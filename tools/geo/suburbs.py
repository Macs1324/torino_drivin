"""suburbs.py: every larger building of the Comune beyond the belt of `hill.py`, as walls and roofs for the views from the Mole and the hill.

The ground under them is the horizon's (`render/atmos/horizon.py`), so the walls reach well below their own ground.
"""
import struct
import numpy as np
import shapely

TILE = 400
# Walls: how the materials of `Placer.suburbs` in cook/mesh/hill.blood count.
HOUSE, FLATS, WORKS = range(3)


def horizon(path):
    """Heights of the polar grid of data/cooked/horizon.pak over the world's origin, as a function of x and z."""
    b = open(path, "rb").read()
    # The table stands at the end, one row a section: kind, size, count, offset, hash.
    n, whole = struct.unpack_from("<I", b, 12)[0], struct.unpack_from("<Q", b, 16)[0]
    rows = [struct.unpack_from("<IIQQQ", b, whole + i * 32) for i in range(n)]
    v = np.frombuffer(b, np.dtype([("h", "<f4"), ("n", "<i2", 2)]), rows[0][2], rows[0][3])["h"]
    r = np.frombuffer(b, "<f4", rows[1][2], rows[1][3])
    v = v.reshape(len(r), -1)

    def at_(x, z):
        i = np.interp(np.hypot(x, z), r, np.arange(len(r))).round().astype(int)
        return v[i, (np.arctan2(x, -z) / (2 * np.pi) * v.shape[1]).round().astype(int) % v.shape[1]]
    return at_


def suburbs(houses, near, ground, inside, beyond, east, north):
    """`houses` are (polygon, height), `near` what `hill.py` or the city draws, `ground` a function, `inside` where it is known, `beyond` for the rest.
    Returns tiles (first quad, quads, first roof corner, corners), quads (ax, az, bx, bz, low, high, kind, seed) and roof corners (x, y, z, kind)."""
    P = np.array([p for p, _ in houses])
    T = []
    for _, t in houses:
        try: T.append(float(t))
        except (TypeError, ValueError): T.append(6.5)
    T = np.clip(T, 3, 90)
    A, b = shapely.area(P), shapely.bounds(P)
    x, z = (b[:, 0] + b[:, 2]) / 2 - east, north - (b[:, 1] + b[:, 3]) / 2
    away = np.hypot(x - 300, z - 300)
    # What a pixel or two could show from the Mole: sheds in courts are left out, and small houses far off.
    keep = (A > np.clip(away / 22, 70, 330)) & (T > 3.4) & ~shapely.contains_xy(near, x, z) & (away < 9500)
    r = np.random.default_rng(5)
    quads, roofs = [], []
    for i in np.nonzero(keep)[0]:
        p = shapely.simplify(shapely.force_2d(P[i]), 1.2)
        if p.geom_type != "Polygon" or p.is_empty or not p.is_valid: continue
        box = shapely.minimum_rotated_rectangle(p)
        t, seed = float(T[i]), int(r.integers(1 << 20))
        y = float(ground(x[i], z[i]) if inside(x[i], z[i]) else beyond(x[i], z[i]) + 3)
        low, high = y - 14, y + t
        kind = WORKS if A[i] > 1800 and t < 14 else FLATS if t > 19 else HOUSE
        square = p.area > .82 * box.area
        a = np.array((box if square else p).exterior.coords)[:-1]
        a = np.stack([a[:, 0] - east, north - a[:, 1]], 1)
        if np.sum(a[:, 0] * np.roll(a[:, 1], -1) - np.roll(a[:, 0], -1) * a[:, 1]) > 0: a = a[::-1]
        for u, v in zip(a, np.roll(a, -1, 0)): quads.append((*u, *v, low, high, kind, seed))
        w = [np.hypot(*(a[1] - a[0])), np.hypot(*(a[2] - a[1]))] if square else [99, 99]
        if square and min(w) < 17 and kind == HOUSE or square and min(w) < 15 and kind == FLATS and seed % 3:
            # A hipped roof of tiles, its ridge along the longer side.
            if w[0] < w[1]: a = np.roll(a, -1, 0)
            m, n = (a[1] + a[2]) / 2, (a[3] + a[0]) / 2
            d = (n - m) / max(np.hypot(*(n - m)), 1e-6) * min(w) * .45
            m, n, top = m + d, n - d, high + min(w) * .24
            e = [(q[0], high, q[1], 0) for q in a]; m, n = (m[0], top, m[1], 0), (n[0], top, n[1], 0)
            for tri in ((e[0], e[1], m), (e[0], m, n), (e[1], e[2], m), (e[2], e[3], n), (e[2], n, m), (e[3], e[0], n)): roofs += [(*c[:3], seed % 2) for c in tri]
        else:
            for q in shapely.get_parts(shapely.constrained_delaunay_triangles(shapely.Polygon(a))):
                roofs += [(c[0], high, c[1], 2 + seed % 2 if kind != HOUSE else seed % 3) for c in np.array(q.exterior.coords)[:3]]
    quads, roofs = np.array(quads, np.float32), np.array(roofs, np.float32)
    # Everything into its tile by its own middle, so that no tile reaches farther than its longest wall.
    mid = roofs[:, [0, 2]].reshape(-1, 3, 2).mean(1)
    kq = np.floor((quads[:, :2] + quads[:, 2:4]) / 2 / TILE).astype(int) @ (1000, 1); kr = np.floor(mid / TILE).astype(int) @ (1000, 1)
    oq, o = np.argsort(kq, kind="stable"), np.argsort(kr, kind="stable")
    quads, kq, kr = quads[oq], kq[oq], kr[o]
    roofs = roofs.reshape(-1, 3, 4)[o]
    tiles = [(np.searchsorted(kq, k), np.count_nonzero(kq == k), 3 * np.searchsorted(kr, k), 3 * np.count_nonzero(kr == k)) for k in np.unique(np.concatenate([kq, kr]))]
    print(f"{len(tiles)} tiles of suburbs, {keep.sum()} buildings, {len(quads)} walls, {len(roofs)} roof triangles")
    return np.array(tiles, "<u4"), quads, roofs.reshape(-1, 4)
