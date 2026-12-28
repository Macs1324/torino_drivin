#!/usr/bin/env python3
"""look.py cars|people OUT.jpg [name...] [lod=N] [back] [clip=NAME]: pictures of actors.geo and anim.pak without a GPU.

A second reader, written from docs/formats-*.md alone, so it also checks the files. Triangles are sampled as points.
"""
import os, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import texlib
from texlib import *
from PIL import ImageDraw, ImageFilter

COOKED = os.path.join(ROOT, "data/cooked")


def sections(path):
    b = np.memmap(path, np.uint8, "r")
    n, at = struct.unpack_from("<IQ", b, 12)
    out = {}
    for i in range(n):
        k, e, c, o, _ = struct.unpack_from("<IIQQQ", b, at + i * 32)
        out[k] = np.array(b[o:o + e * c])
    return out


names = lambda b: bytes(b).decode().split("\n")[:-1]


class Geo:
    def __init__(self):
        s = self.s = sections(f"{COOKED}/actors.geo")
        v = s[1].view("<i2").reshape(-1, 8)
        self.pos = v[:, :3].astype(np.float32)
        o = v[:, 4:6].astype(np.float32) / 32767
        z = 1 - np.abs(o).sum(1); t = np.maximum(-z, 0)
        n = np.dstack([o[:, 0] - np.copysign(t, o[:, 0]), o[:, 1] - np.copysign(t, o[:, 1]), z])[0]
        self.nrm = n / np.linalg.norm(n, axis=1, keepdims=True)
        self.uv = s[1].view("<f2").reshape(-1, 8)[:, 6:8].astype(np.float32)
        self.tri, self.let = s[2].view("<u4"), s[3].view("<u4").reshape(-1, 8)
        self.mesh = s[4].view("<u4").reshape(-1, 12)
        self.mat = s[7].view("<u4").reshape(-1, 16); self.matf = s[7].view("<f4").reshape(-1, 16)
        self.names, self.tex = names(s[8]), names(s[10])
        self.sets = {r[2]: r[3] for r in (l.split("\t") for l in open(f"{OUT}/actors.sets.tsv"))}
        self.cache = {}

    def triangles(self, m, lod):
        """Vertex numbers (n, 3) and materials (n) of one level of mesh m."""
        r = self.mesh[m]
        first, count = r[4 + lod], (r[8 + lod // 2] >> (16 * (lod % 2))) & 0xffff
        a, b = [], []
        for l in self.let[first:first + count]:
            t = self.tri[l[1]:l[1] + ((l[2] >> 8) & 255)]
            a.append(np.stack([t & 255, t >> 8 & 255, t >> 16], 1) + l[0]); b.append(np.full(len(t), l[2] >> 16))
        return np.concatenate(a), np.concatenate(b)

    def place(self, m):
        f = self.mesh[m].view("<f4")
        return f[:3], f[3]

    def albedo(self, k, uv):
        """Linear base colour and coverage of material k."""
        m, f = self.mat[k], self.matf[k]
        c, a = np.repeat(f[None, 4:7], len(uv), 0), np.ones(len(uv), np.float32)
        if m[0]:
            if m[0] not in self.cache:
                n = self.tex[m[0]]
                n = self.sets.get(n, f"{n}.col")
                texlib.OUT = OUT if os.path.exists(f"{OUT}/{n}.json") else f"{ROOT}/build/people/tex"
                im = np.asarray(view(n, 1).convert("RGBA")); self.cache[m[0]] = im, np.array(json.load(open(f"{texlib.OUT}/{n}.json"))["mean"], np.float32)
            im, mean = self.cache[m[0]]
            h, w = im.shape[:2]
            q = im[(np.floor(uv[:, 1] * h)).astype(int) % h, (np.floor(uv[:, 0] * w)).astype(int) % w]
            c, a = c * S2L[q[:, :3]] / np.maximum(mean, 1e-4), q[:, 3] / 255
        return c, a


SUN = np.array([-.5, .7, -.55]) / np.linalg.norm([-.5, .7, -.55])


def sky(d):
    u = np.clip(d[:, 1], -1, 1)[:, None]
    up = np.array([.30, .48, .85]) * u + np.array([.85, .9, .95]) * (1 - u)
    return np.where(u > 0, up + np.exp((d @ SUN)[:, None] * 60 - 60) * 12, np.array([.16, .155, .15]) * (1 - .3 * -u))


class Canvas:
    def __init__(self, w, h, eye, at, fov):
        self.w, self.h, self.eye = w, h, np.array(eye, float)
        f = np.array(at) - self.eye; f /= np.linalg.norm(f)
        r = np.cross(f, [0, 1, 0]); r /= np.linalg.norm(r)
        self.R, self.k = np.stack([r, np.cross(r, f), f]), h / 2 / np.tan(np.radians(fov) / 2)
        self.z, self.c = np.full(w * h, 1e9), np.full((w * h, 3), .55)
        self.glass = np.ones((w * h, 3)); self.shine = np.zeros((w * h, 3)); self.gz = np.full(w * h, 1e9)

    def project(self, p):
        q = (p - self.eye) @ self.R.T
        return self.w / 2 + q[:, 0] / q[:, 2] * self.k, self.h / 2 - q[:, 1] / q[:, 2] * self.k, q[:, 2]

    def add(self, g, pos, nrm, uv, tri, mat, paint=(.35, .02, .02)):
        x, y, z = self.project(pos)
        a, b, c = tri.T
        area = np.abs((x[b] - x[a]) * (y[c] - y[a]) - (x[c] - x[a]) * (y[b] - y[a])) / 2
        n = np.minimum((area * 2.6 + 2).astype(int), 60000)
        i = np.repeat(np.arange(len(tri)), n)
        # low-discrepancy points in each triangle
        k = np.arange(len(i)); u, v = (k * .7548776662) % 1, (k * .5698402910) % 1
        s = u + v > 1; u, v = np.where(s, 1 - u, u), np.where(s, 1 - v, v)
        W = np.stack([1 - u - v, u, v], 1)
        mix = lambda t: (t[tri[i]] * W[..., None]).sum(1)
        P, N, T = mix(pos), mix(nrm), mix(uv)
        N /= np.maximum(np.linalg.norm(N, axis=1, keepdims=True), 1e-6)
        face = np.cross(pos[b] - pos[a], pos[c] - pos[a])[i]
        V = P - self.eye; V /= np.linalg.norm(V, axis=1, keepdims=True)
        X, Y, Z = self.project(P)
        ix, iy = X.astype(int), Y.astype(int)
        two = (g.mat[mat, 11] & 512 != 0)[i]
        ok = (ix >= 0) & (ix < self.w) & (iy >= 0) & (iy < self.h) & (two | ((face * V).sum(1) < 0))
        col, alpha = np.zeros((len(i), 3)), np.ones(len(i))
        M = mat[i]
        for m in np.unique(M):
            q = M == m
            col[q], alpha[q] = g.albedo(m, T[q])
            if g.mat[m, 11] & 256: col[q] = np.array(paint)
        model = g.mat[M, 11]
        ok &= (alpha > .5) | (model & 1024 == 0)
        N = np.where(((N * V).sum(1) > 0)[:, None], -N, N)
        R = V - 2 * (V * N).sum(1)[:, None] * N
        F = .04 + .96 * np.clip(1 + (V * N).sum(1), 0, 1) ** 5
        rough = np.clip(g.matf[M, 7], .04, 1); metal = np.where((g.mat[M, 2] == 0) & (model & 2048 == 0), g.matf[M, 12], 0)[:, None]
        spec = sky(R) * (1 - np.where(g.mat[M, 2] > 0, .8, rough))[:, None] ** 2
        dif = np.clip(N @ SUN, 0, 1)[:, None] * np.array([3, 2.75, 2.4]) + sky(N * [1, .5, 1] + [0, .5, 0]) * .8
        lit = col * (1 - metal) * dif + spec * (F[:, None] * (1 - metal) + col * metal) + np.where((model & 255 == 1)[:, None], spec * .04, 0)
        px = iy * self.w + ix
        g4 = (model & 255) == 4
        for sel, zb in ((ok & ~g4, self.z), (ok & g4, self.gz)):
            o = np.nonzero(sel)[0]; o = o[np.argsort(-Z[o], kind="stable")]
            near = o[Z[o] < zb[px[o]]]
            if zb is self.z: self.z[px[near]], self.c[px[near]] = Z[near], lit[near]
            else: self.gz[px[near]], self.glass[px[near]], self.shine[px[near]] = Z[near], col[near], (spec * F[:, None])[near]

    def ground(self):
        yy, xx = np.mgrid[0:self.h, 0:self.w]
        d = np.stack([(xx + .5 - self.w / 2) / self.k, -(yy + .5 - self.h / 2) / self.k, np.ones_like(xx, float)], -1).reshape(-1, 3) @ self.R
        t = np.where(d[:, 1] < -1e-3, -self.eye[1] / np.minimum(d[:, 1], -1e-3), 1e9)
        p = self.eye + d * t[:, None]
        g = (t < 60) & (t < self.z)
        n = .30 + .04 * ((np.floor(p[:, 0]) + np.floor(p[:, 2])) % 2)
        self.c[g] = n[g, None]; self.z[g] = t[g]

    def image(self):
        c = self.c.copy(); q = self.gz < self.z
        c[q] = c[q] * self.glass[q] + self.shine[q]
        c = np.clip(c * .75, 0, None); c = c * (2.51 * c + .03) / (c * (2.43 * c + .59) + .14)
        return Image.fromarray(to8(srgb(c)).reshape(self.h, self.w, 3))


def cars(g, only, lod, back, W=760, H=430):
    rec, nm = g.s[64].view("<u4").reshape(-1, 32), names(g.s[65])
    paints = [(.42, .02, .015), (.02, .06, .22), (.55, .5, .42), (.03, .12, .07), (.6, .62, .63), (.02, .02, .022), (.5, .24, .02)]
    for i, n in enumerate(nm):
        if only and n not in only: continue
        r, f = rec[i], rec[i].view("<f4")
        L = max(f[12], 1.6)
        s = 1 if back else -1
        cv = Canvas(W, H, (-.62 * L, .36 * L + .4, s * .88 * L), (0, f[14] * .42, 0), 42 if L < 8 else 46)
        tris = 0
        for k, m in enumerate(r[:5]):
            if m == 0xffffffff: continue
            t, mt = g.triangles(m, lod); o, sc = g.place(m)
            spots = [(0, 0, 0)]
            if k >= 3:
                h, z = f[6 + k - 3] / 2, (-.5 if k == 3 else .5) * f[5]
                spots = [(-h, f[8 + k - 3], z), (h, f[8 + k - 3], z)]
            for j, sp in enumerate(spots):
                p, nn = g.pos * sc + o, g.nrm
                u = np.unique(t); q = np.searchsorted(u, t)
                turn = np.array([-1, 1, -1]) if j else np.array([1, 1, 1])
                cv.add(g, p[u] * turn + sp, nn[u] * turn, g.uv[u], q, mt, paints[i % 7]); tris += len(t)
        # plates
        for e in range(2):
            if not f[24 + 3 * e:27 + 3 * e].any(): continue
            m = g.names.index(f"plate_{(i * 7 + 3) % 128}"); t, mt = g.triangles(m, 0); o, sc = g.place(m); u = np.unique(t)
            turn = np.array([1, 1, 1]) if e else np.array([-1, 1, -1])
            cv.add(g, (g.pos[u] * sc + o) * turn + f[24 + 3 * e:27 + 3 * e], g.nrm[u] * turn, g.uv[u], np.searchsorted(u, t), mt)
        cv.ground()
        im = cv.image(); ImageDraw.Draw(im).text((8, 6), f"{n}  LOD{lod} {tris} tris  {f[12]:.2f} x {f[13]:.2f} x {f[14]:.2f} m  wb {f[5]:.2f}  r {f[8]:.3f}", (0, 0, 0))
        yield im


def people(g, only, lod, clip, W=300, H=560):
    a = sections(f"{COOKED}/anim.pak"); text = bytes(a[2]).decode(); rows = a[1].view("<u4").reshape(-1, 6)
    rot, root = a[3].view("<i2").reshape(-1, 52, 4) / 32767, a[4].view("<f4").reshape(-1, 4)
    clips = {text[r[0]:r[0] + r[1]]: r for r in rows}
    P, nm = g.s[66].view("<u4").reshape(-1, 8), names(g.s[67])
    J, w = g.s[68].view("<f4").reshape(-1, 52, 16), g.s[69].reshape(-1, 8)
    for i, n in enumerate(nm):
        if only and n not in only: continue
        r, f = P[i], P[i].view("<f4")
        c = clips[clip or list(clips)[(i * 5) % len(clips)]]; fr = c[2] + int((c[3] - 1) * ((i * .37 + .2) % 1))
        world, skin = [], []
        for j in range(52):
            x, y, z, q = rot[fr, j] / np.linalg.norm(rot[fr, j])
            R = np.array([[1 - 2 * (y * y + z * z), 2 * (x * y - z * q), 2 * (x * z + y * q)], [2 * (x * y + z * q), 1 - 2 * (x * x + z * z), 2 * (y * z - x * q)], [2 * (x * z - y * q), 2 * (y * z + x * q), 1 - 2 * (x * x + y * y)]])
            up = J[i, j].view("<i4")[15]
            T = root[fr, :3] * f[5] / c.view("<f4")[5] if up < 0 else world[up][0] @ J[i, j, 12:15] + world[up][1]
            R = R if up < 0 else world[up][0] @ R
            world.append((R, T))
            B, b = J[i, j, :9].reshape(3, 3).T, J[i, j, 9:12]
            skin.append(np.c_[R @ B, R @ b + T])
        skin = np.array(skin)
        t, mt = g.triangles(r[0], lod); o, sc = g.place(r[0]); u = np.unique(t)
        ww = w[u - r[2] + r[1]]; M = (skin[ww[:, :4]] * (ww[:, 4:, None, None] / 255)).sum(1)
        p = np.einsum("nij,nj->ni", M, np.c_[g.pos[u] * sc + o, np.ones(len(u))]); nn = np.einsum("nij,nj->ni", M[:, :, :3], g.nrm[u])
        cv = Canvas(W, H, (-.9, 1.35, -3.1), (0, .9, 0), 36)
        cv.add(g, p, nn, g.uv[u], np.searchsorted(u, t), mt); cv.ground()
        im = cv.image(); ImageDraw.Draw(im).text((4, 4), f"{n} {text[c[0]:c[0] + c[1]]}\n{len(t)} tris  {f[6]:.2f} m", (0, 0, 0))
        yield im


if __name__ == "__main__":
    kind, out, *rest = sys.argv[1:]
    opt = dict(a.split("=") for a in rest if "=" in a); only = [a for a in rest if "=" not in a and a != "back"]
    lod = int(opt.get("lod", 0)); g = Geo()
    ims = list(cars(g, only, lod, "back" in rest) if kind == "cars" else people(g, only, lod, opt.get("clip")))
    n = min(len(ims), 3 if kind == "cars" else 9); w, h = ims[0].size
    sheet = Image.new("RGB", (n * w, -(-len(ims) // n) * h))
    for i, im in enumerate(ims): sheet.paste(im, (i % n * w, i // n * h))
    sheet.save(out, quality=90); print(out, sheet.size)
