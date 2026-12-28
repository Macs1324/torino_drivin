#!/usr/bin/env python3
"""Finds things that flash, in pictures of the debug view `instance` (every thing has its own colour).

    check.py culling WITH WITHOUT   the same frames with and without culling: culling may not change what is seen
    check.py still DIR              bursts of a still camera: whatever changes its thing from frame to frame fights over a depth

A pixel counts only when its neighbours changed too: edges move with the jitter. Fails over LIMIT pixels in one frame or burst.
"""
import collections
import pathlib
import sys
from concurrent.futures import ThreadPoolExecutor

import numpy as np
from PIL import Image, ImageFilter

LIMIT = {"culling": 400, "still": 1000}


def read(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float32)


def core(d, size):
    return np.asarray(Image.fromarray((d * 255).astype("uint8")).filter(ImageFilter.MinFilter(size))) > 0


def place(m):
    y, x = np.nonzero(m)
    return f"near ({int(np.median(x))}, {int(np.median(y))})" if len(x) else ""


def culling(pair):
    a, b = (read(p) for p in pair)
    m = core(abs(a - b).max(2) > 8, 5)
    return pair[0].stem, int(m.sum()), place(m)


def still(item):
    name, files = item
    # The shading differs with the jitter, the hue of a thing does not.
    fs = [read(p) for p in files]
    fs = [f / np.maximum(f.max(2, keepdims=True), 1) for f in fs]
    m = np.zeros(fs[0].shape[:2], bool)
    for a, b in zip(fs, fs[1:]):
        m |= core(abs(a - b).max(2) > 0.12, 5)
    return name, int(m.sum()), place(m)


def main():
    what, *dirs = sys.argv[1:]
    dirs = [pathlib.Path(d) for d in dirs]
    if what == "culling":
        jobs = [(p, dirs[1] / p.name) for p in sorted(dirs[0].glob("*.png"))]
    else:
        sets = collections.defaultdict(list)
        for p in sorted(dirs[0].glob("*.png")):
            sets[p.name.split(".")[0]].append(p)
        jobs = list(sets.items())
    if not jobs:
        sys.exit("no pictures")
    with ThreadPoolExecutor(8) as e:
        rows = list(e.map({"culling": culling, "still": still}[what], jobs))
    bad = [r for r in rows if r[1] > LIMIT[what]]
    worst = max(rows, key=lambda r: r[1])
    print(f"{what}: {len(rows)} pictures, worst {worst[0]} with {worst[1]} pixels {worst[2]} (limit {LIMIT[what]})")
    for r in bad:
        print(f"  FAIL {r[0]}: {r[1]} pixels {r[2]}")
    sys.exit(bool(bad))


if __name__ == "__main__":
    main()
