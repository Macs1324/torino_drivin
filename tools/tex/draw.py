#!/usr/bin/env python3
"""draw.py [markings|signs|streets|shops|plates]: drawn atlases. Each writes an image set and `<atlas>.rects.tsv`:
name, x, y, w, h in pixels of level 0, and the real width and height in metres."""
import math, os, random, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from PIL import ImageDraw, ImageFont, ImageFilter, ImageChops, ImageOps

FONT = f"{RAW}/font"
SS = 4
CONDENSED = "barlowcondensed/BarlowCondensed-SemiBold.ttf"
CONDENSED_B = "barlowcondensed/BarlowCondensed-Bold.ttf"
CINZEL, LIME, OLEO, POIRET = "display/Cinzel[wght].ttf", "display/Limelight-Regular.ttf", "display/OleoScript-Bold.ttf", "display/PoiretOne-Regular.ttf"
BLUE, RED, WHITE, BLACK, GREEN, YELLOW = (20, 70, 150), (178, 28, 32), (232, 232, 228), (24, 24, 24), (0, 98, 62), (238, 186, 30)


def font(name, size, wght=None):
    f = ImageFont.truetype(f"{FONT}/{name}", max(1, int(size)))
    if wght and "[" in name:
        f.set_variation_by_axes([wght] if "wdth" not in name else [100, wght])
    return f


def text_mask(s, name, w, h, wght=None, track=0.0):
    """The string as an 8-bit mask stretched to exactly w by h."""
    f = font(name, 300, wght)
    if track:
        x, parts = 0, []
        for c in s:
            parts.append((c, x))
            x += f.getlength(c) + track * 300
        im = Image.new("L", (int(x) + 200, 600))
        d = ImageDraw.Draw(im)
        for c, at in parts:
            d.text((at + 100, 100), c, font=f, fill=255)
    else:
        im = Image.new("L", (int(f.getlength(s)) + 200, 600))
        ImageDraw.Draw(im).text((100, 100), s, font=f, fill=255)
    return im.crop(im.getbbox()).resize((max(1, int(w)), max(1, int(h))), Image.LANCZOS)


def text_fit(s, name, w, h, wght=None, track=0.0):
    """As text_mask, but keeps the letter shapes: the largest size inside w by h."""
    m = text_mask(s, name, 10, 10, wght, track)
    f = font(name, 300, wght)
    b = f.getbbox(s)
    bw = b[2] - b[0] + track * 300 * (len(s) - 1)
    bh = b[3] - b[1]
    k = min(w / bw, h / bh)
    return text_mask(s, name, bw * k, bh * k, wght, track)


class Atlas:
    def __init__(self, name, w, h, sources=()):
        self.name, self.w, self.h = name, w, h
        self.im = Image.new("RGBA", (w, h), (128, 128, 128, 0))
        self.rects, self.x, self.y, self.row = [], 4, 4, 0
        self.sources = list(sources)

    def put(self, name, im, mw, mh, at=None):
        """Places a finished tile, in rows, with a 4 pixel gap."""
        w, h = im.size
        if at is None:
            if self.x + w + 4 > self.w:
                self.x, self.y, self.row = 4, self.y + self.row + 8, 0
            at = (self.x, self.y)
            self.x += w + 8
            self.row = max(self.row, h)
        assert at[0] + w <= self.w and at[1] + h <= self.h, f"{self.name} is full at {name}"
        self.im.paste(im, at)
        self.rects.append((name, at[0], at[1], w, h, mw, mh))

    def save(self, rough=0.5, emboss=0.0, metal=0.0, cutoff=None):
        a = np.asarray(self.im)
        rgb, al = lin(a[..., :3]).copy(), a[..., 3].astype(np.float32) / 255
        bleed(rgb, al)
        save(f"{self.name}.col", "bc7s", colour_mips(rgb, al, cutoff), self.sources, (1, 1, 1))
        with open(f"{OUT}/{self.name}.rects.tsv", "w") as f:
            for r in self.rects:
                f.write("\t".join(str(round(v, 4)) if isinstance(v, float) else str(v) for v in r) + "\n")


def bleed(rgb, al):
    """Spreads opaque colour into clear pixels, so filtering at an edge never picks up the background."""
    im, w = rgb * al[..., None], al.copy()
    levels = [(im, w)]
    while max(levels[-1][1].shape) > 1:
        levels.append((half(levels[-1][0]), half(levels[-1][1])))
    c = levels[-1][0] / np.maximum(levels[-1][1], 1e-6)[..., None]
    for im, w in reversed(levels[:-1]):
        up = np.repeat(np.repeat(c, 2 if im.shape[0] > c.shape[0] else 1, 0), 2 if im.shape[1] > c.shape[1] else 1, 1)
        c = im + up * (1 - np.clip(w, 0, 1))[..., None]
    rgb[:] = c


def canvas(w, h, fill=(0, 0, 0, 0)):
    im = Image.new("RGBA", (w * SS, h * SS), fill)
    return im, ImageDraw.Draw(im)


def done(im):
    """Downsamples with alpha-weighted colour."""
    a = np.asarray(im).astype(np.float32)
    al = a[..., 3:] / 255
    f = lambda x: x.reshape(x.shape[0] // SS, SS, x.shape[1] // SS, SS, -1).mean((1, 3))
    w = f(al)
    rgb = f(a[..., :3] * al) / np.maximum(w, 1e-4)
    return Image.fromarray(np.dstack([np.clip(rgb, 0, 255), w * 255]).astype(np.uint8), "RGBA")


def stamp(im, mask, xy, colour):
    im.paste(Image.new("RGBA", mask.size, colour + (255,)), (int(xy[0]), int(xy[1])), mask)


def centred(im, mask, cx, cy, colour):
    stamp(im, mask, (cx - mask.size[0] / 2, cy - mask.size[1] / 2), colour)


# --- road markings -------------------------------------------------------------------------------------------

def noise(h, w, seed, scale):
    """Tileable-enough value noise in 0..1."""
    r = np.random.default_rng(seed)
    out = np.zeros((h, w), np.float32)
    amp, tot = 1.0, 0
    while scale >= 1:
        g = r.random((max(2, int(h / scale) + 2), max(2, int(w / scale) + 2))).astype(np.float32)
        out += amp * np.asarray(Image.fromarray(g, "F").resize((w, h), Image.BICUBIC))
        tot += amp
        amp, scale = amp * 0.6, scale / 2.2
    return out / tot


def arrow(kinds, w, h):
    """Italian lane arrows, drawn in metres 0.9 by 5.0 and scaled."""
    im = Image.new("L", (w * SS, h * SS))
    d = ImageDraw.Draw(im)
    sx, sy = w * SS / 1.5, h * SS / 5.0
    P = lambda pts: d.polygon([(x * sx, y * sy) for x, y in pts], fill=255)
    P([(0.67, 5.0), (0.83, 5.0), (0.83, 1.7), (0.67, 1.7)])
    if "s" in kinds:
        P([(0.67, 2.0), (0.83, 2.0), (0.83, 1.4), (1.05, 1.4), (0.75, 0.0), (0.45, 1.4), (0.67, 1.4)])
    for k, m in (("l", lambda x: x), ("r", lambda x: 1.5 - x)):
        if k in kinds:
            y = 2.3 if "s" in kinds else 1.0
            P([(m(0.83), y + 1.3), (m(0.83), y + 0.75), (m(0.42), y + 0.35), (m(0.42), y - 0.1), (m(0.02), y + 0.75), (m(0.42), y + 1.35), (m(0.42), y + 0.95), (m(0.67), y + 1.3)])
    return im.resize((w, h), Image.LANCZOS)


def figure_bike(w, h):
    im = Image.new("L", (w * SS, h * SS))
    d = ImageDraw.Draw(im)
    k = w * SS / 2.0
    lw = int(k * 0.09)
    e = h * SS / k
    y = e * 0.68
    q = lambda x, yy: (x * k, yy * k * 1.0)
    for x in (0.45, 1.55):
        d.ellipse([*q(x - 0.38, y - 0.38), *q(x + 0.38, y + 0.38)], outline=255, width=lw)
    for a, b in (((0.45, y), (0.75, y - 0.55)), ((0.75, y - 0.55), (1.35, y - 0.55)), ((1.35, y - 0.55), (1.55, y)), ((0.45, y), (0.95, y)),
                 ((0.95, y), (1.35, y - 0.55)), ((0.95, y), (0.72, y - 0.68)), ((1.35, y - 0.55), (1.3, y - 0.8)), ((0.6, y - 0.7), (0.85, y - 0.7)), ((1.3, y - 0.8), (1.5, y - 0.82))):
        d.line([q(*a), q(*b)], fill=255, width=lw)
    return im.resize((w, h), Image.LANCZOS)


def person(d, cx, cy, s, fill):
    """A walking figure of height s."""
    r = s * 0.09
    d.ellipse([cx - r, cy - s * 0.5, cx + r, cy - s * 0.5 + 2 * r], fill=fill)
    L = lambda *p, w: d.line([(cx + x * s, cy + y * s) for x, y in p], fill=fill, width=int(w * s), joint="curve")
    L((0.0, -0.3), (0.0, 0.04), w=0.15)
    L((0.0, 0.02), (0.13, 0.24), (0.15, 0.48), w=0.09)
    L((0.0, 0.02), (-0.06, 0.26), (-0.2, 0.46), w=0.09)
    L((0.0, -0.27), (0.17, -0.12), (0.2, 0.04), w=0.07)
    L((0.0, -0.27), (-0.15, -0.1), (-0.17, 0.04), w=0.07)


def markings():
    A = Atlas("markings", 2048, 2048, [f"font/{CONDENSED_B}"])
    px = 200   # per metre across the road
    k = 0

    def paint(name, mask, mw, mh, colour=(226, 226, 220), wear=0.5):
        nonlocal k
        k += 1
        w, h = mask.size
        # Only the shape, with a soft rim: how the paint wears is up to shaders/material/ground.slang.
        m = np.asarray(ImageOps.expand(mask, 3, 0).filter(ImageFilter.GaussianBlur(1.2)).crop((3, 3, w + 3, h + 3))).astype(np.float32) / 255
        dirt = 0.80 + 0.2 * noise(h, w, k + 200, 90)
        rgb = np.array(colour, np.float32) * dirt[..., None]
        A.put(name, Image.fromarray(np.dstack([rgb, m * 255]).astype(np.uint8), "RGBA"), mw, mh)

    full = lambda w, h: Image.new("L", (w, h), 255)
    txt = lambda s, w, h: text_mask(s, CONDENSED_B, w, h)
    paint("crossing_bar", full(100, 800), 0.5, 4.0, wear=0.55)
    paint("crossing_bar_b", full(100, 800), 0.5, 4.0, wear=0.8)
    paint("crossing_bar_c", full(100, 800), 0.5, 4.0, wear=0.35)
    paint("stop_line", full(100, 800), 0.5, 4.0, wear=0.5)
    paint("line_12", full(24, 800), 0.12, 4.0, wear=0.45)
    paint("line_12_worn", full(24, 800), 0.12, 4.0, wear=0.95)
    paint("line_10", full(20, 800), 0.10, 4.0, wear=0.5)
    paint("line_yellow", full(24, 800), 0.12, 4.0, (226, 168, 38), 0.5)
    paint("line_blue", full(24, 800), 0.12, 4.0, (38, 84, 160), 0.5)
    paint("line_white_wide", full(60, 800), 0.30, 4.0, wear=0.5)
    paint("arrow_straight", arrow("s", 225, 750), 1.5, 5.0)
    paint("arrow_left", arrow("l", 225, 750), 1.5, 5.0)
    paint("arrow_right", arrow("r", 225, 750), 1.5, 5.0)
    paint("arrow_straight_left", arrow("sl", 225, 750), 1.5, 5.0)
    paint("arrow_straight_right", arrow("sr", 225, 750), 1.5, 5.0)
    paint("text_30", txt("30", 260, 320), 1.3, 1.6)
    paint("text_50", txt("50", 260, 320), 1.3, 1.6)
    paint("text_bus", txt("BUS", 360, 320), 1.8, 1.6, (226, 168, 38))
    paint("text_taxi", txt("TAXI", 400, 320), 2.0, 1.6, (226, 168, 38))
    paint("text_tram", txt("TRAM", 440, 320), 2.2, 1.6, (226, 168, 38))
    paint("text_stop", txt("STOP", 440, 320), 2.2, 1.6)
    paint("text_ztl", txt("ZTL", 330, 300), 1.8, 1.6)
    paint("bike", figure_bike(300, 260), 1.5, 1.3)
    yt = Image.new("L", (100 * SS, 140 * SS))
    ImageDraw.Draw(yt).polygon([(0, 0), (100 * SS, 0), (50 * SS, 140 * SS)], fill=255)
    paint("give_way_tooth", yt.resize((100, 140), Image.LANCZOS), 0.5, 0.7)
    hz = Image.new("L", (400 * SS, 300 * SS))
    d = ImageDraw.Draw(hz)
    for i in range(-4, 8):
        x = i * 100 * SS
        d.polygon([(x, 300 * SS), (x + 50 * SS, 300 * SS), (x + 350 * SS, 0), (x + 300 * SS, 0)], fill=255)
    paint("hatch", hz.resize((400, 300), Image.LANCZOS), 2.0, 1.5)
    paint("hatch_yellow", hz.resize((400, 300), Image.LANCZOS), 2.0, 1.5, (226, 168, 38))
    wc, d = Image.new("L", (240 * SS, 280 * SS)), None
    d = ImageDraw.Draw(wc)
    g = lambda *p: [(x * SS, y * SS) for x, y in p]
    d.ellipse(g((92, 10), (128, 46)), fill=255)
    d.line(g((108, 60), (112, 150), (180, 150), (206, 238)), fill=255, width=22 * SS, joint="curve")
    d.line(g((110, 96), (170, 96)), fill=255, width=18 * SS)
    d.arc(g((34, 104), (178, 262)), 40, 270, fill=255, width=18 * SS)
    paint("wheelchair", wc.resize((240, 280), Image.LANCZOS), 1.2, 1.4, (226, 168, 38))
    A.save()


# --- signs ---------------------------------------------------------------------------------------------------

def signs():
    A = Atlas("signs", 2048, 2048, [f"font/{CONDENSED_B}", f"font/{CONDENSED}"])
    N = 240
    S = N * SS

    def disc(face, ring=None):
        im, d = canvas(N, N)
        d.ellipse([4, 4, S - 4, S - 4], fill=WHITE + (255,))
        d.ellipse([14, 14, S - 14, S - 14], fill=(ring or face) + (255,))
        if ring:
            t = S * 0.115
            d.ellipse([t, t, S - t, S - t], fill=face + (255,))
        return im, d

    def square(face, w=N, h=N, edge=WHITE):
        im, d = canvas(w, h)
        d.rounded_rectangle([2, 2, w * SS - 2, h * SS - 2], 14 * SS, fill=edge + (255,))
        d.rounded_rectangle([5 * SS, 5 * SS, (w - 5) * SS, (h - 5) * SS], 10 * SS, fill=face + (255,))
        return im, d

    def triangle(up=True, face=WHITE):
        im, d = canvas(N, N)
        h = S * 0.87
        o = (S - h) / 2
        tri = lambda i: [(S / 2, o + i * 2), (S - i * 1.73, o + h - i), (i * 1.73, o + h - i)]
        flip = lambda p: [(x, S - y) for x, y in p]
        f = (lambda p: p) if up else flip
        d.polygon(f(tri(6)), fill=RED + (255,))
        d.polygon(f(tri(S * 0.09)), fill=face + (255,))
        return im, d

    def put(name, im, m=0.6, mh=None):
        A.put(name, done(im), m, mh or m * im.size[1] / im.size[0])

    im, _ = triangle(False); put("give_way", im, 0.9)
    im, d = canvas(N, N)
    oct_ = lambda r: [(S / 2 + r * math.cos(math.pi * (i + 0.5) / 4), S / 2 + r * math.sin(math.pi * (i + 0.5) / 4)) for i in range(8)]
    d.polygon(oct_(S * 0.53), fill=WHITE + (255,)); d.polygon(oct_(S * 0.505), fill=RED + (255,))
    centred(im, text_mask("STOP", CONDENSED_B, S * 0.74, S * 0.30), S / 2, S / 2, WHITE); put("stop", im, 0.9)
    im, d = disc(RED); d.rectangle([S * 0.17, S * 0.41, S * 0.83, S * 0.59], fill=WHITE + (255,)); put("no_entry", im)
    im, d = disc(WHITE, RED); put("no_vehicles", im)
    for v in ("20", "30", "50", "70"):
        im, d = disc(WHITE, RED); centred(im, text_mask(v, CONDENSED_B, S * 0.52, S * 0.42), S / 2, S / 2, BLACK); put(f"limit_{v}", im)
    im, d = disc(BLUE, RED); d.line([(S * 0.2, S * 0.2), (S * 0.8, S * 0.8)], fill=RED + (255,), width=int(S * 0.1)); put("no_parking", im)
    d.line([(S * 0.8, S * 0.2), (S * 0.2, S * 0.8)], fill=RED + (255,), width=int(S * 0.1)); put("no_stopping", im)

    def arr(d, x0, y0, x1, y1, w, fill=WHITE):
        a = math.atan2(y1 - y0, x1 - x0)
        c, s = math.cos(a), math.sin(a)
        h = w * 1.9
        q = lambda u, v: (x1 - u * c - v * s, y1 - u * s + v * c)
        L = math.hypot(x1 - x0, y1 - y0)
        d.polygon([q(L, w / 2), q(h * .8, w / 2), q(h, h * .72), q(0, 0), q(h, -h * .72), q(h * .8, -w / 2), q(L, -w / 2)], fill=fill + (255,))

    for name, p in (("only_straight", (.5, .82, .5, .16)), ("only_right", (.18, .5, .84, .5)), ("only_left", (.82, .5, .16, .5)), ("keep_right", (.27, .27, .73, .73)), ("keep_left", (.73, .27, .27, .73))):
        im, d = disc(BLUE); arr(d, *[v * S for v in p], S * 0.12); put(name, im)
    im, d = disc(BLUE)
    for i in range(3):
        a0 = i * 120 + 10
        d.arc([S * .24, S * .24, S * .76, S * .76], a0, a0 + 78, fill=WHITE + (255,), width=int(S * .09))
        a = math.radians(a0)
        cx, cy = S / 2 + S * .215 * math.cos(a), S / 2 + S * .215 * math.sin(a)
        t = (math.sin(a), -math.cos(a)); n = (math.cos(a), math.sin(a)); u = S * .1
        d.polygon([(cx + t[0] * u, cy + t[1] * u), (cx + n[0] * u - t[0] * 0, cy + n[1] * u), (cx - n[0] * u, cy - n[1] * u)], fill=WHITE + (255,))
    put("roundabout", im)
    for name, p in (("no_left", (.68, .74, .68, .40, .26, .40)), ("no_right", (.32, .74, .32, .40, .74, .40))):
        im, d = disc(WHITE, RED)
        q = [v * S for v in p]
        d.line([(q[0], q[1]), (q[2], q[3])], fill=BLACK + (255,), width=int(S * .08))
        arr(d, q[2] + (S * .04 if q[4] < q[2] else -S * .04), q[3], q[4], q[5], S * .08, BLACK)
        d.line([(S * .2, S * .2), (S * .8, S * .8)], fill=RED + (255,), width=int(S * .07)); put(name, im)
    im, d = square(BLUE)
    d.polygon([(S * .5, S * .12), (S * .88, S * .82), (S * .12, S * .82)], fill=WHITE + (255,)); person(d, S * .5, S * .58, S * .40, BLACK + (255,))
    for i in range(5): d.rectangle([S * (.26 + i * .1), S * .76, S * (.31 + i * .1), S * .81], fill=BLACK + (255,))
    put("crossing", im)
    for name in ("warn_crossing", "warn_tram", "warn_signals", "warn_works", "warn_bump", "warn_children"):
        im, d = triangle(True, YELLOW if name == "warn_works" else WHITE)
        K = BLACK + (255,)
        if name == "warn_crossing": person(d, S * .5, S * .62, S * .38, K)
        if name == "warn_children": person(d, S * .42, S * .66, S * .32, K); person(d, S * .60, S * .68, S * .27, K)
        if name == "warn_tram":
            d.rounded_rectangle([S * .38, S * .46, S * .62, S * .78], S * .04, fill=K); d.rectangle([S * .42, S * .51, S * .58, S * .62], fill=WHITE + (255,))
            d.ellipse([S * .47, S * .68, S * .53, S * .74], fill=WHITE + (255,)); d.line([(S * .5, S * .46), (S * .42, S * .37), (S * .5, S * .31)], fill=K, width=int(S * .02))
        if name == "warn_signals":
            for i, c in enumerate((RED, YELLOW, GREEN)): d.ellipse([S * .445, S * (.40 + i * .13), S * .555, S * (.51 + i * .13)], fill=c + (255,))
        if name == "warn_works":
            person(d, S * .46, S * .62, S * .36, K); d.polygon([(S * .56, S * .80), (S * .64, S * .68), (S * .74, S * .80)], fill=K)
        if name == "warn_bump": d.chord([S * .28, S * .60, S * .72, S * .96], 180, 360, fill=K)
        put(name, im, 0.9)
    im, d = canvas(N, N)
    dia = lambda r: [(S / 2, S / 2 - r), (S / 2 + r, S / 2), (S / 2, S / 2 + r), (S / 2 - r, S / 2)]
    d.polygon(dia(S * .5), fill=BLACK + (255,)); d.polygon(dia(S * .485), fill=WHITE + (255,)); d.polygon(dia(S * .33), fill=YELLOW + (255,)); put("priority", im)
    im, d = square(BLUE); centred(im, text_mask("P", CONDENSED_B, S * .42, S * .66), S / 2, S / 2, WHITE); put("parking", im)
    im, d = square(BLUE); person(d, S * .40, S * .52, S * .62, WHITE + (255,)); person(d, S * .68, S * .60, S * .44, WHITE + (255,)); put("pedestrian_area", im)
    im, d = disc(BLUE); bk = figure_bike(150, 120).resize((600, 480)); centred(im, bk, S / 2, S * .46, WHITE); put("bike_path", im)
    im, d = square(BLUE); centred(im, text_mask("H", CONDENSED_B, S * .46, S * .62), S / 2, S / 2, WHITE); put("hospital", im)
    im, d = square((212, 120, 20)); centred(im, text_mask("TAXI", CONDENSED_B, S * .72, S * .30), S / 2, S / 2, WHITE); put("taxi", im)
    im, d = square(WHITE, edge=(60, 60, 60)); d.rectangle([5 * SS, S * .72, S - 5 * SS, S - 8 * SS], fill=YELLOW + (255,))
    centred(im, text_mask("FERMATA", CONDENSED_B, S * .72, S * .15), S / 2, S * .16, BLACK); centred(im, text_mask("13", CONDENSED_B, S * .30, S * .34), S * .30, S * .48, (20, 70, 150)); centred(im, text_mask("15", CONDENSED_B, S * .30, S * .34), S * .70, S * .48, (20, 70, 150))
    centred(im, text_mask("LINEA CIVICA", CONDENSED, S * .74, S * .12), S / 2, S * .85, BLACK); put("tram_stop", im, 0.5)
    im, d = square(WHITE, 200, 260, (150, 30, 30)); w, h = im.size
    centred(im, text_mask("PASSO CARRABILE", CONDENSED_B, w * .84, h * .10), w / 2, h * .11, BLACK)
    e = w * .52; b = Image.new("RGBA", (int(e), int(e))); bd = ImageDraw.Draw(b); bd.ellipse([0, 0, e, e], fill=RED + (255,)); bd.ellipse([e * .12, e * .12, e * .88, e * .88], fill=BLUE + (255,)); bd.line([(e * .16, e * .16), (e * .84, e * .84)], fill=RED + (255,), width=int(e * .1))
    im.paste(b, (int(w / 2 - e / 2), int(h * .20)), b); centred(im, text_mask("AUT. N. 0000/I", CONDENSED, w * .7, h * .08), w / 2, h * .74, BLACK); centred(im, text_mask("AREA CIVICA", CONDENSED, w * .6, h * .07), w / 2, h * .87, BLACK); put("passo_carrabile", im, 0.25)
    im, d = square(WHITE, 300, 420, (60, 60, 60)); w, h = im.size
    e = int(w * .6); b = Image.new("RGBA", (e, e)); bd = ImageDraw.Draw(b); bd.ellipse([0, 0, e, e], fill=RED + (255,)); bd.ellipse([e * .12, e * .12, e * .88, e * .88], fill=WHITE + (255,)); im.paste(b, (int(w * .2), int(h * .23)), b)
    centred(im, text_mask("ZTL CENTRALE", CONDENSED_B, w * .82, h * .10), w / 2, h * .12, BLACK); centred(im, text_mask("7.30 - 10.30", CONDENSED_B, w * .7, h * .10), w / 2, h * .76, BLACK); centred(im, text_mask("lun - ven", CONDENSED, w * .42, h * .07), w / 2, h * .89, BLACK); put("ztl", im, 0.9)
    im, d = square(BLUE, 520, 130); arr(d, 520 * SS * .08, 65 * SS, 520 * SS * .94, 65 * SS, 130 * SS * .3); centred(im, text_mask("SENSO UNICO", CONDENSED, 520 * SS * .38, 130 * SS * .17), 520 * SS * .42, 65 * SS, BLUE); put("one_way", im, 1.0)
    # pharmacy, tobacconist, bar blade: used by the shop fronts
    im, d = canvas(N, N); g = (0, 150, 82, 255)
    d.rectangle([S * .34, S * .04, S * .66, S * .96], fill=g); d.rectangle([S * .04, S * .34, S * .96, S * .66], fill=g); d.rectangle([S * .40, S * .10, S * .60, S * .90], fill=(210, 255, 225, 255)); d.rectangle([S * .10, S * .40, S * .90, S * .60], fill=(210, 255, 225, 255)); put("pharmacy_cross", im, 0.8)
    im, d = square((18, 24, 48), 180, 300, (200, 200, 200)); w, h = im.size; centred(im, text_mask("T", CONDENSED_B, w * .6, h * .5), w / 2, h * .40, WHITE); centred(im, text_mask("TABACCHI", CONDENSED_B, w * .8, h * .12), w / 2, h * .82, WHITE); put("tabacchi", im, 0.6)
    for word, c in (("BAR", (190, 32, 30)), ("CAFFÈ", (24, 24, 24)), ("HOTEL", (28, 60, 120)), ("LIBRI", (92, 60, 30))):
        im, d = canvas(90, 420); w, h = im.size; d.rounded_rectangle([2, 2, w - 2, h - 2], 10 * SS, fill=c + (255,))
        for i, ch in enumerate(word): centred(im, text_fit(ch, CONDENSED_B, w * .62, h / len(word) * .7), w / 2, h * (i + .5) / len(word), (255, 240, 214))
        put(f"blade_{word.lower().replace('è', 'e')}", im, 0.45)
    # direction panels, white on blue in town
    for s, a in (("PIAZZA CASTELLO", 1), ("PIAZZA VITTORIO", 1), ("PORTA NUOVA", -1), ("GRAN MADRE", 1), ("PORTA SUSA", -1), ("PARCO DEL VALENTINO", 1), ("COLLINA", 1), ("CENTRO", -1)):
        im, d = square(WHITE if s in ("PIAZZA CASTELLO", "PIAZZA VITTORIO", "CENTRO", "GRAN MADRE", "PARCO DEL VALENTINO") else BLUE, 500, 92, (40, 40, 40) if s in ("PIAZZA CASTELLO", "PIAZZA VITTORIO", "CENTRO", "GRAN MADRE", "PARCO DEL VALENTINO") else WHITE)
        ink = BLACK if im.getpixel((100, 100))[0] > 128 else WHITE
        w, h = im.size
        m = text_fit(s, CONDENSED, w * .74, h * .48)
        if a > 0: stamp(im, m, (w * .05, h / 2 - m.size[1] / 2), ink); arr(d, w * .84, h / 2, w * .96, h / 2, h * .14, ink)
        else: stamp(im, m, (w * .20, h / 2 - m.size[1] / 2), ink); arr(d, w * .16, h / 2, w * .04, h / 2, h * .14, ink)
        put("dir_" + s.lower().replace(" ", "_"), im, 1.5)
    A.save(cutoff=0.5)


# --- street name plates --------------------------------------------------------------------------------------

STREETS = ["VIA PO", "VIA ROMA", "VIA GARIBALDI", "VIA PIETRO MICCA", "VIA CERNAIA", "VIA LAGRANGE", "VIA CARLO ALBERTO", "VIA ACCADEMIA ALBERTINA", "VIA MARIA VITTORIA", "VIA DELLA ROCCA",
           "VIA VERDI", "VIA MONTEBELLO", "VIA ROSSINI", "VIA SAN MASSIMO", "VIA BOGINO", "VIA PRINCIPE AMEDEO", "VIA GIOLITTI", "VIA CAVOUR", "VIA DEI MILLE", "VIA MAZZINI",
           "VIA ANDREA DORIA", "VIA BARBAROUX", "VIA MONTE DI PIETÀ", "VIA SANTA TERESA", "VIA ALFIERI", "VIA ARSENALE", "VIA XX SETTEMBRE", "VIA VENTI SETTEMBRE", "VIA BERTOLA", "VIA GRAMSCI",
           "VIA PLANA", "VIA BONAFOUS", "VIA NAPIONE", "VIA VANCHIGLIA", "VIA GIULIA DI BAROLO", "VIA GAUDENZIO FERRARI", "VIA SACCHI", "VIA NIZZA", "PIAZZA CASTELLO", "PIAZZA SAN CARLO",
           "PIAZZA VITTORIO VENETO", "PIAZZA CARIGNANO", "PIAZZA CARLO ALBERTO", "PIAZZA CARLO FELICE", "PIAZZA SOLFERINO", "PIAZZA CARLO EMANUELE II", "PIAZZA GRAN MADRE DI DIO", "PIAZZA MARIA TERESA", "PIAZZA PALAZZO DI CITTÀ", "PIAZZA CLN",
           "CORSO VITTORIO EMANUELE II", "CORSO CAIROLI", "CORSO SAN MAURIZIO", "CORSO MATTEOTTI", "CORSO RE UMBERTO", "CORSO MONCALIERI", "CORSO CASALE", "LUNGO PO DIAZ", "LUNGO PO CADORNA", "CORSO CASTELFIDARDO"]


def streets():
    A = Atlas("streets", 2048, 2048, [f"font/{CINZEL}"])
    w, h = 392, 156
    for k, s in enumerate(STREETS):
        im, d = canvas(w, h, (0, 0, 0, 0))
        W, H = im.size
        n = noise(H // 4, W // 4, k, 60)
        v = np.asarray(Image.fromarray(n, "F").resize((W, H), Image.BICUBIC))
        vein = np.exp(-np.abs(noise(H // 4, W // 4, k + 500, 80) - 0.5) * 60)
        vein = np.asarray(Image.fromarray(vein.astype(np.float32), "F").resize((W, H), Image.BICUBIC))
        base = np.array([215, 212, 206], np.float32) * (0.93 + 0.10 * v - 0.10 * vein)[..., None]
        marble = Image.fromarray(np.dstack([np.clip(base, 0, 255), np.full((H, W), 255)]).astype(np.uint8), "RGBA")
        m = Image.new("L", (W, H)); ImageDraw.Draw(m).rounded_rectangle([0, 0, W - 1, H - 1], 5 * SS, fill=255)
        im.paste(marble, (0, 0), m)
        ink = (44, 42, 42)
        ImageDraw.Draw(im).rounded_rectangle([7 * SS, 7 * SS, W - 7 * SS, H - 7 * SS], 3 * SS, outline=ink + (255,), width=SS)
        head, rest = s.split(" ", 1)
        if s.startswith("LUNGO PO"): head, rest = "LUNGO PO", s[9:]
        t = text_fit(head, CINZEL, W * .30, H * .17, 700); centred(im, t, W / 2, H * .24, ink)
        lines = [rest]
        if len(rest) > 15:
            ws = rest.split(" "); cut = min(range(1, len(ws)), key=lambda i: abs(len(" ".join(ws[:i])) - len(" ".join(ws[i:])))); lines = [" ".join(ws[:cut]), " ".join(ws[cut:])]
        for i, l in enumerate(lines):
            t = text_fit(l, CINZEL, W * .86, H * (.36 if len(lines) == 1 else .22), 700); centred(im, t, W / 2, H * ((.62,) if len(lines) == 1 else (.52, .80))[i], ink)
        A.put(s.lower().replace(" ", "_").replace("à", "a"), done(im), 0.9, 0.36)
    A.save()


# --- shop signs, invented names ------------------------------------------------------------------------------

SHOPS = [("Caffè del Bicerin Storto", OLEO), ("GIANDUIOTTO & FIGLI", CINZEL), ("LIBRERIA MONVISO", CINZEL), ("Pasticceria Zuccaro", OLEO), ("OTTICA SUPERGA", CONDENSED_B), ("SARTORIA MANDELLI", LIME),
         ("TRATTORIA DEL TORET", CINZEL), ("Gelateria Brina", OLEO), ("ANTICHITÀ VALPERINA", CINZEL), ("CALZATURE FREJA", LIME), ("PANIFICIO SAPERLOT", CONDENSED_B), ("ENOTECA BRICCO", POIRET),
         ("FOTO LUMEN", LIME), ("CAPPELLERIA ORBASSI", LIME), ("DISCHI VINILE 45", CONDENSED_B), ("FIORI DI RIVA", OLEO), ("FARMACIA DEL PORTICO", CONDENSED_B), ("GIOCATTOLI PIRÌ", OLEO),
         ("BAR TRAMVIA", LIME), ("OROLOGERIA QUADRANTE", CINZEL), ("PROFUMERIA IRIDEA", POIRET), ("CICLI SALITA", CONDENSED_B), ("TESSUTI TRAMALTA", POIRET), ("MACELLERIA GROPPO", CONDENSED_B),
         ("CARTOLERIA CALAMO", CINZEL), ("IL CAFFÈ DEL FIUME", OLEO), ("PIZZERIA BRACE VIVA", CONDENSED_B), ("ERBORISTERIA SELVA", OLEO), ("CORNICI E STAMPE", CINZEL), ("LANERIA ALTAVAL", POIRET),
         ("BISTROT ZIGZAG", LIME), ("GASTRONOMIA RUBATÀ", OLEO), ("LIQUIRIZIA DROGHERIA", CINZEL), ("ARREDI MEZZALUNA", POIRET), ("SALONE FORBICE", LIME), ("HOTEL DELLE COLONNE", CINZEL)]
FACES = [((16, 16, 18), (214, 176, 96)), ((20, 48, 36), (222, 196, 130)), ((86, 20, 24), (236, 214, 170)), ((230, 222, 204), (60, 38, 24)), ((24, 40, 78), (240, 236, 224)), ((74, 48, 30), (228, 196, 128)), ((236, 236, 232), (30, 30, 32)), ((60, 62, 64), (240, 240, 236))]


def shops():
    A = Atlas("shopsigns", 2048, 2048, [f"font/{f}" for f in (CINZEL, LIME, OLEO, POIRET, CONDENSED_B)])
    w, h = 660, 132
    for k, (s, f) in enumerate(SHOPS):
        face, ink = FACES[k * 5 % len(FACES)]
        im, d = canvas(w, h, face + (255,))
        W, H = im.size
        n = np.asarray(Image.fromarray(noise(H // 4, W // 4, k + 900, 80), "F").resize((W, H), Image.BICUBIC))
        a = np.asarray(im).astype(np.float32).copy(); a[..., :3] *= (0.86 + 0.28 * n)[..., None]
        im = Image.fromarray(np.clip(a, 0, 255).astype(np.uint8), "RGBA"); d = ImageDraw.Draw(im)
        d.rectangle([9 * SS, 9 * SS, W - 9 * SS, H - 9 * SS], outline=ink + (255,), width=2 * SS)
        t = text_fit(s, f, W * .86, H * .46, 700, 0.0 if f == OLEO else 0.04)
        centred(im, t, W / 2 + 3 * SS, H / 2 + 3 * SS, tuple(int(c * .4) for c in face)); centred(im, t, W / 2, H / 2, ink)
        A.put(f"shop_{k:02}", done(im), 3.0, 0.6)
    A.save()


# --- number plates -------------------------------------------------------------------------------------------

def plates():
    """Italian layout with serials that were never issued: each holds a letter the real series leaves out (I, O, Q, U)."""
    r = random.Random(45)
    A = Atlas("plates", 2048, 1024, [f"font/{CONDENSED_B}"])
    w, h = 246, 52
    LET, OUT_ = "ABCDEFGHJKLMNPRSTVWXYZ", "IOQU"
    for k in range(8 * 16):
        im, d = canvas(w, h)
        W, H = im.size
        d.rounded_rectangle([0, 0, W - 1, H - 1], 5 * SS, fill=(30, 30, 30, 255)); d.rounded_rectangle([SS, SS, W - SS, H - SS], 4 * SS, fill=(226, 226, 220, 255))
        for x0, x1 in ((SS, W * .075), (W * .925, W - SS)): d.rectangle([x0, 3 * SS, x1, H - 3 * SS], fill=(24, 62, 140, 255))
        for i in range(12): a = i * math.pi / 6; d.ellipse([W * .04 + math.cos(a) * 4.4 * SS - 1.6 * SS / 2, H * .3 + math.sin(a) * 4.4 * SS - .8 * SS, W * .04 + math.cos(a) * 4.4 * SS + .8 * SS, H * .3 + math.sin(a) * 4.4 * SS + .8 * SS], fill=(240, 200, 40, 255))
        centred(im, text_mask("I", CONDENSED_B, W * .012, H * .24), W * .04, H * .72, (240, 240, 240))
        l = [r.choice(LET) for _ in range(4)]; l[r.randrange(4)] = r.choice(OUT_)
        while l[0] == l[1] or l[2] == l[3]: l[1], l[3] = r.choice(LET), r.choice(LET); l[0] = r.choice(OUT_)
        s = l[0] + l[1] + "%03d" % r.randrange(1000) + l[2] + l[3]
        xs = [.135, .225, .355, .445, .535, .665, .755]
        for ch, x in zip(s, xs): stamp(im, text_mask(ch, CONDENSED_B, W * (.030 if ch in "1I" else .070), H * .66), (W * (x + (.020 if ch in "1I" else 0)), H * .17), (22, 22, 24))
        d.ellipse([W * .855, H * .3, W * .895, H * .3 + W * .04], outline=(120, 120, 120, 255), width=SS)
        A.put(f"plate_{k:03}", done(im), 0.52, 0.11, (k % 8 * 256 + 5, k // 8 * 64 + 6))
    A.save()


if __name__ == "__main__":
    for n in sys.argv[1:] or ["markings", "signs", "streets", "shops", "plates"]:
        globals()[n]()
        print(n, "ok", flush=True)
