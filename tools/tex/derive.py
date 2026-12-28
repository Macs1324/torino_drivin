#!/usr/bin/env python3
"""derive.py [masks|decals|leaves]: weathering masks, scanned decals and foliage cards."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from draw import bleed


def fbm(n, cells, seed, octaves=5, gain=0.55, stretch=1):
    """Tiling gradient-free noise in 0..1: random spectra summed as wrapped, blurred grids."""
    r = np.random.default_rng(seed)
    out, amp = np.zeros((n, n), np.float32), 1.0
    for _ in range(octaves):
        cy = max(1, int(cells / stretch))
        g = r.random((cy, cells)).astype(np.float32)
        g = np.pad(g, 3, "wrap")
        k = Image.fromarray(g, "F").resize(((cells + 6) * max(1, n // cells), (cy + 6) * max(1, n // cy)), Image.BICUBIC)
        a = np.asarray(k)[3 * (n // cy):3 * (n // cy) + n, 3 * (n // cells):3 * (n // cells) + n]
        if a.shape != (n, n):
            break
        out += a * amp
        amp *= gain
        cells *= 2
    out -= out.min()
    return out / out.max()


def mask(name, x, sources=()):
    save(f"{name}.msk", "bc4", [to8(l) for l in chain(x.astype(np.float32))], sources)


def masks():
    n = 1024
    v = np.linspace(0, 1, n, dtype=np.float32)[:, None]
    # rain streaks: v = 0 at the ledge they start from, fading over the tile height (4 m)
    r = np.random.default_rng(7)
    cols = np.convolve(np.pad(r.random(n) ** 3, 16, "wrap"), np.hanning(9) / np.hanning(9).sum(), "same")[16:-16]
    wide = fbm(n, 8, 11)[0]
    length = np.clip(0.15 + 0.85 * wide * (0.5 + cols * 1.6), 0.05, 1)
    s = np.clip(1 - v / length[None], 0, 1) ** 0.7 * np.clip(cols * 2.2, 0.1, 1)[None]
    s = s * (0.65 + 0.35 * fbm(n, 64, 13, 4, stretch=8))
    mask("streaks", np.clip(blur(s, 1.2) * 1.25, 0, 1))
    # blotchy age for whole walls
    g = fbm(n, 4, 21, 8, 0.62)
    mask("grime", np.clip((g - 0.25) * 1.6, 0, 1))
    # damp and salt line at the foot of a wall: v = 1 at the ground, tile height 1.5 m
    edge = 0.45 + 0.3 * fbm(n, 8, 31)[0][None] + 0.12 * fbm(n, 32, 32)[0][None]
    damp = np.clip((v - (1 - edge)) * 5, 0, 1) * (0.55 + 0.45 * fbm(n, 16, 33))
    salt = np.exp(-((v - (1 - edge)) * 26) ** 2)
    mask("damp", np.clip(damp, 0, 1))
    mask("salt", np.clip(salt * (0.4 + 0.8 * fbm(n, 32, 34)), 0, 1))
    # puddles: soft low spots, compare with the puddle level
    mask("puddles", fbm(n, 4, 41, 4, 0.45))
    # breakup for blending two ground sets
    mask("blend", np.clip((fbm(n, 8, 51, 7, 0.6) - 0.5) * 2.5 + 0.5, 0, 1))
    for name, z, what in (("leaks", "acg:Leaking003", "opacity"), ("dust", "acg:SurfaceImperfections012", "col"), ("scratches", "acg:SurfaceImperfections013", "col"), ("smudges", "acg:Fingerprints009", "opacity")):
        s = Source(z)
        w, h = s.size(1024)
        x = s.gray(what, (w, h))
        lo, hi = np.percentile(x, (1, 99.5))
        mask(name, np.clip((x - lo) / max(hi - lo, 1e-3), 0, 1), s.files)


DECALS = {"manhole": ("acg:ManholeCover003", 1024, 1.0, None), "drain": ("acg:Grate001", 1024, 1.0, None), "asphalt_damage": ("acg:AsphaltDamageSet001", 2048, 0.6, "5a5957"),
          "gum": ("acg:ChewingGum001", 1024, 1.0, None), "tyre_tracks": ("acg:TireTracks001", 2048, 0.3, "2a2928"), "tactile": ("acg:TactilePaving001", 1024, 0.5, "a39a84"),
          "kerb_edge": ("acg:PavingEdge002", 2048, 0.4, "8c8b88")}


def decals():
    for name, (src, longest, sat, to) in DECALS.items():
        s = Source(src)
        size = s.size(longest)
        x, a = s.colour(size).copy(), s.gray("opacity", size)
        a = np.ones(size[::-1], np.float32) if a is None else a.copy()
        y = lum(x)[..., None]
        x = np.clip(y + (x - y) * sat, 0, 1)
        if to: x = np.clip(x * hexlin(to) / np.maximum(x[a > .5].mean(0), 1e-4), 0, 1)
        if a.min() < .99: bleed(x, a)
        save(f"{name}.col", "bc7s", colour_mips(x, a), s.files, (1, 1, 1))
        ns, arms = normal_arm_mips(s.normal(size), s.arm(size))
        save(f"{name}.nrm", "bc5", ns, s.files)
        save(f"{name}.arm", "bc7", arms, s.files)
        print(name, size, flush=True)
    s = Source("acg:GraffitiSet001")
    a = s.gray("opacity", (2048, 2048)).copy()
    x = s.colour((2048, 2048)).copy()
    # tags in marker black, maroon and dull blue instead of the source's neon
    inks = [hexlin(h) for h in ("1c1c20", "4a1a1e", "20304e", "24382a")]
    for i in range(16):
        y0, x0 = i // 4 * 512, i % 4 * 512
        x[y0:y0 + 512, x0:x0 + 512] = inks[i * 7 % 4]
    save("graffiti.col", "bc7s", colour_mips(x, a * 0.92), s.files, (1, 1, 1))
    with open(f"{OUT}/graffiti.rects.tsv", "w") as f:
        for i in range(16): f.write(f"tag_{i:02}\t{i % 4 * 512}\t{i // 4 * 512}\t512\t512\t1.2\t1.2\n")


def cut(s, size):
    """The separate leaves of a scan: crops with alpha, normal, stem at the bottom."""
    x, a, n = s.colour(size), s.gray("opacity", size), s.normal(size)
    sc = s.gray("scatter", size)
    small = a[::8, ::8] > .5
    seen, out = np.zeros(small.shape, int), []
    for y in range(small.shape[0]):
        for q in range(small.shape[1]):
            if small[y, q] and not seen[y, q]:
                stack, pts = [(y, q)], []
                seen[y, q] = 1
                while stack:
                    i, j = stack.pop(); pts.append((i, j))
                    for di, dj in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        u, w = i + di, j + dj
                        if 0 <= u < small.shape[0] and 0 <= w < small.shape[1] and small[u, w] and not seen[u, w]: seen[u, w] = 1; stack.append((u, w))
                if len(pts) < 250: continue
                p = np.array(pts); y0, x0 = p.min(0) * 8; y1, x1 = (p.max(0) + 1) * 8
                y0, x0 = max(0, y0 - 6), max(0, x0 - 6)
                sl = (slice(y0, y1 + 6), slice(x0, x1 + 6))
                out.append(np.dstack([x[sl], a[sl], n[sl], (sc[sl] if sc is not None else np.full(a[sl].shape, .6, np.float32))]).astype(np.float32))
    return out


def place(dst, dep, leaf, cx, cy, ang, size, z, stem, tint):
    """Rotates a leaf so its stem end sits at (cx, cy) and paints it if nearer than what is there."""
    h, w = leaf.shape[:2]
    k = size / max(h, w)
    ca, sa = np.cos(ang), np.sin(ang)
    r = int(size * 1.5)
    x0, x1, y0, y1 = max(0, int(cx - r)), min(dst.shape[1], int(cx + r)), max(0, int(cy - r)), min(dst.shape[0], int(cy + r))
    if x0 >= x1 or y0 >= y1: return
    X, Y = np.meshgrid(np.arange(x0, x1) - cx, np.arange(y0, y1) - cy)
    u = (X * ca + Y * sa) / k + stem[0] * w
    v = (-X * sa + Y * ca) / k + stem[1] * h
    ok = (u >= 1) & (v >= 1) & (u < w - 2) & (v < h - 2)
    ui, vi = np.clip(u, 0, w - 2), np.clip(v, 0, h - 2)
    # box filter by sampling a pre-shrunk leaf
    s = max(1, int(1 / k))
    small = leaf[:h // s * s, :w // s * s].reshape(h // s, s, w // s, s, -1).mean((1, 3)) if s > 1 else leaf
    q = small[np.clip(vi / s, 0, small.shape[0] - 1).astype(int), np.clip(ui / s, 0, small.shape[1] - 1).astype(int)]
    m = ok & (q[..., 3] > .5) & (z > dep[y0:y1, x0:x1])
    n = q[..., 4:7].copy()
    nx = n[..., 0] * ca + n[..., 1] * sa; ny = -n[..., 0] * -sa * -1 + n[..., 1] * ca
    nx, ny = n[..., 0] * ca + n[..., 1] * sa, -n[..., 0] * sa + n[..., 1] * ca
    q = q.copy(); q[..., 4], q[..., 5] = nx, ny; q[..., :3] *= tint
    dst[y0:y1, x0:x1][m] = q[m]; dep[y0:y1, x0:x1][m] = z


CARDS = {  # name: source, leaf size as a share of the card, leaves per twig, mean colour, autumn mean, stem end (u, v), palmate
    "leaf_plane": ("acg:LeafSet010", .105, 30, "4a602e", (.5, .98), 0), "leaf_lime": ("acg:LeafSet023", .105, 30, "44602c", (.02, .5), 0),
    "leaf_elm": ("acg:LeafSet014", .09, 34, "46602e", (.5, .98), 0), "leaf_chestnut": ("acg:LeafSet005", .115, 16, "3e5828", (.5, .98), 1),
    "leaf_maple_autumn": ("acg:LeafSet028", .10, 30, "9c7a30", (.02, .5), 0), "leaf_beech_red": ("acg:LeafSet015", .105, 30, "5a3028", (.5, .98), 0)}


def leaves():
    N = 2048
    for ci, (name, (src, size, count, to, stem, palm)) in enumerate(CARDS.items()):
        s = Source(src)
        L = cut(s, s.size(2048))
        if palm: L = [l for l in L if l.shape[0] > 2 * l.shape[1] and l.shape[1] < 500] or L
        r = np.random.default_rng(ci + 3)
        dst, dep = np.zeros((N, N, 8), np.float32), np.full((N, N), -1, np.float32)
        dst[..., 6] = 1
        # four twigs, one a quarter; each grows from the bottom middle of its cell
        for cell in range(4):
            ox, oy, C = cell % 2 * N // 2, cell // 2 * N // 2, N // 2
            sub, sd = dst[oy:oy + C, ox:ox + C], dep[oy:oy + C, ox:ox + C]
            segs, px, py, a = [], C / 2, C * .985, r.uniform(-.12, .12)
            main, step = [], (.93 - 2.1 * size) / 24
            for i in range(24):
                nx, ny = px + np.sin(a) * C * step, py - np.cos(a) * C * step
                segs.append((px, py, nx, ny, C * .006 * (1 - i / 30))); main.append((nx, ny, a)); px, py = nx, ny; a += r.normal(0, .07)
            tips = [(main[-1][0], main[-1][1], a, 3.0)]
            for j in range(count):
                i = int(3 + (j + r.random()) / count * 20); x, y, b = main[min(i, 23)]
                side = 1 if j % 2 else -1
                b2 = b + side * r.uniform(.6, 1.15); ln = C * r.uniform(.08, .30) * (1.15 - i / 30)
                segs.append((x, y, x + np.sin(b2) * ln, y - np.cos(b2) * ln, C * .003)); tips.append((x + np.sin(b2) * ln, y - np.cos(b2) * ln, b2, 1 + r.random()))
                if j % 3 == 0: tips.append((x + np.sin(b2) * ln * .4, y - np.cos(b2) * ln * .4, b2 + r.uniform(-.6, .6), r.random()))
            yy, xx = np.mgrid[0:C, 0:C].astype(np.float32)
            for x0, y0, x1, y1, w in segs:
                bx0, bx1, by0, by1 = int(max(0, min(x0, x1) - 9)), int(min(C, max(x0, x1) + 9)), int(max(0, min(y0, y1) - 9)), int(min(C, max(y0, y1) + 9))
                if bx0 >= bx1 or by0 >= by1: continue
                X, Y = xx[by0:by1, bx0:bx1] - x0, yy[by0:by1, bx0:bx1] - y0
                dx, dy = x1 - x0, y1 - y0; t = np.clip((X * dx + Y * dy) / (dx * dx + dy * dy + 1e-6), 0, 1)
                m = (np.hypot(X - t * dx, Y - t * dy) < max(w, 1.6)) & (sd[by0:by1, bx0:bx1] < 0)
                sub[by0:by1, bx0:bx1][m] = np.array([.06, .045, .03, 1, 0, 0, 1, 0], np.float32); sd[by0:by1, bx0:bx1][m] = 0
            for x, y, b, z in tips:
                sz = size * C * 2 * r.uniform(.75, 1.05)
                tint = np.float32(r.uniform(.8, 1.15)) * np.array([r.uniform(.92, 1.1), 1, r.uniform(.85, 1.1)], np.float32)
                base = np.arctan2(stem[0] - .5, stem[1] - .5) if stem[0] < .1 else 0   # stem at the left: turn it down
                for k in range(7 if palm else 1):
                    f = (k - 3) * .5 if palm else 0
                    place(sub, sd, L[r.integers(len(L))], x, y, b + f + r.normal(0, .08) - (np.pi / 2 if stem[0] < .1 else 0), sz * (1 - .1 * abs(k - 3) if palm else 1), z + k * .01, stem, tint)
        a = dst[..., 3]
        x = dst[..., :3]
        leaf = (a > .5) & (dst[..., 7] > .01)
        y = lum(x)[..., None]
        x = np.clip(y + (x - y) * .8, 0, 1)
        x[leaf] = np.clip(x[leaf] * hexlin(to) / np.maximum(x[leaf].mean(0), 1e-4), 0, 1)
        a = np.clip(blur(a, .8), 0, 1)
        bleed(x, (dst[..., 3] > .5).astype(np.float32))
        save(f"{name}.col", "bc7s", colour_mips(x, a, .5), s.files, (1, 1, 1))
        n = dst[..., 4:7]
        arm = np.dstack([np.clip(.55 + .45 * np.maximum(dep, 0) / 3, 0, 1), np.full(a.shape, .55, np.float32), dst[..., 7]]).astype(np.float32)
        ns, arms = normal_arm_mips(n, arm)
        save(f"{name}.nrm", "bc5", ns, s.files); save(f"{name}.arm", "bc7", arms, s.files)
        print(name, len(L), "leaves", flush=True)


if __name__ == "__main__":
    for n in sys.argv[1:] or ["masks", "decals", "leaves"]:
        globals()[n]()
        print(n, "ok", flush=True)
