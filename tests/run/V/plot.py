"""plot.py OUT.png TITLE COLS[;COLS...] FILE...  Small line plots of telemetry; COLS is a comma list, scaled by *k."""
import csv, sys
from PIL import Image, ImageDraw, ImageFont
import numpy as np
out, title, panels, files = sys.argv[1], sys.argv[2], sys.argv[3].split(';'), sys.argv[4:]
INK = [(42,120,214), (235,104,52), (27,175,122), (74,58,167), (201,133,0), (227,73,72), (0,131,0), (110,110,110)]
W, PH, L = 1300, 210, 70
im = Image.new('RGB', (W, 40 + PH * len(panels)), 'white'); d = ImageDraw.Draw(im); f = ImageFont.load_default(14)
d.text((L, 10), title, fill='black', font=f)
data = [{k: np.array([float(r[k]) for r in rows]) for k in rows[0]} for rows in (list(csv.DictReader(open(p))) for p in files)]
for n, panel in enumerate(panels):
    y0 = 40 + n * PH; cols = panel.split(','); lines = []
    for di, D in enumerate(data):
        for c in cols:
            k, _, s = c.partition('*'); lines.append((c + (f' [{di}]' if len(data) > 1 else ''), D['t'], D[k] * float(s or 1)))
    lo = min(l[2].min() for l in lines); hi = max(l[2].max() for l in lines); hi += (hi == lo); t1 = max(l[1][-1] for l in lines)
    X = lambda t: L + t / t1 * (W - L - 180); Y = lambda v: y0 + PH - 28 - (v - lo) / (hi - lo) * (PH - 48)
    for g in np.linspace(lo, hi, 5): d.line((L, Y(g), W - 180, Y(g)), fill=(225,225,225)); d.text((4, Y(g) - 8), f'{g:.3g}', fill=(90,90,90), font=f)
    for g in range(int(t1) + 1): d.line((X(g), y0 + 20, X(g), y0 + PH - 28), fill=(235,235,235)); d.text((X(g) - 4, y0 + PH - 26), str(g), fill=(90,90,90), font=f)
    for i, (name, t, v) in enumerate(lines):
        d.line([(X(a), Y(b)) for a, b in zip(t, v)], fill=INK[i % 8], width=2); d.text((W - 172, y0 + 20 + 17 * i), name, fill=INK[i % 8], font=f)
im.save(out)
