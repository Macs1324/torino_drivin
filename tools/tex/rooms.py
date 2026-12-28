#!/usr/bin/env python3
"""rooms.py: the walls, floors, furniture, people, lamps and curtains behind the city's windows, from the sheets in data/raw/gen/win.

win_walls  8 x 8 cells of 1024 x 768: 16 walls of homes, 16 back walls and 16 side walls of shops, 8 floors, 8 ceilings.
           Alpha is what glows of itself when the room's light is on.
win_cards  8 x 10 cells of 768 x 576, cut out: furniture, shop counters, window displays, people, hanging lamps, curtains.
win_glow   what glows on win_cards, a quarter of its size.
Every cell of win_cards has a fixed size in metres (`ROWS` here, `card()` in shaders/material/window.slang). Shops are in the order of
`TRADES` in cook/mesh/trade.blood.
"""
import os, sys
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from PIL import Image, ImageFilter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import texlib
from texlib import ROOT, chain, half, lin, lum, save, srgb, to8

texlib.OUT = os.path.join(ROOT, "build/extras/tex")
WIN = os.path.join(ROOT, "data/raw/gen/win")
WALL, CARD = (1024, 768), (768, 576)
SHEET = 4672, 3504          # pixels of a sheet; boxes below are in a picture of it 1400 wide
K = SHEET[0] / 1400


def sheet(name, mode="RGB"):
    im = Image.open(f"{WIN}/{name}.png").convert(mode)
    return im if im.size == SHEET else im.resize(SHEET, Image.LANCZOS)


# What shines: sheet -> boxes (x0, y0, x1, y1, how much, least brightness that counts).
GLOW = {
    "walls_home": [(38, 630, 85, 652, 1, .5), (262, 630, 310, 652, 1, .5), (350, 878, 372, 905, 1, .5), (680, 878, 697, 905, 1, .5), (750, 430, 775, 452, .8, .4), (975, 430, 1002, 452, .8, .4)],
    "walls_shop": [(718, 322, 1035, 492, .10, .5), (1195, 862, 1258, 1002, .10, .5), (150, 85, 205, 110, .8, .7), (738, 872, 770, 890, .8, .5), (980, 872, 1018, 890, .8, .5)],
    "sides_shop": [(55, 80, 92, 96, 1, .5), (258, 80, 295, 96, 1, .5), (36, 600, 58, 628, 1, .6), (166, 600, 184, 628, 1, .6), (292, 600, 312, 628, 1, .6), (765, 815, 785, 835, 1, .5), (990, 815, 1010, 835, 1, .5)],
    "furniture": [(552, 25, 617, 77, 1, .4), (1253, 45, 1285, 75, 1, .4), (612, 588, 665, 628, 1, .4), (1190, 808, 1220, 845, 1, .6)],
    "counters": [(68, 110, 262, 186, .12, .2), (740, 82, 1006, 176, .12, .2), (755, 372, 996, 474, .12, .3), (55, 605, 300, 690, .12, .3), (583, 845, 625, 855, 1, .3), (836, 855, 846, 866, 1, .5), (978, 855, 988, 866, 1, .5)],
    "hang": [(0, 0, 1400, 1050, 1, .42)],
}


def glow(name, rgb):
    """0 to 1 a pixel of the whole sheet."""
    out = np.zeros(rgb.shape[:2], np.float32)
    for x0, y0, x1, y1, much, least in GLOW.get(name, []):
        s = np.s_[int(y0 * K):int(y1 * K), int(x0 * K):int(x1 * K)]
        y = lum(rgb[s])
        out[s] = np.maximum(out[s], much * np.clip((y - least) / 0.3, 0, 1))
    return out


def walls_of(name):
    """The 16 cells of one sheet as (colour, glow)."""
    rgb = lin(np.asarray(sheet(name)))
    g, w, h, out = glow(name, rgb), SHEET[0] // 4, SHEET[1] // 4, []
    for k in range(16):
        e = 9 if name == "walls_home" else 5        # the line between two pictures stays out
        s = np.s_[k // 4 * h + e:(k // 4 + 1) * h - e, k % 4 * w + e:(k % 4 + 1) * w - e]
        fit = lambda x: np.asarray(Image.fromarray(x).resize(WALL, Image.BOX if x.ndim == 2 else Image.LANCZOS))
        c = np.dstack([fit(rgb[s][..., i]) for i in range(3)])
        out.append((np.clip(c, 0, 1), np.clip(fit(g[s]), 0, 1)))
    return out


# Height in metres of every thing on a sheet, in its order.
FURNITURE = [1.0, 1.65, 1.0, 1.2, 1.8, 1.35, 1.1, 1.6, 0.9, 1.25, 1.2, 1.8, 1.5, 1.4, 1.15, 1.5]
COUNTERS = [1.65, 1.25, 1.75, 1.7, 1.8, 1.75, 1.6, 1.45, 1.65, 1.6, 1.65, 1.5, 1.7, 1.6, 1.15, 1.75]
HANG = [1.3, 1.2, 1.15, 1.2, 1.1, 1.3, 1.15, 0.9, 1.1, 1.15, 1.2, 1.1, 1.15, 1.25, 1.15, 0.8]
DISPLAY_WIDTH = 1.4


def cut(im, box):
    """The part of an RGBA sheet inside `box` without its empty border."""
    c = im.crop(tuple(int(v) for v in box))
    b = c.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
    return c.crop(b), b


def place(cell, glows, thing, shine, at, size):
    """Puts a cut-out into `cell` at pixels `at` (left, top), `size` pixels large, colour weighted by alpha."""
    a = np.asarray(thing).astype(np.float32)
    al = a[..., 3] / 255
    pm = lin(a[..., :3].astype(np.uint8)) * al[..., None]
    fit = lambda x: np.asarray(Image.fromarray(x.astype(np.float32)).resize(size, Image.LANCZOS))
    al, pm, sh = np.clip(fit(al), 0, 1), np.dstack([fit(pm[..., i]) for i in range(3)]), np.clip(fit(shine), 0, 1)
    x, y = at
    H, W = cell.shape[:2]
    x0, y0, x1, y1 = max(x, 0), max(y, 0), min(x + size[0], W), min(y + size[1], H)
    s, t = np.s_[y0:y1, x0:x1], np.s_[y0 - y:y1 - y, x0 - x:x1 - x]
    cell[s] = np.dstack([np.maximum(pm, 0), al])[t]
    glows[s] = sh[t]


def cards_of(name):
    """The cells of one sheet as (premultiplied RGBA, glow)."""
    W, H = CARD
    im = sheet(name, "RGBA")
    rgb = lin(np.asarray(im.convert("RGB")))
    shine = glow(name, rgb) * (np.asarray(im.getchannel("A")) > 60)
    two = name in ("people", "hang")                # two in a cell
    cells = [(np.zeros((H, W, 4), np.float32), np.zeros((H, W), np.float32)) for _ in range(8 if two else 16)]
    cols, rows = (8, 2) if two else (4, 4)
    w, h = SHEET[0] / cols, SHEET[1] / rows
    for k in range(16):
        x, y = k % cols * w, k // cols * h
        cell, gl = cells[k // 2] if two else cells[k]
        if name == "curtains":
            # Every cloth hangs in the same frame of its cell, which becomes the window.
            box = tuple(int(v) for v in (x + 85 * K, y + 17.5 * K, x + 265 * K, y + (246 if k < 12 else 247) * K))
            place(cell, gl, im.crop(box), shine[box[1]:box[3], box[0]:box[2]], (0, 0), (W, H))
            continue
        thing, b = cut(im, (x, y, x + w, y + h))
        sh = shine[int(y) + b[1]:int(y) + b[3], int(x) + b[0]:int(x) + b[2]]
        if name == "people":
            m = H / 2.1                             # pixels a metre
            size = (np.array(thing.size) * (1.83 * m) / (445 * K)).round().astype(int)
            at = (W // 4 + k % 2 * (W // 2) - size[0] // 2, H - size[1])
        elif name == "hang":
            m = H / 1.4
            size = (np.array(thing.size) * HANG[k] * m / thing.size[1]).round().astype(int)
            at = (W // 4 + k % 2 * (W // 2) - size[0] // 2, 0)
        elif name == "displays":
            size = (np.array(thing.size) * DISPLAY_WIDTH * W / 1.6 / thing.size[0]).round().astype(int)
            at = (W // 2 - size[0] // 2, H - size[1])
        else:
            m = H / (2.1 if name == "furniture" else 2.4)
            size = (np.array(thing.size) * (FURNITURE if name == "furniture" else COUNTERS)[k] * m / thing.size[1]).round().astype(int)
            at = (W // 2 - size[0] // 2, H - size[1])
        place(cell, gl, thing, sh, at, tuple(int(v) for v in size))
    if name == "curtains":
        # Lace and thin cotton let half of the room through.
        for k, much in ((0, 0.92), (1, 0.62), (2, 0.85), (5, 0.9)):
            cells[k][0][...] *= much
    return cells


def bleed(pm, a):
    """Colour for the texels a cut-out leaves empty, from the nearest full ones, so that no dark rim shows."""
    levels = [(pm, a)]
    while all(n > 8 and n % 2 == 0 for n in levels[-1][1].shape):
        levels.append((half(levels[-1][0]), half(levels[-1][1])))
    up = levels[-1][0] / np.maximum(levels[-1][1], 1e-5)[..., None]
    for p, w in reversed(levels[:-1]):
        up = up.repeat(2, 0).repeat(2, 1)[:w.shape[0], :w.shape[1]]
        k = np.clip(w * 4, 0, 1)[..., None]
        up = p / np.maximum(w, 1e-5)[..., None] * k + up * (1 - k)
    return np.clip(up, 0, 1)


def main():
    WALLS, CARDS = ["walls_home", "walls_shop", "sides_shop", "planes"], ["furniture", "counters", "displays", "people", "hang", "curtains"]
    with ProcessPoolExecutor(4) as pool:
        walls, cards = pool.map(walls_of, WALLS), pool.map(cards_of, CARDS)
        walls, cards = [c for s in walls for c in s], [c for s in cards for c in s]
    w, h = WALL
    rgb, al = np.zeros((8 * h, 8 * w, 3), np.float32), np.zeros((8 * h, 8 * w), np.float32)
    for i, (c, g) in enumerate(walls):
        s = np.s_[i // 8 * h:(i // 8 + 1) * h, i % 8 * w:(i % 8 + 1) * w]
        rgb[s], al[s] = c, g
    # Down to 8 x 6 texels a cell, so that neighbours never mix.
    levels = [np.dstack([to8(srgb(c)), to8(a)]) for c, a in zip(chain(rgb)[:8], chain(al)[:8])]
    files = lambda names: [f"gen/win/{n}.png" for n in names]
    save("win_walls.col", "bc7s", levels, files(WALLS))
    print("win_walls", levels[0].shape, f"mean {lum(rgb).mean():.3f}", flush=True)

    w, h = CARD
    pm, gl = np.zeros((10 * h, 8 * w, 4), np.float32), np.zeros((10 * h, 8 * w), np.float32)
    for i, (c, g) in enumerate(cards):
        s = np.s_[i // 8 * h:(i // 8 + 1) * h, i % 8 * w:(i % 8 + 1) * w]
        pm[s], gl[s] = c, g
    levels, shine, x, y = [], [], pm, half(half(gl))
    for _ in range(7):
        levels.append(np.dstack([to8(srgb(bleed(x[..., :3], x[..., 3]))), to8(x[..., 3])]))
        shine.append(to8(y))
        x, y = half(x), half(y) if len(shine) < 5 else y
    save("win_cards.col", "bc7s", levels, files(CARDS))
    save("win_glow.col", "bc4", shine[:5], files(CARDS))
    print("win_cards", levels[0].shape, flush=True)


if __name__ == "__main__":
    main()
