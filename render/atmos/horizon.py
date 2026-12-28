"""Cooks the horizon: the hills and the Alps around Torino as one polar grid, data/cooked/horizon.pak.

    python3 render/atmos/horizon.py DEM_DIR [out]      inside the dev shell

DEM_DIR holds Copernicus GLO-90 tiles named NxxEyyy.tif, N44 to N46 and E005 to E009, free of charge from
https://copernicus-dem-90m.s3.amazonaws.com (15 files, 75 MB). Credit: (c) DLR e.V. 2010-2014 and (c) Airbus Defence and
Space GmbH 2014-2018, provided under COPERNICUS by the European Union and ESA; all rights reserved.

Container of contract/pak.blood, magic THOR, version 1. Section 1: RINGS x SPOKES vertices of 8 bytes, height over the
world's origin f32, then the normal's x and z as snorm16. Section 2: the rings' radii f32. Spoke k looks at bearing
k / SPOKES of a turn from grid north, clockwise.
"""
import pathlib, struct, subprocess, sys, tempfile
import numpy as np
import shapely

SPOKES, RINGS = 2048, 192
NEAR, FAR = 620.0, 125000.0
EAST, NORTH, UP = 396500.0, 4991700.0, 238.0
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[2] / "tools/geo"))
from outline import outline  # noqa: E402

# What `tools/geo/hill.py` covers with finer ground beyond the city's own mesh, a little less than all of it: the hills, x then z, and
# a belt around the city.
BELT = 420
HILL = (1060, 7180, -1980, 5580)
MASK = (1 << 64) - 1


def pak_hash(b):
    h = 0x9E3779B97F4A7C15 ^ len(b)
    b8 = len(b) // 8
    for (x,) in struct.iter_unpack("<Q", b[: b8 * 8]):
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    for x in b[b8 * 8:]:
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    return h or 1


def container(magic, sections):
    out, table = bytearray(64), b""
    for kind, size, data in sections:
        out += bytes(-len(out) % 256)
        table += struct.pack("<IIQQQ", kind, size, len(data) // size, len(out), pak_hash(data))
        out += data
    out += bytes(-len(out) % 256)
    out[:32] = struct.pack("<4sIIIQQ", magic, 1, 0, len(sections), len(out), pak_hash(table))
    return bytes(out + table)


def smooth(h, sigma):
    if not sigma:
        return h
    k = np.exp(-0.5 * (np.arange(-3 * sigma, 3 * sigma + 1) / sigma) ** 2)
    k /= k.sum()
    for axis in (0, 1):
        h = sum(w * np.roll(h, i - 3 * sigma, axis) for i, w in enumerate(k)).astype(np.float32)
    return h


def sample(h, row, col):
    i, j = np.floor(row).astype(int), np.floor(col).astype(int)
    y, x = row - i, col - j
    return (h[i, j] * (1 - x) + h[i, j + 1] * x) * (1 - y) + (h[i + 1, j] * (1 - x) + h[i + 1, j + 1] * x) * y


def main(dem, out):
    step, half = 90.0, FAR + 2000
    n = int(2 * half / step)
    with tempfile.TemporaryDirectory() as t:
        tiles = [str(p) for p in sorted(pathlib.Path(dem).glob("N*.tif"))]
        subprocess.run(["gdalwarp", "-q", "-t_srs", "EPSG:32632", "-r", "bilinear", "-ot", "Float32", "-of", "ENVI", "-ts", str(n), str(n), "-te",
                        *(str(x) for x in (EAST - half, NORTH - half, EAST + half, NORTH + half)), *tiles, f"{t}/h.raw"], check=True)
        h = np.fromfile(f"{t}/h.raw", "<f4").reshape(n, n)
    assert h.max() > 4500, "the Alps are missing; are all 15 tiles there?"
    h[h < 0] = 0
    ratio = (FAR / NEAR) ** (1 / (RINGS - 1))
    r = NEAR * ratio ** np.arange(RINGS)
    a = np.arange(SPOKES) / SPOKES * 2 * np.pi
    height, nx, nz = (np.zeros((RINGS, SPOKES), np.float32) for _ in range(3))
    # Several grids by smoothness: a vertex takes the one that matches the arc between its spokes.
    levels = [(s, smooth(h, s)) for s in (0, 1, 2)]
    for i in range(RINGS):
        arc = r[i] * 2 * np.pi / SPOKES / step
        g = levels[0 if arc < 1.2 else 1 if arc < 2.5 else 2][1]
        # Ridges decide the skyline: take the highest of the stretch this ring stands for.
        fine = np.linspace(-0.5, 0.5, max(1, int(np.ceil(r[i] * (ratio - 1) / step)) | 1)) if i > 40 else np.zeros(1)
        best = np.full(SPOKES, -1e9, np.float32)
        for k in fine:
            rr = r[i] * ratio ** k
            col, row = (rr * np.sin(a) + half) / step - 0.5, (half - rr * np.cos(a)) / step - 0.5
            best = np.maximum(best, sample(h, row, col))
        height[i] = best
        col, row = (r[i] * np.sin(a) + half) / step - 0.5, (half - r[i] * np.cos(a)) / step - 0.5
        ex = sample(g, row, col + 1) - sample(g, row, col - 1)
        ez = sample(g, row + 1, col) - sample(g, row - 1, col)
        l = np.sqrt(ex * ex + ez * ez + 4 * step * step)
        nx[i], nz[i] = -ex / l, -ez / l
        x, z = r[i] * np.sin(a), -r[i] * np.cos(a)
        inside = shapely.contains_xy(outline()[1].buffer(BELT), x, z)
        # The elevation model holds roofs; the city's ground lies lower. Under the city it must not show at all.
        hill = (x > HILL[0]) & (x < HILL[1]) & (z > HILL[2]) & (z < HILL[3])
        height[i] -= np.where(inside | hill, 90, np.clip(1 - (r[i] - 3000) / 2000, 0, 1) * 6)
    v = np.zeros((RINGS, SPOKES), dtype=[("h", "<f4"), ("n", "<i2", 2)])
    v["h"] = height - UP
    v["n"] = np.round(np.stack([nx, nz], -1) * 32767)
    pathlib.Path(out).write_bytes(container(b"THOR", [(1, 8, v.tobytes()), (2, 4, r.astype("<f4").tobytes())]))
    # What stands on the skyline, from a man's height at the origin.
    drop = r[:, None] ** 2 / (2 * 7390e3)
    angle = np.degrees(np.arctan2(height - UP - 2 - drop, r[:, None]))
    angle[r < 2500] = -90
    for name, b, want in (("Superga", 80, 3.8), ("Maddalena", 144, 6.4), ("Monviso", 227, 2.9), ("Rocciamelone", 287, 3.6),
                          ("Gran Paradiso", 327, 3.5), ("Monte Rosa", 8, 2.2)):
        k = np.arange(round((b - 2) / 360 * SPOKES), round((b + 2) / 360 * SPOKES) + 1) % SPOKES
        i, j = np.unravel_index(angle[:, k].argmax(), (RINGS, len(k)))
        print(f"{name:14} bearing {k[j] / SPOKES * 360:5.1f}  {r[i] / 1000:5.1f} km  {angle[i, k[j]]:4.1f} degrees up, expected {want}")
    print(f"{out}: {pathlib.Path(out).stat().st_size} bytes")


main(sys.argv[1], sys.argv[2] if len(sys.argv) > 2 else "data/cooked/horizon.pak")
