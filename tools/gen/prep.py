#!/usr/bin/env python3
"""prep.py [MESH ...]: turns the generated GLB files into clean, reduced, placed ones for `cook-asset extras`.

Reads tools/gen/models.tsv and data/raw/gen/glb, writes build/extras/mesh/NAME.glb (geometry only) and one line a model.
Columns: faces = where the raw model looks; front = where the game wants it (-z props, +z wall pieces); metres along axis x or y;
base foot (y = 0 below; the share `cut` of its height goes from under it), back (z = 0 behind) or face (z = 0 on the flat of the block, everything more than `cut` behind it goes);
keep = pieces smaller than this share of the whole diagonal are debris and go.

Levels 1 to 3 go to NAME.1.glb and so on. A coarse triangle often covers several islands of the picture and would smear them, so each
such triangle takes the picture of the place at its middle instead. build/extras/levels.tsv holds the error of each level in metres.
"""
import json, os, struct, subprocess, sys
from concurrent.futures import ProcessPoolExecutor
os.environ.setdefault("OPENBLAS_NUM_THREADS", "4")
import numpy as np
from PIL import Image, ImageDraw
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from turn import ROOT, glb

OUT = os.path.join(ROOT, "build/extras/mesh")
MAP = 2048
TURN = {"+z": 0, "+x": 1, "-z": 2, "-x": 3}


def write_glb(path, p, n, uv, t):
    b, views, acc = b"", [], []
    for a, kind, comp in ((p, "VEC3", 5126), (n, "VEC3", 5126), (uv, "VEC2", 5126), (t.reshape(-1), "SCALAR", 5125)):
        d = a.astype("<f4" if comp == 5126 else "<u4").tobytes()
        views.append({"buffer": 0, "byteOffset": len(b), "byteLength": len(d)})
        acc.append({"bufferView": len(views) - 1, "componentType": comp, "count": len(a), "type": kind})
        b += d
    acc[0]["min"], acc[0]["max"] = p.min(0).tolist(), p.max(0).tolist()
    j = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0]}], "nodes": [{"mesh": 0}], "buffers": [{"byteLength": len(b)}], "bufferViews": views, "accessors": acc,
         "meshes": [{"primitives": [{"attributes": {"POSITION": 0, "NORMAL": 1, "TEXCOORD_0": 2}, "indices": 3}]}]}
    s = json.dumps(j).encode()
    s += b" " * (-len(s) % 4)
    open(path, "wb").write(struct.pack("<3I", 0x46546C67, 2, 28 + len(s) + len(b)) + struct.pack("<2I", len(s), 0x4E4F534A) + s + struct.pack("<2I", len(b), 0x004E4942) + b)


def pieces(p, t):
    """A label for each triangle: which connected piece it belongs to, joined by position."""
    _, v = np.unique(np.round(p / 1e-5).astype(np.int64), axis=0, return_inverse=True)
    q = v.reshape(-1)[t]
    lab = np.arange(q.max() + 1)
    while True:
        m = lab[q].min(1)
        new = lab.copy()
        for k in range(3):
            np.minimum.at(new, q[:, k], m)
        new = new[new]
        if (new == lab).all():
            return lab[q[:, 0]]
        lab = new


def islands(uv, t, count):
    """The picture island of every vertex, and a map of them: 0 = none."""
    lab = np.arange(count)
    while True:
        m = lab[t].min(1)
        new = lab.copy()
        for k in range(3):
            np.minimum.at(new, t[:, k], m)
        new = new[new]
        if (new == lab).all():
            break
        lab = new
    _, lab = np.unique(lab, return_inverse=True)
    im = Image.new("I", (MAP, MAP))
    d = ImageDraw.Draw(im)
    for tri, l in zip((uv[t] * MAP).reshape(-1, 6).tolist(), lab[t[:, 0]].tolist()):
        d.polygon(tri, fill=l + 1)
    return lab + 1, np.asarray(im)


def nearest(q, cloud):
    """For each row of q the index of the closest row of the cloud."""
    out = np.empty(len(q), np.int64)
    c = cloud.astype(np.float32)
    cc = (c * c).sum(1)
    for i in range(0, len(q), 256):
        a = q[i:i + 256].astype(np.float32)
        out[i:i + 256] = (cc - 2 * a @ c.T).argmin(1)
    return out


def reduce(path, out, share, *more):
    """gltfpack down to `share` of the triangles. What its careful way leaves too heavy, such as loose petals, it does roughly."""
    want = share * sum(len(x["t"]) for x in glb(path))
    for rough in ([], ["-sa"]):
        subprocess.run(["gltfpack", "-i", path, "-o", out, "-noq", "-kn", "-km", "-kv", "-si", str(share), *more, *rough], check=True, stdout=subprocess.DEVNULL)
        if sum(len(x["t"]) for x in glb(out)) < want * 1.6:
            break
    return bool(rough)


def level(path, out, share, full, lab, chart):
    """Writes one coarser level and returns its error."""
    p, uv, t = full
    reduce(path, out, share, "-sp", "-se", "0.05")
    g = glb(out)[0]
    P, N, U, T = g["p"].astype(np.float64), g["n"], g["uv"].astype(np.float64), g["t"]
    order = np.argsort(uv[:, 0] + uv[:, 1] * 3.7)
    key = (uv[:, 0] + uv[:, 1] * 3.7)[order]
    own = lab[order[np.searchsorted(key, U[:, 0] + U[:, 1] * 3.7 - 1e-7).clip(0, len(key) - 1)]]
    inside = lambda u: chart[(u[..., 1] * MAP).astype(int).clip(0, MAP - 1), (u[..., 0] * MAP).astype(int).clip(0, MAP - 1)]
    mids = np.stack([U[T].mean(1), U[T[:, :2]].mean(1), U[T[:, 1:]].mean(1), U[T[:, ::2]].mean(1)], 1)
    good = (own[T] == own[T[:, :1]]).all(1) & (inside(mids) == own[T[:, :1]]).all(1)
    bad = T[~good]
    rng = np.random.default_rng(2)
    a = np.linalg.norm(np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]), axis=1)
    near = rng.choice(len(t), 90000, p=a / a.sum())
    cloud = p[t[near]].mean(1)
    c = P[bad].mean(1)
    k = near[nearest(c, cloud)]
    # Walk the plane of that small triangle out to the corners, then pull them in until they stay on its island.
    q0, e1, e2 = p[t[k, 0]], p[t[k, 1]] - p[t[k, 0]], p[t[k, 2]] - p[t[k, 0]]
    d11, d12, d22 = (e1 * e1).sum(1), (e1 * e2).sum(1), (e2 * e2).sum(1)
    det = np.maximum(d11 * d22 - d12 * d12, 1e-18)
    w = P[bad] - c[:, None]                      # directions from the middle
    x, y = np.einsum("nij,nj->ni", w, e1), np.einsum("nij,nj->ni", w, e2)
    b1, b2 = (x * d22[:, None] - y * d12[:, None]) / det[:, None], (y * d11[:, None] - x * d12[:, None]) / det[:, None]
    f1, f2 = uv[t[k, 1]] - uv[t[k, 0]], uv[t[k, 2]] - uv[t[k, 0]]
    step = b1[..., None] * f1[:, None] + b2[..., None] * f2[:, None]
    middle, home = uv[t[k]].mean(1), lab[t[k, 0]]
    size = np.full(len(bad), 1.0)
    for _ in range(9):
        u = middle[:, None] + step * size[:, None, None]
        ring = np.concatenate([u, (u + u[:, [1, 2, 0]]) / 2], 1)
        out_ = ((ring < 0) | (ring > 1)).any((1, 2)) | (inside(ring) != home[:, None]).any(1)
        if not out_.any():
            break
        size[out_] *= 0.6
    u = middle[:, None] + step * np.where(out_, 0.002, size)[:, None, None]
    n = len(P)
    P2, N2, U2 = np.concatenate([P, P[bad].reshape(-1, 3)]), np.concatenate([N, N[bad].reshape(-1, 3)]), np.concatenate([U, u.reshape(-1, 2).clip(0, 1)])
    T2 = np.concatenate([T[good], np.arange(len(bad) * 3).reshape(-1, 3) + n])
    ids, inv = np.unique(T2, return_inverse=True)
    write_glb(out, P2[ids], N2[ids], U2[ids], inv.reshape(-1, 3))
    # Both ways: where the coarse level strays from the model, and what of the model it lost.
    grain = (a.sum() / 2 / 90000) ** 0.5
    b = np.linalg.norm(np.cross(P[T[:, 1]] - P[T[:, 0]], P[T[:, 2]] - P[T[:, 0]]), axis=1)
    r = np.sort(rng.random((90000, 2)), 1)
    w = np.stack([r[:, 0], r[:, 1] - r[:, 0], 1 - r[:, 1]], 1)[..., None]
    mine = (P[T[rng.choice(len(T), 90000, p=b / b.sum())]] * w).sum(1)
    far = lambda x, y: float(np.quantile(np.linalg.norm(x - y[nearest(x, y)], axis=1), 0.97)) - grain
    return len(T2), (~good).mean(), max(0.002, far(mine[:4000], cloud), far(cloud[:4000], mine))


def model(row):
    """Makes one model and returns its name and errors."""
    name, src, faces, front, metres, axis, base, cut, keep, tris, _ = row
    q = glb(os.path.join(ROOT, f"data/raw/gen/glb/{src}.glb"))[0]
    p, n, uv, t = q["p"].astype(np.float64), q["n"], q["uv"], q["t"]
    k = (TURN[front] - TURN[faces]) % 4 * np.pi / 2
    r = np.round(np.array([[np.cos(k), 0, np.sin(k)], [0, 1, 0], [-np.sin(k), 0, np.cos(k)]]))
    p, n = p @ r.T, n @ r.T
    gone = 0
    if float(keep) > 0:
        lab, all_ = pieces(p, t), np.linalg.norm(np.ptp(p, 0))
        ok = np.zeros(len(t), bool)
        for l in np.unique(lab):
            s = lab == l
            if np.linalg.norm(np.ptp(p[t[s]].reshape(-1, 3), 0)) > float(keep) * all_:
                ok |= s
        gone = int((~ok).sum())
        t = t[ok]
    if base == "foot" and cut != "-":
        t = t[p[t][:, :, 1].min(1) > p[:, 1].min() + float(cut) * np.ptp(p[:, 1])]
    used = p[np.unique(t)]
    p *= float(metres) / np.ptp(used[:, "xyz".index(axis)])
    used = p[np.unique(t)]
    lo, hi = used.min(0), used.max(0)
    move = [-(lo[0] + hi[0]) / 2, -lo[1], -(lo[2] + hi[2]) / 2]
    if base in ("back", "face"):
        move[2] = -lo[2]
    if base == "face":
        tri = p[t]
        f = np.cross(tri[:, 1] - tri[:, 0], tri[:, 2] - tri[:, 0])
        a = np.linalg.norm(f, axis=1)
        flat = f[:, 2] > 0.97 * a
        h, e = np.histogram(tri[flat].mean(1)[:, 2], 60, weights=a[flat])
        move[2] = -(e[h.argmax()] + e[h.argmax() + 1]) / 2
    p += move
    if base != "foot" and cut != "-":
        t = t[p[t][:, :, 2].max(1) > -float(cut)]
    ids, inv = np.unique(t, return_inverse=True)
    p, n, uv, t = p[ids], n[ids], uv[ids], inv.reshape(-1, 3)
    path = os.path.join(OUT, name.replace("/", "_") + ".glb")
    write_glb(path + ".full.glb", p, n, uv, t)
    share = min(1, int(tris) / len(t))
    rough = reduce(path + ".full.glb", path, share)
    lab, chart = islands(uv, t, len(p))
    if rough:
        level(path + ".full.glb", path, share, (p, uv, t), lab, chart)      # with every triangle painted anew
    os.remove(path + ".full.glb")
    errors, note = [], ""
    for i, share in enumerate((0.45, 0.18, 0.06)):
        count, moved, e = level(path, path.replace(".glb", f".{i + 1}.glb"), share, (p, uv, t), lab, chart)
        errors.append(max(e, *errors, 0.002) if errors else e)
        if i == 2:
            errors[1] = max(errors[1], errors[2] / 4)     # the file bounds level 3 by four times level 2
        note += f"  {count} ({moved:.0%} repainted, {errors[-1] * 1000:.0f} mm)"
    z = glb(path)
    m = np.concatenate([x["p"] for x in z])
    print(f"{name}\t{sum(len(x['t']) for x in z)} of {len(t)} triangles, {gone} of debris gone\tlow {np.round(m.min(0), 3)} high {np.round(m.max(0), 3)}\n   {note}", flush=True)
    return name, *errors


def main():
    want = set(sys.argv[1:])
    os.makedirs(OUT, exist_ok=True)
    rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(ROOT, "tools/gen/models.tsv"))][1:]
    with ProcessPoolExecutor(4) as pool:
        levels = list(pool.map(model, [r for r in rows if not want or r[0] in want]))
    if not want:
        with open(os.path.join(ROOT, "build/extras/levels.tsv"), "w") as f:
            f.write("mesh\tlod1\tlod2\tlod3\n" + "".join("\t".join([r[0], *(f"{v:.4f}" for v in r[1:])]) + "\n" for r in levels))


if __name__ == "__main__":
    main()
