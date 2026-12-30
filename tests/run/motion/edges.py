#!/usr/bin/env python3
"""How many edges break up in motion: edges.py DIR [LIMIT], after bash build/gpu.sh tests/run/motion/edges.jsonl DIR --scale 0.6 --flags 256.

NAME.final.png is one moment of a moving eye, NAME.still.png the same moment after seventy pictures at rest, so what it ought to look like.
Along a clean edge nothing changes from pixel to pixel, however soft the edge is. So at every clear edge of the picture at rest the
brightness is followed along the edge, two pixels each way: where it jumps by more than BROKEN, and did not at rest, the edge is broken.
`sharp` is the contrast across the same edges against that at rest: a blur would lower the number of breaks, and this share with it.
"""
import sys
import numpy as np
from PIL import Image

EDGE, BROKEN = 0.10, 0.06
NAMES = ["day30", "day50", "walk", "noon30", "night30", "nightwalk", "rain50"]


def luma(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float32) @ np.float32([0.2126, 0.7152, 0.0722]) / 255


def smooth(x, n):
    for _ in range(n):
        x = (np.roll(x, 1, 0) + 2 * x + np.roll(x, -1, 0)) / 4
        x = (np.roll(x, 1, 1) + 2 * x + np.roll(x, -1, 1)) / 4
    return x


def slope(x):
    return (np.roll(x, -1, 1) - np.roll(x, 1, 1)) / 2, (np.roll(x, -1, 0) - np.roll(x, 1, 0)) / 2


def at(x, px, py):
    """Between four pixels."""
    h, w = x.shape
    px, py = np.clip(px, 0, w - 1.01), np.clip(py, 0, h - 1.01)
    i, j = px.astype(int), py.astype(int)
    a, b = px - i, py - j
    return (x[j, i] * (1 - a) + x[j, i + 1] * a) * (1 - b) + (x[j + 1, i] * (1 - a) + x[j + 1, i + 1] * a) * b


def look(moving, still):
    """Broken places a thousand edge pixels, how sharp the edges are against rest, and the edge pixels."""
    gx, gy = slope(smooth(still, 1))
    # One direction for a small neighbourhood, and only where it has one: leaves and grain have none.
    xx, yy, xy = smooth(gx * gx, 3), smooth(gy * gy, 3), smooth(gx * gy, 3)
    turn, sure = 0.5 * np.arctan2(2 * xy, xx - yy), np.hypot(xx - yy, 2 * xy) / (xx + yy + 1e-6)
    edge = (np.hypot(gx, gy) > EDGE / 2) & (sure > 0.8)
    edge[:4] = edge[-4:] = False
    edge[:, :4] = edge[:, -4:] = False
    y, x = np.nonzero(edge)
    tx, ty = -np.sin(turn[y, x]), np.cos(turn[y, x])

    def jump(p):
        c = at(p, x, y)
        return np.maximum(*[np.abs(at(p, x + tx * s, y + ty * s) + at(p, x - tx * s, y - ty * s) - 2 * c) / 2 for s in (1, 2)])

    broken = (jump(moving) > BROKEN) & (jump(moving) > jump(still) + BROKEN / 2)
    across = [np.abs(at(p, x + ty, y - tx) - at(p, x - ty, y + tx)).mean() for p in (moving, still)]
    return 1000 * broken.sum() / max(len(x), 1), across[0] / across[1], len(x), (x[broken], y[broken])


def main():
    if len(sys.argv) not in (2, 3):
        sys.exit(__doc__)
    rows = []
    for n in NAMES:
        moving = luma(f"{sys.argv[1]}/{n}.final.png")
        r = look(moving, luma(f"{sys.argv[1]}/{n}.still.png"))
        rows.append(r)
        print("%-10s broken %6.1f of 1000   sharp %.2f   edge pixels %d" % (n, *r[:3]))
    mean = sum(r[0] for r in rows) / len(rows)
    print("mean %.1f, sharp %.3f" % (mean, sum(r[1] for r in rows) / len(rows)))
    if len(sys.argv) == 3:
        sys.exit(int(mean > float(sys.argv[2])))


if __name__ == "__main__":
    main()
