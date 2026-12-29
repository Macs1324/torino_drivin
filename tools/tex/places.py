#!/usr/bin/env python3
"""places.py: surfaces and pictures of the rooms one can enter, into build/places/tex. `cook-asset places` joins them into places.pak.

Woods and marbles are scans, coloured here. Paintings, labels, books and damask are ours (data/raw/gen/room). Signs are set in Cinzel.
The order of SIGNS is that of `sign_row` in cook/mesh/places.blood.
"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont
import texlib
from texlib import RAW, ROOT, Source, colour_mips, hexlin, lin, lum, normal_arm_mips, recolour, save

texlib.OUT = OUT = os.path.join(ROOT, "build/places/tex")
GEN = os.path.join(ROOT, "data/raw/gen/room")
# name: source, colour, saturation, contrast, share of blotches removed, roughness
SCANS = {
    "room_walnut": ("ph:rosewood_veneer1", "5a3420", 0.9, 0.9, 0.3, 0.30),
    "room_cherry": ("ph:rosewood_veneer1", "8a5230", 0.9, 0.8, 0.3, 0.34),
    "room_parquet": ("ph:herringbone_parquet", "7a5232", 0.9, 0.9, 0.3, 0.34),
    "room_marble_green": ("acg:Marble016", "2c4438", 0.55, 0.7, 0.2, 0.14),
    "room_marble_red": ("acg:Marble012", "7c3a2c", 0.6, 1.9, 0.2, 0.15),
    "room_marble_gold": ("acg:Marble012", "bf9250", 0.7, 1.5, 0.2, 0.16),
    "room_marble_white": ("acg:Marble012", "dcd8d0", 0.5, 1.1, 0.2, 0.16),
    "room_marble_black": ("acg:Marble016", "2a2a2c", 0.5, 1.2, 0.2, 0.13),
}
SIGNS = ["CAFFÈ BARATTI E MILANO", "CAFFÈ SAN CARLO", "CAFFÈ FIORIO", "CAFFÈ TORINO", "AL BICERIN", "LIBRERIA ANTIQUARIA", "ANTICHITÀ", "CIOCCOLATERIA", "BARBIERE", "BAR SPORT", "CAFFÈ MULASSANO", "GELATERIA PEPINO", "PASTICCERIA", "MERCATO COPERTO", "GALLERIA SUBALPINA", "CONFETTERIA",
         "CAFFÈ ELENA", "CAFFÈ PLATTI", "CONFETTERIA STRATTA", "LIBRERIA INTERNAZIONALE", "CIOCCOLATO GOBINO", "BIBLIOTECA REALE", "ERBORISTERIA", "CINEMA ROMANO", "CARTOLERIA", "OROLOGERIA", "CAPPELLERIA", "SARTORIA", "PANETTERIA", "SALUMERIA", "DROGHERIA", "TABACCHI"]


def scan(name):
    src, to, sat, contrast, flat, rough = SCANS[name]
    s = Source(src)
    size = s.size(1024)
    x = recolour(s.colour(size), hexlin(to), sat, contrast, flat)
    save(f"{name}.col", "bc7s", colour_mips(x), s.files, x.mean((0, 1)))
    arm = s.arm(size)
    arm[..., 1] = np.clip(arm[..., 1] * rough / arm[..., 1].mean(), 0.05, 1)
    arm[..., 2] = 0
    ns, arms = normal_arm_mips(s.normal(size), arm)
    save(f"{name}.nrm", "bc5", ns, s.files)
    save(f"{name}.arm", "bc7", arms, s.files)


def picture(name, box=None, size=2048):
    im = Image.open(f"{GEN}/{name}.png").convert("RGB")
    if box:
        im = im.crop(box)
    x = lin(np.asarray(im.resize((size, size), Image.LANCZOS)))
    save(f"room_{name}.col", "bc7s", colour_mips(x), [f"gen/room/{name}.png"], x.mean((0, 1)))


def signs():
    """32 gold lines on dark enamel, 2048 x 128 each."""
    W, H = 2048, 128
    im = Image.new("RGB", (W, H * len(SIGNS)), (13, 20, 17))
    d = ImageDraw.Draw(im)
    for i, s in enumerate(SIGNS):
        size = 88
        while True:
            f = ImageFont.truetype(f"{RAW}/font/display/Cinzel[wght].ttf", size)
            f.set_variation_by_axes([700])
            w = d.textlength(s, f) + 6 * len(s)
            if w < W - 200:
                break
            size -= 4
        x, y = (W - w) / 2, i * H + H / 2
        for c in s:
            for o, k in ((3, (30, 20, 8)), (0, (226, 182, 96))):
                d.text((x + o, y + 4 + o), c, k, f, anchor="lm")
            x += d.textlength(c, f) + 6
        for m, k in ((5, (150, 112, 48)), (11, (90, 68, 30))):
            d.rectangle((m, i * H + m, W - 1 - m, i * H + H - 1 - m), outline=k, width=2)
    x = lin(np.asarray(im))
    save("room_signs.col", "bc7s", colour_mips(x)[:9], ["font/display/Cinzel[wght].ttf"], x.mean((0, 1)))


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    want = sys.argv[1:]
    for n in SCANS:
        if not want or n in want:
            scan(n); print(n, flush=True)
    # The printed sheet has a paper margin.
    for n, box in (("paintings", None), ("labels", (66, 66, 1996, 2030)), ("books", None), ("damask", None), ("altars_a", None), ("altars_b", None), ("cafe_art", None), ("photos", None), ("ceilings", None), ("sheets", None), ("film", None)):
        if not want or n in want:
            picture(n, box, 1024 if n == "damask" else 2048); print(n, flush=True)
    if not want or "signs" in want:
        signs(); print("signs", flush=True)
