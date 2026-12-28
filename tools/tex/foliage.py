#!/usr/bin/env python3
"""foliage.py [NAME ...]: crown atlases for cook/mesh/tree.blood, written to build/land/tex.

Each atlas is two by two cells. Cells 0 and 1 are twigs for a card of 1 m, cell 2 a clump for 2.4 m, cell 3 a clump
for 5 m. A leaf has its true size in every cell, so coarse levels of a tree do not grow giant leaves.
Leaves deep in a clump are darker and the clump's normals are domed, which gives a flat card volume.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import texlib
from texlib import *
from derive import cut
from draw import bleed

texlib.OUT = os.path.join(ROOT, "build/land/tex")
N, C = 2048, 1024
METRES = (1.0, 1.0, 2.4, 5.0)
# name: source, leaf length in metres, leaves on a twig, mean colour, stem end of the scan (u, v), leaflets, spread of twigs
KINDS = {
    "crown_plane": ("acg:LeafSet010", .17, 40, "55702f", (.5, .98), 1),
    "crown_lime": ("acg:LeafSet023", .10, 80, "4b692c", (.02, .5), 1),
    "crown_elm": ("acg:LeafSet014", .085, 95, "4f6b31", (.5, .98), 1),
    "crown_chestnut": ("acg:LeafSet005", .17, 22, "3f5b27", (.5, .98), 5),
    "crown_needle": (None, .11, 0, "2c4226", (.5, .98), 1)}


def shrink(leaf, k):
    s = max(1, int(1 / k))
    h, w = leaf.shape[:2]
    return leaf[:h // s * s, :w // s * s].reshape(h // s, s, w // s, s, -1).mean((1, 3)) if s > 1 else leaf


class Card:
    """Channels: linear rgb, alpha, normal xyz, light passed. Depth decides what is in front."""

    def __init__(self):
        self.px = np.zeros((C, C, 8), np.float32)
        self.px[..., 6] = 1
        self.z = np.full((C, C), -9, np.float32)

    def leaf(self, img, cx, cy, ang, size, z, stem, tint, tip=(0, 0)):
        h, w = img.shape[:2]
        k = size / max(h, w)
        q_ = shrink(img, k)
        s = h / q_.shape[0]
        r = int(size * 1.25) + 2
        x0, x1, y0, y1 = max(0, int(cx - r)), min(C, int(cx + r)), max(0, int(cy - r)), min(C, int(cy + r))
        if x0 >= x1 or y0 >= y1: return
        ca, sa = np.cos(ang), np.sin(ang)
        X, Y = np.meshgrid(np.arange(x0, x1) - cx, np.arange(y0, y1) - cy)
        # `tip` tilts the leaf away from the picture plane, which shortens it
        u = (X * ca + Y * sa) / (k * (1 - abs(tip[0]) * .5)) + stem[0] * w
        v = (-X * sa + Y * ca) / (k * (1 - abs(tip[1]) * .5)) + stem[1] * h
        ok = (u >= 1) & (v >= 1) & (u < w - 2) & (v < h - 2)
        q = q_[np.clip(v / s, 0, q_.shape[0] - 1).astype(int), np.clip(u / s, 0, q_.shape[1] - 1).astype(int)]
        m = ok & (q[..., 3] > .5) & (z > self.z[y0:y1, x0:x1])
        q = q[m].copy()
        nx, ny = q[:, 4] + tip[0], q[:, 5] + tip[1]
        q[:, 4], q[:, 5] = nx * ca - ny * sa, nx * sa + ny * ca
        q[:, :3] *= tint
        self.px[y0:y1, x0:x1][m] = q
        self.z[y0:y1, x0:x1][m] = z

    def stick(self, x0, y0, x1, y1, w, z, rgb=(.07, .055, .04)):
        a = int(max(w, 1) + 3)
        bx0, bx1, by0, by1 = int(max(0, min(x0, x1) - a)), int(min(C, max(x0, x1) + a)), int(max(0, min(y0, y1) - a)), int(min(C, max(y0, y1) + a))
        if bx0 >= bx1 or by0 >= by1: return
        Y, X = np.mgrid[by0:by1, bx0:bx1].astype(np.float32)
        X -= x0; Y -= y0
        dx, dy = x1 - x0, y1 - y0
        t = np.clip((X * dx + Y * dy) / (dx * dx + dy * dy + 1e-6), 0, 1)
        m = (np.hypot(X - t * dx, Y - t * dy) < max(w, .8)) & (z > self.z[by0:by1, bx0:bx1])
        self.px[by0:by1, bx0:bx1][m] = np.array([*rgb, 1, 0, 0, 1, 0], np.float32)
        self.z[by0:by1, bx0:bx1][m] = z


def leaves_of(name, src):
    if src is None: return None, []
    s = Source(src)
    L = cut(s, s.size(2048))
    if name == "crown_chestnut": L = [l for l in L if l.shape[0] > 2 * l.shape[1] and l.shape[1] < 500] or L
    if name == "crown_lime": L = [np.ascontiguousarray(l) for l in L]
    return L, s.files


def spray(c, r, L, kind, x, y, a, length, count, z, m2p, shade=1.0):
    """One twig from (x, y) towards `a`, `length` metres long, with `count` leaves."""
    src, size, _, to, stem, fingers = KINDS[kind]
    n, pts = 10, []
    step = length * m2p / n
    for i in range(n):
        nx, ny = x + np.sin(a) * step, y - np.cos(a) * step
        c.stick(x, y, nx, ny, .006 * m2p * (1 - i / 14), z - .02)
        pts.append((nx, ny, a)); x, y = nx, ny; a += r.normal(0, .10)
    turn = np.pi / 2 if stem[0] < .1 else 0
    if L is None:
        # needles stand all around the twig
        for i in range(int(length * 260)):
            px, py, b = pts[min(int(r.random() * n), n - 1)]
            px, py = px + r.normal(0, step * .4), py + r.normal(0, step * .4)
            e = b + r.choice((-1, 1)) * r.uniform(.35, 1.1)
            ln = size * m2p * r.uniform(.5, 1)
            g = shade * r.uniform(.6, 1.5)
            c.stick(px, py, px + np.sin(e) * ln, py - np.cos(e) * ln, .0016 * m2p, z + r.random() * .3, (.035 * g, .07 * g, .028 * g))
        return
    for j in range(count + 1):
        i = n - 1 if j == count else min(int((.12 + .88 * (j + r.random()) / count) * n), n - 1)
        px, py, b = pts[i]
        side = 1 if j % 2 else -1
        e = b + (0 if j == count else side * r.uniform(.5, 1.5))
        stalk = 0 if j == count else size * m2p * r.uniform(.15, .5)
        qx, qy = px + np.sin(e) * stalk, py - np.cos(e) * stalk
        c.stick(px, py, qx, qy, .0015 * m2p, z)
        tint = np.float32(shade * r.uniform(.6, 1.4)) * np.array([r.uniform(.88, 1.16), 1, r.uniform(.8, 1.15)], np.float32)
        lz = z + r.random() * .6
        sz = size * m2p * r.uniform(.65, 1.08)
        for k in range(fingers):
            f = (k - fingers // 2) * .52
            c.leaf(L[r.integers(len(L))], qx, qy, e + f - turn + r.normal(0, .1), sz * (1 - .13 * abs(k - fingers // 2)), lz + k * .002, stem, tint, tuple(r.uniform(-.55, .55, 2)))


def clump(c, r, L, kind, metres):
    """Many twigs in a ragged ball: far ones first and darker, near ones over them."""
    src, size, count, to, stem, fingers = KINDS[kind]
    m2p = C / metres
    per, length = max(6, count // 5), .42
    lobes = [(.5 + np.cos(t) * q, .48 + np.sin(t) * q, r.uniform(.075, .15)) for t, q in ((r.uniform(0, 6.283), .31 * np.sqrt(r.random())) for _ in range(17))] + [(.5, .5, .2)]
    want = int((metres / .23) ** 2 * (1.15 if fingers == 1 else .85))
    if L is None: want = int((metres / .3) ** 2 * 1.2)
    for i in range(want):
        z = i / want
        lx, ly, lr = lobes[r.integers(len(lobes))]
        t, q = r.uniform(0, 2 * np.pi), np.sqrt(r.random()) * lr
        x, y = (lx + np.cos(t) * q) * C, (ly + np.sin(t) * q) * C
        out = np.arctan2(x - C * .5, C * .75 - y)
        ln = length * r.uniform(.5, 1)
        reach = min(x, C - x, y, C - y) / m2p
        spray(c, r, L, kind, x, y, out + r.normal(0, .7), min(ln, max(reach - size, .05)), per, z * 3, m2p, .2 + 1.0 * z ** 1.5)


def bake(name):
    src, size, count, to, stem, fingers = KINDS[name]
    L, files = leaves_of(name, src)
    r = np.random.default_rng(len(name) * 7 + 1)
    px, dep = np.zeros((N, N, 8), np.float32), np.zeros((N, N), np.float32)
    for cell in range(4):
        c, m2p = Card(), C / METRES[cell]
        if cell < 2:
            # a leading twig and side twigs that fill the card
            spray(c, r, L, name, C / 2, C * .99, r.uniform(-.1, .1), .74, count // 3, 2, m2p)
            for j in range(9):
                side = 1 if j % 2 else -1
                y = C * (.9 - .075 * j)
                ln = (.40 - .024 * j) * r.uniform(.75, 1)
                c.stick(C / 2, y + .03 * C, C / 2 + side * .03 * C, y, .004 * m2p, 0)
                spray(c, r, L, name, C / 2 + side * .02 * C, y, side * r.uniform(.6, 1.05), ln, max(4, count // 8), r.uniform(0, 1.6), m2p, r.uniform(.8, 1.05))
        else:
            clump(c, r, L, name, METRES[cell])
        # the clump swells towards the eye
        Y, X = np.mgrid[0:C, 0:C].astype(np.float32) / C - .5
        k = .5 if cell < 2 else .6
        c.px[..., 4] += X * 2 * k; c.px[..., 5] -= Y * 2 * k
        oy, ox = cell // 2 * C, cell % 2 * C
        px[oy:oy + C, ox:ox + C] = c.px
        dep[oy:oy + C, ox:ox + C] = np.clip(c.z / 3, 0, 1)
        print(name, "cell", cell, "covered %.2f" % (c.px[..., 3] > .5).mean(), flush=True)
    a, x = px[..., 3], px[..., :3].copy()
    leaf = (a > .5) & ((px[..., 7] > .01) | (src is None))
    y = lum(x)[..., None]
    x = np.clip(y + (x - y) * .85, 0, 1)
    x[leaf] = np.clip(x[leaf] * hexlin(to) / np.maximum(x[leaf].mean(0), 1e-4), 0, 1)
    alpha = np.clip(blur(a, .7), 0, 1)
    bleed(x, (a > .5).astype(np.float32))
    files = files or ["tools/tex/foliage.py"]
    save(f"{name}.col", "bc7s", colour_mips(x, alpha, .5), files, (1, 1, 1))
    arm = np.dstack([.5 + .5 * dep, np.full(a.shape, .5, np.float32), px[..., 7]]).astype(np.float32)
    ns, arms = normal_arm_mips(px[..., 4:7], arm)
    save(f"{name}.nrm", "bc5", ns, files)
    save(f"{name}.arm", "bc7", arms, files)


def turf():
    """Four tufts of short grass, 30 cm wide, for `turf` in cook/mesh/bank.blood."""
    r = np.random.default_rng(8)
    px = np.zeros((N // 2, N // 2, 8), np.float32); px[..., 6] = 1
    global C
    C, keep = N // 4, C
    for cell in range(4):
        c = Card()
        for i in range(58):
            x, h, lean = r.uniform(.04, .96) * C, C * r.uniform(.35, .97) ** 1.3, r.normal(0, .16) * C
            g, dry = r.uniform(.6, 1.35), r.random() < .14
            rgb = np.array([.34, .28, .12] if dry else [.13, .19, .05]) * g
            for k in range(6):
                t, u = k / 6, (k + 1) / 6
                c.stick(x + lean * t * t, C - h * t, x + lean * u * u, C - h * u, C * .0075 * (1.15 - u), i / 58, tuple(rgb * (.45 + .75 * t)))
        oy, ox = cell // 2 * C, cell % 2 * C
        px[oy:oy + C, ox:ox + C] = c.px
    C = keep
    a, x = px[..., 3], px[..., :3].copy()
    bleed(x, (a > .5).astype(np.float32))
    files = ["tools/tex/foliage.py"]
    save("turf.col", "bc7s", colour_mips(x, np.clip(blur(a, .7), 0, 1), .5), files, (1, 1, 1))
    ns, arms = normal_arm_mips(px[..., 4:7], np.dstack([np.ones_like(a), np.full(a.shape, .8, np.float32), np.zeros_like(a)]).astype(np.float32))
    save("turf.nrm", "bc5", ns, files)
    save("turf.arm", "bc7", arms, files)
    print("turf covered %.2f" % (a > .5).mean(), flush=True)


def canopy():
    """Ten metres of a wood's roof, tiling, for lumps of whole crowns seen from far."""
    L, files = leaves_of("crown_elm", KINDS["crown_elm"][0])
    r = np.random.default_rng(5)
    c, m2p = Card(), C / 10
    want = 3400
    for i in range(want):
        z = i / want
        x, y, a = r.random() * C, r.random() * C, r.uniform(0, 6.28)
        state = r.bit_generator.state
        m = .6 * m2p
        for dx in (0, C if x < m else -C if x > C - m else None):
            for dy in (0, C if y < m else -C if y > C - m else None):
                if dx is None or dy is None: continue
                r.bit_generator.state = state
                spray(c, r, L, "crown_elm", x + dx, y + dy, a, .5, 16, z * 3, m2p, .3 + .9 * z)
    a, x = c.px[..., 3], c.px[..., :3].copy()
    bleed(x, (a > .5).astype(np.float32))
    y = lum(x)[..., None]
    x = np.clip(y + (x - y) * .8, 0, 1)
    save("canopy.col", "bc7s", colour_mips(x), files, x.mean((0, 1)))
    n = c.px[..., 4:7] * np.float32([1.6, 1.6, 1])
    ns, arms = normal_arm_mips(n, np.dstack([.4 + .6 * np.clip(c.z / 3, 0, 1), np.full(a.shape, .6, np.float32), np.full(a.shape, .5, np.float32)]).astype(np.float32))
    save("canopy.nrm", "bc5", ns, files)
    save("canopy.arm", "bc7", arms, files)
    print("canopy covered %.2f" % (a > .5).mean(), flush=True)


if __name__ == "__main__":
    for n in sys.argv[1:] or [*KINDS, "canopy", "turf"]:
        if n in ("canopy", "turf"): globals()[n]()
        else: bake(n)
