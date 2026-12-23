"""Hangneigung und Exposition rund um eine Position aus dem Höhenmodell Copernicus DEM GLO-30.

Quelle: copernicus-dem-30m (AWS Open Data, frei, Namensnennung: "Copernicus DEM GLO-30, © DLR e.V. 2010-2014 and
© Airbus Defence and Space GmbH 2014-2018 provided under COPERNICUS by the European Union and ESA").
Kacheln 1°x1° als Cloud-Optimized GeoTIFF (float32, DEFLATE, Prädiktor 3, Blöcke 1024x1024). Geholt werden nur die
Blöcke, die gebraucht werden (HTTP-Range), entpackt und als float32 auf Platte zwischengespeichert (je Block 4 MB).
Hinweis: GLO-30 ist ein Oberflächenmodell (mit Wald). An Waldrändern kann die Neigung zu hoch ausfallen.

Raster für die Uhr (Format v2):
  {"v":2,"lat":..,"lon":..,"step":25,"n":25,"g":"<3 Zeichen je Zelle>","z":..}
Zellen zeilenweise von Süd nach Nord, in jeder Zeile von West nach Ost; Mitte = abgefragte Position.
Zeichen 1: Neigung in Grad + 48 (0..70, darüber 70). Zeichen 2: Exposition 0..7 (N, NO, …, NW) + 48, "-" bei flach (<5°).
Zeichen 3: Neigung des steilsten Hangs oberhalb, aus dem eine Lawine bis zur Zelle reichen kann (+48; "0" = keiner).
"""
import array
import json
import math
import os
import struct
import sys
import threading
import urllib.error
import urllib.request
import zlib
from collections import OrderedDict

TILE_URL = ("https://copernicus-dem-30m.s3.amazonaws.com/Copernicus_DSM_COG_10_{ns}{la:02d}_00_{ew}{lo:03d}_00_DEM/"
            "Copernicus_DSM_COG_10_{ns}{la:02d}_00_{ew}{lo:03d}_00_DEM.tif")
UA = "skitour-lawinen-buddy-api/1 (open source Garmin data field)"
GRID_N = 25        # Zellen je Seite (ungerade, Mitte = Position)
GRID_STEP_M = 25   # Abstand der Zellen
FLAT_DEG = 5
MAX_DEG = 70
MEM_BLOCKS = 24    # entpackte Blöcke im Speicher (je 4 MB)
M_PER_DEG = 111320.0

_lock = threading.Lock()
_meta = {}                 # (la, lo) -> dict oder None (keine Kachel, z. B. Meer)
_blocks = OrderedDict()    # (la, lo, bx, by) -> array('f') oder None


def _cache_dir():
    d = os.path.join(os.environ.get("SKIMATE_API_CACHE", os.path.expanduser("~/.cache/skimate-api")), "dem")
    os.makedirs(d, exist_ok=True)
    return d


def _get(url, rng=None, timeout=30):
    h = {"User-Agent": UA}
    if rng:
        h["Range"] = "bytes=%d-%d" % rng
    with urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=timeout) as r:
        return r.read()


def _url(la, lo):
    return TILE_URL.format(ns="N" if la >= 0 else "S", la=abs(la), ew="E" if lo >= 0 else "W", lo=abs(lo))


def _parse_ifd(b):
    """Erstes IFD (volle Auflösung) eines COG lesen; die Kopf-Bytes müssen die Tabellen enthalten."""
    bo = "<" if b[:2] == b"II" else ">"
    off = struct.unpack(bo + "I", b[4:8])[0]
    n = struct.unpack(bo + "H", b[off:off + 2])[0]
    size = {1: 1, 2: 1, 3: 2, 4: 4, 11: 4, 12: 8, 16: 8}
    fmt = {1: "B", 2: "B", 3: "H", 4: "I", 11: "f", 12: "d", 16: "Q"}
    tags = {}
    for i in range(n):
        e = off + 2 + 12 * i
        tag, typ, cnt = struct.unpack(bo + "HHI", b[e:e + 8])
        nbytes = size[typ] * cnt
        pos = e + 8 if nbytes <= 4 else struct.unpack(bo + "I", b[e + 8:e + 12])[0]
        if pos + nbytes > len(b):
            raise ValueError("TIFF-Kopf zu kurz")
        tags[tag] = struct.unpack(bo + str(cnt) + fmt[typ], b[pos:pos + nbytes])
    if tags[259][0] != 8 or tags[339][0] != 3 or tags[258][0] != 32:
        raise ValueError("unerwartetes TIFF-Format")
    return {
        "w": tags[256][0], "h": tags[257][0], "tw": tags[322][0], "th": tags[323][0],
        "pred": tags.get(317, (1,))[0], "off": list(tags[324]), "cnt": list(tags[325]),
        "dx": tags[33550][0], "dy": tags[33550][1], "x0": tags[33922][3], "y0": tags[33922][4],
        "le": bo == "<",
    }


def _meta_for(la, lo):
    key = (la, lo)
    if key in _meta:
        return _meta[key]
    path = os.path.join(_cache_dir(), "%d_%d.json" % key)
    m = None
    if os.path.exists(path):
        with open(path) as f:
            m = json.load(f)
    else:
        try:
            m = _parse_ifd(_get(_url(la, lo), (0, 65535)))
        except urllib.error.HTTPError as e:
            if e.code not in (403, 404):
                raise
            m = {"none": True}  # keine Kachel (Meer oder außerhalb)
        with open(path, "w") as f:
            json.dump(m, f)
    m = None if m.get("none") else m
    _meta[key] = m
    return m


def _decode_block(raw, m):
    """DEFLATE + Gleitkomma-Prädiktor (TIFF Prädiktor 3) -> array('f') tw*th."""
    tw, th = m["tw"], m["th"]
    data = zlib.decompress(raw)
    rowlen = tw * 4
    out = bytearray(len(data))
    for r in range(th):
        row = bytearray(data[r * rowlen:(r + 1) * rowlen])
        if m["pred"] == 3:
            acc = 0
            for i in range(rowlen):  # Byte-Differenzen aufsummieren
                acc = (acc + row[i]) & 255
                row[i] = acc
            o = r * rowlen  # Bytes liegen als Ebenen vor (höchstwertiges Byte zuerst) -> big-endian float
            for k in range(4):
                out[o + k:o + rowlen:4] = row[k * tw:(k + 1) * tw]
        else:
            out[r * rowlen:(r + 1) * rowlen] = row
    a = array.array("f")
    a.frombytes(bytes(out))
    big_endian = m["pred"] == 3 or not m["le"]
    if big_endian != (sys.byteorder == "big"):
        a.byteswap()
    return a


def _block(la, lo, bx, by, m):
    key = (la, lo, bx, by)
    with _lock:
        if key in _blocks:
            _blocks.move_to_end(key)
            return _blocks[key]
    path = os.path.join(_cache_dir(), "%d_%d_%d_%d.f32" % key)
    a = array.array("f")
    if os.path.exists(path):
        with open(path, "rb") as f:
            a.frombytes(f.read())
    else:
        i = by * ((m["w"] + m["tw"] - 1) // m["tw"]) + bx
        off, cnt = m["off"][i], m["cnt"][i]
        a = _decode_block(_get(_url(la, lo), (off, off + cnt - 1), timeout=60), m)
        tmp = path + ".tmp"
        with open(tmp, "wb") as f:
            a.tofile(f)
        os.replace(tmp, path)
    with _lock:
        _blocks[key] = a
        while len(_blocks) > MEM_BLOCKS:
            _blocks.popitem(last=False)
    return a


def _pixel(la, lo, px, py):
    """Höhe am Pixel (px, py) der Kachel (la, lo); px/py dürfen über den Rand laufen (Nachbarkachel)."""
    m = _meta_for(la, lo)
    if m is None:
        return None
    if px < 0 or px >= m["w"] or py < 0 or py >= m["h"]:
        lat = m["y0"] - (py + 0.5) * m["dy"]
        lon = m["x0"] + (px + 0.5) * m["dx"]
        la2, lo2 = math.floor(lat), math.floor(lon)
        if (la2, lo2) == (la, lo):
            return None
        m2 = _meta_for(la2, lo2)
        if m2 is None:
            return None
        return _pixel(la2, lo2, int((lon - m2["x0"]) / m2["dx"]), int((m2["y0"] - lat) / m2["dy"]))
    a = _block(la, lo, px // m["tw"], py // m["th"], m)
    v = a[(py % m["th"]) * m["tw"] + (px % m["tw"])]
    return None if v < -1000 else v


def elevation(lat, lon):
    """Höhe in m, bilinear zwischen den Pixelmitten; None ohne Daten."""
    la, lo = math.floor(lat), math.floor(lon)
    m = _meta_for(la, lo)
    if m is None:
        return None
    fx = (lon - m["x0"]) / m["dx"] - 0.5
    fy = (m["y0"] - lat) / m["dy"] - 0.5
    x, y = math.floor(fx), math.floor(fy)
    tx, ty = fx - x, fy - y
    z = [_pixel(la, lo, x + i, y + j) for j in (0, 1) for i in (0, 1)]
    if None in z:
        return None
    return (z[0] * (1 - tx) + z[1] * tx) * (1 - ty) + (z[2] * (1 - tx) + z[3] * tx) * ty


def slope_aspect(dzdx, dzdy):
    """Neigung in Grad und Expositionsindex 0..7 (N, NO, …, NW) bzw. -1 bei flach. dzdx Richtung Ost, dzdy Nord."""
    s = math.degrees(math.atan(math.hypot(dzdx, dzdy)))
    if s < FLAT_DEG:
        return s, -1
    az = math.degrees(math.atan2(-dzdx, -dzdy)) % 360  # Richtung, in die der Hang abfällt
    return s, int((az + 22.5) // 45) % 8


# Hang oberhalb: Eine Zelle gilt als erreichbar von einer steilen Zelle Q (Neigung >= RELEASE_DEG), wenn Q höher liegt
# und die Linie von Q zur Zelle mindestens ALPHA_DEG steil ist (Fahrböschung/Alpha-Winkel, vereinfacht: gerade Linie,
# kein Fließweg). Suchradius REACH_M. Konservativ und grob: ein Hinweis, keine Lawinensimulation.
RELEASE_DEG = 30
ALPHA_DEG = 24
REACH_M = 400


def _flows_to(z, asp, rj, ri, j, i):
    """Kann Schnee von (rj, ri) nach (j, i) fließen? Richtung innerhalb ±67,5° der Fallrichtung des Anrisshangs
    und Gelände entlang der Linie ohne Gegenanstieg (über 5 m Toleranz)."""
    a = asp[rj][ri]
    if a < 0:
        return False
    az = math.degrees(math.atan2(i - ri, j - rj)) % 360   # Ost = i, Nord = j
    diff = abs((az - a * 45 + 180) % 360 - 180)
    if diff > 67.5:
        return False
    n = int(max(abs(j - rj), abs(i - ri)))
    prev = z[rj][ri]
    for t in range(1, n):
        zz = z[rj + round((j - rj) * t / n)][ri + round((i - ri) * t / n)]
        if zz is None or zz > prev + 5:
            return False
        prev = min(prev, zz)
    return True


def steepen(s):
    """Gleicht aus, dass das 30-m-Modell steile Hänge glättet: ab 20° ansteigend, ab 30° drei Grad mehr.

    Bestimmt an 12, geprüft an 12 anderen Gebieten gegen die amtliche Hangneigungskarte der Schweiz (22.12.2026): Flächen ab
    30° fehlen statt zu 15 noch zu 11 %, ab 40° statt zu 30 noch zu 22 %. Zu steil gezeigt: 8 statt 5 % bzw. 16 statt 12 %.
    """
    return s + min(3.0, max(0.0, (s - 20) * 0.3))


def grid(lat, lon, n=GRID_N, step=GRID_STEP_M):
    """Format v2: 3 Zeichen je Zelle: Neigung+48, Exposition+48 bzw. "-", steilster Hang oberhalb, der bis hierher
    reicht (+48, "0" = keiner). Horn-Verfahren auf einem Höhenraster mit Abstand step."""
    m = int(math.ceil(REACH_M / step))       # Rand für die Suche nach Hängen oberhalb
    k = n // 2 + 1 + m                       # Index der Mitte im erweiterten Höhenraster
    big = n + 2 + 2 * m
    dlat = step / M_PER_DEG
    dlon = step / (M_PER_DEG * math.cos(math.radians(lat)))
    z = [[elevation(lat + (j - k) * dlat, lon + (i - k) * dlon) for i in range(big)] for j in range(big)]
    if z[k][k] is None:
        return {"v": 2, "err": "gelaende"}
    sl = [[-1] * big for _ in range(big)]
    asp = [[-1] * big for _ in range(big)]
    for j in range(1, big - 1):
        for i in range(1, big - 1):
            w = [z[j + dj][i + di] for dj in (-1, 0, 1) for di in (-1, 0, 1)]
            if None in w:
                continue
            # Horn: w = [SW, S, SE, W, C, E, NW, N, NE] (Zeilen von Süd nach Nord)
            dzdx = ((w[2] + 2 * w[5] + w[8]) - (w[0] + 2 * w[3] + w[6])) / (8 * step)
            dzdy = ((w[6] + 2 * w[7] + w[8]) - (w[0] + 2 * w[1] + w[2])) / (8 * step)
            s, a = slope_aspect(dzdx, dzdy)
            sl[j][i] = steepen(s)
            asp[j][i] = a
    rel = [(j, i, sl[j][i], z[j][i]) for j in range(big) for i in range(big) if sl[j][i] >= RELEASE_DEG]
    tana = math.tan(math.radians(ALPHA_DEG))
    reach2 = (REACH_M / step) ** 2
    lo = k - n // 2
    out = []
    for j in range(lo, lo + n):
        for i in range(lo, lo + n):
            s = sl[j][i]
            zc = z[j][i]
            if s < 0 or zc is None:
                out.append("0-0")
                continue
            above = 0.0
            for (rj, ri, rs, rz) in rel:
                if rs <= above:
                    continue
                d2 = (rj - j) ** 2 + (ri - i) ** 2
                if d2 == 0 or d2 > reach2:
                    continue
                if rz - zc < tana * math.sqrt(d2) * step:
                    continue
                if not _flows_to(z, asp, rj, ri, j, i):
                    continue
                above = rs
            a = asp[j][i]
            out.append(chr(48 + min(MAX_DEG, int(round(s)))) + ("-" if a < 0 else chr(48 + a))
                       + chr(48 + min(MAX_DEG, int(round(above)))))
    return {"v": 2, "lat": round(lat, 5), "lon": round(lon, 5), "step": step, "n": n, "g": "".join(out),
            "z": int(round(z[k][k]))}


TILE_DEG = 0.036    # Kachelhöhe in Grad Breite, rund 4 km
TILE_N = 80         # Felder je Seite, rund 50 m


def tile_of(lat, lon):
    """Feste Kachel zur Position: (zeile, spalte, süd, west, breite in Grad Länge). Die Breite hängt nur an der Zeile."""
    ty = math.floor(lat / TILE_DEG)
    south = ty * TILE_DEG
    wdeg = TILE_DEG / math.cos(math.radians(south + TILE_DEG / 2))
    tx = math.floor(lon / wdeg)
    return ty, tx, south, tx * wdeg, wdeg


def tile(lat, lon):
    """Hangneigung einer 4-km-Kachel für den Betrieb ohne Empfang (Format k1): ein Zeichen je Feld, steilste der vier
    25-m-Zellen + 48, "-" = keine Daten (nicht dasselbe wie flach). Zeilen Süd->Nord, Spalten West->Ost."""
    ty, tx, south, west, wdeg = tile_of(lat, lon)
    m = 2 * TILE_N
    dlat, dlon = TILE_DEG / m, wdeg / m
    step_y = dlat * M_PER_DEG
    step_x = dlon * M_PER_DEG * math.cos(math.radians(south + TILE_DEG / 2))
    z = [[elevation(south + (j - 0.5) * dlat, west + (i - 0.5) * dlon) for i in range(m + 2)] for j in range(m + 2)]
    if z[m // 2][m // 2] is None:
        return {"v": 1, "err": "gelaende"}
    out = []
    for j in range(TILE_N):
        for i in range(TILE_N):
            best = 0.0
            luecke = False  # fehlt nur eine der vier Zellen, könnte gerade dort die steilste Stelle sein
            for dj in (1, 2):
                r0, r1, r2 = z[2 * j + dj - 1], z[2 * j + dj], z[2 * j + dj + 1]
                for di in (1, 2):
                    x = 2 * i + di
                    w = (r0[x - 1], r0[x], r0[x + 1], r1[x - 1], r1[x + 1], r2[x - 1], r2[x], r2[x + 1])
                    if None in w:
                        luecke = True
                        continue
                    gx = ((w[2] + 2 * w[4] + w[7]) - (w[0] + 2 * w[3] + w[5])) / (8 * step_x)
                    gy = ((w[5] + 2 * w[6] + w[7]) - (w[0] + 2 * w[1] + w[2])) / (8 * step_y)
                    g = gx * gx + gy * gy
                    if g > best:
                        best = g
            if luecke:
                out.append("-")
                continue
            s = steepen(math.degrees(math.atan(math.sqrt(best))))
            out.append(chr(48 + min(MAX_DEG, int(round(s)))))
    return {"v": 1, "k": 1, "ty": ty, "tx": tx, "s": round(south, 6), "w": round(west, 6), "h": TILE_DEG, "b": round(wdeg, 6),
            "n": TILE_N, "g": "".join(out)}


if __name__ == "__main__":  # Probe: terrain.py <lat> <lon>
    g = grid(float(sys.argv[1]), float(sys.argv[2]))
    print(json.dumps({k: v for k, v in g.items() if k != "g"}))
    if "g" in g:
        n = g["n"]
        for j in reversed(range(n)):
            print(" ".join("%2d/%2d" % (ord(g["g"][3 * (j * n + i)]) - 48, ord(g["g"][3 * (j * n + i) + 2]) - 48) for i in range(n)))
