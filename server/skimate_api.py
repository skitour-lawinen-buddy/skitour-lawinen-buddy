#!/usr/bin/env python3
"""Skimate-API: Lawinenbericht für eine Position, auf die Uhr verdichtet (Format v1, siehe source/Bulletin.mc).

GET /terrain?lat=47.1&lon=11.4   ->  Hangneigung/Exposition um die Position (server/terrain.py, Copernicus DEM)
GET /bulletin?lat=47.1&lon=11.4  ->  {"v":1,"reg":"AT-07-19","name":…,"day":"01.12.","lo":2,"hi":3,"bd":"2600","p":[…],…}
Fehler ebenfalls als JSON mit HTTP 200: {"v":1,"err":"region"} (keine Warnregion) bzw. "bericht" (keiner veröffentlicht).

Quellen (EAWS, static.avalanche.report): Warnregionen regions.avalanches.org (CC0), Berichte CAAMLv6 je Land/Region.
Nur Python-Standardbibliothek. Zwischenspeicher im Speicher, Regionen zusätzlich auf Platte (CACHE_DIR).
"""
import json
import math
import os
import sys
import threading
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse
from zoneinfo import ZoneInfo

import terrain

PORT = int(os.environ.get("SKIMATE_API_PORT", "8781"))
CACHE_DIR = os.environ.get("SKIMATE_API_CACHE", os.path.expanduser("~/.cache/skimate-api"))
REGIONS_URL = "https://regions.avalanches.org/micro-regions/{p}_micro-regions.geojson.json"
BULLETIN_URL = "https://static.avalanche.report/eaws_bulletins/{d}/{d}-{p}{lang}.json"
UA = "skitour-lawinen-buddy-api/1 (open source Garmin data field)"

# Warndienste mit Berichten im EAWS-Verzeichnis (Alpen zuerst). Längster passender Präfix gewinnt.
PREFIXES = [
    "AT-02", "AT-03", "AT-04", "AT-05", "AT-06", "AT-07", "AT-08", "DE-BY", "CH",
    "IT-32-BZ", "IT-32-TN", "IT-21", "IT-23", "IT-25", "IT-34", "IT-57", "SI", "FR",
]
# Dateien der Warndienste selbst, gleiches Format. Die Sammelstelle hinkt beim Ausgabewechsel (17 Uhr) einige Minuten nach; diese hier
# sind pünktlich da. Gefragt werden sie nur, wenn sonst kein gültiger Bericht vorliegt. AINEVA (übriges Italien), FR, SI: nur Sammelstelle.
_LAW = "https://static.{}.lawinen-warnung.eu/bulletins/latest/{}_de_CAAMLv6.json"
_EUR = "https://avalanche.report/bulletins/latest/EUREGIO_de_CAAMLv6.json"
OFFICIAL_URL = {"AT-07": _EUR, "IT-32-BZ": _EUR, "IT-32-TN": _EUR, "AT-02": "https://avalanche.report/bulletins/latest/AT-02_de_CAAMLv6.json",
                "CH": "https://aws.slf.ch/api/bulletin/caaml/de/json",
                **{p: _LAW.format(p.lower(), p) for p in ("AT-03", "AT-04", "AT-05", "AT-06", "AT-08", "DE-BY")}}
REGION_TTL_S = 7 * 24 * 3600
BULLETIN_TTL_S = 5 * 60  # kurz: um 17 Uhr wechseln die Berichte, Zwischenausgaben sollen schnell da sein
STALE_S = 15 * 60     # so alt darf ein Bericht sein, den die Uhr sofort bekommt, während im Hintergrund neu geholt wird
WARM_S = 2 * 3600     # so lange nach der letzten Anfrage hält der Server einen Dienst von selbst frisch
MISS_TTL_S = 60  # fehlt ein Bericht: bald wieder nachsehen
NEXT_H = 3         # so früh vor dem Ende eines Berichts kann der nächste schon gelten (Frankreich: zwei Stunden)
TZ = ZoneInfo("Europe/Vienna")

LEVELS = {"low": 1, "moderate": 2, "considerable": 3, "high": 4, "very_high": 5}
PROBLEMS = {
    "new_snow": "ns", "wind_slab": "ws", "persistent_weak_layers": "pw",
    "wet_snow": "we", "gliding_snow": "gl", "cornices": "co",
}
ASPECT_BITS = {"N": 1, "NE": 2, "E": 4, "SE": 8, "S": 16, "SW": 32, "W": 64, "NW": 128}
# Lizenz je Warndienst, soweit belegt (siehe docs/DATA_SOURCES.md, Stand 02.12.2026).
# Euregio (Tirol, Südtirol, Trentino) und Kärnten: avalanche.report CC BY 4.0. Salzburg: CC BY 4.0 (lawine.salzburg.at/impressum).
# AINEVA-Regionen: CC BY 4.0 (bollettini.aineva.it open-data). SLF: CC BY 4.0 mit sichtbarem Verweis auf slf.ch.
LICENSES = {
    "AT-02": "CC BY 4.0", "AT-05": "CC BY 4.0", "AT-07": "CC BY 4.0", "IT-32-BZ": "CC BY 4.0", "IT-32-TN": "CC BY 4.0",
    "IT-21": "CC BY 4.0", "IT-23": "CC BY 4.0", "IT-25": "CC BY 4.0", "IT-34": "CC BY 4.0", "IT-57": "CC BY 4.0",
    "CH": "CC BY 4.0", "AT-03": "CC BY 4.0", "AT-06": "CC BY 4.0", "DE-BY": "CC BY 4.0",
    "AT-04": "CC BY 4.0",
}
# NÖ, Steiermark, Bayern belegt am 22.12.2026: open_data_noe.html, lawine-steiermark.at/kontakt/nutzungsbedingungen,
# lawinenwarndienst.bayern.de/presse/#caaml (Bayern hat auf Anfrage per Mail darauf verwiesen).
# Oberösterreich belegt am 23.12.2026: oberoesterreich.avalanche-warnings.eu/open_data.html (per Mail darauf verwiesen).
# Lizenz belegt, aber nicht freigeschaltet. Slowenien: am 22.12.2026 kein aktueller Bericht auf der amtlichen Seite, Vergleich nicht möglich.
# Frankreich ist seit 25.12.2026 frei: an zwei Tagen alle 35 Massive von Hand gegen die amtlichen Dateien verglichen.
PENDING = {"SI"}
# Weiterverwendung mit Quellenangabe erlaubt, ohne CC-Lizenz: Frankreich (Etalab 2.0, Quelle Météo-France), Slowenien (Quelle ARSO).
# Öffentliche App (?pub=1) bekommt nur diese Dienste. Vorarlberg: mit Erlaubnis des Warndienstes (24.12.2026), ohne CC-Lizenz.
PUBLIC_OK = (set(LICENSES) | {"FR", "SI", "AT-08"}) - PENDING
# Für alle Fassungen gesperrt, auch Tester und Dev (z. B. SKIMATE_API_LOCKED="AT-08", solange der Dienst nicht geantwortet hat).
LOCKED = {x for x in os.environ.get("SKIMATE_API_LOCKED", "").split(",") if x}
# Sperrdatei des täglichen Abgleichs (abgleich.py): {"DE-BY": "Grund", "FR-03": "Grund"} sperrt Dienst oder einzelne Region.
SPERRE = os.environ.get("SKIMATE_API_SPERRE", os.path.join(CACHE_DIR, "sperre.json"))
# Frankreich liefert keine Gebietsnamen mit. Namen: regions.avalanches.org (CC0), zwei Tippfehler berichtigt.
REGION_NAMES = {
    "FR-01": "Chablais", "FR-02": "Aravis", "FR-03": "Mont-Blanc", "FR-04": "Bauges",
    "FR-05": "Beaufortain", "FR-06": "Haute-Tarentaise", "FR-07": "Chartreuse", "FR-08": "Belledonne",
    "FR-09": "Maurienne", "FR-10": "Vanoise", "FR-11": "Haute-Maurienne", "FR-12": "Grandes-Rousses",
    "FR-13": "Thabor", "FR-14": "Vercors", "FR-15": "Oisans", "FR-16": "Pelvoux",
    "FR-17": "Queyras", "FR-18": "Devoluy", "FR-19": "Champsaur", "FR-20": "Embrunais-Parpaillon",
    "FR-21": "Ubaye", "FR-22": "Haut-Var/Haut-Verdon", "FR-23": "Mercantour", "FR-40": "Cinto-Rotondo",
    "FR-41": "Renoso-Incudine", "FR-64": "Pays-Basque", "FR-65": "Aspe-Ossau", "FR-66": "Haute-Bigorre",
    "FR-67": "Aure-Louron", "FR-68": "Luchonnais", "FR-69": "Couserans", "FR-70": "Haute-Ariege",
    "FR-72": "Orlu St Barthelemy", "FR-73": "Capcir-Puymorens", "FR-74": "Cerdagne-Canigou",
}
SOURCE_NAMES = {"CH": "SLF slf.ch", "FR": "Météo-France", "SI": "ARSO", "AT-04": "LWD Oberösterreich", "AT-08": "LWD Vorarlberg",
                # wie in der Sammelstelle; die Dateien der Warndienste selbst nennen den Namen nicht
                "AT-02": "LWD Kärnten", "AT-03": "LWD Niederösterreich", "AT-05": "LWD Salzburg", "AT-06": "LWD Steiermark", "AT-07": "LWD Tirol",
                "DE-BY": "LWD Bayern", "IT-32-BZ": "AINEVA Provinz Bozen", "IT-32-TN": "AINEVA Trentino"}
# Vorarlberg (mit Erlaubnis des Warndienstes, 24.12.2026, keine CC-Lizenz): Veröffentlichungszeit und Gültigkeitsende müssen sichtbar sein. Die Zeit
# steht in der Kopfzeile anstelle des Tages, das Ende zeigt die Uhr im Bericht („Gilt bis …“).
SHOW_PUBLISHED = {"AT-08", "FR"}
SHORT_NAMES = {"Bregenzerwaldgebirge": "Bregenzerwald", "Allgäuer Alpen West": "Allgäu West", "Lechquellengebirge": "Lechquellen",
               "Voralpenbereich": "Voralpen"}

_lock = threading.Lock()
_regions = {}    # Präfix -> (geladen_um, [(id, bbox, polygone)])
_bulletins = {}  # (Präfix, Datum) -> (geladen_um, [bulletins] oder None, frisch_bis)
_gates = {}      # (Präfix, Datum) -> Lock, damit derselbe Tag nur einmal zugleich geholt wird
_running = set() # läuft gerade im Hintergrund
_used = {}       # Präfix -> zuletzt gefragt
_pool = ThreadPoolExecutor(max_workers=8)     # Anfragen, auf die eine Uhr wartet
_pool_bg = ThreadPoolExecutor(max_workers=4)  # nur Auffrischen, darf Uhren nie aufhalten


def _get(url, timeout=20):
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


# ---------- Warnregionen ----------

def _load_regions(prefix):
    path = os.path.join(CACHE_DIR, f"{prefix}.geojson")
    fresh = os.path.exists(path) and time.time() - os.path.getmtime(path) < REGION_TTL_S
    if not fresh:
        try:
            raw = _get(REGIONS_URL.format(p=prefix))
            os.makedirs(CACHE_DIR, exist_ok=True)
            with open(path + ".tmp", "wb") as f:
                f.write(raw)
            os.replace(path + ".tmp", path)
        except (urllib.error.URLError, OSError) as e:
            if not os.path.exists(path):
                print(f"regionen {prefix}: {e}", file=sys.stderr)
                return []
    with open(path, encoding="utf-8") as f:
        feats = json.load(f)["features"]
    today = datetime.now(TZ).date().isoformat()
    out = []
    for ft in feats:
        pr = ft["properties"]
        if pr.get("end_date") and pr["end_date"] <= today:
            continue
        if pr.get("start_date") and pr["start_date"] > today:
            continue
        g = ft["geometry"]
        polys = g["coordinates"] if g["type"] == "MultiPolygon" else [g["coordinates"]]
        xs = [p[0] for poly in polys for p in poly[0]]
        ys = [p[1] for poly in polys for p in poly[0]]
        out.append((pr["id"], (min(xs), min(ys), max(xs), max(ys)), polys))
    return out


def regions(prefix):
    with _lock:
        hit = _regions.get(prefix)
    if hit and time.time() - hit[0] < REGION_TTL_S:
        return hit[1]
    data = _load_regions(prefix)
    with _lock:
        _regions[prefix] = (time.time(), data)
    return data


def _in_ring(x, y, ring):
    inside = False
    j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i][0], ring[i][1]
        xj, yj = ring[j][0], ring[j][1]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi:
            inside = not inside
        j = i
    return inside


def _in_polygon(x, y, poly):
    return _in_ring(x, y, poly[0]) and not any(_in_ring(x, y, hole) for hole in poly[1:])


def _hits(lat, lon, cand):
    """Alle Regionen [(Präfix, Regions-ID)] aus cand, in denen die Position liegt, in der Reihenfolge von PREFIXES."""
    return [(c[0], c[1]) for c in cand
            if c[2][0] <= lon <= c[2][2] and c[2][1] <= lat <= c[2][3] and any(_in_polygon(lon, lat, q) for q in c[3])]


def find_regions(lat, lon):
    """Mikroregionen an der Position. Meist eine; an Landesgrenzen überlappen sich amtliche Umrisse stellenweise."""
    return _hits(lat, lon, ((p, rid, b, polys) for p in PREFIXES for rid, b, polys in regions(p)))


def pick_region(hits, pub, memo=None):
    """Mehrere Regionen am selben Ort: die mit der höheren Gefahrenstufe, bei Gleichstand die erste. Ohne Bericht zählt als 0."""
    if len(hits) < 2:
        return hits[0] if hits else None
    memo = {} if memo is None else memo

    def level(h):
        if h not in memo:
            d = bulletin_region(h[0], h[1], pub)
            memo[h] = (0, 0) if "err" in d else (max(d["lo"], d["hi"]), min(d["lo"], d["hi"]))
        return memo[h]
    return max(hits, key=level)   # max nimmt bei Gleichstand den ersten


def _fetch_bulletins(prefix, day):
    if day == "amtlich":
        return [b for b in json.loads(_get(OFFICIAL_URL[prefix]))["bulletins"]
                if any(str(r.get("regionID", "")).startswith(prefix) for r in b.get("regions", []))] or None
    for lang in (".de", ""):
        try:
            return json.loads(_get(BULLETIN_URL.format(d=day, p=prefix, lang=lang)))["bulletins"]
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
    return None


def _wait_s(day, data):
    """So lange gilt ein Abruf als frisch. Der Bericht für morgen erscheint nachmittags: bis dahin seltener nachsehen."""
    now = datetime.now(TZ)
    if not data and now.hour == 17 and now.minute < 20:
        return 15           # Ausgabewechsel: jede Minute ohne Bericht zählt
    if day == "amtlich":
        return MISS_TTL_S   # wird nur in der Lücke gebraucht: jede Minute nachsehen
    if data:
        return BULLETIN_TTL_S
    return BULLETIN_TTL_S if day > now.date().isoformat() and now.hour < 13 else MISS_TTL_S


def _refresh(key):
    """Einen Tag eines Dienstes neu holen, je Schlüssel nur einmal zugleich. Fehler: alten Stand behalten, erst später neu versuchen."""
    with _lock:
        gate = _gates.setdefault(key, threading.Lock())
    with gate:
        with _lock:
            e = _bulletins.get(key)
        now = time.time()
        if e and now < e[2]:        # ein anderer Aufruf war schneller
            return e
        try:
            data = _fetch_bulletins(*key)
            e = (now, data, now + _wait_s(key[1], data))
        except (urllib.error.URLError, OSError, ValueError, KeyError) as x:
            print(f"bericht {key[0]} {key[1]}: {type(x).__name__}", file=sys.stderr)
            e = (e[0], e[1], time.time() + MISS_TTL_S) if e else (0, None, time.time() + 20)
        with _lock:
            _bulletins[key] = e
        return e


def _sync_needed(e, now):
    """Muss die Anfrage warten? Nein, solange der Stand frisch ist oder ein vorhandener Bericht höchstens STALE_S alt."""
    return e is None or (now >= e[2] and (not e[1] or now - e[0] > STALE_S))


def bulletins(prefix, day, wait=True):
    """Berichte eines Dienstes für einen Tag. Vorhandenes sofort, Auffrischen im Hintergrund; Abgelaufenes siebt pick_bulletin aus.
    wait=False: auch auf einen Tag, der beim letzten Mal noch fehlte, nicht warten."""
    key, now = (prefix, day), time.time()
    with _lock:
        e = _bulletins.get(key)
    if _sync_needed(e, now) and (wait or e is None or e[1]):
        e = _refresh(key)
    elif now >= e[2]:
        _later(key)
    return e[1]


def _later(key):
    with _lock:
        if key in _running:
            return
        _running.add(key)

    def job():
        try:
            _refresh(key)
        finally:
            with _lock:
                _running.discard(key)
    _pool_bg.submit(job)


def _days(now=None):
    now = now or datetime.now(timezone.utc)
    return [(now + timedelta(days=off)).astimezone(TZ).date().isoformat() for off in (1, 0, -1)]


def _prefetch(prefixes):
    """Fehlende Tage gleichzeitig statt nacheinander holen und merken, dass diese Dienste gerade gebraucht werden."""
    now = time.time()
    keys = [(p, d) for p in prefixes for d in _days()]
    with _lock:
        for p in prefixes:
            _used[p] = now
        need = [k for k in keys if k not in _bulletins or (_bulletins[k][1] and _sync_needed(_bulletins[k], now))]
    if len(need) > 1:
        list(_pool.map(_refresh, need))


def _warm():
    """Dienste, die in den letzten zwei Stunden gefragt waren, im Hintergrund frisch halten; alte Tage aufräumen."""
    while True:
        time.sleep(15)
        try:
            now, days = time.time(), _days()
            with _lock:
                keys = [(p, d) for p, t in _used.items() if now - t < WARM_S for d in days]
                due = [k for k in keys if k not in _bulletins or now >= _bulletins[k][2]]
                for k in [k for k in _bulletins if k[1] < days[2] and k[1] != "amtlich"]:
                    del _bulletins[k]
                    _gates.pop(k, None)
            for k in due:
                _later(k)
        except Exception as e:
            print(f"auffrischen: {type(e).__name__}", file=sys.stderr)


def _ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def pick_bulletin(prefix, rid, now=None):
    """Bericht für die Region, der jetzt gilt; sonst der neueste der letzten zwei Tage.

    Gelten zwei zugleich (Frankreich gibt nachmittags schon den für morgen heraus), zählt der, der zuerst endet, mit den höheren
    Stufen aus beiden (both). Bei gleichem Ende gewinnt der zuletzt veröffentlichte (außerplanmäßige Ausgabe).
    """
    now = now or datetime.now(timezone.utc)
    old = _next_old(prefix, now)   # vor dem ersten Blick: der stößt schon das Auffrischen an
    # Erst mit dem, was da ist; ohne gültigen Bericht auf fehlende Tage warten; dann beim Warndienst selbst nachsehen.
    for step in (0, 1, 2) if prefix in OFFICIAL_URL else (0, 1):
        best = None if step < 2 else best
        valid = []
        for day in _days(now) if step < 2 else ["amtlich"]:
            for b in bulletins(prefix, day, step > 0) or []:
                if not any(r.get("regionID") == rid for r in b.get("regions", [])):
                    continue
                vt = b.get("validTime", {})
                start, end = _ts(vt["startTime"]), _ts(vt["endTime"])
                if start <= now < end:
                    valid.append((end, -_ts(b.get("publicationTime") or vt["startTime"]).timestamp(), len(valid), b))
                elif end <= now and (best is None or end > _ts(best["validTime"]["endTime"])):
                    best = b
        if valid and not (step == 0 and old and max(v[0] for v in valid) - now < timedelta(hours=NEXT_H)):
            return both(sorted(valid)), True
    return best, False


def _next_old(prefix, now):
    """Stand für morgen leer und veraltet: Niemand hat gefragt, also hielt ihn auch niemand frisch. Endet der laufende Bericht bald, muss die
    Anfrage dann einmal warten: Der neue gilt womöglich schon und nennt eine höhere Stufe."""
    with _lock:
        e = _bulletins.get((prefix, _days(now)[0]))
    t = time.time()
    return e is not None and not e[1] and t >= e[2] and t - e[0] > 3 * MISS_TTL_S


def both(valid):
    """Zwei gültige Berichte mit verschiedenem Ende: der laufende, dazu die Stufen und Probleme des neuen. Sonst wäre die
    Stufe an Tagen mit steigender Gefahr zwei Stunden lang zu niedrig (Frankreich 2026: 948 von 5105 Fällen)."""
    b, ends = valid[0][3], {valid[0][0]}
    for end, _, _, x in valid[1:]:
        if end in ends:
            continue  # ältere Ausgabe desselben Zeitraums
        ends.add(end)
        b = dict(b, **{k: (b.get(k) or []) + (x.get(k) or []) for k in ("dangerRatings", "avalancheProblems")})  # compact vereint gleiche Probleme
    return b


# ---------- Verdichten (Format v1) ----------

def _bound(v):
    if v is None:
        return None
    return "WG" if str(v).lower() == "treeline" else str(v)


def _short(name):
    """Kurzname für den Kopf der Uhr (Platz für etwa 11 Zeichen neben dem Datum)."""
    if name in SHORT_NAMES:
        return SHORT_NAMES[name]
    if name.startswith("Totes Gebirge"):
        return "Totes Geb."  # nur "Totes" liest sich auf der Uhr falsch
    cut = name.split(",")[0]
    for suffix in (" Gruppe", "gruppe", " Group", " Alpen", " Alps", " Mountains"):
        cut = cut.replace(suffix, "")
    cut = cut.strip()
    if len(cut) <= 11:
        return cut
    return cut.split(" ")[0]  # nicht abschneiden ("Werdenfelse"), die Uhr kürzt bei Bedarf selbst mit "…"


def _published(b):
    """Veröffentlicht, in Ortszeit und so kurz, dass der Gebietsname daneben passt: "23.12. 17h" bzw. "23.12. 8:30"."""
    t = _ts(b.get("publicationTime") or b["validTime"]["startTime"]).astimezone(TZ)
    return t.strftime("%d.%m. ") + (f"{t.hour}h" if t.minute == 0 else f"{t.hour}:{t.minute:02d}")


def compact(b, rid, current, prefix=""):
    # Stufen: Vor- und Nachmittag zusammengefasst zum jeweils höheren Wert (vorsichtig).
    lo = hi = 0
    bounds = set()
    for r in b.get("dangerRatings", []):
        lv = LEVELS.get(r.get("mainValue"), 0)
        el = r.get("elevation") or {}
        if el.get("upperBound") is not None and el.get("lowerBound") is None:
            lo = max(lo, lv)
            bounds.add(_bound(el["upperBound"]))
        elif el.get("lowerBound") is not None and el.get("upperBound") is None:
            hi = max(hi, lv)
            bounds.add(_bound(el["lowerBound"]))
        else:
            lo, hi = max(lo, lv), max(hi, lv)
    lo, hi = lo or hi, hi or lo
    # Vormittags und nachmittags können verschiedene Höhengrenzen gelten. Es zählt die, bei der die höhere Stufe den größeren Bereich
    # bekommt. Waldgrenze und Meter sind nicht vergleichbar: dann gilt die höhere Stufe überall.
    bd = None
    if lo != hi and bounds:
        if len(bounds) > 1 and "WG" in bounds:
            lo = hi = max(lo, hi)
        elif len(bounds) == 1:
            bd = bounds.pop()
        else:
            bd = str((min if hi > lo else max)(int(x) for x in bounds))
    elif lo != hi:
        lo = hi = max(lo, hi)

    probs = []
    for p in b.get("avalancheProblems", []):
        t = PROBLEMS.get(p.get("problemType"))
        if t is None:
            continue
        el = p.get("elevation") or {}
        mask = 0
        for a in p.get("aspects") or []:
            mask |= ASPECT_BITS.get(a, 0)
        e = {"t": t, "a": mask or 0xFF}
        if el.get("lowerBound") is not None:
            e["lb"] = _bound(el["lowerBound"])
        if el.get("upperBound") is not None:
            e["ub"] = _bound(el["upperBound"])
        same = next((q for q in probs if q["t"] == t), None)
        if same:  # dasselbe Problem mehrfach (Vor-/Nachmittag, zwei Höhenbänder): Expositionen und Höhen vereinen
            same["a"] |= e["a"]
            for k, weiter in (("lb", min), ("ub", max)):
                v, w = same.pop(k, None), e.get(k)
                if v is not None and w is not None:
                    if v == w:
                        same[k] = v
                    elif "WG" not in (v, w):
                        same[k] = str(weiter(int(v), int(w)))
                    # Waldgrenze gegen Meter: nicht vergleichbar, Grenze weglassen (gilt dann in allen Höhen)
            continue
        probs.append(e)
    # Uhr-Fassungen bis 0.7.2 senken die Stufe außerhalb der genannten Problemzonen um eins. "xx" (alle Expositionen und
    # Höhen) verhindert das: gezeigt wird immer die amtliche Stufe. Ab 0.8.0 senkt die Uhr nie und blendet "xx" neben
    # echten Problemen aus; alte Fassungen zeigen es höchstens als zweiten Chip "Problem".
    if max(lo, hi) > 1:
        probs.append({"t": "xx", "a": 0xFF})

    name = next((r.get("name") for r in b.get("regions", []) if r.get("regionID") == rid), None) or REGION_NAMES.get(rid, rid)
    end = _ts(b["validTime"]["endTime"]).astimezone(TZ)
    out = {
        "v": 1, "reg": rid, "name": name, "short": _short(name),
        "day": _published(b) if prefix in SHOW_PUBLISHED else end.strftime("%d.%m."), "lo": lo, "hi": hi, "bd": bd,
        "p": probs,
        "src": SOURCE_NAMES.get(prefix) or (b.get("source", {}).get("provider", {}).get("name") or "EAWS")[:20],
        "exp": int(end.timestamp()),
        **({"pub": int(_ts(b.get("publicationTime") or b["validTime"]["startTime"]).timestamp())} if prefix in SHOW_PUBLISHED else {}),
    }
    if prefix in LICENSES:
        out["lic"] = LICENSES[prefix]
    if not current:
        out["alt"] = 1  # kein gültiger Bericht für heute, das ist der letzte
    return out


_sperre = {"mtime": None, "ids": {}}


def _gesperrt(prefix, rid):
    """Vom Abgleich gesperrt? Datei wird neu gelesen, sobald sie sich ändert; unlesbar = letzter Stand bleibt."""
    try:
        m = os.stat(SPERRE).st_mtime_ns
        if m != _sperre["mtime"]:
            with open(SPERRE, encoding="utf-8") as f:
                _sperre["ids"] = dict(json.load(f))
            _sperre["mtime"] = m
    except FileNotFoundError:
        _sperre.update(mtime=None, ids={})
    except (OSError, ValueError, TypeError) as e:
        print(f"sperrdatei: {type(e).__name__}", file=sys.stderr)
    return prefix in _sperre["ids"] or rid in _sperre["ids"]


def bulletin_for(lat, lon, pub=False):
    hit = pick_region(find_regions(lat, lon), pub)
    if hit is None:
        return {"v": 1, "err": "region"}
    return bulletin_region(hit[0], hit[1], pub)


def bulletin_region(prefix, rid, pub=False):
    if prefix in LOCKED or _gesperrt(prefix, rid) or (pub and prefix not in PUBLIC_OK):
        return {"v": 1, "err": "lizenz", "reg": rid}
    _prefetch([prefix])
    b, current = pick_bulletin(prefix, rid)
    if b is None or not current:  # abgelaufene Berichte nie ausliefern, die Uhr zeigt dann "Noch kein Bericht"
        return {"v": 1, "err": "bericht", "reg": rid}
    d = compact(b, rid, current, prefix)
    if max(d["lo"], d["hi"]) == 0:  # Bericht ohne Gefahrenstufe (Schweiz, 17.-19.12.2026): wie „kein Bericht“, die Uhr warnt dann ab 30°
        return {"v": 1, "err": "bericht", "reg": rid}
    return d


AREA_N = 41         # Felder je Seite
AREA_STEP_M = 500   # Feldgröße: 41 x 500 m = rund 10 km in jede Richtung


def area_for(lat, lon, pub=False):
    """Alle Berichte im Umkreis: Raster mit Regionsnummern plus Liste der Berichte (Format a1, siehe source/Area.mc).

    So kennt die Uhr auch ohne Empfang den Bericht, der an ihrer Position gilt. "g": Zeilen Süd->Nord, Spalten West->Ost,
    ein Zeichen je Feld: "0" keine Region, sonst chr(48 + Nummer), Nummer 1 = erster Eintrag in "l".
    """
    h = AREA_N // 2
    dlat = AREA_STEP_M / 111320.0
    dlon = AREA_STEP_M / (111320.0 * math.cos(math.radians(lat)))
    box = (lon - (h + 1) * dlon, lat - (h + 1) * dlat, lon + (h + 1) * dlon, lat + (h + 1) * dlat)
    near = [(p, rid, b, polys) for p in PREFIXES for rid, b, polys in regions(p)
            if b[0] <= box[2] and b[2] >= box[0] and b[1] <= box[3] and b[3] >= box[1]]
    ids, out, memo = {}, [], {}
    for j in range(AREA_N):
        y = lat + (j - h) * dlat
        for i in range(AREA_N):
            x = lon + (i - h) * dlon
            hit = pick_region(_hits(y, x, near), pub, memo)
            out.append("0" if hit is None else chr(48 + ids.setdefault((hit[0], hit[1]), len(ids) + 1)))
    _prefetch({p for p, _ in ids} - LOCKED)
    lst = [bulletin_region(p, rid, pub) for p, rid in ids]
    return {"v": 1, "a": 1, "lat": round(lat, 4), "lon": round(lon, 4), "st": AREA_STEP_M, "n": AREA_N, "g": "".join(out), "l": lst}


# ---------- HTTP ----------

class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        u = urlparse(self.path)
        if u.path == "/health":
            return self._send(200, {"ok": True})
        if u.path not in ("/bulletin", "/area", "/terrain", "/tile"):
            return self._send(404, {"err": "not found"})
        q = parse_qs(u.query)
        try:
            lat, lon = float(q["lat"][0]), float(q["lon"][0])
            if not (-90 <= lat <= 90 and -180 <= lon <= 180) or math.isnan(lat) or math.isnan(lon):
                raise ValueError
        except (KeyError, ValueError, IndexError):
            return self._send(400, {"v": 1, "err": "lat/lon"})
        try:
            pub = q.get("pub", ["0"])[0] == "1"
            if u.path == "/terrain":
                self._send(200, terrain.grid(lat, lon))
            elif u.path == "/tile":
                self._send(200, terrain.tile(lat, lon))
            else:
                self._send(200, (area_for if u.path == "/area" else bulletin_for)(lat, lon, pub))
        except Exception as e:  # nie mit Stacktrace an die Uhr
            print(f"fehler: {type(e).__name__}", file=sys.stderr)  # keine Position ins Journal
            self._send(200, {"v": 1, "err": "server"})

    def _send(self, code, obj):
        body = json.dumps(obj, ensure_ascii=False, separators=(",", ":")).encode()
        self.send_response(code)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):  # keine Positionen ins Log
        pass


def main():
    if len(sys.argv) == 3:  # Probe von Hand: skimate_api.py <lat> <lon>
        print(json.dumps(bulletin_for(float(sys.argv[1]), float(sys.argv[2])), ensure_ascii=False))
        return
    for p in PREFIXES:  # Regionen vorab laden, damit die erste Uhr-Anfrage nicht wartet
        regions(p)
    threading.Thread(target=_warm, daemon=True).start()
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
