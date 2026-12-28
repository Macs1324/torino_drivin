"""Reads meshes back from data/cooked/extras.geo, for turn.py: what the game gets, not what went in."""
import os, struct, sys
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "tools/tex"))
import texlib
texlib.OUT = os.path.join(ROOT, "build/extras/tex")
from PIL import Image

_file = {}


def sections(path):
    if path not in _file:
        b = open(path, "rb").read()
        count, table = struct.unpack_from("<IQ", b, 12)
        _file[path] = {}
        for i in range(count):
            kind, size, n, off = struct.unpack_from("<2I2Q", b, table + 32 * i)
            _file[path][kind] = (b, off, n * size, size)
    return _file[path]


def part(s, kind, dtype):
    b, off, length, _ = s[kind]
    return np.frombuffer(b, dtype, length // np.dtype(dtype).itemsize, off)


def names(s, kind):
    b, off, length, _ = s[kind]
    return b[off:off + length].decode().split("\n")[:-1]


def picture(name):
    return texlib.view(name) if os.path.exists(f"{texlib.OUT}/{name}.json") else None


def mesh(name, lod=0, path=os.path.join(ROOT, "data/cooked/extras.geo")):
    s = sections(path)
    k = names(s, 8).index(name)
    m = part(s, 4, "u1").reshape(-1, 48)[k].tobytes()
    ox, oy, oz, scale = struct.unpack_from("<4f", m, 0)
    f = np.frombuffer(m, "<u4", 12)
    first, count = int(f[4 + lod]), int(f[8 + lod // 2]) >> (16 * (lod % 2)) & 0xFFFF
    lets = part(s, 3, "<u4").reshape(-1, 8)[first:first + count]
    V, T = part(s, 1, "<u4").reshape(-1, 4), part(s, 2, "<u4")
    mats, mat_names, sets = part(s, 7, "<u4").reshape(-1, 16), names(s, 9), names(s, 10)
    out = {}
    for l in lets:
        nv, nt, mat = int(l[2]) & 255, int(l[2]) >> 8 & 255, int(l[2]) >> 16
        at = out.setdefault(mat, {"v": [], "t": [], "n": 0})
        t = T[l[1]:l[1] + nt]
        at["t"].append(np.stack([t & 255, t >> 8 & 255, t >> 16 & 255], 1).astype(np.int64) + at["n"])
        at["v"].append(V[l[0]:l[0] + nv])
        at["n"] += nv
    parts = []
    for mat, a in out.items():
        v = np.concatenate(a["v"])
        lo = lambda x: (x & 0xFFFF).astype(np.uint16).view(np.int16).astype(float)
        hi = lambda x: (x >> 16).astype(np.uint16).view(np.int16).astype(float)
        p = np.stack([lo(v[:, 0]), hi(v[:, 0]), lo(v[:, 1])], 1) * scale + [ox, oy, oz]
        x, y = lo(v[:, 2]) / 32767, hi(v[:, 2]) / 32767
        z = 1 - abs(x) - abs(y)
        t = np.maximum(-z, 0)
        n = np.stack([x - np.where(x >= 0, t, -t), y - np.where(y >= 0, t, -t), z], 1)
        uv = np.stack([(v[:, 3] & 0xFFFF).astype(np.uint16).view(np.float16), (v[:, 3] >> 16).astype(np.uint16).view(np.float16)], 1).astype(np.float32)
        g = mats[mat]
        col = picture(sets[g[0]] + ".col") if g[0] and g[0] < len(sets) else None
        model = int(g[11])
        if model & 255 == 2:         # behind glass the game shows a room; a dark pane is enough here
            col = None
        nrm = picture(sets[g[1]] + ".nrm") if g[1] and g[1] < len(sets) else None
        if nrm is not None:
            xy = np.asarray(nrm.convert("RGB"))[..., :2].astype(np.float32) / 127.5 - 1
            z = np.sqrt(np.clip(1 - (xy ** 2).sum(2), 0, 1))
            nrm = Image.fromarray((np.dstack([xy, z]) * 127.5 + 127.5).astype(np.uint8))
        parts.append({"p": p, "n": n / np.linalg.norm(n, axis=1, keepdims=True), "uv": uv, "t": np.concatenate(a["t"]), "col": col, "nrm": nrm, "alpha": bool(model & 1024), "name": mat_names[mat],
                      "flat": None if col else (0.02, 0.02, 0.03)})
    return parts
