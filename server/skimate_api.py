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
REGION_TTL_S = 7 * 24 * 3600
BULLETIN_TTL_S = 5 * 60  # kurz: um 17 Uhr wechseln die Berichte, Zwischenausgaben sollen schnell da sein
MISS_TTL_S = 60  # gegen 17 Uhr fehlt der neue Bericht einige Minuten: schnell wieder nachsehen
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
# Lizenz belegt, aber nicht freigeschaltet. Frankreich: erst wieder, wenn die Anzeige drei Tage lang fehlerfrei gegen die
# amtliche Seite geprüft ist (22.12.2026: nachmittags überlappen sich heutiger und morgiger Bericht).
# Slowenien: amtliche Seite zeigte am 22.12. keinen aktuellen Bericht, Vergleich daher nicht möglich.
PENDING = {"FR", "SI"}
# Weiterverwendung mit Quellenangabe erlaubt, ohne CC-Lizenz: Frankreich (Etalab 2.0, Quelle Météo-France), Slowenien (Quelle ARSO).
# Öffentliche App (?pub=1) bekommt nur diese Dienste; Vorarlberg unklar (Anfrage vom 22.12.2026 läuft).
PUBLIC_OK = (set(LICENSES) | {"FR", "SI"}) - PENDING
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
SOURCE_NAMES = {"CH": "SLF slf.ch", "FR": "Météo-France", "SI": "ARSO", "AT-04": "LWD Oberösterreich"}

_lock = threading.Lock()
_regions = {}    # Präfix -> (geladen_um, [(id, bbox, polygone)])
_bulletins = {}  # (Präfix, Datum) -> (geladen_um, [bulletins] oder None)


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


def find_region(lat, lon):
    """(Präfix, Regions-ID) der Mikroregion, in der die Position liegt, sonst None."""
    for prefix in PREFIXES:
        for rid, (x0, y0, x1, y1), polys in regions(prefix):
            if x0 <= lon <= x1 and y0 <= lat <= y1 and any(_in_polygon(lon, lat, p) for p in polys):
                return prefix, rid
    return None


# ---------- Berichte ----------

def _fetch_bulletins(prefix, day):
    for lang in (".de", ""):
        try:
            return json.loads(_get(BULLETIN_URL.format(d=day, p=prefix, lang=lang)))["bulletins"]
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
    return None


def bulletins(prefix, day):
    key = (prefix, day)
    with _lock:
        hit = _bulletins.get(key)
    if hit and time.time() - hit[0] < (BULLETIN_TTL_S if hit[1] else MISS_TTL_S):
        return hit[1]
    try:
        data = _fetch_bulletins(prefix, day)
    except (urllib.error.URLError, OSError, ValueError) as e:
        print(f"bericht {prefix} {day}: {e}", file=sys.stderr)
        return hit[1] if hit else None
    with _lock:
        _bulletins[key] = (time.time(), data)
    return data


def _ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def pick_bulletin(prefix, rid, now=None):
    """Bericht für die Region, der jetzt gilt; sonst der neueste der letzten zwei Tage.

    Gelten zwei zugleich (Frankreich gibt nachmittags schon den für morgen heraus), zählt der, der zuerst endet: Er
    beschreibt den laufenden Tag. Bei gleichem Ende gewinnt der zuletzt veröffentlichte (außerplanmäßige Ausgabe).
    """
    now = now or datetime.now(timezone.utc)
    best = None
    valid = []
    for off in (1, 0, -1):
        day = (now + timedelta(days=off)).astimezone(TZ).date().isoformat()
        for b in bulletins(prefix, day) or []:
            if not any(r.get("regionID") == rid for r in b.get("regions", [])):
                continue
            vt = b.get("validTime", {})
            start, end = _ts(vt["startTime"]), _ts(vt["endTime"])
            if start <= now < end:
                valid.append((end, -_ts(b.get("publicationTime") or vt["startTime"]).timestamp(), len(valid), b))
            elif end <= now and (best is None or end > _ts(best["validTime"]["endTime"])):
                best = b
    if valid:
        return min(valid)[3], True
    return best, False


# ---------- Verdichten (Format v1) ----------

def _bound(v):
    if v is None:
        return None
    return "WG" if str(v).lower() == "treeline" else str(v)


def _short(name):
    """Kurzname für den Kopf der Uhr (Platz für etwa 11 Zeichen neben dem Datum)."""
    if name.startswith("Totes Gebirge"):
        return "Totes Geb."  # nur "Totes" liest sich auf der Uhr falsch
    cut = name.split(",")[0]
    for suffix in (" Gruppe", "gruppe", " Group", " Alpen", " Alps", " Mountains"):
        cut = cut.replace(suffix, "")
    cut = cut.strip()
    if len(cut) <= 11:
        return cut
    return cut.split(" ")[0]  # nicht abschneiden ("Werdenfelse"), die Uhr kürzt bei Bedarf selbst mit "…"


def compact(b, rid, current, prefix=""):
    # Stufen: Vor- und Nachmittag zusammengefasst zum jeweils höheren Wert (vorsichtig).
    lo = hi = 0
    bd = None
    for r in b.get("dangerRatings", []):
        lv = LEVELS.get(r.get("mainValue"), 0)
        el = r.get("elevation") or {}
        if el.get("upperBound") is not None and el.get("lowerBound") is None:
            lo = max(lo, lv)
            bd = bd or _bound(el["upperBound"])
        elif el.get("lowerBound") is not None and el.get("upperBound") is None:
            hi = max(hi, lv)
            bd = bd or _bound(el["lowerBound"])
        else:
            lo, hi = max(lo, lv), max(hi, lv)
    if lo == 0:
        lo = hi
    if hi == 0:
        hi = lo
    if lo == hi:
        bd = None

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
        "day": end.strftime("%d.%m."), "lo": lo, "hi": hi, "bd": bd,
        "p": probs,
        "src": SOURCE_NAMES.get(prefix) or (b.get("source", {}).get("provider", {}).get("name") or "EAWS")[:20],
        "exp": int(end.timestamp()),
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
    hit = find_region(lat, lon)
    if hit is None:
        return {"v": 1, "err": "region"}
    return bulletin_region(hit[0], hit[1], pub)


def bulletin_region(prefix, rid, pub=False):
    if prefix in LOCKED or _gesperrt(prefix, rid) or (pub and prefix not in PUBLIC_OK):
        return {"v": 1, "err": "lizenz", "reg": rid}
    b, current = pick_bulletin(prefix, rid)
    if b is None or not current:  # abgelaufene Berichte nie ausliefern, die Uhr zeigt dann "Noch kein Bericht"
        return {"v": 1, "err": "bericht", "reg": rid}
    return compact(b, rid, current, prefix)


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
    ids, out, last = {}, [], None
    for j in range(AREA_N):
        y = lat + (j - h) * dlat
        for i in range(AREA_N):
            x = lon + (i - h) * dlon
            hit = None
            for c in ([last] if last else []) + near:  # Nachbarfelder liegen meist in derselben Region
                if c[2][0] <= x <= c[2][2] and c[2][1] <= y <= c[2][3] and any(_in_polygon(x, y, q) for q in c[3]):
                    hit = c
                    break
            last = hit
            out.append("0" if hit is None else chr(48 + ids.setdefault((hit[0], hit[1]), len(ids) + 1)))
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
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()


if __name__ == "__main__":
    main()
