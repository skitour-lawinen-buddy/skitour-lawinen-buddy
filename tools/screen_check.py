#!/usr/bin/env python3
"""screen_check.py <laufordner>

Screen-Prüfung nach der ScreenLab-Methode für einen Lauf von app-render.sh (ein Unterordner je Gerät).
Je Bild: Anzeige ausschneiden (screen_crop.py), Pixel-Prüfung R1 (Farbe im Randstreifen des runden Sichtbereichs),
Logzeilen der Code-Prüfung (LAYOUT ... aus monkeydo-*.log, R1/R2 aus Rechtecken).
Schreibt <lauf>/native/<geraet>/<bild>.png, <lauf>/matrix.md, Bildreihen für die Blind-Prüfung
<lauf>/reihen/<geraet>-<screen>.png (Fälle 0–4 nebeneinander, nativ, ohne Prüfergebnis) und gibt eine
Zusammenfassung aus. Exit 1 bei FAIL.
"""
import re
import subprocess
import sys
from pathlib import Path

import cv2
import numpy as np

RAND = {416: 4, 454: 4, 466: 4, 260: 2, 280: 2}   # Rand in px, wie die Code-Prüfung
SCREENS = {"1": "bericht-hinweis", "2": "hang-hinweis", "3": "hauptansicht", "4": "hauptansicht-dunkel"}

lauf = Path(sys.argv[1])
crop = Path(__file__).with_name("screen_crop.py")
rows = []
for devdir in sorted(p for p in lauf.iterdir() if p.is_dir() and p.name != "native"):
    dev = devdir.name
    for png in sorted(devdir.glob("render-s*.png")):
        name = png.stem.removeprefix("render-")              # s3c1-fenix9pro47mm
        m = re.match(r"s(\d)(?:c(\d))?-", name)
        scr, case = m.group(1), m.group(2) or "0"
        out = lauf / "native" / dev / f"{SCREENS[scr]}-fall{case}.png"
        out.parent.mkdir(parents=True, exist_ok=True)
        cr = subprocess.run([sys.executable, str(crop), str(png), dev, str(out)], check=True, capture_output=True, text=True)
        dev_px = float(re.search(r"abweichung=([0-9.]+)", cr.stdout).group(1))
        img = cv2.imread(str(out)).astype(int)
        h, w = img.shape[:2]
        r = min(w, h) / 2
        yy, xx = np.mgrid[0:h, 0:w]
        d = np.hypot(xx - (w - 1) / 2, yy - (h - 1) / 2)
        band = (d >= r - RAND.get(w, 3)) & (d < r - 2.5)   # außen 2,5 px: Kantenglättung der Sim-Maske
        bg = np.median(img[(d >= r - 12) & (d < r - 6)], axis=0)   # Hintergrund knapp innerhalb des Randes
        ink = (np.abs(img - bg).sum(axis=2) > 120) & band   # Schwelle über dem Skin-Saum (fenix943mm, ~22 je Kanal)
        # Gewollter Ring der Hinweise in EAWS-Farben (samt Kantenglättung) zählt nicht: nur unbunte Pixel (Text,
        # Linien in Weiß/Grau/Schwarz) gelten als Clipping. Farbige Flächen am Rand prüft die Code-Prüfung.
        ink &= (img.max(axis=2) - img.min(axis=2)) <= 0.25 * img.max(axis=2)   # relativ: auch dunkle Kantenpixel des Rings sind bunt
        px_r1 = int(ink.sum())
        log = devdir / f"monkeydo-{name}.log"
        text = log.read_text(errors="replace") if log.exists() else ""
        text = text[text.rfind("LAYOUT font"):] if "LAYOUT font" in text else text   # letzte Prüfung zählt (alle 3 s wiederholt)
        lay = re.findall(r"LAYOUT screen=\S+ case=\d+ boxes=(\d+) fails=(\d+)", text)
        fails = re.findall(r"LAYOUT FAIL (.+)", text)
        code = "keine Logzeile" if not lay else ("ok" if not fails else "; ".join(sorted(set(fails))))
        verdict = "FAIL" if (px_r1 > 0 or fails) else ("PRÜFEN" if not lay else "PASS")
        if dev_px > 5:
            # Simulator hat die Anzeige gegen die Lünette verschoben (gesehen: 4-6 px) - Bild neu rendern, kein Urteil.
            verdict = "WIEDERHOLEN"
            code += f"; Lünette weicht ab ({dev_px:.1f})"
        rows.append((dev, SCREENS[scr], case, px_r1, code, verdict, out.relative_to(lauf)))

with open(lauf / "matrix.md", "w") as f:
    f.write("| Gerät | Screen | Fall | R1 Pixel am Rand | Code-Prüfung R1/R2 | Automatik |\n|---|---|---|---|---|---|\n")
    for dev, scr, case, px, code, v, _ in rows:
        f.write(f"| {dev} | {scr} | {case} | {px} | {code} | {v} |\n")
# Bildreihen: je Gerät und Screen die Fälle nebeneinander, darunter nur Gerät und Fall (blind: kein Ergebnis).
groups = {}
for dev, scr, case, *_rest, rel in rows:
    groups.setdefault((dev, scr), []).append((case, lauf / rel))
(lauf / "reihen").mkdir(exist_ok=True)
for (dev, scr), items in groups.items():
    ims = [cv2.imread(str(p)) for _, p in sorted(items)]
    h, w = ims[0].shape[:2]
    sheet = np.full((h + 40, (w + 20) * len(ims), 3), 60, np.uint8)
    for i, ((case, _), im) in enumerate(zip(sorted(items), ims)):
        sheet[0:h, i * (w + 20):i * (w + 20) + w] = im
        cv2.putText(sheet, f"fall {case}", (i * (w + 20) + 6, h + 28), cv2.FONT_HERSHEY_SIMPLEX, 0.6, (255, 255, 255), 1)
    cv2.imwrite(str(lauf / "reihen" / f"{dev}-{scr}.png"), sheet)

n_fail = sum(r[5] == "FAIL" for r in rows)
n_chk = sum(r[5] in ("PRÜFEN", "WIEDERHOLEN") for r in rows)
print(f"{len(rows)} Bilder: {len(rows) - n_fail - n_chk} PASS, {n_fail} FAIL, {n_chk} ohne Logzeile/wiederholen -> {lauf / 'matrix.md'}")
for r in rows:
    if r[5] != "PASS":
        print(" ", r[5], r[0], r[1], "Fall", r[2], "Rand-Pixel", r[3], "|", r[4])
sys.exit(1 if n_fail else 0)
