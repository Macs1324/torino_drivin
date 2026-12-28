#!/usr/bin/env python3
"""Compares new pictures of the ten views with the stored ones.

compare.py NEW_DIR [--store] [--limit DB]
Pictures are v01.png to v10.png, 2560x1440. The golden ones are kept at a quarter of the size, which also hides grain and sub-pixel jitter.
Prints per view: PSNR, mean luminance change, share of clipped pixels, mean saturation, and writes NEW_DIR/diff.jpg (old, new, 8 x difference).
Ends with 1 when a view falls under the limit (30 dB) or clips more than 3 percent.
"""
import sys, os
import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
VIEWS = ["v%02d" % i for i in range(1, 11)]


def small(path):
    with Image.open(path) as i:
        return i.convert("RGB").resize((640, 360), Image.BOX)


def figures(path):
    with Image.open(path) as i:
        a = np.asarray(i.convert("RGB")).astype(np.float32)
    top, low = a.max(2), a.min(2)
    # The sun itself may burn out; views 1 and 8 look into it, and its disc is a few pixels.
    return 100 * float((top >= 254).mean()), float(np.where(top > 0, (top - low) / np.maximum(top, 1), 0).mean())


def main():
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    limit = 30.0
    if "--limit" in sys.argv:
        limit = float(sys.argv[sys.argv.index("--limit") + 1])
        args = [a for a in args if a != sys.argv[sys.argv.index("--limit") + 1]]
    if len(args) != 1:
        sys.exit(__doc__)
    new, bad, rows = args[0], [], []
    for v in VIEWS:
        p = os.path.join(new, v + ".png")
        if not os.path.exists(p):
            bad.append(v + " is missing")
            continue
        clip, sat = figures(p)
        b, gold = small(p), os.path.join(HERE, v + ".png")
        if "--store" in sys.argv:
            b.save(gold)
        if not os.path.exists(gold):
            bad.append(v + " has no golden picture")
            continue
        x, y = np.asarray(Image.open(gold).convert("RGB")).astype(np.float32), np.asarray(b).astype(np.float32)
        mse = float(((x - y) ** 2).mean())
        db = 99.0 if mse < 1e-6 else 10 * float(np.log10(255 * 255 / mse))
        print("%s  %5.1f dB  light %+5.1f  clipped %4.1f %%  saturation %.2f" % (v, db, float(y.mean() - x.mean()), clip, sat))
        if db < limit:
            bad.append("%s: %.1f dB" % (v, db))
        if clip > 3:
            bad.append("%s: %.1f %% clipped" % (v, clip))
        rows.append(np.concatenate([x, y, np.clip(np.abs(x - y) * 8, 0, 255)], 1).astype(np.uint8))
    if rows:
        Image.fromarray(np.concatenate(rows, 0)).save(os.path.join(new, "diff.jpg"), quality=88)
    for b in bad:
        print("BAD", b)
    sys.exit(1 if bad else 0)


main()
