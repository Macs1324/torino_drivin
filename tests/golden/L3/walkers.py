#!/usr/bin/env python3
"""The gate for dotted halos around walkers: walkers.py DIR, after bash build/gpu.sh tests/golden/L3/walkers.jsonl DIR.

NAME.final.png is a moment of a moving crowd over bright paving, NAME.still.png the same moment after sixty pictures at rest,
so what it ought to look like. A dot is a pixel that stands out from all four neighbours in the first and not in the second.
A reference with --scale 1 does not do: it passes through the same filter in time and has the same dots.
It takes a long warmup, or fences that still load count too. Runs differ by a fifth, so only the sum of both views counts.
"""
import sys
import numpy as np
from PIL import Image

LIMIT = 1450  # midway: 1764 to 1903 in three runs before single pixels without a past were smoothed, 933 to 1207 in four after


def luma(p):
    return np.asarray(Image.open(p).convert("RGB")).astype(np.float32) @ np.float32([0.2126, 0.7152, 0.0722]) / 255


def stands_out(x):
    n = np.stack([np.roll(x, 1, 0), np.roll(x, -1, 0), np.roll(x, 1, 1), np.roll(x, -1, 1)])
    return np.maximum(np.maximum(x - n.max(0), n.min(0) - x), 0)


def dots(moving, still):
    return int(((stands_out(moving) - stands_out(still) > 0.04) & (np.abs(moving - still) > 0.05)).sum())


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    count = [dots(luma("%s/%s.final.png" % (sys.argv[1], v)), luma("%s/%s.still.png" % (sys.argv[1], v))) for v in "ab"]
    print("dots %d + %d = %d, limit %d" % (*count, sum(count), LIMIT))
    sys.exit(sum(count) > LIMIT)


main()
