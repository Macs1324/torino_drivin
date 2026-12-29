#!/usr/bin/env python3
"""faces.py [gneiss|porphyry|wear|street|fall|markings]: what shaders/material lays and weathers stone by stone, written to build/mat/tex.

`face_gneiss` and `face_porphyry` are stone without joints: patches cut from inside the scanned slabs, sewn into one tile.
`wear` holds masks for every surface: r cracks, g drops and spots, b runs of water down a wall, a clouds of dirt.
`street` maps the city from its north-west corner, 3840 x 3840 m: r distance to the middle of a lane over 4 m, g the way
the nearest street runs in 32 steps of half a turn, so that courses of stone lie across it.
`fall` is a map of the same square: r how thick leaves fall, from the crowns, and at 1 round
each trunk, g where a toret's bowl runs over.
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import texlib
from texlib import *
from derive import fbm
import draw
from PIL import ImageFilter

texlib.OUT = draw.OUT = os.path.join(ROOT, "build/mat/tex")


def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def even(x, sigma):
    """Takes the wide light and dark out of a patch and keeps its veins."""
    y = lum(x)
    pad = np.pad(y, 64, "reflect")
    return x * (y.mean() / np.maximum(blur(pad, sigma)[64:-64, 64:-64], 1e-3))[..., None] ** .8


def sew(patches, n, seed, turns, rounds):
    """Lays patches (h, w, channels) over a wrapping tile with soft ragged edges."""
    r = np.random.default_rng(seed)
    out, have = np.zeros((n, n, patches[0].shape[2]), np.float32), np.zeros((n, n), np.float32)
    rag = fbm(n, 32, seed, 5)
    # Two rounds over a jittered grid, so that no place stays bare.
    side = min(patches[0].shape[:2]) * .42
    k = int(np.ceil(n / side))
    spots = [(int((i + r.random()) * n / k), int((j + r.random()) * n / k)) for i in range(k) for j in range(k)] * rounds
    r.shuffle(spots)
    for y0, x0 in spots:
        p = patches[r.integers(len(patches))]
        if r.random() < .5:
            p = p[::-1, ::-1].copy()
            p[..., 3:5] *= -1
        if turns and r.random() < .5:
            p = np.swapaxes(p, 0, 1).copy()
            nx = p[..., 3].copy()
            p[..., 3], p[..., 4] = -p[..., 4], -nx
        h, w = p.shape[:2]
        ys, xs = (np.arange(h) + y0) % n, (np.arange(w) + x0) % n
        dy, dx = np.minimum(np.arange(h) + 1, h - np.arange(h))[:, None], np.minimum(np.arange(w) + 1, w - np.arange(w))[None]
        edge = np.minimum(dy, dx) / (min(h, w) * .32)
        a = np.clip(edge * 1.8 - rag[np.ix_(ys, xs)] * .8, 0, 1).astype(np.float32)
        a = a * a * (3 - 2 * a)
        at = np.ix_(ys, xs)
        out[at] = out[at] * (1 - a[..., None]) + p * a[..., None]
        have[at] = have[at] * (1 - a) + a
    assert have.min() > .05, f"holes: {have.min()}"
    return out / have[..., None]


def write(name, t, mean, rough, metal=0.0, files=()):
    x = recolour(t[..., :3], hexlin(mean), 1, 1, .85)
    save(f"{name}.col", "bc7s", colour_mips(x), files, x.mean((0, 1)))
    arm = np.dstack([np.ones(t.shape[:2]), np.clip(t[..., 6] * rough / t[..., 6].mean(), .05, 1), np.full(t.shape[:2], metal)]).astype(np.float32)
    ns, arms = normal_arm_mips(t[..., 3:6], arm)
    save(f"{name}.nrm", "bc5", ns, files)
    save(f"{name}.arm", "bc7", arms, files)
    print(name, x.shape[:2], flush=True)


def gneiss():
    patches, files = [], []
    for src, shift, cracked in (("acg:PavingStones126B", 0, {(0, 4), (3, 4), (4, 5), (7, 2), (9, 1)}), ("acg:PavingStones128", .5, set())):
        s = Source(src)
        c, n, a = s.colour((4096, 4096)), s.normal((4096, 4096)), s.arm((4096, 4096))
        files += s.files
        for row in range(12):
            for col in range(6):
                if (row, col) in cracked: continue
                x0 = (col + shift * (row % 2)) * 4096 / 6
                if x0 + 4096 / 6 > 4097: continue
                sl = (slice(int(row * 4096 / 12) + 22, int((row + 1) * 4096 / 12) - 22), slice(int(x0) + 26, int(x0 + 4096 / 6) - 26))
                x = recolour(even(c[sl], 40), None, .55, 1.0)
                x = x * (.4 / lum(x).mean())
                patches.append(np.dstack([x, n[sl], a[sl][..., 1]]).astype(np.float32))
        del c, n, a
    write("face_gneiss", sew(patches, 2048, 3, False, 2), "8f8e88", .62, files=files)


def porphyry():
    """The setts of a scan, all turned grey: colour comes from the shader, one tone a stone."""
    s = Source("acg:PavingStones070")
    c, n, a, h = s.colour((2048, 2048)), s.normal((2048, 2048)), s.arm((2048, 2048)), s.gray("hgt", (2048, 2048))
    patches, r = [], np.random.default_rng(5)
    good = blur((h > np.percentile(h, 45)).astype(np.float32), 3)
    while len(patches) < 90:
        y, x = r.integers(2048 - 100, size=2)
        sl = (slice(y, y + 100), slice(x, x + 100))
        if good[sl].min() < .9: continue
        p = recolour(even(c[sl], 22), None, .25, 1.0)
        nn = n[sl].copy(); nn[..., :2] -= nn[..., :2].mean((0, 1))
        patches.append(np.dstack([p * (.4 / lum(p).mean()), nn, a[sl][..., 1]]).astype(np.float32))
    t = sew(patches, 1024, 9, True, 4)
    # Pale crystals the size of rice, as in the stone from Trentino.
    g = Source("acg:Granite005A"); q = lum(g.colour((1024, 1024)))
    t[..., :3] *= np.clip(1 + 1.1 * (q / blur(q, 6) - 1), .6, 1.7)[..., None]
    write("face_porphyry", t, "8f8e8c", .7, files=s.files + g.files)


def cells(n, count, seed, bend):
    """Distance to the border between the cells of random points, in tiles, wrapping."""
    r = np.random.default_rng(seed)
    p = r.random((count, 2)).astype(np.float32)
    p = np.concatenate([p + (i, j) for i in (-1, 0, 1) for j in (-1, 0, 1)]).astype(np.float32)
    p = p[((p > -.35) & (p < 1.35)).all(1)]
    g = (np.arange(n, dtype=np.float32) + .5) / n
    x, y = np.meshgrid(g, g)
    x, y = x + (fbm(n, 6, seed + 1, 7, .6) - .5) * bend, y + (fbm(n, 6, seed + 2, 7, .6) - .5) * bend
    out = np.zeros((n, n), np.float32)
    for i in range(0, n, 32):
        d = np.sqrt((x[i:i + 32, :, None] - p[:, 0]) ** 2 + (y[i:i + 32, :, None] - p[:, 1]) ** 2)
        q = np.partition(d, 1, -1)[..., :2]
        out[i:i + 32] = np.abs(q[..., 1] - q[..., 0])
    return out


def wear():
    n = 2048
    r = np.random.default_rng(23)
    where = fbm(n, 5, 61, 5)
    big, small = cells(n, 14, 5, .16), cells(n, 120, 8, .07)
    crack = np.maximum((1 - step(big, .0006, .0030)) * step(where, .30, .45), .8 * (1 - step(small, .0004, .0024)) * step(where, .58, .72))
    spots = np.zeros((n, n), np.float32)
    for _ in range(2600):
        rad = min(2.2 * r.random() ** -.62, 46)
        k = int(rad * 1.6) + 2
        y0, x0 = r.integers(n, size=2)
        yy, xx = np.mgrid[-k:k + 1, -k:k + 1].astype(np.float32)
        d = np.hypot(yy * r.uniform(.8, 1.25), xx) / rad
        ys, xs = (np.arange(2 * k + 1) + y0) % n, (np.arange(2 * k + 1) + x0) % n
        spots[np.ix_(ys, xs)] = np.maximum(spots[np.ix_(ys, xs)], (1 - step(d, .55, 1.15)) * r.uniform(.35, 1))
    spots *= .72 + .28 * fbm(n, 64, 71, 4)
    runs = fbm(n, 128, 81, 4, .7, stretch=32) * .55 + fbm(n, 24, 82, 6, .62, stretch=8) * .45
    runs = step(runs, .35, .78)
    cloud = fbm(n, 4, 91, 9, .62)
    q = np.dstack([crack, spots, runs, step(cloud, .18, .82)]).astype(np.float32)
    save("wear.msk", "bc7", [to8(l) for l in chain(q)], [])
    print("wear", flush=True)


STEP, FIRST = 5.625, 27.3   # degrees; most of the centre lies on the Roman grid


def street():
    b = open(os.path.join(ROOT, "data/cooked/torino.world"), "rb").read()
    count, table = struct.unpack_from("<I", b, 12)[0], struct.unpack_from("<Q", b, 16)[0]
    part = {}
    for i in range(count):
        kind, size, n, at = struct.unpack_from("<IIQQ", b, table + i * 32)
        part[kind] = (size, n, at)
    size, n, at = part[13]
    lanes = np.frombuffer(b, np.uint8, size * n, at).reshape(n, size)
    pts = np.frombuffer(b, "<f4", part[14][1] * 4, part[14][2]).reshape(-1, 4)[:, [0, 2]]
    place, way, main = [], [], []
    for r in lanes:
        first, m = struct.unpack_from("<II", r.tobytes(), 0)
        # Only straight streets say how the stones lie; bends and ways across a crossing follow them.
        line = pts[first:first + m]
        link = struct.unpack_from("<H", r.tobytes(), 38)[0] & 1 or np.hypot(*(line[-1] - line[0])) < max(30, .995 * np.hypot(*np.diff(line, axis=0).T).sum())
        for a, c in zip(pts[first:first + m - 1], pts[first + 1:first + m]):
            k = max(1, int(np.hypot(*(c - a)) / .25))
            place.append(a + (c - a) * (np.arange(k)[:, None] + .5) / k)
            way.append(np.full(k, np.degrees(np.arctan2(c[1] - a[1], c[0] - a[0])) % 180))
            main.append(np.full(k, not link))
    place, way, main = np.concatenate(place), np.concatenate(way), np.concatenate(main)
    lane, side = place - (-1728, -1152), np.array([3840, 3840])
    # Distances up to 4 m: every point of a lane tells the texels around it.
    n, cell = 4096, side / 4096
    far, at = np.full(n * n, 4, np.float32), np.floor(lane / cell).astype(int)
    for dy in range(-7, 8):
        for dx in range(-6, 7):
            t = at + (dx, dy)
            ok = ((t >= 0) & (t < n)).all(1)
            np.minimum.at(far, t[ok, 1] * n + t[ok, 0], np.hypot(*((t[ok] + .5) * cell - lane[ok]).T).astype(np.float32))
    far = far.reshape(n, n)
    # The nearest street by jump flooding.
    n, cell = 1024, side / 1024
    lane, way = lane[main], way[main]
    at = np.clip(np.floor(lane / cell).astype(int), 0, n - 1)
    best = np.full((n, n), -1)
    best[at[:, 1], at[:, 0]] = np.arange(len(lane))
    mid = np.stack(np.meshgrid((np.arange(n) + .5) * cell[0], (np.arange(n) + .5) * cell[1]), -1)
    dist = np.where(best < 0, 1e9, np.hypot(*(mid - lane[best]).transpose(2, 0, 1)))
    for jump in (512, 256, 128, 64, 32, 16, 8, 4, 2, 1, 1):
        for dy in (-jump, 0, jump):
            for dx in (-jump, 0, jump):
                pad = np.full((n, n), -1)
                pad[max(0, dy):n + min(0, dy), max(0, dx):n + min(0, dx)] = best[max(0, -dy):n + min(0, -dy), max(0, -dx):n + min(0, -dx)]
                d = np.where(pad < 0, 1e9, np.hypot(*(mid - lane[pad]).transpose(2, 0, 1)))
                best, dist = np.where(d < dist, pad, best), np.minimum(d, dist)
    turn = (np.round((way[best] - FIRST) / STEP) % 32).astype(np.uint8)
    turn = np.asarray(Image.fromarray(turn).filter(ImageFilter.ModeFilter(15))).repeat(4, 0).repeat(4, 1)
    q = np.dstack([np.minimum(far / 4, 1), turn / 31.875, np.zeros_like(far)]).astype(np.float32)
    save("street.msk", "bc5", [to8(l) for l in chain(q)], [])
    print("street", np.bincount(turn.ravel(), minlength=32).argsort()[::-1][:6], flush=True)


def fall():
    def rows(name, part):
        b = open(os.path.join(ROOT, "data/cooked", name), "rb").read()
        for i in range(struct.unpack_from("<I", b, 12)[0]):
            kind, size, n, at = struct.unpack_from("<IIQQ", b, struct.unpack_from("<Q", b, 16)[0] + i * 32)
            if kind == part: return np.frombuffer(b, "<f4", size * n // 4, at).reshape(n, size // 4)
    trees, things = rows("torino.world", 9), rows("torino_osm.world", 40)
    n, cell = 4096, 3840 / 4096
    out, wet = np.zeros((2, n, n), np.float32)
    for x, _, z, high, wide in trees[:, :5]:
        r = max(wide * .5, 1.5) * 1.5
        px, pz = (x + 1728) / cell - .5, (z + 1152) / cell - .5
        k = int(r / cell) + 2
        i0, j0 = int(px) - k, int(pz) - k
        if i0 < 0 or j0 < 0 or i0 + 2 * k + 2 > n or j0 + 2 * k + 2 > n: continue
        g = np.hypot(np.arange(i0, i0 + 2 * k + 2) - px, (np.arange(j0, j0 + 2 * k + 2) - pz)[:, None]) * cell
        p = out[j0:j0 + 2 * k + 2, i0:i0 + 2 * k + 2]
        # Crowns that meet add up, but only a trunk makes a heap.
        p[:] = np.maximum(np.minimum(p + .34 * np.clip(1 - (g / r) ** 2, 0, 1), np.maximum(p, .55)), np.clip(1.25 - g / 1.6, 0, 1))
    for p in things[(things[:, 5].view(np.uint32) & 0xffff) == 66]:
        px, pz = (p[0] - np.sin(p[3]) * .4 + 1728) / cell - .5, (p[2] - np.cos(p[3]) * .4 + 1152) / cell - .5
        j, i = np.mgrid[int(pz) - 3:int(pz) + 5, int(px) - 3:int(px) + 5]
        wet[j, i] = np.maximum(wet[j, i], np.clip(1.25 - np.hypot(i - px, j - pz) * cell / 1.7, 0, 1))
    save("fall.msk", "bc5", [to8(l) for l in chain(np.dstack([out, wet, np.zeros_like(out)]))], [])
    print("fall", round(float(out.mean()), 4), len(trees), flush=True)


def markings():
    draw.markings()


if __name__ == "__main__":
    os.makedirs(texlib.OUT, exist_ok=True)
    for k in sys.argv[1:] or ["gneiss", "porphyry", "wear", "street", "fall", "markings"]: globals()[k]()
