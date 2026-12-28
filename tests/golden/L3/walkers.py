#!/usr/bin/env python3
"""The gate for dotted halos around walkers: walkers.py DIR, after bash build/gpu.sh tests/golden/L3/walkers.jsonl DIR --flags 256.

NAME.final.png is a moment of a moving crowd over bright paving, NAME.still.png the same moment after sixty pictures at rest,
so what it ought to look like. A dot is a pixel that stands out from all four neighbours in the first and not in the second.
A reference with --scale 1 does not do: it passes through the same filter in time and has the same dots.
wires.N.png is a moving eye under tram wires. A wire is a line; dots all over the blue sky are wires of earlier pictures.
It takes a long warmup, or fences that still load count too. The flag holds the picture size, and then every run gives the same number.
Without it the size follows the load of the card, the two pictures of a pair differ in size, and runs gave 202 to 495 (1483 to 1650 before).
"""
import sys
import numpy as np
from PIL import Image

LIMIT = 300  # 819 before the filter knew what moves and whose shadow moves, 216 after, both with --flags 256
TRAIL = 200  # 45 to 80; 4176 when the sky counted as at rest under a moving eye


def luma(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float32) @ np.float32([0.2126, 0.7152, 0.0722]) / 255


def stands_out(x):
    n = np.stack([np.roll(x, 1, 0), np.roll(x, -1, 0), np.roll(x, 1, 1), np.roll(x, -1, 1)])
    return np.maximum(np.maximum(x - n.max(0), n.min(0) - x), 0)


def dots(moving, still):
    return int(((stands_out(moving) - stands_out(still) > 0.04) & (np.abs(moving - still) > 0.05)).sum())


def trail(p):
    c = np.asarray(Image.open(p).convert("RGB")).astype(np.float32)[80:450, 200:1100] / 255
    return int((stands_out(c @ np.float32([0.2126, 0.7152, 0.0722])) > 0.04).sum())


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    count = [dots(luma("%s/%s.final.png" % (sys.argv[1], v)), luma("%s/%s.still.png" % (sys.argv[1], v))) for v in "ab"]
    print("dots %d + %d = %d, limit %d" % (*count, sum(count), LIMIT))
    left = trail(sys.argv[1] + "/wires.2.png")
    print("dots in the sky %d, limit %d" % (left, TRAIL))
    sys.exit(sum(count) > LIMIT or left > TRAIL)


main()
