#!/usr/bin/env python3
"""screen_crop.py <render.png> <geraet> <ausgabe.png>

Schneidet aus einem Simulator-Fenster (app-render.sh) genau die Anzeige der Uhr in nativer Auflösung aus.
Sucht das Geräte-Bild (device.png aus dem SDK) im Fenster und nimmt dann display.location aus simulator.json.
Außerhalb des runden Sichtbereichs wird schwarz gefüllt. Gibt Lage und Trefferwert aus.
"""
import json
import sys
from pathlib import Path

import cv2
import numpy as np

render, dev, out = sys.argv[1], sys.argv[2], sys.argv[3]
ddir = Path.home() / ".Garmin/ConnectIQ/Devices" / dev
disp = json.load(open(ddir / "simulator.json"))["display"]
loc = disp["location"]

win = cv2.imread(render, cv2.IMREAD_COLOR)
# Rand anfügen: das Fenster liegt manchmal ein paar px links außerhalb des Bildes (Uhrenbild bei x < 0).
PAD = 24
win = cv2.copyMakeBorder(win, PAD, PAD, PAD, PAD, cv2.BORDER_CONSTANT, value=(255, 255, 255))
skin = cv2.imread(str(ddir / "device.png"), cv2.IMREAD_UNCHANGED)
mask = None
if skin.shape[2] == 4:
    mask = cv2.merge([skin[:, :, 3]] * 3)
    skin = skin[:, :, :3]
# Anzeige selbst aus dem Vergleich nehmen (dort zeichnet die App).
if mask is None:
    mask = np.full(skin.shape, 255, np.uint8)
mask[loc["y"]:loc["y"] + loc["height"], loc["x"]:loc["x"] + loc["width"]] = 0
# Der Simulator zeichnet das Uhrenbild nicht immer in Originalgröße (Fensterbreite hängt u. a. an der Statuszeile):
# Lünette (Ring um die Anzeige) bei mehreren Maßstäben suchen, halbe Auflösung zum Suchen, dann voll nachrechnen.
cx0, cy0, rr = loc["x"] + loc["width"] / 2, loc["y"] + loc["height"] / 2, min(loc["width"], loc["height"]) / 2
yy, xx = np.mgrid[0:skin.shape[0], 0:skin.shape[1]]
dd = np.hypot(xx - cx0, yy - cy0)
ring = (((dd > rr + 10) & (dd < rr + 60)) & (mask[:, :, 0] > 0)).astype(np.float32)
g = cv2.cvtColor(win, cv2.COLOR_BGR2GRAY).astype(np.float32)
gs = cv2.cvtColor(skin, cv2.COLOR_BGR2GRAY).astype(np.float32)
best = None
for sc in (1.0, 0.995, 0.99, 0.985, 0.98, 0.975, 0.97, 0.96, 0.95, 1.005, 1.01, 1.02):
    t = cv2.resize(gs, None, fx=sc / 2, fy=sc / 2, interpolation=cv2.INTER_AREA)
    m = cv2.resize(ring, (t.shape[1], t.shape[0]), interpolation=cv2.INTER_NEAREST)
    res = cv2.matchTemplate(cv2.resize(g, None, fx=0.5, fy=0.5, interpolation=cv2.INTER_AREA), t, cv2.TM_SQDIFF, mask=m)
    v, _, (px, py), _ = cv2.minMaxLoc(res)
    v = v / max(1.0, float(m.sum()))
    if best is None or v < best[0]:
        best = (v, sc, px * 2, py * 2)
_, sc, sx0, sy0 = best
# Feinsuche ±3 px in voller Auflösung beim besten Maßstab.
t = cv2.resize(gs, None, fx=sc, fy=sc, interpolation=cv2.INTER_AREA)
m = cv2.resize(ring, (t.shape[1], t.shape[0]), interpolation=cv2.INTER_NEAREST)
fine = None
for oy in range(-3, 4):
    for ox in range(-3, 4):
        X, Y = sx0 + ox, sy0 + oy
        if X < 0 or Y < 0 or X + t.shape[1] > g.shape[1] or Y + t.shape[0] > g.shape[0]:
            continue
        d2 = (((g[Y:Y + t.shape[0], X:X + t.shape[1]] - t) ** 2) * m).sum() / m.sum()
        if fine is None or d2 < fine[0]:
            fine = (d2, X, Y)
score, sx, sy = fine[0] ** 0.5, fine[1], fine[2]
w, h = loc["width"], loc["height"]
x, y = sx + round(loc["x"] * sc), sy + round(loc["y"] * sc)
crop = win[y:y + round(h * sc), x:x + round(w * sc)].copy()
if sc != 1.0:
    crop = cv2.resize(crop, (w, h), interpolation=cv2.INTER_CUBIC)
if disp.get("shape") == "round":
    m = np.zeros((h, w), np.uint8)
    cv2.circle(m, (w // 2, h // 2), min(w, h) // 2, 255, -1)
    crop[m == 0] = 0
cv2.imwrite(out, crop)
print(f"{out} display={x - PAD},{y - PAD} {w}x{h} massstab={sc} abweichung={score:.1f}")
