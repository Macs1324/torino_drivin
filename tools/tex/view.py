#!/usr/bin/env python3
"""view.py OUT.jpg [image...]: contact sheet of baked images, decoded from the shipped blocks. No names: every image."""
import glob, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from PIL import ImageDraw

W, COLS = 230, 10


def tile(name):
    j = json.load(open(f"{OUT}/{name}.json"))
    lv = max(0, int(np.log2(max(j["width"], j["height"]) / 512)))
    im = view(name, lv)
    if im.mode == "RGBA":
        bg = Image.new("RGBA", im.size, (160, 60, 160, 255))
        im = Image.alpha_composite(bg, im) if name.endswith((".col",)) else im
    im = im.convert("RGB")
    im.thumbnail((W - 4, W - 4))
    return im, f"{name} {j['width']}x{j['height']}"


if __name__ == "__main__":
    names = sys.argv[2:] or sorted(os.path.basename(p)[:-5] for p in glob.glob(f"{OUT}/*.json"))
    rows = (len(names) + COLS - 1) // COLS
    s = Image.new("RGB", (COLS * W, rows * (W + 14)), "white")
    d = ImageDraw.Draw(s)
    for i, n in enumerate(names):
        im, label = tile(n)
        x, y = i % COLS * W, i // COLS * (W + 14)
        s.paste(im, (x, y + 13))
        d.text((x, y), label, fill=(0, 0, 0))
    s.save(sys.argv[1], quality=90)
