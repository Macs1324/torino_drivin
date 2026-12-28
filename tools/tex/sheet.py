#!/usr/bin/env python3
"""sheet.py OUT.jpg: every named material of materials.tsv as a lit 2 m sample, tinted, bumped and labelled."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from PIL import ImageDraw

S = 190
rows = [l.split("\t") for l in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), "materials.tsv")).read().splitlines() if l and l[0] != "#"]
head, rows = rows[0], rows[1:]
n = 12
out = Image.new("RGB", (n * S, -(-len(rows) // n) * (S + 14)), (20, 20, 20))
d = ImageDraw.Draw(out)
L = np.array([-.5, .45, .74]); L /= np.linalg.norm(L)
for i, r in enumerate(rows):
    m = dict(zip(head, r)); t = float(m["metres"]) or 1
    v, u = np.mgrid[0:S, 0:S] / S * 2 / t
    def tex(kind):
        p = f"{OUT}/{m['set']}.{kind}.json"
        if not os.path.exists(p): return None, None
        im = np.asarray(view(f"{m['set']}.{kind}", 1).convert("RGBA")); h, w = im.shape[:2]
        k = max(1, int(round(w / t * 2 / S)))              # box filter by whole texels
        if k > 1: im = im[:h // k * k, :w // k * k].reshape(h // k, k, w // k, k, 4).mean((1, 3)); h, w = im.shape[:2]
        return im[(v * h).astype(int) % h, (u * w).astype(int) % w], json.load(open(p))["mean"]
    c, mean = tex("col"); nn, _ = tex("nrm")
    tint = m["tint"]
    rgb = np.array([lin(int(tint[k:k + 2], 16)) for k in (0, 2, 4)]) if len(tint) == 6 else None
    if c is None: a = np.ones((S, S, 3)) * (rgb if rgb is not None else .5)
    else:
        a = S2L[c[..., :3].astype(np.uint8)]
        if rgb is not None: a = a / np.maximum(mean[:3], 1e-3) * rgb
        if "alpha" in m["flags"].lower(): a = np.where(c[..., 3:] > 128, a, .25)
    light = np.full((S, S), L[2])
    if nn is not None:
        x, y = nn[..., 0] / 127.5 - 1, nn[..., 1] / 127.5 - 1
        light = np.clip(x * L[0] + y * L[1] + np.sqrt(np.clip(1 - x * x - y * y, 0, 1)) * L[2], 0, 1)
    p = (i % n * S, i // n * (S + 14))
    out.paste(Image.fromarray(to8(srgb(np.clip(a * (.35 + 1.0 * light[..., None]), 0, 1)))), p)
    d.text((p[0] + 2, p[1] + S + 1), m["name"], (230, 230, 230))
out.save(sys.argv[1], quality=88); print(sys.argv[1], out.size)
