#!/usr/bin/env python3
"""dusk.py DIR: in pictures c0 to c7 (final and clouds) compares clouds with the gaps beside them, band by band of the same height.
Fails when the clouds of a band shine more than 1.1 times as bright as its gaps, or when they are flat: less than 4 levels between their parts."""
import sys
import numpy as np
from PIL import Image

bad = seen = 0
for i in range(8):
    p = f"{sys.argv[1]}/c{i}"
    rgb, over = (np.asarray(Image.open(f"{p}.{k}.png").convert("RGB")).astype(float) for k in ("final", "clouds"))
    light, over = rgb @ [0.2126, 0.7152, 0.0722], over[..., 0] / 255
    # What is no sky has no cloud either: only bands above the highest roof count.
    high, step, most, depth = light.shape[0], light.shape[0] // 24, 0.0, []
    for y in range(0, high // 4, step):
        l, o = light[y:y + step], over[y:y + step]
        cloud, gap = o > 0.6, (o < 0.04) & (np.abs(np.gradient(l, axis=1)) < 3)
        if min(cloud.sum(), gap.sum()) < 400:
            continue
        most = max(most, np.median(l[cloud]) / max(np.median(l[gap]), 1))
        depth.append(np.percentile(l[cloud], 90) - np.percentile(l[cloud], 10))
        seen += 1
    flat = max(depth) if depth else 99
    print(f"c{i}: cloud over gap at most {most:.2f}, parts of the clouds {flat:.1f} levels apart")
    bad += most > 1.1 or flat < 4
print("bands", seen, "bad pictures", bad)
sys.exit(1 if bad or seen < 8 else 0)
