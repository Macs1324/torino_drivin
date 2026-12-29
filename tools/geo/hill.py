#!/usr/bin/env python3
"""hill.py [OUT]: the Torino hill and a belt of plain blocks beyond the edge of the city's own mesh, for `cook-mesh land`.

Sources: DTM 10 m of Regione Piemonte (ICE 2009-2011, the coverage of docs/research/geodata.md at another size) and the
topographic database of the Comune di Torino, both open data. Writes `build/land/hill.bin`, a TOWR-style container
with magic THIL: 1 tiles (8 u32: vertices from, count, indices from, count, material, spare), 2 vertices (6 f32: place,
normal), 3 indices (u32), 4 things (12 f32: x, y, z, yaw, width, height, depth, slope along x, slope along z, kind,
seed, spare), and the suburbs beyond of `suburbs.py`: 5 tiles, 6 walls, 7 corners of roofs. It also places the Murazzi, boats and the rail of the bridge on the walls of `data/cooked/shell.bin`.
What no place in the city can see is left out.
"""
import os, sqlite3, struct, subprocess, sys, tempfile, zipfile
import numpy as np
import shapely
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools/geo"))
from container import container
from outline import outline
from suburbs import horizon, suburbs

EAST, NORTH, UP = 396500.0, 4991700.0, 238.0
RAW = f"{ROOT}/data/raw/geo"
# The window in world metres, x then z, and what the city's own mesh covers.
X0, X1, Z0, Z1 = -2240, 7240, -2040, 5640
MESH = outline()[1]
CITY = tuple(int(v) for v in (MESH.bounds[0] - 40, MESH.bounds[2] + 40, MESH.bounds[1] - 40, MESH.bounds[3] + 40))
# West of here the land is flat: only a belt this wide around the city's mesh.
HILLS, BELT = 1000, 450
CELL, TILE = 10, 32
NX, NZ = (X1 - X0) // CELL, (Z1 - Z0) // CELL
GRASS, WOOD, WATER, TOWN = range(4)
# The order of `hill_name` in cook/mesh/hill.blood.
GROVE, LONE, HOUSE, BLOCK, TREE = range(5)
WOOD_H = 19  # the tallest of the three trees of `Placer.hill`
# From here on the order of `bank_name` in cook/mesh/bank.blood.
ARCH, SHUT, BLIND, COPING, ROWING, BARGE, RAIL, LAMP, WEIR, TURF, PLANT, TURF_SMALL, SPAN, PIER, TURF_TINY = range(5, 20)
WATER_Y = -24.72
LAYERS = {"wood": "060101_BOSCO", "green": "060401_AREA_VERDE", "field": "060106_COLTURA_AGRICOLA", "house": "020101_UNITA_VOLUMETRICA",
          "road": "010107_ELEMENTO_STRADALE", "water": "040101_AREA_BAGNATA_DI_CORSO_ACQUA"}


def layers(tmp, wanted, window):
    whole = zipfile.ZipFile(f"{RAW}/DB_Topografico_GPKG_EPSG32632.zip").extract("DB_Topografico_EPSG32632.gpkg", tmp)
    x0, x1, z0, z1 = window
    box = [str(v) for v in (EAST + x0, NORTH - z1, EAST + x1, NORTH - z0)]
    out = {}
    for k in wanted:
        f = f"{tmp}/{k}.gpkg"
        subprocess.run(["ogr2ogr", "-f", "GPKG", f, whole, f"{LAYERS[k]}_ETRF2000", "-nln", "t", "-spat", *box], check=True, stderr=subprocess.DEVNULL)
        c = sqlite3.connect(f)
        cols = [r[1] for r in c.execute("pragma table_info(t)")]
        g = cols[1]
        rows = []
        for r in c.execute(f'select "{g}"{", ALTEZZA_VOLUME, TIPO_DI_PORZIONE" if k == "house" else ""} from t'):
            if r[0] is None or len(r) > 2 and "soffitto" in (r[2] or ""): continue
            head = 8 + (0, 32, 48, 48, 64)[(r[0][3] >> 1) & 7]
            for p in shapely.get_parts(shapely.force_2d(shapely.from_wkb(r[0][head:]))): rows.append((p, r[1] if len(r) > 1 else None))
        out[k] = rows
    return out


def xz(coords):
    a = np.asarray(coords)
    return np.stack([a[:, 0] - EAST, NORTH - a[:, 1]], 1)


def raster(shapes, scale=1):
    im = Image.new("1", (NX * scale, NZ * scale)); d = ImageDraw.Draw(im)
    for p, _ in shapes:
        if p.geom_type != "Polygon": continue
        d.polygon([tuple(q) for q in (xz(p.exterior.coords) - (X0, Z0)) / CELL * scale], fill=1)
        for h in p.interiors: d.polygon([tuple(q) for q in (xz(h.coords) - (X0, Z0)) / CELL * scale], fill=0)
    return np.asarray(im)


def boxes(p, depth=0):
    """The polygon as upright boxes: its own if it fills it well, else those of its two halves."""
    b = shapely.minimum_rotated_rectangle(p)
    if b.geom_type != "Polygon" or p.area < 30: return []
    a = xz(b.exterior.coords)[:4]
    if p.area > .68 * b.area and max(np.hypot(*(a[1] - a[0])), np.hypot(*(a[3] - a[0]))) < 90 or depth == 6: return [(p, a)]
    q = np.asarray(b.exterior.coords)[:4]
    if np.hypot(*(q[1] - q[0])) < np.hypot(*(q[3] - q[0])): q = np.roll(q, -1, 0)
    m, n = (q[0] + q[1]) / 2, (q[2] + q[3]) / 2
    out = []
    for half in ((q[0], m, n, q[3]), (m, q[1], q[2], n)):
        for part in shapely.get_parts(shapely.intersection(p, shapely.Polygon(half))):
            if part.geom_type == "Polygon": out += boxes(part, depth + 1)
    return out


def seen_from_city(h, top):
    """Cells whose tree tops show above the ground between them and any of some places in the city."""
    H, step = h[::4, ::4], CELL * 4
    seen = np.zeros(H.shape, bool)
    zz, xx = np.mgrid[0:H.shape[0], 0:H.shape[1]]
    for ex, ez, up in ((60, 60, 4), (400, 300, 4), (760, 700, 4), (930, 860, 6), (1084, 998, 12), (560, 1000, 4), (300, 1400, 4), (700, 1300, 6), (1200, 700, 5), (1300, 200, 5),
                       (1000, 1250, 45), (1400, 1100, 25), (0, -500, 5), (-600, 800, 5), (1250, 1700, 35), (900, 0, 5)):
        gx, gz = (ex - X0) / step, (ez - Z0) / step
        ey = (top[int(np.clip(gz * 4, 0, NZ - 1)), int(np.clip(gx * 4, 0, NX - 1))] if gx >= 0 else -10) + up
        dx, dz = xx - gx, zz - gz
        far = np.hypot(dx, dz) * step + 1
        want = (H + 16 - ey) / far
        block = np.full(H.shape, -9.0)
        for t in np.linspace(.02, .985, 150):
            i, j = np.rint(gz + dz * t).astype(int), np.rint(gx + dx * t).astype(int)
            ok = (i >= 0) & (j >= 0) & (i < H.shape[0]) & (j < H.shape[1])
            y = np.where(ok, H[np.clip(i, 0, H.shape[0] - 1), np.clip(j, 0, H.shape[1] - 1)], -30)
            block = np.maximum(block, (y - ey) / (far * t))
        seen |= want >= block
    for _ in range(3): seen = seen | np.roll(seen, 1, 0) | np.roll(seen, -1, 0) | np.roll(seen, 1, 1) | np.roll(seen, -1, 1)
    return np.repeat(np.repeat(seen, 4, 0), 4, 1)[:NZ, :NX]


def shell(mats):
    """Triangles of some materials of the city's plain mesh, by material."""
    b = open(f"{ROOT}/data/cooked/shell.bin", "rb").read()
    n, at = struct.unpack_from("<I", b, 12)[0], struct.unpack_from("<Q", b, 16)[0]
    S = {k: (c, o) for k, _, c, o, _ in (struct.unpack_from("<IIQQQ", b, at + i * 32) for i in range(n))}
    tiles = np.frombuffer(b, np.dtype([("mid", "<f4", 3), ("v", "<u4"), ("nv", "<u4"), ("t", "<u4"), ("nt", "<u4"), ("pad", "<u4")]), *S[1])
    V = np.frombuffer(b, np.dtype([("p", "<i2", 4), ("n", "<i2", 2), ("uv", "<f4", 2)]), *S[2])["p"][:, :3]
    T = np.frombuffer(b, "<u4", S[3][0] * 4, S[3][1]).reshape(-1, 4)
    out = {m: [] for m in mats}
    for h in tiles:
        q = T[h["t"]:h["t"] + h["nt"]]
        for m in mats: out[m].append(V[h["v"] + q[q[:, 3] >> 24 == m][:, :3]] / 128 + h["mid"])
    return {m: np.concatenate(v) for m, v in out.items()}


def wall_runs(tris):
    """The upright faces as straight runs (a, b, foot, top, out, rim), a to the left seen from outside; `rim` is the upper edge as metres from a and height."""
    seg, high = {}, {}
    for p in tris:
        n = np.cross(p[1] - p[0], p[2] - p[0]); l = np.linalg.norm(n)
        if l < 1e-6 or abs(n[1] / l) > .2: continue
        out = n[[0, 2]] / np.hypot(n[0], n[2])
        u = sorted(set(map(tuple, np.round(p[:, [0, 2]] * 8).astype(int))), key=lambda c: c[0] * out[1] - c[1] * out[0])
        if len(u) != 2: continue
        k = tuple(u); o = seg.get(k, (99.0, -99.0))
        seg[k] = (min(o[0], p[:, 1].min()), max(o[1], p[:, 1].max()), *out)
        for q in p:
            e = (k, tuple(np.round(q[[0, 2]] * 8).astype(int))); high[e] = max(high.get(e, -99.0), q[1])
    start = {}
    for (a, b), v in seg.items(): start.setdefault(a, []).append((b, v))
    ends = {k[1] for k in seg}
    left, runs = set(seg), []
    for first in sorted(seg, key=lambda k: k[0] in ends):
        if first not in left: continue
        a, b = first; v = list(seg[first]); left.discard(first)
        rim = [(a, high[first, a]), (b, high[first, b])]
        while True:
            for c, w in start.get(b, []):
                if (b, c) in left and w[2] * v[2] + w[3] * v[3] > .995 and abs(w[1] - v[1]) < .7: break
            else: break
            left.discard((b, c)); rim += [(b, high[(b, c), b]), (c, high[(b, c), c])]; b = c; v[0], v[1] = min(v[0], w[0]), max(v[1], w[1])
        A, B = np.array(a) / 8, np.array(b) / 8
        runs.append((A, B, v[0], v[1], np.array(v[2:]), np.array([(np.hypot(*(np.array(p) / 8 - A)), y) for p, y in rim])))
    return runs


def banks(r):
    """The Murazzi, the edge of the quays, boats and the rail of the bridge, placed on the city's own walls."""
    m = shell((41, 42, 12))
    steps = m[12].mean(1)
    things, arches, length = [], 0, 0
    def put(p, y, out, sx, sy, kind, lean=(0, 0)): things.append((p[0], y, p[1], float(np.arctan2(out[0], out[1])), sx, sy, 1, *lean, kind, r.integers(1 << 20), 0))
    for a, b, foot, top, out, rim in wall_runs(m[41]):
        long = np.hypot(*(b - a)); mid = (a + b) / 2
        if not (500 < mid[0] < 1000 and 690 < mid[1] < 1300) or out[0] < .3 or long < .5: continue
        d = (b - a) / long
        face = np.array([-d[1], d[0]])
        if face @ out < 0: continue
        def edge(i, n):
            """Height in the middle of piece `i` of `n` and the slope: the street falls, and its wall with it."""
            y0, y1 = (float(np.interp(long * t, rim[:, 0], rim[:, 1])) for t in ((i + .02) / n, (i + .98) / n))
            return (y0 + y1) / 2, (y1 - y0) / (long / n * .96)
        if top - foot > 4.8 and foot > WATER_Y + .6:
            n = max(1, round(long / 5))
            length += long
            for i in range(n):
                q = a + d * long * (i + .5) / n
                door = top - foot > 6.5 and long / n > 3.6
                # No arch opens behind a flight of steps.
                near = np.hypot(steps[:, 0] - (q + face * 1.4)[0], steps[:, 2] - (q + face * 1.4)[1]) < long / n * .5 + .6
                door = door and not (near & (steps[:, 1] > foot + .8)).any()
                k = (ARCH if r.random() < .55 else SHUT) if door else BLIND
                y, g = edge(i, n)
                y0 = foot - .02 - abs(g) * long / n / 2
                put(q + face * .35, y0, face, long / n / 5, max(y - y0, 1) / 8, k, d * g); arches += door
        elif foot < WATER_Y + .3 and .5 < top - WATER_Y < 4.5 and long > 2:
            n = max(1, round(long / 4))
            for i in range(n):
                q = a + d * long * (i + .5) / n
                y, g = edge(i, n)
                put(q, y, face, long / n / 4, 1, COPING, d * g)
                if 850 < q[1] < 1240 and r.random() < .3: put(q + face * (1.5 + r.uniform(0, .4)), WATER_Y, (face[1], -face[0]) if r.random() < .5 else (-face[1], face[0]), 1, 1, ROWING)
            if 900 < mid[1] < 1200 and long > 22 and sum(t[9] == BARGE for t in things) < 3: put(mid + face * 3.1, WATER_Y, (d[0], d[1]), 1, 1, BARGE)
    # Two boats never lie in each other.
    kept = []
    for t in things:
        if t[9] in (ROWING, BARGE) and any(k[9] in (ROWING, BARGE) and np.hypot(t[0] - k[0], t[2] - k[2]) < (12.5 if BARGE in (t[9], k[9]) else 6) for k in kept): continue
        kept.append(t)
    # The bridge: its edges in its own axes, from the topmost faces of the stone.
    c, u = np.array([950.0, 874.0]), np.array([22.0, 21.0]) / np.hypot(22, 21)
    w = np.array([-u[1], u[0]])
    q = np.stack([(m[42][:, :, [0, 2]] - c) @ u, m[42][:, :, 1], (m[42][:, :, [0, 2]] - c) @ w], -1)
    q = q[(np.abs(q[:, :, 0]).max(1) < 100) & (np.abs(q[:, :, 2]).max(1) < 14)]
    n = np.cross(q[:, 1] - q[:, 0], q[:, 2] - q[:, 0]); top = q[n[:, 1] > .9 * np.linalg.norm(n, axis=1)].reshape(-1, 3)
    for side in (-1, 1):
        e = top[(top[:, 2] < -7) if side < 0 else (top[:, 2] > 1.5)]
        edge = np.polyfit(e[:, 0], e[:, 2], 1)
        # The survey's edge wavers; the stone stands before its outermost point.
        mid = e[np.abs(e[:, 0] - 9) < 70]
        front = edge + (0, side * (side * (mid[:, 2] - np.polyval(edge, mid[:, 0]))).max())
        # Five arches of stone; the city's vaults run from -67.6 to 86 m.
        deck = np.polyfit(e[:, 0], e[:, 1], 1)
        for i in range(-1, 10):
            x = -67.6 + 15.36 * (i + 1)
            kept.append((*(p := c + u * x + w * np.polyval(front, x))[:1], float(np.polyval(deck, x)), p[1], float(np.arctan2(*(w * side))), 1, 1, 1, 0, 0, SPAN if i % 2 == 0 else PIER, 0, 0))
        for i in range(56):
            x = -65 + 2.5 * (i + .5)
            z = np.polyval(edge, x) - side * .16
            near = e[np.abs(e[:, 0] - x) < 9]
            y = float(np.median(near[:, 1])) if len(near) else -14.6
            kept.append((*(p := c + u * x + w * z)[:1], y, p[1], float(np.arctan2(*(w * side))), 1, 1, 1, 0, 0, RAIL, 0, 0))
    print(f"{arches} arches on {length:.0f} m of wall, {sum(t[9] == ROWING for t in kept)} boats, {sum(t[9] == BARGE for t in kept)} barges")
    return kept


def view_line(x, z):
    """How high a tree may stand before it hides the city from the terrace of the Cappuccini: `view_line` of cook/city/check.blood."""
    dx, dz = x - 946, 1277 - z
    d, heading = np.hypot(dx, dz), np.degrees(np.arctan2(dx, dz))
    return 1e9 if dz < 0 or d > 420 or not -62 <= heading <= 8 else 44.6 - .115 * d


def lawns(r):
    """Turf on the city's grass in squares of 4, 2 and 1 m, trees on its wild slopes beyond the river, plants at the water's edge."""
    m = shell((6, 7, 8, 9, 3))
    x0, z0, s = CITY[0], CITY[2], 4
    w, h = (CITY[1] - x0) * s, (CITY[3] - z0) * s
    tris, ids = [], Image.new("I", (w, h), 0)
    d = ImageDraw.Draw(ids)
    for k in (8, 3, 7, 9, 6):
        for t in m[k]:
            n = np.cross(t[1] - t[0], t[2] - t[0])
            if abs(n[1]) < .5 * np.linalg.norm(n) or not np.linalg.norm(n) > 1e-6: continue
            tris.append((k, *t[0], -n[0] / n[1], -n[2] / n[1]))
            d.polygon([((p[0] - x0) * s, (p[2] - z0) * s) for p in t], fill=len(tris))
    ids = np.asarray(ids); T = np.array([(0, 0, 0, 0, 0, 0)] + tris)
    kind = T[ids, 0].astype(np.uint8)
    def height(x, z, i=None):
        i = ids[int((z - z0) * s), int((x - x0) * s)] if i is None else i
        _, a, b, c, gx, gz = T[i]
        return float(b + (x - a) * gx + (z - c) * gz), gx, gz
    out, free = [], kind == 6
    for size, name in ((4, TURF), (2, TURF_SMALL), (1, TURF_TINY)):
        q = size * s
        ok = free[:h // q * q, :w // q * q].reshape(h // q, q, w // q, q).all((1, 3))
        for i, j in zip(*np.nonzero(ok)):
            x, z = x0 + (j + .5) * size, z0 + (i + .5) * size
            y, gx, gz = height(x, z)
            # A square bends no more than its triangles do: leave out those that a slope's edge would lift.
            e = [height(x + a * size * .45, z + b * size * .45)[0] - y - a * size * .45 * gx - b * size * .45 * gz for a in (-1, 1) for b in (-1, 1)]
            if max(map(abs, e)) > .07 * size: continue
            out.append((x, y, z, 0, 1, 1, 1, gx, gz, name, r.integers(1 << 20), 0))
        free = free & ~np.kron(ok, np.ones((q, q), bool)) if free.shape == tuple(np.array(ok.shape) * q) else free & ~np.pad(np.kron(ok, np.ones((q, q), bool)), ((0, h - ok.shape[0] * q), (0, w - ok.shape[1] * q)))
    turf = len(out)
    # The slopes under the Cappuccini and behind the Gran Madre are wooded.
    for x in np.arange(300, CITY[1] - 6, 6.6):
        for z in np.arange(700 if x > 860 else 1850, CITY[3] - 6, 6.6):
            px, pz = x + r.uniform(-2.4, 2.4), z + r.uniform(-2.4, 2.4)
            i = ids[int((pz - z0) * s), int((px - x0) * s)]
            if T[i, 0] not in (3, 6, 7, 8): continue
            y, gx, gz = height(px, pz, i)
            tilt = np.hypot(gx, gz)
            if y < -20 or tilt < (.16 if T[i, 0] in (6, 7) else .3) or r.random() > .9: continue
            # The square before the church stays open.
            if np.hypot(px - 966, pz - 1300) < 30 or np.hypot(px - 941, pz - 1285) < 27: continue
            high, wide = r.uniform(.6, 1.05), r.uniform(.5, .85)
            # The mesh is WOOD_H high.
            k = min((view_line(px, pz) - y) / (WOOD_H * high), 1)
            if k * high < .2: continue
            out.append((px, y - .2, pz, 0, high * k, wide * max(k, .6), 1, 0, 0, TREE, r.integers(1 << 20), 0))
    trees = len(out)
    # Willows and reeds where grass or gravel meets the water.
    wet = kind == 9
    near = np.zeros_like(wet)
    for a in range(-6, 7, 3):
        for b in range(-6, 7, 3): near |= np.roll(np.roll(wet, a, 0), b, 1)
    zz, xx = np.nonzero(near & ((kind == 6) | (kind == 7)))
    for k in r.permutation(len(zz))[:len(zz) // 90]:
        x, z = x0 + (xx[k] + .5) / s, z0 + (zz[k] + .5) / s
        y = height(x, z)[0]
        if y < -20: out.append((x, y - .1, z, 0, (k_ := r.uniform(.3, .95)), k_ * r.uniform(.45, .8), 1, 0, 0, PLANT, r.integers(1 << 20), 0))
    print(f"{turf} squares of turf, {trees - turf} trees on slopes, {len(out) - trees} plants by the water")
    return out


def main(out):
    r = np.random.default_rng(11)
    dtm = np.asarray(Image.open(f"{RAW}/dtm10_wide.tif")).astype(np.float32)
    # Pixel (0, 0) has its middle at E 393705, N 4994395. Heights at the grid's corners.
    def ground(x, z):
        c, w = (np.asarray(x) + EAST - 393705) / 10, (4994395 - (NORTH - np.asarray(z))) / 10
        c, w = np.clip(c, 0, dtm.shape[1] - 1.001), np.clip(w, 0, dtm.shape[0] - 1.001)
        i, j = w.astype(int), c.astype(int); a, b = w - i, c - j
        return (dtm[i, j] * (1 - b) + dtm[i, j + 1] * b) * (1 - a) + (dtm[i + 1, j] * (1 - b) + dtm[i + 1, j + 1] * b) * a - UP
    gz, gx = np.mgrid[0:NZ + 1, 0:NX + 1]
    wx, wz = X0 + gx * CELL, Z0 + gz * CELL
    h = ground(wx, wz)
    with tempfile.TemporaryDirectory() as tmp:
        L = layers(tmp, LAYERS, (X0, X1, Z0, Z1))
        every = layers(tmp, ["house"], (-10000, 10000, -11000, 11000))["house"]
    wood, green, field, water = (raster(L[k]) for k in ("wood", "green", "field", "water"))
    sl = np.hypot(*np.gradient(h))[:-1, :-1] / CELL
    # Beyond the border of the Comune there is no map: woods on what is steep, but for clearings.
    def blobs(n, seed):
        q = np.random.default_rng(seed).random((NZ // n + 3, NX // n + 3)).astype(np.float32)
        return np.asarray(Image.fromarray(q).resize(((NX // n + 3) * n, (NZ // n + 3) * n), Image.BICUBIC))[:NZ, :NX]
    cx, cz = X0 + (np.arange(NX) + .5) * CELL, Z0 + (np.arange(NZ) + .5) * CELL
    CX, CZ = np.meshgrid(cx, cz)
    far_side = np.asarray(Image.fromarray((wood | green | field | water | raster(L["house"])).astype(np.uint8) * 255).resize((NX // 30, NZ // 30), Image.BOX).resize((NX, NZ), Image.BILINEAR)) < 40
    outside = far_side & (CX > 2400)
    # What stands between the trees: nothing grows in houses and on roads.
    solid = np.asarray(Image.fromarray(raster(L["house"], 4).astype(np.uint8) * 255).resize((NX, NZ), Image.BOX)) > 40
    wood = wood | (outside & (sl > .1) & (blobs(24, 3) + .35 * blobs(7, 4) < .85))
    kind = np.where(water, WATER, np.where(wood, WOOD, GRASS))
    in_city = shapely.contains_xy(MESH.buffer(-6), CX, CZ)
    belt = shapely.contains_xy(MESH.buffer(BELT), CX, CZ)
    h[:-1, :-1][water] -= .2
    # Coarse and finely stepped ground, woods as a rough canopy where single crowns are too small to see.
    away = np.hypot(CX - 1100, CZ - 900)
    CANOPY = 2700
    canopy = (kind == WOOD) & (away > CANOPY)
    corner = np.zeros((NZ + 1, NX + 1), bool)
    # A corner rises only when all its cells are wooded, so that the edge of a wood stands as a wall of leaves.
    c4 = np.pad(canopy, 1)
    corner = c4[:-1, :-1] & c4[1:, :-1] & c4[:-1, 1:] & c4[1:, 1:]
    lump = r.random((NZ + 1, NX + 1)) * 6.5 + 9.5 + 3 * np.pad(blobs(9, 8), ((0, 1), (0, 1)), "edge")
    top = h + np.where(corner, lump, 0)
    seen = seen_from_city(h[:-1, :-1], h[:-1, :-1])
    seen = belt | (seen & (CX > HILLS))
    print(f"seen {seen.mean():.2f}, wood {wood.mean():.2f}", flush=True)

    ny = np.gradient(top)
    normal = np.dstack([-ny[1] / CELL, np.ones_like(top), -ny[0] / CELL])
    normal /= np.linalg.norm(normal, axis=-1, keepdims=True)
    tiles, V, I, nv, ni = [], [], [], 0, 0
    draw = seen & ~in_city
    label = np.where(canopy, 3, kind)
    # Around the city streets and yards lie between the houses, not meadows: material 5.
    label[(label == GRASS) & ~green & ~field & (CX < 2300) & (sl < .12)] = 5
    for tz in range(0, NZ, TILE):
        for tx in range(0, NX, TILE):
            z1, x1 = min(tz + TILE, NZ), min(tx + TILE, NX)
            if not draw[tz:z1, tx:x1].any(): continue
            mid = np.hypot(X0 + (tx + 16) * CELL - 1100, Z0 + (tz + 16) * CELL - 900)
            s = 1 if mid < 4200 else 2
            for mat in (0, 1, 2, 3, 5):
                quads = [(i, j) for i in range(tz, z1 - s + 1, s) for j in range(tx, x1 - s + 1, s) if draw[i, j] and label[i, j] == mat]
                if quads:
                    tiles.append(emit(quads, s, mat, wx, wz, top if mat == 3 else h, normal, V, I, nv, ni))
                    nv += tiles[-1][1]; ni += tiles[-1][3]
    things = []

    def slope(x, z): return float(ground(x + 8, z) - ground(x - 8, z)) / 16, float(ground(x, z + 8) - ground(x, z - 8)) / 16

    def cell(x, z):
        i, j = int((z - Z0) // CELL), int((x - X0) // CELL)
        return (i, j) if 0 <= i < NZ and 0 <= j < NX else None
    # Woods near by: patches of 20 m of crowns, leaning with the slope.
    for x in np.arange(X0, X1, 20.0):
        for z in np.arange(Z0, Z1, 20.0):
            q = cell(x + 10, z + 10)
            if q is None or in_city[q] or not seen[q] or away[q] > CANOPY + 100: continue
            if np.hypot(x + 10 - 6535, z + 10 + 968) < 75 or np.hypot(x + 10 - 1801, z + 10 - 1491) < 48: continue
            share = wood[q[0] - 1:q[0] + 1, q[1] - 1:q[1] + 1].mean() if min(q) > 0 else 0
            px, pz = x + 10 + r.uniform(-3, 3), z + 10 + r.uniform(-3, 3)
            sx, sz = slope(px, pz)
            if share > .6:
                k = r.uniform(.85, 1.25)
                things.append((px, float(ground(px, pz)) - .4, pz, 0, k, k * r.uniform(.8, 1.15), k, sx, sz, GROVE, r.integers(1 << 20), 0))
            elif not water[q] and not solid[q] and not (field[q] and sl[q] < .1) and (CX[q] > HILLS or green[q]) and r.random() < (.9 if sl[q] > .1 or share > 0 else .5):
                k = r.uniform(.75, 1.3)
                things.append((px, float(ground(px, pz)) - .3, pz, r.uniform(0, 6.28), k, k * r.uniform(.7, 1.1), k, 0, 0, LONE, r.integers(1 << 20), 0))
    trees = len(things)
    for x in np.arange(X0, X1, 40.0):
        for z in np.arange(Z0, Z1, 40.0):
            q = cell(x + 20, z + 20)
            if q is None or in_city[q] or not seen[q] or away[q] <= CANOPY + 100 or wood[q] or water[q] or solid[q] or sl[q] < .05 or r.random() > .85: continue
            px, pz = x + r.uniform(0, 40), z + r.uniform(0, 40)
            things.append((px, float(ground(px, pz)) - .3, pz, r.uniform(0, 6.28), 1.1, r.uniform(.8, 1.1), 1.1, 0, 0, LONE, r.integers(1 << 20), 0))
    # Woods inside the city's mesh, on the slopes behind the Gran Madre and under the Cappuccini: single trees.
    inner = 0
    for x in np.arange(HILLS, CITY[1], 8.5):
        for z in np.arange(CITY[2], CITY[3], 8.5):
            px, pz = x + r.uniform(-2.6, 2.6), z + r.uniform(-2.6, 2.6)
            q = cell(px, pz)
            if q is None or not in_city[q] or not wood[q]: continue
            if np.hypot(px - 941, pz - 1285) < 27: continue
            y, high, wide = float(ground(px, pz)), r.uniform(.75, 1.15), r.uniform(.7, 1.05)
            k = min((view_line(px, pz) - y) / (WOOD_H * high), 1)
            if k * high < .2: continue
            things.append((px, y - .2, pz, 0, high * k, wide * max(k, .6), 1, 0, 0, TREE, r.integers(1 << 20), 0)); inner += 1
    # Houses: the box around each volume.
    houses = 0
    for whole, tall in L["house"]:
        if whole.geom_type != "Polygon" or whole.area < 45: continue
        try: t = float(tall)
        except (TypeError, ValueError): t = 6.5
        t = min(max(t, 3.0), 60)
        for p, a in boxes(shapely.make_valid(whole)) if whole.is_valid else []:
            c = p.centroid; x, z = c.x - EAST, NORTH - c.y
            q = cell(x, z)
            if q is None or in_city[q] or not seen[q]: continue
            # Superga and the Villa della Regina are models of their own (`landmark.blood`).
            if np.hypot(x - 6535, z + 968) < 75 or np.hypot(x - 1801, z - 1491) < 42: continue
            e, f = a[1] - a[0], a[3] - a[0]
            w, d = np.hypot(*e), np.hypot(*f)
            if w < d: e, w, d = f, d, w
            k = max(p.area / (w * d), .55) ** .5
            lo = min(float(ground(*u)) for u in a)
            things.append((x, lo - .3, z, float(np.arctan2(-e[1], e[0])), w * k, t + .5 + float(ground(x, z)) - lo, d * k, 0, 0, HOUSE if t < 13 and w < 40 else BLOCK, r.integers(1 << 20), 0)); houses += 1
    # Roads as ribbons, 5.6 m wide.
    V2, I2 = [], []
    for p, _ in L["road"]:
        if p.geom_type != "LineString": continue
        p = p.segmentize(9)
        a = xz(p.coords)
        if len(a) < 2: continue
        t = np.gradient(a, axis=0); t /= np.maximum(np.hypot(*t.T), 1e-6)[:, None]
        side = np.stack([-t[:, 1], t[:, 0]], 1) * 2.8
        ok = [(q := cell(*u)) is not None and not in_city[q] and seen[q] and away[q] < CANOPY for u in a]
        base = len(V2)
        for u, v in zip(a, side):
            y = float(max(ground(*(u + v)), ground(*u), ground(*(u - v)))) + .35
            V2 += [(u[0] + v[0], y, u[1] + v[1], 0, 1, 0), (u[0] - v[0], y, u[1] - v[1], 0, 1, 0)]
        for i in range(len(a) - 1):
            if ok[i] and ok[i + 1]: k = base + i * 2; I2 += [k, k + 3, k + 1, k, k + 2, k + 3]
    V2, I2 = np.array(V2, np.float32), np.array(I2, np.uint32)
    # Split into tiles by the first corner of each pair of triangles.
    if len(I2):
        q = I2.reshape(-1, 6)
        where = ((V2[q[:, 0], 0] - X0) // 320).astype(int) * 1000 + ((V2[q[:, 0], 2] - Z0) // 320).astype(int)
        for k in np.unique(where):
            u, inv = np.unique(q[where == k], return_inverse=True)
            tiles.append((nv, len(u), ni, inv.size, 4, 0, 0, 0)); V.append(V2[u]); I.append(inv.reshape(-1).astype(np.uint32)); nv += len(u); ni += inv.size
    weir = (1076 - 4.2 * .711, WATER_Y + .06, 763.5 + 4.2 * .703, float(np.arctan2(.711, -.703)), 1, 1, 1, 0, 0, WEIR, 0, 0)
    things = np.array(things + banks(r) + [weir] + lawns(r), np.float32)
    done = shapely.union(MESH.buffer(-6), shapely.box(HILLS, Z0, X1, Z1)).union(MESH.buffer(BELT)).intersection(shapely.box(X0, Z0, X1, Z1))
    st, sq, sr = suburbs(every, done, ground, lambda x, z: -2700 < x < 7200 and -2650 < z < 5650, horizon(f"{ROOT}/data/cooked/horizon.pak"), EAST, NORTH)
    os.makedirs(os.path.dirname(out), exist_ok=True)
    data = container(b"THIL", 1, [(1, 32, np.array(tiles, "<u4").tobytes()), (2, 24, np.concatenate(V).astype("<f4").tobytes()), (3, 4, np.concatenate(I).astype("<u4").tobytes()), (4, 48, things.astype("<f4").tobytes()),
                                   (5, 16, st.tobytes()), (6, 32, sq.astype("<f4").tobytes()), (7, 16, sr.astype("<f4").tobytes())])
    open(out + ".part", "wb").write(data); os.replace(out + ".part", out)
    print(f"{out}: {len(tiles)} tiles, {ni // 3} triangles, {trees} groves, {inner} trees in the city, {houses} houses, {len(data) >> 20} MiB")


def emit(quads, s, mat, wx, wz, h, normal, V, I, nv, ni):
    q = np.array(quads)
    corners = np.concatenate([q, q + (0, s), q + (s, s), q + (s, 0)])
    u, inv = np.unique(corners, axis=0, return_inverse=True)
    inv = inv.reshape(-1); n = len(q)
    a, b, c, d = inv[:n], inv[n:2 * n], inv[2 * n:3 * n], inv[3 * n:]
    v = np.stack([wx[u[:, 0], u[:, 1]], h[u[:, 0], u[:, 1]], wz[u[:, 0], u[:, 1]], *normal[u[:, 0], u[:, 1]].T], 1)
    V.append(v.astype(np.float32))
    # Counter-clockwise from above, with z to the south.
    I.append(np.stack([a, d, c, a, c, b], 1).reshape(-1).astype(np.uint32))
    return (nv, len(u), ni, 6 * n, mat, 0, 0, 0)


if __name__ == "__main__": main(sys.argv[1] if len(sys.argv) > 1 else f"{ROOT}/build/land/hill.bin")
