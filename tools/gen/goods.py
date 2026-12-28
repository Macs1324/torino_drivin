#!/usr/bin/env python3
"""goods.py: posters, painted walls, shop boards and shopfronts as geometry, into build/extras/mesh, plus build/extras/parts.tsv.

A part file holds one material; parts.tsv lists mesh, file, material. Wall pieces: x along the wall, y up, +z out of it, z = 0 on the wall.
A shopfront is its photograph put back in depth: every corner keeps its place in the picture seen from CAMERA metres away, so the
recessed door, the cornice and the pilasters move against each other as they should.
"""
import os, subprocess
import numpy as np
from prep import OUT, write_glb
from turn import ROOT, glb

CAMERA = 7.0
TEX = os.path.join(ROOT, "build/extras/tex")


class Mesh:
    def __init__(self):
        self.p, self.n, self.uv, self.t = [], [], [], []

    def quad(self, corners, uvs):
        """Counter-clockwise seen from outside."""
        c = np.array(corners, float)
        n = np.cross(c[1] - c[0], c[2] - c[0])
        n /= max(np.linalg.norm(n), 1e-12)
        k = len(self.p)
        self.p += list(c); self.n += [n] * 4; self.uv += list(map(tuple, uvs))
        self.t += [(k, k + 1, k + 2), (k, k + 2, k + 3)]

    def save(self, name):
        path = os.path.join(OUT, name + ".glb")
        write_glb(path, *(np.array(x, float) for x in (self.p, self.n, self.uv)), np.array(self.t))
        return path


def rects(name):
    out = {}
    for l in open(f"{TEX}/{name}.rects.tsv"):
        r = l.rstrip("\n").split("\t")
        out[r[0]] = [float(v) for v in r[1:]]
    return out


def board(rect, w, h, depth, rim, size):
    """A panel with its picture in front; the sides repeat the picture's rim."""
    x, y, rw, rh = rect[:4]
    u0, u1, v0, v1 = (x + 1) / size[0], (x + rw - 1) / size[0], (y + 1) / size[1], (y + rh - 1) / size[1]
    e, f = rim / rect[2], rim / rect[3]
    a, b, c, d = u0 + (u1 - u0) * e, u1 - (u1 - u0) * e, v0 + (v1 - v0) * f, v1 - (v1 - v0) * f
    m, s = Mesh(), w / 2
    m.quad([(-s, 0, depth), (s, 0, depth), (s, h, depth), (-s, h, depth)], [(u0, v1), (u1, v1), (u1, v0), (u0, v0)])
    if depth > 0.02:
        m.quad([(-s, h, depth), (s, h, depth), (s, h, 0), (-s, h, 0)], [(u0, v0), (u1, v0), (u1, c), (u0, c)])
        m.quad([(-s, 0, 0), (s, 0, 0), (s, 0, depth), (-s, 0, depth)], [(u0, d), (u1, d), (u1, v1), (u0, v1)])
        m.quad([(s, 0, depth), (s, 0, 0), (s, h, 0), (s, h, depth)], [(u1, v1), (b, v1), (b, v0), (u1, v0)])
        m.quad([(-s, 0, 0), (-s, 0, depth), (-s, h, depth), (-s, h, 0)], [(a, v1), (u0, v1), (u0, v0), (a, v0)])
    return m


def box(m, lo, hi, uv=(0.5, 0.5)):
    (x0, y0, z0), (x1, y1, z1) = lo, hi
    for c in ([(x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1)], [(x1, y0, z0), (x0, y0, z0), (x0, y1, z0), (x1, y1, z0)], [(x1, y0, z1), (x1, y0, z0), (x1, y1, z0), (x1, y1, z1)],
              [(x0, y0, z0), (x0, y0, z1), (x0, y1, z1), (x0, y1, z0)], [(x0, y1, z1), (x1, y1, z1), (x1, y1, z0), (x0, y1, z0)], [(x0, y0, z0), (x1, y0, z0), (x1, y0, z1), (x0, y0, z1)]):
        m.quad(c, [uv] * 4)


def face(m, r, corners, size=(4096, 2048), rim=1):
    """A quad that shows the whole picture `r`: corners from its lower left, counter-clockwise."""
    x, y, w, h = r[:4]
    u0, u1, v0, v1 = (x + rim) / size[0], (x + w - rim) / size[0], (y + rim) / size[1], (y + h - rim) / size[1]
    m.quad(corners, [(u0, v1), (u1, v1), (u1, v0), (u0, v0)])


def easel(r):
    """A folding chalkboard on the pavement: two boards that lean against each other. Front to -z."""
    m, w, h, y, z = Mesh(), r[4] / 2, r[5], 0.08, 0.24
    top = y + h * 0.97
    face(m, r, [(w, y, -z), (-w, y, -z), (-w, top, -0.02), (w, top, -0.02)])
    face(m, r, [(-w, y, z), (w, y, z), (w, top, 0.02), (-w, top, 0.02)])
    f = Mesh()
    for s in (-1, 1):
        for x in (-w - 0.015, w + 0.015):
            a, b = 0.018, 0.02
            c = [(x - a, 0, s * z - b), (x + a, 0, s * z - b), (x + a, top + 0.02, s * 0.022 - b), (x - a, top + 0.02, s * 0.022 - b)]
            e = [(v[0], v[1], v[2] + 2 * b) for v in c]
            f.quad([c[1], c[0], c[3], c[2]], [(0.5, 0.5)] * 4)
            f.quad(e, [(0.5, 0.5)] * 4)
            f.quad([c[0], e[0], e[3], c[3]], [(0.5, 0.5)] * 4)
            f.quad([e[1], c[1], c[2], e[2]], [(0.5, 0.5)] * 4)
    box(f, (-w, top - 0.01, -0.03), (w, top + 0.02, 0.03))
    return m, f


def blade(r):
    """A sign that stands out from the wall on two arms, with a picture on both sides; its middle is at y = 0."""
    m, f, h, z0, z1, x = Mesh(), Mesh(), r[5] / 2, 0.16, 0.16 + r[4], 0.055
    face(m, r, [(-x, -h, z0), (-x, -h, z1), (-x, h, z1), (-x, h, z0)])
    face(m, r, [(x, -h, z1), (x, -h, z0), (x, h, z0), (x, h, z1)])
    e = 0.022
    for a, b in (((-x - 0.008, -h - e, z0 - e), (x + 0.008, -h, z1 + e)), ((-x - 0.008, h, z0 - e), (x + 0.008, h + e, z1 + e)), ((-x - 0.008, -h, z0 - e), (x + 0.008, h, z0)), ((-x - 0.008, -h, z1), (x + 0.008, h, z1 + e))):
        box(f, a, b)
    for y in (-h * 0.6, h * 0.6):
        box(f, (-0.02, y - 0.02, 0), (0.02, y + 0.02, z0 - e))
    box(f, (-0.05, -h * 0.8, 0), (0.05, h * 0.8, 0.02))
    return m, f


def flag(r):
    """A cloth that hangs in folds from a pole slanting out of the wall. The pole's foot is the origin."""
    m, f, n = Mesh(), Mesh(), 14
    a = np.array((0, np.sin(0.85), np.cos(0.85)))          # along the pole
    x, y, w, h = r[:4]
    at = lambda i, j: (np.array((0.05 * np.sin(i * 1.7 + j * 0.5) * (0.3 + j / 8), 0, 0)) + a * (0.75 + 1.0 * (1 - j / 8) + 0.04 * i / n)
                       + np.array((0, -1, 0)) * 1.35 * (i / n) + np.array((0, 0, -0.55)) * (i / n) * (1 - j / 8) * 0.9)
    uv = lambda i, j: ((x + 2 + (w - 4) * i / n) / 4096, (y + 2 + (h - 4) * j / 8) / 2048)
    grid = np.array([[at(i, j) for j in range(9)] for i in range(n + 1)])
    out = np.cross(np.gradient(grid, axis=1), np.gradient(grid, axis=0))
    out /= np.linalg.norm(out, axis=2, keepdims=True)
    for back in (0, 1):
        first = len(m.p)
        for i in range(n + 1):
            for j in range(9):
                m.p.append(grid[i, j]); m.n.append(out[i, j] * (1 - 2 * back)); m.uv.append(uv(i, j))
        for i in range(n):
            for j in range(8):
                q = [first + i * 9 + j, first + i * 9 + j + 1, first + i * 9 + j + 10, first + i * 9 + j + 9][::1 - 2 * back]
                m.t += [(q[0], q[1], q[2]), (q[0], q[2], q[3])]
    for k in range(6):
        g = [(0.02 * np.cos(b * np.pi / 3), 0.02 * np.sin(b * np.pi / 3)) for b in (k, k + 1)]
        up = np.array((0, np.cos(0.85), -np.sin(0.85)))
        p = [np.array((c, 0, 0)) + up * s for c, s in g]
        f.quad([p[0], p[1], p[1] + a * 1.85, p[0] + a * 1.85], [(0.5, 0.5)] * 4)
    box(f, (-0.05, -0.12, 0), (0.05, 0.12, 0.05))
    return m, f


# Measured in the picture, 966 units a side. body: x left, right. top, cornice foot, ground. board: y of the name board.
# door: xa xb xc xd (mouth, then the door behind it), y of ceiling front and back, y of floor back and front.
FRONTS = {
    "caffe": dict(body=(54, 912), top=45, foot=104, ground=911, pilaster=70, sill=757, door=(333, 366, 604, 636, 250, 302, 865, 900), panes=((130, 310, 268, 748), (656, 838, 268, 748)), wing=None, far=0.75),
    "libreria": dict(body=(42, 926), top=68, foot=126, ground=888, pilaster=74, sill=742, door=(291, 327, 481, 487, 266, 300, 846, 882), panes=((128, 278, 286, 726), (564, 840, 286, 726)), wing=None, far=0.75),
    "pasticceria": dict(body=(47, 921), top=45, foot=104, ground=906, pilaster=70, sill=757, door=(336, 377, 596, 632, 262, 312, 861, 897), panes=((128, 326, 288, 748), (640, 840, 288, 748)), wing=None, far=0.8),
    "farmacia": dict(body=(51, 917), top=45, foot=102, ground=906, pilaster=82, sill=768, door=(352, 398, 569, 615, 272, 316, 862, 895), panes=((145, 336, 298, 754), (632, 820, 298, 754)), wing=None, far=0.85),
}
UNIT = 4.0 / 866        # metres: pier to pier is 4 m


def shopfront(k, f):
    """The relief and its panes. Returns two meshes."""
    xa, xb, xc, xd, yc, yb, yd, ye = f["door"]
    b0, b1 = f["body"]
    far = f["far"]

    def depth(x, y):
        """How far a point of the picture stands out of the wall."""
        if y < f["foot"]:
            return 0.10 + 0.26 * min(1, (f["foot"] - y) / 26)
        if xa < x < xd and yc < y < ye:
            k = min((x - xa) / max(xb - xa, 1), (xd - x) / max(xd - xc, 1), (y - yc) / (yb - yc), (ye - y) / (ye - yd), 1)
            return 0.05 - (far + 0.05) * k
        p = f["pilaster"]
        if x < b0 + p or x > b1 - p:
            return 0.12
        if y < 238:
            return 0.09
        return 0.05 if y < f["sill"] else 0.07

    def place(x, y, z=None, back=0.0):
        z = (depth(x, y) if z is None else z) - back
        k = (CAMERA - z) / CAMERA
        return ((x - 483) * UNIT * k, 1.6 + ((f["ground"] - y) * UNIT - 1.6) * k, z)

    cx, cy = {"caffe": (0, 0), "libreria": (1, 0), "pasticceria": (0, 1), "farmacia": (1, 1)}[k]
    uv = lambda x, y: ((x / 966 + cx) / 2, (y / 966 + cy) / 2)
    p = f["pilaster"]
    steps = [b0 + p, b1 - p, xa, xd]
    xs = sorted({*np.linspace(2, 964, 97), b0, b1, xb, xc, *(s + d for s in steps for d in (-1.2, 1.2))})
    ys = sorted({*np.linspace(f["top"], f["ground"], 88), *(f["foot"] + d for d in (-26, -0.1, 0.1)), 236.8, 239.2, f["sill"] - 1.2, f["sill"] + 1.2, yb, yd, yc - 1.2, yc + 1.2, ye - 1.2, ye + 1.2})
    keep = lambda x, y: (y < f["foot"] and x > 2 + max(0, y - f["top"] - 14) * 0.75 and x < 964 - max(0, y - f["top"] - 14) * 0.75) or b0 <= x <= b1 or (f["wing"] and f["wing"][0] <= x <= f["wing"][1] and f["wing"][2] <= y <= f["wing"][3])
    m = Mesh()
    idx, cells = {}, set()

    def vert(i, j):
        if (i, j) not in idx:
            idx[i, j] = len(m.p)
            m.p.append(place(xs[i], ys[j])); m.uv.append(uv(xs[i], ys[j])); m.n.append((0, 0, 0))
        return idx[i, j]

    for i in range(len(xs) - 1):
        for j in range(len(ys) - 1):
            if keep((xs[i] + xs[i + 1]) / 2, (ys[j] + ys[j + 1]) / 2):
                cells.add((i, j))
                a, b, c, d = vert(i, j + 1), vert(i + 1, j + 1), vert(i + 1, j), vert(i, j)
                m.t += [(a, b, c), (a, c, d)]
    P, T = np.array(m.p), np.array(m.t)
    n = np.zeros_like(P)
    g = np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]])
    for c in range(3):
        np.add.at(n, T[:, c], g)
    m.n = list(n / np.linalg.norm(n, axis=1, keepdims=True))
    # Close the edge back to the wall, with the colour just inside it.
    for i, j in sorted(cells):
        x0, x1, y0, y1 = xs[i], xs[i + 1], ys[j], ys[j + 1]
        for di, dj, a, b, (ix, iy) in ((-1, 0, (x0, y0), (x0, y1), (9, 0)), (1, 0, (x1, y1), (x1, y0), (-9, 0)), (0, -1, (x1, y0), (x0, y0), (0, 9)), (0, 1, (x0, y1), (x1, y1), (0, -9))):
            if (i + di, j + dj) in cells or (dj == 1 and y1 >= f["ground"] - 1):
                continue
            A, B = place(*a), place(*b)
            m.quad([A, (A[0], A[1], -0.06), (B[0], B[1], -0.06), B], [uv(a[0] + ix, a[1] + iy), uv(a[0] + 2 * ix, a[1] + 2 * iy), uv(b[0] + 2 * ix, b[1] + 2 * iy), uv(b[0] + ix, b[1] + iy)])
    # Panes: the shop behind is one room as wide as the front, so left and right window look into the same place.
    q, lo, hi = Mesh(), place(b0, 0, 0)[0], place(b1, 0, 0)[0]
    top = place(0, 250, 0)[1]
    for (x0, y0, z0), (x1, y1, z1) in [((a, t, 0.02), (b, u, 0.02)) for a, b, t, u in f["panes"]] + \
            [((xb, yb, -far - 0.03), (xc, yd - 40, -far - 0.03)), ((xa - 7, yc - 8, 0.03), (xb, ye - 60, -far - 0.03)), ((xc, yc - 8, -far - 0.03), (xd + 7, ye - 60, 0.03))]:
        c = [place(x0, y1, z0), place(x1, y1, z1), place(x1, y0, z1), place(x0, y0, z0)]
        if x1 - x0 > 12:
            q.quad(c, [((v[0] - lo) / (hi - lo), v[1] / top) for v in c])
    return m, q


def main():
    os.makedirs(OUT, exist_ok=True)
    parts = []

    def put(mesh, m, material, ratio=None):
        name = f"{mesh.replace('/', '_')}.{material}"
        path = m.save(name)
        if ratio:
            subprocess.run(["gltfpack", "-i", path, "-o", path + ".s.glb", "-noq", "-kn", "-kv", "-si", str(ratio), "-se", "0.002"], check=True, stdout=subprocess.DEVNULL)
            os.replace(path + ".s.glb", path)
        parts.append((mesh, name + ".glb", material))
        return sum(len(x["t"]) for x in glb(path))

    for l in open(os.path.join(ROOT, "tools/gen/models.tsv")).read().splitlines()[1:]:
        n = l.split("\t")[0]
        parts.append((n, n.replace("/", "_") + ".glb", n.replace("/", "_")))
    for n, r in rects("prints").items():
        if n.startswith("ghost_"):
            put(f"wall/{n}", board(r, r[4], r[5], 0.012, 6, (4096, 4096)), "ghost")
        elif r[4] > 1:       # a street frame with the poster behind the edge of the metal
            put(f"poster/{n}", board(r, 1.2, 1.8, 0.045, 6, (4096, 4096)), "prints")
            m = Mesh()
            for a, b in (((-0.66, -0.06, 0), (-0.6, 1.86, 0.07)), ((0.6, -0.06, 0), (0.66, 1.86, 0.07)), ((-0.6, -0.06, 0), (0.6, 0, 0.07)), ((-0.6, 1.8, 0), (0.6, 1.86, 0.07))):
                box(m, a, b)
            put(f"poster/{n}", m, "poster_frame")
        else:
            put(f"poster/{n}", board(r, 0.7, 1.05, 0.006, 6, (4096, 4096)), "prints")
    for n, r in rects("fascias").items():
        put(f"sign/{n}", board(r, 3.6, 0.6, 0.07, 8, (4096, 2048)), "fascias")
    for n, r in rects("boards").items():
        kind, what = n.split("_")
        a, b = {"chalk": easel, "blade": blade, "flag": flag}[kind](r)
        put(f"{kind}/{what}", a, "blades" if kind == "blade" else "boards")
        put(f"{kind}/{what}", b, "poster_frame" if kind != "chalk" else "easel")
    for n, f in FRONTS.items():
        a, b = shopfront(n, f)
        print(n, put(f"front/{n}", a, "fronts", 0.22), "triangles,", put(f"front/{n}", b, "front_glass"), "of glass")
    with open(os.path.join(ROOT, "build/extras/parts.tsv"), "w") as o:
        o.write("mesh\tfile\tmaterial\n" + "".join("\t".join(p) + "\n" for p in parts))
    print(len(parts), "parts,", len({p[0] for p in parts}), "meshes")


if __name__ == "__main__":
    main()
