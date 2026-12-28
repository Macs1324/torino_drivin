#!/usr/bin/env python3
"""turn.py OUT.jpg FILE.glb [FILE.glb ...]: four views of each model without a GPU, and its size and triangle count.
turn.py OUT.jpg GEO:mesh[:level] ... reads meshes back from data/cooked/extras.geo and textures of tools/tex/gen.py.

Points are spread over the triangles by area and kept by depth, then lit by one sun and a grey sky.
"""
import io, json, os, struct, sys
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))


def glb(path):
    b = open(path, "rb").read()
    n = struct.unpack_from("<I", b, 12)[0]
    j, bin_ = json.loads(b[20:20 + n]), b[28 + n:]

    def acc(i):
        a = j["accessors"][i]
        v = j["bufferViews"][a["bufferView"]]
        t = {5126: "f4", 5125: "u4", 5123: "u2", 5121: "u1"}[a["componentType"]]
        w = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
        at, step, size = v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride", 0), np.dtype(t).itemsize * w
        if step and step != size:
            r = np.lib.stride_tricks.as_strided(np.frombuffer(bin_, "u1", offset=at), (a["count"], size), (step, 1)).copy()
            return r.view(t).reshape(-1, w)
        return np.frombuffer(bin_, t, a["count"] * w, at).reshape(-1, w)

    def image(t):
        s = j["images"][j["textures"][t["index"]]["source"]]
        v = j["bufferViews"][s["bufferView"]]
        at = v.get("byteOffset", 0)
        return Image.open(io.BytesIO(bin_[at:at + v["byteLength"]]))

    def matrix(n):
        if "matrix" in n:
            return np.array(n["matrix"], float).reshape(4, 4).T
        m = np.eye(4)
        x, y, z, w = n.get("rotation", [0, 0, 0, 1])
        m[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
        m[:3, :3] *= np.array(n.get("scale", [1, 1, 1]))
        m[:3, 3] = n.get("translation", [0, 0, 0])
        return m

    parts = []

    def walk(i, m):
        n = j["nodes"][i]
        m = m @ matrix(n)
        if "mesh" in n:
            for p in j["meshes"][n["mesh"]]["primitives"]:
                a = p["attributes"]
                q = {"p": acc(a["POSITION"]) @ m[:3, :3].T + m[:3, 3], "t": acc(p["indices"]).reshape(-1, 3).astype(np.int64)}
                q["n"] = acc(a["NORMAL"]) @ np.linalg.inv(m[:3, :3]) if "NORMAL" in a else None
                q["uv"] = acc(a["TEXCOORD_0"]).astype(np.float32) if "TEXCOORD_0" in a else None
                mat = j["materials"][p["material"]] if "material" in p else {}
                pbr = mat.get("pbrMetallicRoughness", {})
                q["col"] = image(pbr["baseColorTexture"]) if "baseColorTexture" in pbr else None
                q["orm"] = image(pbr["metallicRoughnessTexture"]) if "metallicRoughnessTexture" in pbr else None
                q["nrm"] = image(mat["normalTexture"]) if "normalTexture" in mat else None
                q["name"] = mat.get("name", "")
                parts.append(q)
        for c in n.get("children", []):
            walk(c, m)

    for r in j["scenes"][j.get("scene", 0)]["nodes"]:
        walk(r, np.eye(4))
    return parts


def cloud(parts, count=3_000_000):
    """Points, normals and linear colours over all triangles."""
    rng = np.random.default_rng(1)
    areas = []
    for q in parts:
        a, b, c = (q["p"][q["t"][:, k]] for k in range(3))
        areas.append(np.linalg.norm(np.cross(b - a, c - a), axis=1))
    total = sum(x.sum() for x in areas)
    P, N, C = [], [], []
    for q, ar in zip(parts, areas):
        k = int(count * ar.sum() / total)
        if not k:
            continue
        t = q["t"][np.searchsorted(np.cumsum(ar), rng.random(k) * ar.sum()).clip(0, len(ar) - 1)]
        u, v = rng.random(k), rng.random(k)
        f = u + v > 1
        u[f], v[f] = 1 - u[f], 1 - v[f]
        w = np.stack([1 - u - v, u, v], 1)[..., None]
        P.append((q["p"][t] * w).sum(1))
        face = np.cross(q["p"][t[:, 1]] - q["p"][t[:, 0]], q["p"][t[:, 2]] - q["p"][t[:, 0]])
        n = (q["n"][t] * w).sum(1) if q["n"] is not None else face
        n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        col = np.tile(q.get("flat") or (0.5, 0.5, 0.5), (k, 1)).astype(float)
        keep = np.ones(k, bool)
        if q["uv"] is not None and q.get("col") is not None:
            uv = (q["uv"][t] * w).sum(1) % 1
            im = np.asarray(q["col"].convert("RGBA"))
            s = im[(uv[:, 1] * im.shape[0]).astype(int) % im.shape[0], (uv[:, 0] * im.shape[1]).astype(int) % im.shape[1]]
            col = (s[:, :3] / 255.0) ** 2.2
            if q.get("alpha"):
                keep = s[:, 3] > 127
            if q.get("nrm") is not None:
                e1, e2 = q["p"][t[:, 1]] - q["p"][t[:, 0]], q["p"][t[:, 2]] - q["p"][t[:, 0]]
                d1, d2 = q["uv"][t[:, 1]] - q["uv"][t[:, 0]], q["uv"][t[:, 2]] - q["uv"][t[:, 0]]
                T = e1 * d2[:, 1:] - e2 * d1[:, 1:]
                det = d1[:, 0] * d2[:, 1] - d2[:, 0] * d1[:, 1]
                T = T * np.sign(det)[:, None]
                T = T - n * (T * n).sum(1, keepdims=True)
                T = T / np.maximum(np.linalg.norm(T, axis=1, keepdims=True), 1e-9)
                B = np.cross(n, T) * -np.sign(det)[:, None]      # v grows downwards, green points up
                m = np.asarray(q["nrm"].convert("RGB"))
                s = m[(uv[:, 1] * m.shape[0]).astype(int) % m.shape[0], (uv[:, 0] * m.shape[1]).astype(int) % m.shape[1]] / 127.5 - 1
                n = T * s[:, :1] + B * s[:, 1:2] + n * s[:, 2:3]
                n = n / np.maximum(np.linalg.norm(n, axis=1, keepdims=True), 1e-9)
        P.append(P.pop()[keep]); N.append(n[keep]); C.append(col[keep])
    return np.concatenate(P), np.concatenate(N), np.concatenate(C)


def shot(P, N, C, yaw, pitch, size, zoom=1.0):
    lo, hi = P.min(0), P.max(0)
    mid, r = (lo + hi) / 2, np.linalg.norm(hi - lo) / 2 / zoom
    cy, sy, cp, sp = np.cos(yaw), np.sin(yaw), np.cos(pitch), np.sin(pitch)
    right, back = np.array([cy, 0, -sy]), np.array([sy * cp, sp, cy * cp])
    up = np.cross(back, right)
    q = P - mid
    x = ((q @ right) / r * 0.5 + 0.5) * size
    y = (0.5 - (q @ up) / r * 0.5) * size
    z = q @ back
    ok = (x >= 0) & (x < size) & (y >= 0) & (y < size)
    # a point facing away belongs to a back face: drop it, so holes and flipped faces show as gaps
    ok &= (N @ back) > -0.35
    ix = y[ok].astype(int) * size + x[ok].astype(int)
    order = np.argsort(z[ok])
    first = np.full(size * size, -1)
    first[ix[order]] = np.nonzero(ok)[0][order]
    hit = first >= 0
    n, c = N[first[hit]], C[first[hit]]
    sun = right * 0.5 + up * 0.65 + back * 0.57
    sun /= np.linalg.norm(sun)
    lit = np.maximum(n @ sun, 0) * 1.9 + 0.45 + 0.35 * n[:, 1]
    h = back + sun
    h /= np.linalg.norm(h)
    v = c * lit[:, None] + (np.maximum(n @ h, 0) ** 40 * 0.25)[:, None]
    img = np.full((size * size, 3), 0.30)
    img[hit] = v
    return Image.fromarray((np.clip(img, 0, 1) ** (1 / 2.2) * 255).astype(np.uint8).reshape(size, size, 3))


def sheet(rows, out, size=440):
    w = Image.new("RGB", (size * 4, (size + 22) * len(rows)), (30, 30, 30))
    for i, (name, parts) in enumerate(rows):
        P, N, C = cloud(parts)
        lo, hi = P.min(0), P.max(0)
        text = f"{name}  {sum(len(q['t']) for q in parts)} triangles  size {np.round(hi - lo, 2)}  low {np.round(lo, 2)}"
        print(text)
        ImageDraw.Draw(w).text((6, i * (size + 22) + 4), text, (255, 255, 255))
        for k, (yaw, pitch) in enumerate([(0, 0.1), (1.0, 0.15), (2.6, 0.15), (-1.0, 0.35)] if not name.startswith(("GEO:wall", "GEO:front", "GEO:sign", "GEO:poster")) else [(0, 0.0), (0.7, 0.1), (-0.9, 0.1), (0.3, 0.6)]):
            w.paste(shot(P, N, C, yaw, pitch, size, 1.25), (k * size, i * (size + 22) + 22))
    w.save(out, quality=90)


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    rows = []
    for a in sys.argv[2:]:
        if a.startswith("GEO:"):
            sys.path.insert(0, os.path.join(ROOT, "tools/gen"))
            from geo import mesh
            f = a.split(":")
            parts = mesh(f[1], int(f[2]) if len(f) > 2 else 0)
            if f[1].split("/")[0] in ("statue", "prop"):        # these face -z: walk round to their front
                for q in parts:
                    q["p"], q["n"] = q["p"] * [-1, 1, -1], q["n"] * [-1, 1, -1]
            rows.append((a, parts))
        else:
            rows.append((os.path.basename(a), glb(a)))
    sheet(rows, sys.argv[1])
