#!/usr/bin/env python3
"""sheet.py <ordner> <ausgabe.png> <render-a.png> [<render-b.png> ...]

Schneidet die Uhr aus Simulator-Fotos (app-render.sh) und legt sie in eine Reihe pro Geraet.
Reihen: alle Fotos mit gleichem Geraete-Suffix (render-s<n>-<geraet>.png) nebeneinander.
"""
import sys
from collections import OrderedDict
from PIL import Image

folder, out, files = sys.argv[1], sys.argv[2], sys.argv[3:]
rows = OrderedDict()
for f in files:
    dev = f.rsplit("-", 1)[-1].removesuffix(".png")
    im = Image.open(f"{folder}/{f}").convert("RGB")
    bbox = im.convert("L").point(lambda p: 255 if p > 8 else 0).getbbox()
    c = im.crop(bbox)
    c = c.crop((0, int(c.height * 0.04), c.width, int(c.height * 0.97)))
    c.save(f"{folder}/crop-{f}")
    rows.setdefault(dev, []).append(c.resize((int(c.width * 560 / c.height), 560)))
W = max(sum(c.width for c in r) for r in rows.values())
sheet = Image.new("RGB", (W, 560 * len(rows)), "white")
for y, r in enumerate(rows.values()):
    x = 0
    for c in r:
        sheet.paste(c, (x, y * 560))
        x += c.width
sheet.save(out)
print(out, sheet.size)
