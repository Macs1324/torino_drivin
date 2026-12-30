#!/usr/bin/env python3
"""gen.py [models] [prints] [fascias] [boards] [fronts] [art] [journal] [NAME ...]: bakes the pictures of data/raw/gen into build/extras/tex.

`cook-asset extras` joins them into data/cooked/extras.pak. Everything read here has a row in data/manifest/gen.tsv.
"""
import os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter
import texlib
from texlib import ROOT, chain, colour_mips, half, lin, lum, normal_arm_mips, save, srgb, to8
sys.path.insert(0, os.path.join(ROOT, "tools/gen"))
from turn import glb

texlib.OUT = OUT = os.path.join(ROOT, "build/extras/tex")
GEN = os.path.join(ROOT, "data/raw/gen")
BRONZE = {"rider_t", "tamer", "cavalry"}


def rgb(path, size=None, box=None):
    im = Image.open(os.path.join(GEN, path)).convert("RGB")
    if box:
        im = im.crop(box)
    return np.asarray(im.resize(size, Image.LANCZOS) if size and im.size != size else im)


def spread(x, ok):
    """Fills the texels that no triangle uses from the nearest used ones, coarse to fine."""
    pyr = [(x * ok[..., None], ok.astype(np.float32))]
    while min(pyr[-1][1].shape) > 1:
        a, w = pyr[-1]
        pyr.append((half(a), half(w)))
    a, w = pyr[-1]
    up = a / np.maximum(w, 1e-6)[..., None]
    for a, w in reversed(pyr[:-1]):
        up = up.repeat(2, 0).repeat(2, 1)
        k = np.minimum(w, 1)[..., None]
        up = np.where(k > 0, a / np.maximum(w, 1e-6)[..., None], up)
    return up


def occlusion(q, size, count=2_500_000, dirs=96):
    """Sky visibility a texel, from depth pictures of the surface itself out of many directions."""
    rng = np.random.default_rng(7)
    p, t = q["p"], q["t"]
    ar = np.linalg.norm(np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]), axis=1)
    k = t[np.searchsorted(np.cumsum(ar), rng.random(count) * ar.sum()).clip(0, len(ar) - 1)]
    u, v = rng.random(count), rng.random(count)
    f = u + v > 1
    u[f], v[f] = 1 - u[f], 1 - v[f]
    w = np.stack([1 - u - v, u, v], 1)[..., None].astype(np.float32)
    P, N, U = ((q[c][k].astype(np.float32) * w).sum(1) for c in ("p", "n", "uv"))
    N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
    P = P - (P.min(0) + P.max(0)) / 2
    r = float(np.linalg.norm(P, axis=1).max())
    seen, full, res = np.zeros(count, np.float32), np.zeros(count, np.float32), 420
    for i in range(dirs):
        z = 1 - (i + 0.5) * 1.6 / dirs          # from straight up to well below the horizon
        a = i * 2.399963
        s = (1 - z * z) ** 0.5
        d = np.array([s * np.cos(a), z, s * np.sin(a)], np.float32)
        e = np.cross(d, [0, 1, 0] if abs(z) < 0.9 else [1, 0, 0])
        e = (e / np.linalg.norm(e)).astype(np.float32)
        g = np.cross(d, e)
        at = ((P @ g / r * 0.5 + 0.5) * (res - 1)).astype(np.int32) * res + ((P @ e / r * 0.5 + 0.5) * (res - 1)).astype(np.int32)
        h = P @ d
        top = np.full(res * res, -1e9, np.float32)
        np.maximum.at(top, at, h)
        c = np.maximum(N @ d, 0)
        full += c
        seen += c * (h > top[at] - 0.018 * r)
    ao = seen / np.maximum(full, 1e-3)
    ix = (U[:, 1] * size).astype(np.int64).clip(0, size - 1) * size + (U[:, 0] * size).astype(np.int64).clip(0, size - 1)
    n = np.bincount(ix, minlength=size * size).reshape(size, size)
    m = np.bincount(ix, ao, size * size).reshape(size, size) / np.maximum(n, 1)
    return spread(m[..., None].astype(np.float32), n > 0)[..., 0]


def models(want):
    rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(ROOT, "tools/gen/models.tsv"))][1:]
    for r in rows:
        name, src, size = r[0].replace("/", "_"), r[1], int(r[10])
        if want and name not in want:
            continue
        q = glb(f"{GEN}/glb/{src}.glb")[0]
        fit = lambda im: np.asarray(im.convert("RGB").resize((size, size), Image.LANCZOS))
        # which texels the triangles use, one texel wider so that no seam shows
        m = Image.new("L", (size, size))
        d = ImageDraw.Draw(m)
        for a, b, c in (q["uv"][q["t"]] * size).tolist():
            d.polygon([*a, *b, *c], fill=255, outline=255)
        ok = np.asarray(m) > 0
        col = spread(lin(fit(q["col"])), ok)
        if src == "scooter":
            # The green lacquer becomes white, so that an instance's tint gives it any colour.
            y, green = lum(col), np.clip((col[..., 1] - np.maximum(col[..., 0], col[..., 2])) / np.maximum(col[..., 1], 1e-3) * 14 - 0.2, 0, 1)
            col = col * (1 - green[..., None]) + np.clip(y * 2.3, 0, 0.9)[..., None] * green[..., None]
        nrm = spread(fit(q["nrm"]).astype(np.float32) / 127.5 - 1, ok)
        orm = spread(fit(q["orm"]).astype(np.float32) / 255, ok)
        ao = occlusion(q, size // 2).repeat(2, 0).repeat(2, 1)
        ao = (ao + np.roll(ao, 1, 0) + np.roll(ao, 1, 1) + np.roll(ao, (1, 1), (0, 1))) / 4
        arm = np.dstack([ao, orm[..., 1], orm[..., 2]])
        if src in BRONZE:
            # Bare metal shows where hands and rain keep the patina thin: the light, open places.
            y = lum(col)
            lo, hi = np.quantile(y[ok], (0.45, 0.97))
            bare = np.clip((y - lo) / (hi - lo), 0, 1) * np.clip(ao * 1.6 - 0.5, 0, 1)
            arm[..., 2] = 0.12 + 0.6 * bare
            arm[..., 1] = np.clip(orm[..., 1] - 0.14 * bare, 0.2, 1)
        sources = [f"gen/glb/{src}.glb"]
        save(f"{name}.col", "bc7s", colour_mips(col), sources)
        ns, arms = normal_arm_mips(nrm, arm)
        save(f"{name}.nrm", "bc5", ns, sources)
        save(f"{name}.arm", "bc7", arms, sources)
        print(name, size, f"used {ok.mean():.2f} ao {ao[ok].mean():.2f}", flush=True)


POSTERS = {"posters_a": "jazz cioccolato locandiera libri barocco tram", "posters_b2": "amaro caffe circo coppa cinema ballo", "posters_c": "gelato ottica cicli gomme olio musei"}
GHOSTS = "vermut pneumatici cioccolato sartoria"


def rects(name, rows):
    with open(f"{OUT}/{name}.rects.tsv", "w") as f:
        for r in rows:
            f.write("\t".join(map(str, r)) + "\n")


def prints(want):
    """18 posters of 682 x 1024 and four painted walls of 1024 x 1024 on one sheet."""
    out, alpha, rows = np.zeros((4096, 4096, 3), np.float32), np.ones((4096, 4096), np.float32), []
    for j, (f, names) in enumerate(POSTERS.items()):
        for k, n in enumerate(names.split()):
            x, y = k % 3 * 1365, k // 3 * 2048
            e = 26 if f == "posters_a" else 4
            X, Y = k * 682, j * 1024
            out[Y:Y + 1024, X:X + 682] = lin(rgb(f"print/{f}.png", (682, 1024), (x + e, y + e, x + 1365 - e, y + 2048 - e)))
            size = (1.2, 1.8) if f == "posters_c" else (0.7, 1.05)
            rows.append((n, X, Y, 682, 1024, *size))
    rng = np.random.default_rng(3)
    for k, n in enumerate(GHOSTS.split()):
        x, y = k % 2 * 2048, k // 2 * 2048
        a = lin(rgb("print/ghost.png", (1024, 1024), (x + 20, y + 20, x + 2028, y + 2028)))
        out[3072:, k * 1024:(k + 1) * 1024] = a
        # Paint is gone where the picture shows bare grey plaster, and along a ragged border.
        i = np.linspace(-1, 1, 1024)
        noise = sum(texlib.blur(rng.random((1024, 1024)).astype(np.float32), s) * w for s, w in ((3, 5), (12, 20), (40, 60)))
        noise = (noise - noise.mean()) / noise.std()
        edge = np.minimum(1 - abs(i)[None], 1 - abs(i)[:, None]) * 9
        s8 = srgb(a)
        grey = 1 - np.clip((s8.max(2) - s8.min(2)) * 9, 0, 1)
        grey = texlib.blur((grey * (s8.mean(2) < 0.74)).astype(np.float32), 2)
        alpha[3072:, k * 1024:(k + 1) * 1024] = np.clip(0.75 + edge * 0.6 - 0.9 + noise * 0.22 - np.clip(grey - 0.45, 0, 1) * 1.6, 0, 1)
        rows.append((f"ghost_{n}", k * 1024, 3072, 1024, 1024, 3.2, 3.2))
    save("prints.col", "bc7s", colour_mips(out, alpha, 0.5)[:9], [f"gen/print/{f}.png" for f in (*POSTERS, "ghost")])
    rects("prints", rows)
    print("prints", len(rows), flush=True)


FASCIAS = {"fascia_a": ("caffe libreria pasticceria farmacia tabaccheria sartoria", (4, 682, 1366, 2050, 2703, 3414, 4092)),
           "fascia_b": ("ottica enoteca gelateria antichita panetteria cicli", (4, 683, 1366, 2048, 2731, 3413, 4092))}


def fascias(want):
    """Twelve shop boards of 2048 x 340."""
    out, rows = np.zeros((2048, 4096, 3), np.float32), []
    for j, (f, (names, cut)) in enumerate(FASCIAS.items()):
        for k, n in enumerate(names.split()):
            y0, y1 = cut[k] + 5, cut[k + 1] - 5
            out[k * 341:k * 341 + 340, j * 2048:(j + 1) * 2048] = lin(rgb(f"print/{f}.png", (2048, 340), (4, y0, 4092, y1)))
            rows.append((n, j * 2048, k * 341, 2048, 340, 3.6, 0.6))
    save("fascias.col", "bc7s", colour_mips(out)[:8], [f"gen/print/{f}.png" for f in FASCIAS])
    rects("fascias", rows)
    print("fascias", len(rows), flush=True)


CHALKS = "menu aperitivo colazione gelato vino bicerin piatti panini"
BLADES = "bar tabacchi farmacia hotel gelato pizzeria libri pane"


def flag(n, w, h):
    """Italy, Europe, Piemonte and the blue of the city with a golden border."""
    im = Image.new("RGB", (w * 2, h * 2), {"italia": "#f2f0e8", "europa": "#0b3b96", "piemonte": "#b3151d", "torino": "#163f8f"}[n])
    d = ImageDraw.Draw(im)
    W, H = im.size
    if n == "italia":
        d.rectangle((0, 0, W // 3, H), fill="#12813f")
        d.rectangle((W * 2 // 3, 0, W, H), fill="#c5202c")
    elif n == "europa":
        for k in range(12):
            a, b = W / 2 + H * 0.33 * np.sin(k * np.pi / 6), H / 2 - H * 0.33 * np.cos(k * np.pi / 6)
            r = [(a + H * 0.055 * s * np.sin(i * np.pi / 5), b - H * 0.055 * s * np.cos(i * np.pi / 5)) for i, s in enumerate((1, 0.4) * 5)]
            d.polygon(r, fill="#f7cf1c")
    elif n == "piemonte":
        d.rectangle((0, H * 0.4, W, H * 0.6), fill="#f0eee6")
        d.rectangle((W * 0.42, 0, W * 0.58, H), fill="#f0eee6")
        d.rectangle((0, H * 0.06, W, H * 0.13), fill="#1f4ea1")
        for x in (0.17, 0.46, 0.75):
            d.rectangle((W * x, H * 0.06, W * (x + 0.08), H * 0.3), fill="#1f4ea1")
    else:
        d.rectangle((H * 0.06, H * 0.06, W - H * 0.06, H * 0.94), outline="#d9ab35", width=H // 28)
    return im.resize((w, h), Image.LANCZOS)


def boards(want):
    """Eight chalkboards of 512 x 768, eight projecting signs of 512 x 512 and four flags of 512 x 340 on one sheet of 4096 x 2048."""
    out, rows = np.zeros((2048, 4096, 3), np.float32), []
    w, h = Image.open(f"{GEN}/print/chalk.png").size
    for k, n in enumerate(CHALKS.split()):
        x, y = k % 4 * w // 4, k // 4 * h // 2
        out[:768, k * 512:(k + 1) * 512] = lin(rgb("print/chalk.png", (512, 768), (x + 6, y + 6, x + w // 4 - 6, y + h // 2 - 6)))
        rows.append((f"chalk_{n}", k * 512, 0, 512, 768, 0.62, 0.93))
    w, h = Image.open(f"{GEN}/print/blades.png").size
    for k, n in enumerate(BLADES.split()):
        x, y = k % 4 * w // 4, k // 4 * h // 2
        # Only the face inside the painted frame.
        out[768:1280, k * 512:(k + 1) * 512] = lin(rgb("print/blades.png", (512, 512), (x + w * 0.0262, y + h * 0.061, x + w * 0.2325, y + h * 0.439)))
        rows.append((f"blade_{n}", k * 512, 768, 512, 512, 0.62, 0.62))
    for k, n in enumerate(("italia", "europa", "piemonte", "torino")):
        out[1280:1620, k * 512:(k + 1) * 512] = lin(np.asarray(flag(n, 512, 340)))
        rows.append((f"flag_{n}", k * 512, 1280, 512, 340, 1.5, 1.0))
    save("boards.col", "bc7s", colour_mips(out)[:8], ["gen/print/chalk.png", "gen/print/blades.png"])
    rects("boards", rows)
    print("boards", len(rows), flush=True)


FRONTS = "caffe libreria pasticceria farmacia"


def fronts(want):
    """Four shopfronts, glass cut out. Colour runs on under the cut so that no pink shows."""
    a = rgb("print/fronts.png").astype(np.int32)
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    pink = (np.minimum(r, b) - g > 60) & (abs(r - b) < 90)
    wide = np.asarray(Image.fromarray((pink * 255).astype(np.uint8)).filter(ImageFilter.MaxFilter(7))) > 0
    core = np.asarray(Image.fromarray((pink * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(5))) > 0
    x = spread(lin(a.astype(np.uint8)), ~wide)
    save("fronts.col", "bc7s", colour_mips(x, 1 - core.astype(np.float32), 0.5)[:10], ["gen/print/fronts.png"])
    rects("fronts", [(n, k % 2 * 2048, k // 2 * 2048, 2048, 2048, 4.47, 4.47) for k, n in enumerate(FRONTS.split())])
    print("fronts", f"glass {core.mean():.2f}", flush=True)


ART = {"menu": "menu2", "san_carlo": "load_san_carlo2", "murazzi": "load_murazzi", "quadrilatero": "load_quadrilatero2", "valentino": "load_valentino", "tram": "load_tram", "results": "results"}
PAPER = {"murazzi", "valentino"}      # painted on a sheet with a ragged border, which stays


def art(want):
    for n, f in ART.items():
        im = rgb(f"art/{f}.png", (2560, 1440))
        x = lin(im)
        levels = [np.dstack([to8(srgb(l)), np.full(l.shape[:2], 255, np.uint8)]) for l in (x, half(x), half(half(x)))]
        save(f"art_{n}.col", "bc7s", levels, [f"gen/art/{f}.png"], x.mean((0, 1)))
    print("art", len(ART), flush=True)


def journal(want):
    """The 36 drawings of the notebook, six by six in the order of SKETCHES in rules/book.blood. White: alpha says how dark the pencil is."""
    out = np.zeros((3072, 3072), np.float32)
    for j, f in enumerate("abcd"):
        for k in range(9):
            x, y = k % 3 * 1365, k // 3 * 1365
            g = rgb(f"journal/{f}.png", (512, 512), (x, y, x + 1365, y + 1365)).astype(np.float32).mean(-1)
            paper = np.percentile(g, 90)
            n = j * 9 + k
            # The grain of the paper goes, and nothing touches the drawing beside it.
            a = np.clip((paper - 7 - g) / (paper - 40), 0, 1) ** .85
            e = np.minimum(np.arange(512), np.arange(511, -1, -1)) / 14
            out[n // 6 * 512:n // 6 * 512 + 512, n % 6 * 512:n % 6 * 512 + 512] = a * np.clip(np.minimum(e[:, None], e[None]), 0, 1)
    levels = [np.dstack([np.full((*l.shape, 3), 255, np.uint8), to8(l)]) for l in (out, half(out[..., None])[..., 0], half(half(out[..., None]))[..., 0])]
    save("art_journal.col", "bc7s", levels, [f"gen/journal/{f}.png" for f in "abcd"])
    print("journal", flush=True)


JOBS = {"models": models, "prints": prints, "fascias": fascias, "boards": boards, "fronts": fronts, "art": art, "journal": journal}

if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    jobs = [a for a in sys.argv[1:] if a in JOBS]
    want = {a for a in sys.argv[1:] if a not in JOBS}
    for j in jobs or JOBS:
        JOBS[j](want)
