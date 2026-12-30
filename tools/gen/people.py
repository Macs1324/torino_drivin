#!/usr/bin/env python3
"""people.py [PERSON ...]: gives the generated people of tools/gen/people.tsv the skeleton of the Rocketbox avatars.

Reads data/raw/gen/people and data/cooked/work/people, writes build/people/PERSON.glb and PERSON.1.glb to .3.glb (coarser levels) for
`cook-asset actors`, PERSON.face.glb (the head alone) and build/people/homes.tsv for the same people without a coat, build/people/levels.tsv with the error of each level in metres, and the pictures in build/people/tex for `cook-asset people`.

The joints of the donor avatar move into the new body: arms and legs along the middle of what is seen of them, spine and head as deep in the
body as in the donor. Each vertex then takes the weights of the nearest donor skin that faces the same way. Skirts of coats hang between the thighs.
Columns: metres tall; faces = where the raw model looks; bulk = degrees the arms hang further out than the donor's, for thick clothes;
wears = what tells hair, skin, scarf and coat apart where their colours do not: scarf, long (hair on the shoulders), bob (to the jaw), fair, bald, bearded,
open (a throat between the points of a collar); and wool for a coat of coarse dots, see `calm`.
"""
import json, os, struct, sys
from concurrent.futures import ProcessPoolExecutor
os.environ.setdefault("OPENBLAS_NUM_THREADS", "4")
import numpy as np
from PIL import Image, ImageFilter
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from turn import ROOT, glb
from prep import TURN, islands, level, nearest, pieces, reduce, write_glb
sys.path.insert(0, os.path.join(ROOT, "tools/tex"))
import texlib
from texlib import blur, chain, colour_mips, lin, normal_arm_mips, save, to8

OUT = os.path.join(ROOT, "build/people")
texlib.OUT = os.path.join(OUT, "tex")
TRIANGLES = 30000
# Without the coat: the avatar whose clothes one has on at home, and the colour of its throat and of its hands.
HOME = {False: ("Male_Adult_02", (.465, .264, .156), (.610, .309, .223)), True: ("Female_Adult_14", (.432, .205, .106), (.610, .301, .191))}
LUMA = np.array([.2126, .7152, .0722], np.float32)
SIDES = ("L", "R")
FINGERS = [f"Finger{k}{e}" for k in range(5) for e in ("", "1", "2")]
CHAIN = ["Clavicle", "UpperArm", "Forearm", "Hand", *FINGERS, "Thigh", "Calf", "Foot", "Toe0"]
JOINTS = ["Pelvis", "Spine", "Spine1", "Spine2", "Neck", "Head", *(f"{s} {n}" for s in SIDES for n in CHAIN)]


def donor(name):
    """The avatar at rest in the space of the game (metres, looking to -z): skin with weights over JOINTS, and the frame of each joint."""
    b = open(os.path.join(ROOT, f"data/cooked/work/people/{name}.glb"), "rb").read()
    n = struct.unpack_from("<I", b, 12)[0]
    j, blob = json.loads(b[20:20 + n]), b[28 + n:]

    def acc(i):
        a = j["accessors"][i]; v = j["bufferViews"][a["bufferView"]]
        t = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
        w = {"SCALAR": 1, "VEC3": 3, "VEC4": 4, "MAT4": 16}[a["type"]]
        at, step = v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride", 0) or w * np.dtype(t).itemsize
        return np.ndarray((a["count"], w), t, blob, at, (step, np.dtype(t).itemsize)).astype(np.float64)

    def local(q):
        if "matrix" in q: return np.array(q["matrix"], float).reshape(4, 4).T
        m = np.eye(4); x, y, z, w = q.get("rotation", [0, 0, 0, 1])
        m[:3, :3] = [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)], [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)], [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]
        m[:3, :3] *= np.array(q.get("scale", [1, 1, 1])); m[:3, 3] = q.get("translation", [0, 0, 0])
        return m

    world, up = {}, {}
    todo = [(i, np.diag([-.01, .01, -.01, 1]), None) for i in j["scenes"][j.get("scene", 0)]["nodes"]]
    while todo:
        i, m, p = todo.pop()
        world[i], up[i] = m @ local(j["nodes"][i]), p
        todo += [(c, world[i], i) for c in j["nodes"][i].get("children", [])]
    own = lambda i: j["nodes"][i]["name"].replace("Bip02", "Bip01").replace("Bip01 ", "")
    frames = {}
    for i, m in world.items():
        if own(i) in JOINTS:
            f = m.copy(); f[:3, :3] /= np.linalg.norm(f[:3, :3], axis=0); frames[own(i)] = f
    kept = []
    for i in j["skins"][0]["joints"]:
        while own(i) not in JOINTS and up[i] is not None: i = up[i]
        kept.append(JOINTS.index(own(i)) if own(i) in JOINTS else 0)
    kept = np.array(kept)
    P, N, W, T = [], [], [], []
    for i, m in world.items():
        if "mesh" not in j["nodes"][i]: continue
        for q in j["meshes"][j["nodes"][i]["mesh"]]["primitives"]:
            a = q["attributes"]
            T.append(acc(q["indices"]).astype(int).reshape(-1, 3) + sum(map(len, P)))
            P.append(acc(a["POSITION"]) @ m[:3, :3].T + m[:3, 3]); N.append(acc(a["NORMAL"]) @ np.linalg.inv(m[:3, :3]))
            w = np.zeros((len(P[-1]), len(JOINTS)))
            jo, we = kept[acc(a["JOINTS_0"]).astype(int)], acc(a["WEIGHTS_0"])
            for k in range(4): np.add.at(w, (np.arange(len(w)), jo[:, k]), we[:, k])
            W.append(w)
    P, N, W = np.concatenate(P), np.concatenate(N), np.concatenate(W)
    return P, N / np.linalg.norm(N, axis=1, keepdims=True), W / W.sum(1, keepdims=True), frames, spray(P, np.concatenate(T))


def spray(p, t, count=200000):
    """Points all over a surface."""
    rng = np.random.default_rng(3)
    a = np.linalg.norm(np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]), axis=1)
    r = np.sort(rng.random((count, 2)), 1)
    return (p[t[rng.choice(len(t), count, p=a / a.sum())]] * np.stack([r[:, 0], r[:, 1] - r[:, 0], 1 - r[:, 1]], 1)[..., None]).sum(1)


def arc(a, b):
    """The shortest turn from direction a to direction b."""
    a, b = a / np.linalg.norm(a), b / np.linalg.norm(b)
    v, c = np.cross(a, b), a @ b
    k = np.array([[0, -v[2], v[1]], [v[2], 0, -v[0]], [-v[1], v[0], 0]])
    return np.eye(3) + k + k @ k / (1 + c)


def about_z(deg):
    c, s = np.cos(np.radians(deg)), np.sin(np.radians(deg))
    return np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]])


def slices(p, h):
    """For every centimetre of height the runs of the body across x: (low, high, middle of z)."""
    out = {}
    order = np.argsort(p[:, 1]); y = p[order, 1]
    for k in range(int(h * 100)):
        q = p[order[np.searchsorted(y, k * .01 - .004):np.searchsorted(y, k * .01 + .014)]]
        q = q[np.argsort(q[:, 0])]
        cut = np.nonzero(np.diff(q[:, 0]) > .012)[0] + 1
        out[k] = [(r[0, 0], r[-1, 0], (r[:, 2].min() + r[:, 2].max()) / 2) for r in np.split(q, cut) if len(r) > 5]
    return out


def along(line, at, step):
    """The point `step` metres further along a polyline than its point number `at`."""
    d = np.r_[0, np.cumsum(np.linalg.norm(np.diff(line, axis=0), axis=1))]
    return np.array([np.interp(d[at] + step, d, line[:, k]) for k in range(3)])


def fit(p, h, D, F):
    """Where each joint lies in the new body, and the height of the hem."""
    k = h / (D[:, 1].max())                       # the donor's size
    rows = slices(p, h)
    dense = lambda y, r: (lambda q: (q[:, 2].min() + q[:, 2].max()) / 2)(r[np.abs(r[:, 1] - y) < .012])
    at = {}
    for n in ("Pelvis", "Spine", "Spine1", "Spine2", "Neck", "Head"):
        d = F[n][:3, 3]
        near = lambda r, w: r[np.abs(r[:, 0]) < w]
        off = d[2] - dense(d[1], near(D, .09))
        at[n] = np.array([0, d[1] * k, dense(d[1] * k, near(p, .09)) + off * k])
    hem = max((r for r, runs in rows.items() if r < 62 * h / 1.7 and len([1 for a, b, _ in runs if a < 0 < b]) == 0 and sum(1 for a, b, _ in runs if abs(a + b) < .5) >= 2), default=0) * .01
    for s, side in zip(SIDES, (-1, 1)):
        # The donor looks to -z, so its left is -x.
        side = 1 if F[f"{s} Hand"][0, 3] > 0 else -1
        # The arm: the outermost run, from the finger tips up to where it meets the chest.
        line = []
        for r in sorted(rows):
            if r < 35 * h / 1.7: continue
            runs = [q for q in rows[r] if (q[0] + q[1]) * side > (.3 if line else .5)]
            if not runs:
                if line and r * .01 > line[-1][1] + .03: break
                continue
            a, b, z = max(runs, key=lambda q: (q[0] + q[1]) * side)
            if len(rows[r]) < 3 and b - a > .2: break
            line.append(((a + b) / 2, r * .01, z))
        line = np.array(line)
        for _ in range(8): line[1:-1] = (line[:-2] + line[1:-1] * 2 + line[2:]) / 4
        A = {n: F[f"{s} {n}"][:3, 3] for n in ("Clavicle", "UpperArm", "Forearm", "Hand")}
        fore, upper = np.linalg.norm(A["Hand"] - A["Forearm"]) * k, np.linalg.norm(A["Forearm"] - A["UpperArm"]) * k
        tips = D[(D[:, 0] * side > 0)]
        reach = (A["Hand"][1] - tips[np.abs(tips[:, 0]) > .45][:, 1].min()) * k
        up = lambda y: np.array([np.interp(y, line[:, 1], line[:, c]) for c in range(3)])
        wrist = up(line[0, 1] + reach * .97)
        i = np.argmin(np.abs(line[:, 1] - wrist[1]))
        room = np.linalg.norm(line[-1] - line[i])
        elbow = along(line, i, min(fore, room * .9))
        far = along(line, i, min(fore + upper * .6, room))
        d = (far - elbow) / np.linalg.norm(far - elbow)
        shoulder = elbow + d * upper
        shoulder[1] = min(shoulder[1], A["UpperArm"][1] * k)
        shoulder[0] = side * np.clip(shoulder[0] * side, .145 * h / 1.7, .2 * h / 1.7)
        mid = dense(shoulder[1], p[np.abs(p[:, 0] - shoulder[0]) < .05])
        shoulder[2] = (shoulder[2] + mid) / 2
        at[f"{s} UpperArm"], at[f"{s} Forearm"], at[f"{s} Hand"] = shoulder, elbow, wrist
        at[f"{s} Clavicle"] = np.array([A["Clavicle"][0] * k, A["Clavicle"][1] * k, at["Spine2"][2] + (A["Clavicle"][2] - F["Spine2"][2, 3]) * k])
        low = p[(p[:, 1] < line[0, 1] + .03) & (np.abs(p[:, 0] - line[0, 0]) < .06)]
        at[f"{s} tip"] = low.mean(0)
        # The leg below the hem.
        leg = np.array([((a + b) / 2, r * .01, z) for r in sorted(rows) if .06 * h < r * .01 < hem for a, b, z in rows[r] if (a + b) * side > 0 and abs(a + b) < .6])
        fy = np.polyfit(leg[:, 1], leg[:, 0], 1), np.polyfit(leg[:, 1], leg[:, 2], 2)
        hip, knee, foot = F[f"{s} Thigh"][:3, 3], F[f"{s} Calf"][:3, 3], F[f"{s} Foot"][:3, 3]
        on = lambda y: np.array([np.polyval(fy[0], y), y, dense(y, p[(p[:, 0] * side > 0) & (np.abs(p[:, 0]) < .3)]) if y < hem else np.polyval(np.polyfit(leg[:, 1], leg[:, 2], 1), y)])
        # As far before or behind the middle of the leg as in the donor.
        depth = lambda q: q[2] - dense(q[1], D[(D[:, 0] * side > 0) & (np.abs(D[:, 0]) < .3)])
        at[f"{s} Calf"] = on(knee[1] * k) + [0, 0, depth(knee) * k]
        sole = p[(p[:, 1] < .05 * h) & (p[:, 0] * side > 0)]
        long = np.ptp(sole[:, 2])
        at[f"{s} Foot"] = np.array([np.polyval(fy[0], foot[1] * k), foot[1] * k, sole[:, 2].max() - long * .27])
        toe = sole[sole[:, 2] < sole[:, 2].min() + long * .3]
        at[f"{s} Toe0"] = np.array([toe[:, 0].mean(), F[f"{s} Toe0"][1, 3] * k, sole[:, 2].min() + long * .27])
        at[f"{s} Thigh"] = np.array([side * np.clip(at[f"{s} Calf"][0] * side * .85, .07, .10) * h / 1.7, hip[1] * k, at["Pelvis"][2]])
    return at, hem, k


def frames(at, F, k, bulk):
    """The frames the new body rests in: the donor's, turned with each limb."""
    G = {n: F[n].copy() for n in JOINTS}
    for n in ("Pelvis", "Spine", "Spine1", "Spine2", "Neck", "Head"): G[n][:3, 3] = at[n]
    for s in SIDES:
        side = 1 if F[f"{s} Hand"][0, 3] > 0 else -1
        for n, to in (("Clavicle", None), ("UpperArm", "Forearm"), ("Forearm", "Hand"), ("Hand", "tip"), ("Thigh", "Calf"), ("Calf", "Foot"), ("Foot", "Toe0"), ("Toe0", None)):
            j = f"{s} {n}"
            r = np.eye(3)
            if to:
                old = (F[f"{s} {to}"][:3, 3] if to != "tip" else F[f"{s} Finger22"][:3, 3] * .75 + F[f"{s} Finger32"][:3, 3] * .25) - F[j][:3, 3]
                r = arc(old, at[f"{s} {to}"] - at[j])
            if n == "UpperArm": r = about_z(-bulk * side) @ r
            G[j][:3, :3], G[j][:3, 3] = r @ F[j][:3, :3], at[j]
        for n in FINGERS:
            G[f"{s} {n}"] = G[f"{s} Hand"] @ np.linalg.inv(F[f"{s} Hand"]) @ F[f"{s} {n}"]
            v = G[f"{s} {n}"][:3, 3] - at[f"{s} Hand"]
            G[f"{s} {n}"][:3, 3] = at[f"{s} Hand"] + v * k
    return G


def smooth(w, p, t, rounds):
    """Evens weights out over the mesh; vertices in one place stay together."""
    _, v = np.unique(np.round(p / 1e-5).astype(np.int64), axis=0, return_inverse=True)
    v = v.reshape(-1); n = v.max() + 1
    cnt = np.bincount(v, minlength=n).astype(float)
    x = np.stack([np.bincount(v, w[:, k], n) for k in range(w.shape[1])], 1) / cnt[:, None]
    e = np.unique(np.sort(np.concatenate([v[t[:, [0, 1]]], v[t[:, [1, 2]]], v[t[:, [2, 0]]]]), 1), axis=0)
    e = np.concatenate([e, e[:, ::-1]])
    deg = np.maximum(np.bincount(e[:, 0], minlength=n), 1)
    for _ in range(rounds):
        x = .5 * x + .5 * np.stack([np.bincount(e[:, 0], x[e[:, 1], k], n) if x[:, k].any() else x[:, k] for k in range(x.shape[1])], 1) / deg[:, None]
    return x[v]


def away(p, a, b):
    """Metres from every point to the line from `a` to `b`."""
    s = np.clip((p - a) @ (b - a) / ((b - a) @ (b - a)), 0, 1)
    return np.linalg.norm(p - a - s[:, None] * (b - a), axis=1)


def weigh(p, n, t, hem, D, Dn, W, F, G, at, k):
    """The weights of every vertex."""
    # The donor in the pose and size of the new body.
    size = np.diag([k, k, k, 1])
    M = np.stack([G[j] @ size @ np.linalg.inv(F[j]) for j in JOINTS])
    pose = np.einsum("vj,jab,vb->va", W, M, np.c_[D, np.ones(len(D))])[:, :3]
    turn = np.einsum("vj,jab,vb->va", W, M[:, :3, :3], Dn); turn /= np.linalg.norm(turn, axis=1, keepdims=True)
    q = np.c_[p, n * .035].astype(np.float32); c = np.c_[pose, turn * .035].astype(np.float32); cc = (c * c).sum(1)
    w = np.empty((len(p), len(JOINTS)))
    for i in range(0, len(q), 1024):
        d = (q[i:i + 1024] ** 2).sum(1)[:, None] + cc - 2 * q[i:i + 1024] @ c.T
        near = np.argpartition(d, 6, 1)[:, :6]
        s = 1 / (np.maximum(np.take_along_axis(d, near, 1), 0) + 1e-5)
        w[i:i + 1024] = np.einsum("nk,nkj->nj", s / s.sum(1, keepdims=True), W[near])
    J = {n_: i for i, n_ in enumerate(JOINTS)}
    # Fingers bend as one with the hand in most poses: soften the borders between them, not the hand itself.
    w = smooth(w, p, t, 6)
    # A wide coat comes near the hands: what is far from the bones of an arm does not move with it.
    for side in "LR":
        a, b, c = (G[f"{side} {n_}"][:3, 3] for n_ in ("UpperArm", "Forearm", "Hand"))
        reach = np.min([away(p, a, b), away(p, b, c), away(p, c, c + (c - b) / np.linalg.norm(c - b) * .2)], 0)
        off = (np.clip((reach - .085) / .03, 0, 1) * np.clip((b[1] + .12 - p[:, 1]) / .08, 0, 1))[:, None]
        mine = [i for i, n_ in enumerate(JOINTS) if n_.startswith(side) and any(k_ in n_ for k_ in ("Arm", "arm", "Hand", "Finger"))]
        w[:, J["Pelvis"]] += (w[:, mine] * off).sum(1)
        w[:, mine] *= 1 - off
    # The skirt of a coat: what lies outside the legs between hip and hem hangs from the hips and follows both thighs.
    hip = at["Pelvis"][1]
    if hem < hip - .1:
        ease = lambda x: (lambda c: c * c * (3 - 2 * c))(np.clip(x, 0, 1))
        arm = w[:, [i for i, n_ in enumerate(JOINTS) if any(a in n_ for a in ("Arm", "arm", "Hand", "Finger", "Clav"))]].sum(1)
        cloth = ease((p[:, 1] - hem + .012) / .01) * ease((hip + .12 - p[:, 1]) / .16) * (arm < .3)
        across = ease(p[:, 0] / .30 + .5)         # 0 at one hip, 1 at the other
        share = .72 * ease((hip + .06 - p[:, 1]) / .34)
        sk = np.zeros_like(w)
        left = "L" if F["L Hand"][0, 3] < 0 else "R"; right = "R" if left == "L" else "L"
        sk[:, J["Pelvis"]] = 1 - share; sk[:, J[f"{left} Thigh"]] = share * (1 - across); sk[:, J[f"{right} Thigh"]] = share * across
        w = w * (1 - cloth[:, None]) + sk * cloth[:, None]
    return w


# Four finger tips give their joints to the face: the finger goes with the joint before, and the runtime puts them where the head is
# (`FACE_*` in actors/anim.blood). Metres and shares agree with `Clips.face` there.
LIDS, EYES, JAW, LIPS = (JOINTS.index(n) for n in ("L Finger42", "L Finger32", "R Finger42", "R Finger32"))
LID, OPEN = .020, .5
soft = lambda x: (lambda c: c * c * (3 - 2 * c))(np.clip(x, 0, 1))


def marks(name):
    """Where eyes and mouth are, read from tools/gen/faces.tsv: millimetres to the left of the middle, and down from 30 mm under the crown."""
    rows = [l.split() for l in open(os.path.join(ROOT, "tools/gen/faces.tsv"))]
    m = dict(zip(rows[0][1:], map(float, next(r for r in rows if r[0] == name)[1:])))
    return [(m["eye1"], m["up1"], m["low1"]), (m["eye2"], m["up2"], m["low2"])], (m["mouth"], m["line"], m["half"])


def on_face(p, crown):
    """Millimetres across and down as `marks` has them."""
    return p[:, 0] * 1000, (crown - .03 - p[:, 1]) * 1000


def front_of(p, crown, name, known={}):
    """How far ahead the nose is, whatever hat or fringe is ahead of it: of the whole model, which is asked first, for its coarse levels too."""
    if name not in known:
        x, y = on_face(p, crown); my = marks(name)[1][1]
        known[name] = p[(np.abs(x) < 25) & (np.abs(y - my + 20) < 30)][:, 2].min()
    return known[name]


def lips(p, uv, crown, name, col):
    """The dark line between the lips: its height over x as a polynomial, and a spot of the picture as dark as a mouth."""
    _, (mx, my, half) = marks(name)
    im = np.asarray(col.convert("L").resize((1024, 1024), Image.LANCZOS).filter(ImageFilter.GaussianBlur(1.5))).astype(np.float32)
    x, y = on_face(p, crown); front = front_of(p, crown, name)
    light = im[(uv[:, 1] * 1024).astype(int).clip(0, 1023), (uv[:, 0] * 1024).astype(int).clip(0, 1023)]
    near = (p[:, 2] < front + .045) & (np.abs(x - mx) < half) & (np.abs(y - my) < 5)
    at, line = [], []
    for a in np.arange(-half * .8, half * .81, 4):
        i = np.nonzero(near & (np.abs(x - mx - a) < 2))[0]
        if len(i): k = i[np.argmin(light[i] + .8 * (y[i] - my) ** 2)]; at.append(a / half); line.append(y[k] - my)
    c = np.polyfit(at, np.clip(line, -4, 4), 2)
    i = np.nonzero((p[:, 2] < front + .05) & (np.abs(x - mx) < half) & (y > my - 32) & (y < my + 3))[0]
    return lambda q: my + np.clip(np.polyval(c, np.clip((q - mx) / half, -1.1, 1.1)), -4, 4), uv[i[np.argmin(light[i])]]


def open_mouth(p, n, uv, t, crown, name, line, dark):
    """Parts the skin along the line of the lips. Returns the mesh and for each vertex -1 on the upper lip's rim, 1 on the lower one's.
    Between the rims hangs a dark band, which has no height until the mouth opens."""
    _, (mx, my, half) = marks(name)
    p, n, uv = [list(v) for v in (p, n, uv)]
    P = np.array(p); x, y = on_face(P, crown); s = y - line(x)
    near = (P[:, 2] < front_of(P, crown, name) + .045) & (np.abs(x - mx) < half) & (np.abs(s) < 12)
    snap = near & (np.abs(s) < .35)
    for i in np.nonzero(snap)[0]: p[i] = p[i] + np.array([0, s[i] / 1000, 0])
    s = np.where(snap, 0, s)
    # Whatever lies on the line and is not made a twin stays above, also at a seam of the picture: rounding took some of it down with the jaw.
    side = {i: -1 for i in np.nonzero(snap)[0]}; twin, cut, band, out = {}, {}, [], []
    def add(a, b, f):
        p.append(p[a] * (1 - f) + p[b] * f); m = n[a] * (1 - f) + n[b] * f; n.append(m / np.linalg.norm(m)); uv.append(uv[a] * (1 - f) + uv[b] * f)
        return len(p) - 1
    def low(i):
        if i not in twin: twin[i] = add(i, i, 0); side[i] = -1; side[twin[i]] = 1
        return twin[i]
    def rim(a, b):
        k = (min(a, b), max(a, b))
        if k not in cut: cut[k] = add(a, b, s[a] / (s[a] - s[b])); low(cut[k])
        return cut[k]
    for tri in t:
        if not near[tri].all(): out.append(list(tri)); continue
        v = s[tri]
        if v.max() <= 0: out.append(list(tri)); continue
        if v.min() >= 0:
            on = [i for i in tri if s[i] == 0]
            out.append([low(i) if s[i] == 0 else i for i in tri])
            if len(on) == 2: band.append(on)
            continue
        up, down, on = [], [], []
        for k in range(3):
            a, b = tri[k], tri[(k + 1) % 3]
            if s[a] <= 0: up.append(a)
            if s[a] >= 0: down.append(low(a) if s[a] == 0 else a)
            if s[a] == 0: on.append(a)
            if s[a] * s[b] < 0: c = rim(a, b); up.append(c); down.append(twin[c]); on.append(c)
        for poly in (up, down): out += [[poly[0], poly[k], poly[k + 1]] for k in range(1, len(poly) - 1)]
        if len(on) == 2: band.append(on)
    for a, b in band:
        if p[a][0] > p[b][0]: a, b = b, a
        k = []
        for i, d in ((a, -1), (b, -1), (twin[a], 1), (twin[b], 1)):
            p.append(p[i]); n.append(np.array([0, 0, -1.])); uv.append(dark); side[len(p) - 1] = d; k.append(len(p) - 1)
        out += [[k[0], k[1], k[2]], [k[1], k[3], k[2]]]
    rims = np.zeros(len(p)); rims[list(side)] = list(side.values())
    return np.array(p), np.array(n), np.array(uv), np.array(out), rims


def split(t, new):
    """Triangles cut at the middles of their edges; `new` has for each of the three edges the number of its middle, or -1."""
    out = []
    for tri, m in zip(t, new):
        c = m >= 0
        if not c.any(): out.append(tri); continue
        if c.all(): out += [[tri[0], m[0], m[2]], [m[0], tri[1], m[1]], [m[2], m[1], tri[2]], list(m)]; continue
        k = int(np.argmax(c)) if c.sum() == 1 else int(np.argmin(c)) + 1
        tri, m = np.roll(tri, -(k % 3)), np.roll(m, -(k % 3))
        if c.sum() == 1: out += [[tri[0], m[0], tri[2]], [m[0], tri[1], tri[2]]]
        else: out += [[tri[0], m[0], tri[2]], [m[0], m[1], tri[2]], [m[0], tri[1], m[1]]]
    return np.array(out)


def finer(p, n, uv, t, crown, name):
    """Splits triangles round eyes and mouth until they are small enough to blink and speak. Corners in one place are split alike."""
    eyes, (mx, my, half) = marks(name)
    front = front_of(p, crown, name) + .045
    for _ in range(4):
        e = np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]), 1)
        a, b = p[e[:, 0]], p[e[:, 1]]
        mid = (a + b) / 2
        x, y = on_face(mid, crown)
        near = np.min([np.maximum(np.abs(x - ex) - 18, np.maximum(up - 7 - y, y - low - 3)) for ex, up, low in eyes] + [np.maximum(np.abs(x - mx) - half - 3, np.maximum(my - 5 - y, y - my - 6))], 0)
        want = 2.6 + .6 * np.maximum(near, 0)
        cut = (np.linalg.norm(a - b, axis=1) * 1000 > want) & (near < 9) & (mid[:, 2] < front)
        if not cut.any(): break
        # The same in every triangle that has the edge, also across a seam of the picture.
        key = np.unique((mid * 1e6).round().astype(np.int64), axis=0, return_inverse=True)[1].reshape(-1)
        cut = np.bincount(key, cut)[key] > 0
        ids, at = np.unique(e[cut], axis=0, return_inverse=True)
        new = np.full(len(e), -1); new[cut] = len(p) + at.reshape(-1)
        half_ = lambda v: (v[ids[:, 0]] + v[ids[:, 1]]) / 2
        nn = half_(n); nn /= np.linalg.norm(nn, axis=1, keepdims=True)
        p, n, uv = np.concatenate([p, half_(p)]), np.concatenate([n, nn]), np.concatenate([uv, half_(uv)])
        t = split(t, new.reshape(3, -1).T)
    return p, n, uv, t


def features(p, w, crown, name, line, rims):
    """The shares of lids, eyes, jaw and lips at each vertex, taken from the head. `rims` is what `open_mouth` says."""
    w = w.copy()
    for j in (LIDS, EYES, JAW, LIPS): w[:, j - 1] += w[:, j]; w[:, j] = 0
    eyes, (mx, my, half) = marks(name)
    x, y = on_face(p, crown)
    front = front_of(p, crown, name)
    face = 1 - soft((p[:, 2] - front - .045) / .02)
    lids, gaze = np.zeros(len(p)), np.zeros(len(p))
    for ex, up, low in eyes:
        u = np.abs(x - ex) / 17
        corner = low - 2.2
        top, bottom = up + (corner - up) * np.minimum(u, 1) ** 2, low + (corner - low) * np.minimum(u, 1) ** 2
        gap = np.maximum(bottom - top, 0)
        down = np.where(y > top, np.clip(bottom - y, 0, None), gap * (1 - soft((top - y) / 11)))
        lids = np.maximum(lids, .94 * down * (u < 1) / (LID * 1000))
        r = np.hypot(x - ex, (y - (up + low) / 2) * .8)
        inside = np.clip(np.minimum(y - top, bottom - y) / 1.6 + .25, 0, 1)
        gaze = np.maximum(gaze, .5 * (1 - soft((r - 5.5) / 7)) * inside)
    u, d = np.abs(x - mx) / half, np.where(rims != 0, rims * .01, y - line(x))
    lip, chin = np.clip(1 - u ** 2, 0, 1) ** .7, 1 - soft((u - .9) / 1.1)
    jaw = np.where(d > 0, (lip + (chin - lip) * soft(d / 14)) * (1 - soft((d - 42) / 26)), 0) * OPEN
    round_ = .5 * np.exp(-(d / 11) ** 2) * (1 - soft((u - .8) / .8))
    head = JOINTS.index("Head")
    for j, share in ((LIDS, lids), (EYES, gaze), (JAW, jaw), (LIPS, round_)):
        w[:, j] = share * face * w[:, head]
    w[:, head] -= w[:, [LIDS, EYES, JAW, LIPS]].sum(1)
    return np.maximum(w, 0)


def four(w):
    o = np.argsort(-w, 1)[:, :4]; v = np.take_along_axis(w, o, 1)
    return o, v / v.sum(1, keepdims=True)


def write(path, p, n, uv, t, w, G):
    """A GLB like those of the avatars: centimetres, looking to +z, one skin over a flat set of joints, in the order of JOINTS."""
    flip = np.array([-100., 100, -100])
    jo, we = four(w)
    b, views, acc = b"", [], []

    def put(a, kind, comp):
        nonlocal b
        d = a.astype({5126: "<f4", 5125: "<u4", 5121: "u1"}[comp]).tobytes()
        views.append({"buffer": 0, "byteOffset": len(b), "byteLength": len(d)}); acc.append({"bufferView": len(views) - 1, "componentType": comp, "count": len(a), "type": kind})
        b += d + b"\0" * (-len(d) % 4)
        return len(acc) - 1

    at = {"POSITION": put(p * flip, "VEC3", 5126), "NORMAL": put(n * [-1, 1, -1], "VEC3", 5126), "TEXCOORD_0": put(uv, "VEC2", 5126), "JOINTS_0": put(jo, "VEC4", 5121), "WEIGHTS_0": put(we, "VEC4", 5126)}
    acc[0]["min"], acc[0]["max"] = (p * flip).min(0).tolist(), (p * flip).max(0).tolist()
    ix = put(t.reshape(-1), "SCALAR", 5125)
    back = np.diag([-100., 100, -100, 1])
    world = {}
    for j in JOINTS:
        m = back @ G[j]; m[:3, :3] /= np.linalg.norm(m[:3, :3], axis=0); world[j] = m
    up = {j: ("Pelvis" if j == "Spine" else "Spine" if j == "Spine1" else "Spine1" if j == "Spine2" else "Spine2" if j == "Neck" else "Neck" if j == "Head" else None) for j in JOINTS}
    for s in SIDES:
        up.update({f"{s} Clavicle": "Neck", f"{s} UpperArm": f"{s} Clavicle", f"{s} Forearm": f"{s} UpperArm", f"{s} Hand": f"{s} Forearm", f"{s} Thigh": "Spine", f"{s} Calf": f"{s} Thigh", f"{s} Foot": f"{s} Calf", f"{s} Toe0": f"{s} Foot"})
        for f in range(5):
            up.update({f"{s} Finger{f}": f"{s} Hand", f"{s} Finger{f}1": f"{s} Finger{f}", f"{s} Finger{f}2": f"{s} Finger{f}1"})
    nodes = []
    for j in JOINTS:
        m = world[j] if up[j] is None else np.linalg.inv(world[up[j]]) @ world[j]
        q = {"name": f"Bip01 {j}", "matrix": m.T.reshape(-1).tolist()}
        kids = [JOINTS.index(c) for c in JOINTS if up[c] == j]
        if kids: q["children"] = kids
        nodes.append(q)
    nodes.append({"name": "body", "mesh": 0, "skin": 0})
    inv = put(np.stack([np.linalg.inv(world[j]).T.reshape(-1) for j in JOINTS]), "MAT4", 5126)
    name = os.path.basename(path).split(".")[0]
    j = {"asset": {"version": "2.0"}, "scene": 0, "scenes": [{"nodes": [0, len(nodes) - 1]}], "nodes": nodes, "buffers": [{"byteLength": len(b)}], "bufferViews": views, "accessors": acc, "materials": [{"name": f"{name}_whole"}],
         "skins": [{"joints": list(range(len(JOINTS))), "inverseBindMatrices": inv}], "meshes": [{"primitives": [{"attributes": at, "indices": ix, "material": 0}]}]}
    s = json.dumps(j).encode(); s += b" " * (-len(s) % 4)
    open(path, "wb").write(struct.pack("<3I", 0x46546C67, 2, 28 + len(s) + len(b)) + struct.pack("<2I", len(s), 0x4E4F534A) + s + struct.pack("<2I", len(b), 0x004E4942) + b)


def placed(src, metres, faces):
    """The raw model on the ground in the space of the game, without debris."""
    q = glb(os.path.join(ROOT, f"data/raw/gen/people/{src}.glb"))[0]
    p, n, uv, t = q["p"].astype(np.float64), q["n"].astype(np.float64), q["uv"].astype(np.float64), q["t"]
    a = (TURN["-z"] - TURN[faces]) % 4 * np.pi / 2
    r = np.round(np.array([[np.cos(a), 0, np.sin(a)], [0, 1, 0], [-np.sin(a), 0, np.cos(a)]]))
    p, n = p @ r.T, n @ r.T
    lab = pieces(p, t); size = np.bincount(lab)
    t = t[size[lab] > .004 * len(t)]
    ids, inv = np.unique(t, return_inverse=True)
    p, n, uv, t = p[ids], n[ids], uv[ids], inv.reshape(-1, 3)
    p *= metres / np.ptp(p[:, 1])
    feet = p[p[:, 1] < p[:, 1].min() + .05]
    p -= [(feet[:, 0].min() + feet[:, 0].max()) / 2, p[:, 1].min(), (feet[:, 2].min() + feet[:, 2].max()) / 2 + .02]
    return p, n, uv, t, q


def tidy(P, k, among, cell=.006, least=60):
    """Spots of one kind in the midst of another, on the points `among`: each becomes what surrounds it. Works on cells of 6 mm; a patch of
    fewer than `least` cells that hang together is a spot."""
    lo = P[among].min(0) - 2 * cell
    at = ((P[among] - lo) / cell).astype(int); n = at.max(0) + 3
    flat = np.ravel_multi_index(at.T, n)
    votes = np.stack([np.bincount(flat[k[among] == v], minlength=n.prod()) for v in (0, 85, 170, 255)], -1).astype(np.float32).reshape(*n, 4)
    full = votes.sum(-1) > 0
    kind = np.where(full, votes.argmax(-1), -1)
    mark = np.where(full, np.arange(n.prod()).reshape(n), -1)
    sides = [(a, d) for a in range(3) for d in (-1, 1)]
    while True:
        old = mark
        for a, d in sides: mark = np.where(full & (np.roll(kind, d, a) == kind), np.maximum(mark, np.roll(mark, d, a)), mark)
        if (mark == old).all(): break
    count = np.bincount(mark[full], minlength=n.prod())
    small = full & (count[np.maximum(mark, 0)] < least)
    good = np.eye(4, dtype=np.float32)[np.maximum(kind, 0)] * (full & ~small)[..., None]
    for _ in range(60):
        if not small.any(): break
        near = sum(np.roll(good, d, a) for a, d in sides)
        done = small & (near.sum(-1) > 0)
        if not done.any(): break
        kind = np.where(done, near.argmax(-1), kind); small &= ~done
        good = np.where(done[..., None], np.eye(4, dtype=np.float32)[np.maximum(kind, 0)], good)
    # And edges without teeth.
    soft = np.eye(4, dtype=np.float32)[np.maximum(kind, 0)] * full[..., None]
    for a in range(3): soft = soft + np.roll(soft, 1, a) + np.roll(soft, -1, a)
    kind = np.where(full, soft.argmax(-1), kind)
    k[among] = np.array([0, 85, 170, 255], np.uint8)[kind.reshape(-1)[flat]]


def P_at(P, at, n): return np.stack([np.bincount(at, P[:, i], n) for i in range(3)], 1) / np.bincount(at, minlength=n)[:, None]


def settle(P, C, k, neck, fixed, cell=.003, sure=3, width=11.0, rounds=500):
    """Moves the borders between kinds to where the colour changes. Within `sure` cells of a border nothing is certain: there every cell asks its
    neighbours, those of its own colour most, until all agree. The points `fixed` stay
    what they are. Returns for each point the shares of the four kinds."""
    lo = P.min(0) - 2 * cell
    q = ((P - lo) / cell).astype(np.int64); n = q.max(0) + 3
    flat = np.ravel_multi_index(q.T, n)
    ids, at = np.unique(flat, return_inverse=True); at = at.reshape(-1); N = len(ids)
    has = np.bincount(at, minlength=N)
    colour = np.stack([np.bincount(at, C[:, i], N) for i in range(3)], 1) / has[:, None] * (.6, 1.5, 1.5)
    votes = np.stack([np.bincount(at[k == v], minlength=N) for v in KINDS], 1)
    mine = votes.argmax(1)
    step = np.array([(a, b, c) for a in (-1, 0, 1) for b in (-1, 0, 1) for c in (-1, 0, 1) if (a, b, c) > (0, 0, 0)])
    A, B, L = [], [], []
    for d in step:
        to = ids + np.ravel_multi_index(d + 1, n) - np.ravel_multi_index((1, 1, 1), n)
        i = np.searchsorted(ids, to).clip(0, N - 1); ok = np.nonzero(ids[i] == to)[0]
        A.append(ok); B.append(i[ok]); L.append(np.full(len(ok), 1 / np.linalg.norm(d)))
    A, B, L = np.concatenate(A), np.concatenate(B), np.concatenate(L)
    open_ = votes.max(1) < .85 * has
    for _ in range(sure):
        edge = open_.copy(); differ = (mine[A] != mine[B]) | open_[A] | open_[B]
        edge[A[differ]] = True; edge[B[differ]] = True; open_ = edge
    held = np.bincount(at, fixed, N) > .5 * has; open_ &= ~held
    w = L * np.exp(-((colour[A] - colour[B]) ** 2).sum(1) / width ** 2) + 1e-4
    A0, B0 = A, B; use = open_[A] | open_[B]; A, B, w = A[use], B[use], w[use]
    # What it was counts a little, so that nothing spreads where all have one colour.
    was = np.eye(4)[mine]; x = was.copy(); total = np.bincount(A, w, N) + np.bincount(B, w, N) + .02
    for _ in range(rounds):
        y = np.stack([np.bincount(A, w * x[B, i], N) + np.bincount(B, w * x[A, i], N) for i in range(4)], 1)
        x = np.where(open_[:, None], (y + .02 * was) / total[:, None], x)
    # What is left of another colour in the midst of the coat is a fold of it, or a button.
    kind = x.argmax(1); mark = np.arange(N); same = kind[A0] == kind[B0]; a, b = A0[same], B0[same]
    while True:
        old = mark.copy(); np.minimum.at(mark, a, old[b]); np.minimum.at(mark, b, old[a]); mark = mark[mark]
        if (mark == old).all(): break
    count, other = np.bincount(mark, minlength=N), np.zeros(N)
    for a, b in ((A0[~same], B0[~same]), (B0[~same], A0[~same])): np.add.at(other, mark[a], (kind[b] == 3) * 2. - 1)
    fold = ~held & ((kind == 1) | (kind == 2)) & (count[mark] < 350) & (other[mark] > 0)
    x[fold] = np.eye(4)[3]
    # Nor does hair grow where no hair is around.
    lone = ~held & (kind == 1) & (count[mark] < 350) & (P_at(P, at, N)[:, 1] < neck - .12) & ~fold
    x[lone] = np.eye(4)[2]
    # A point is somewhere in its cell: shaken, the cells leave no steps.
    shaken = np.ravel_multi_index(((P + np.random.default_rng(8).uniform(-.8, .8, P.shape) * cell - lo) / cell).astype(np.int64).T, n)
    i = np.searchsorted(ids, shaken).clip(0, N - 1)
    return x[np.where(ids[i] == shaken, i, at)]


KINDS = (0, 85, 170, 255)


def kinds(q, p, uv, t, w, at, hem, long, size, wears=""):
    """What each texel shows, as the alpha of the colour map: 0 skin, 1/3 hair, 2/3 other clothes, 1 the coat or whatever is worn on top."""
    rng = np.random.default_rng(5)
    a = np.linalg.norm(np.cross(p[t[:, 1]] - p[t[:, 0]], p[t[:, 2]] - p[t[:, 0]]), axis=1) + 1e-7
    f = t[np.repeat(np.arange(len(t)), 1 + rng.poisson(a / a.sum() * 5_000_000))]
    r = np.sort(rng.random((len(f), 2)), 1); b = np.stack([r[:, 0], r[:, 1] - r[:, 0], 1 - r[:, 1]], 1)
    mix = lambda x: (x[f] * b[..., None]).sum(1)
    of = lambda *names: w[:, [i for i, n in enumerate(JOINTS) if any(k in n for k in names)]].sum(1)
    P, U = mix(p), mix(uv)
    F = mix(np.stack([of("Head"), of("Hand", "Finger"), of("Arm", "arm")], 1))
    ycc = np.asarray(q["col"].convert("RGB").resize((size, size), Image.LANCZOS).filter(ImageFilter.GaussianBlur(size / 1024)).convert("YCbCr")).astype(np.float32)
    ix = (U[:, 1] * size).astype(int).clip(0, size - 1) * size + (U[:, 0] * size).astype(int).clip(0, size - 1)
    C = ycc.reshape(-1, 3)[ix]
    head, crown = at["Head"], p[:, 1].max()
    tall = crown - head[1]
    face = (F[:, 0] > .8) & (np.abs(P[:, 0]) < .045) & (P[:, 1] > head[1] + .25 * tall) & (P[:, 1] < head[1] + .55 * tall)
    face &= P[:, 2] < np.quantile(P[face, 2], .4)
    skin, mane = np.median(C[face], 0), np.median(C[P[:, 1] > crown - .03], 0)
    chest = (F[:, 0] < .2) & (F[:, 1] < .2) & (P[:, 1] > max(hem, at["Pelvis"][1]) + .05) & (P[:, 1] < head[1] - .25)
    coat = np.median(C[chest], 0)
    far = lambda c, k: np.linalg.norm((C - c) * k, axis=1)
    k = np.full(len(P), 170, np.uint8)
    k[((P[:, 1] > hem - .01) | (F[:, 2] > .5)) & (P[:, 1] < head[1] + .02) & (far(coat, (.22, 1, 1)) < 15)] = 255
    # At the back, the sides and the arms there is nothing else to see than a light coat, in the sun or in a fold; black ones look like trousers.
    if coat[0] > 70: k[(P[:, 1] > hem + .01) & (P[:, 1] < head[1] - .2) & ((P[:, 2] > at["Pelvis"][2] + .03) | (np.abs(P[:, 0]) > .15)) & (F[:, 1] < .5) & (far(coat, (0, 1, 1)) < 24)] = 255
    top = (F[:, 0] > .45) | (P[:, 1] > head[1] - .20)
    # Hair on the shoulders: only of women, and only where it is plainly no coat.
    # Over a black coat the tint tells.
    plain = far(mane, (.45, 1, 1)) * 1.8 < far(coat, (.45, 1, 1))
    black = coat[0] < 60 and np.linalg.norm((mane - coat)[1:]) > 4
    fall = (P[:, 1] > head[1] - .48) & (P[:, 1] <= head[1]) & (F[:, 2] < .5) & black & long & (far(mane, (0, 1, 1)) < far(coat, (0, 1, 1)))
    top &= (P[:, 1] > head[1]) | (long & plain)
    k[top & (far(mane, (.45, 1, 1)) < far(coat, (.45, 1, 1))) & (far(mane, (.3, 1, 1)) < 20)] = 85
    k[fall] = 85
    k[(F[:, 0] > .75) & (P[:, 1] > head[1] + .2 * tall)] = 85
    like = far(skin, (.3, 1, 1)) < 21
    k[((F[:, 0] > .5) | (F[:, 1] > .5)) & like & (far(skin, (.6, 1, 1)) < far(mane, (.6, 1, 1)))] = 0
    # Eyes, brows and lips belong to the face.
    k[(F[:, 0] > .8) & (np.abs(P[:, 0]) < .05) & (P[:, 1] > head[1] + .1 * tall) & (P[:, 1] < head[1] + .58 * tall) & (P[:, 2] < np.quantile(P[face, 2], .9) + .02)] = 0
    # A nostril or the corner of a mouth is no cloth, however low the head hangs: on the head whatever has the tint of skin is skin.
    k[(F[:, 0] > .6) & (k > 85) & (far(skin, (0, 1, 1)) < np.minimum(far(coat, (0, 1, 1)), 16))] = 0
    # On top of a dark head there is only hair, white as a spot may be.
    front = np.quantile(P[face, 2], .5) if face.any() else head[2]
    # But a forehead ends where the hair begins, not at a height: the line showed across it.
    brow = (P[:, 1] < head[1] + .92 * tall) & (P[:, 2] < front + .05) & (C[:, 0] > skin[0] - 45) & (far(skin, (0, 1, 1)) < 14)
    if mane[0] < 90: k[(F[:, 0] > .75) & (P[:, 1] > head[1] + .74 * tall) & ~brow] = 85
    oval = (F[:, 0] > .5) & (((P[:, 0] / .068) ** 2 + ((P[:, 1] - head[1] - .30 * tall) / (.40 * tall)) ** 2) < 1) & (P[:, 2] < front + .055)
    if "fair" in wears:
        # Fair hair has the colour of skin: only the oval of the face is a face.
        k[(F[:, 0] > .75) & (P[:, 1] > head[1] - .02) & (k == 0) & ~oval] = 85
        k[oval & (far(skin, (.6, 1, 1)) < 26)] = 0
    if "bald" in wears: k[(F[:, 0] > .6) & (k == 85)] = 0
    if "bearded" in wears: k[(F[:, 0] > .4) & (P[:, 1] > head[1] - .03) & (P[:, 2] < front + .09) & (k > 85) & (C[:, 0] < skin[0] - 35)] = 85
    # Hair ends at the nape; only long hair goes on.
    low = P[:, 1] < head[1] + (.02 if "long" in wears else -.055 if "bob" in wears else .035)
    dress = np.where(far(coat, (.45, 1, 1)) < 22, 255, 170).astype(np.uint8)
    if "long" not in wears: k = np.where(low & ((P[:, 2] > front + .09) | (P[:, 1] < head[1] + .02)) & (k == 85) & ("bearded" not in wears or P[:, 2] > front + .09), dress, k)
    else:
        back = (P[:, 2] > front + .07) & (P[:, 1] > head[1] - .05) & (P[:, 1] < head[1] + .25 * tall) & (F[:, 0] + F[:, 1] > .1)
        k[back & (k != 0) & (far(mane, (.45, 1, 1)) < 30)] = 85
    if "bob" in wears: k[(P[:, 1] < head[1] + .045) & ~low & (P[:, 2] > front + .035) & (k > 85) & (far(mane, (.45, 1, 1)) < np.minimum(far(coat, (.45, 1, 1)), 32))] = 85
    if "scarf" in wears:
        # What is wound about the neck is one thing, whichever of its folds looks like the coat, the hair or a chin.
        ring = (P[:, 1] > head[1] - .30) & (P[:, 1] < head[1] + np.where((P[:, 2] > front + .07) & ("long" not in wears), .08, .05)) & (np.abs(P[:, 0]) < .13)
        knot = ring & (np.abs(P[:, 0]) < .035) & (P[:, 1] < head[1] - .05) & (P[:, 1] > head[1] - .15) & (P[:, 2] < front + .06)
        wool = np.median(C[knot], 0)
        mine = ring & (far(wool, (.6, 1.6, 1.6)) < far(coat, (.6, 1.6, 1.6))) & (far(wool, (.4, 1, 1)) < 30)
        # Where the scarf has a colour of its own the tint tells it from the collar and from the hair, in every light.
        tint = lambda c: far(c, (.15, 1, 1))
        if np.linalg.norm((wool - coat)[1:]) > 5: mine &= (tint(wool) < tint(coat)) | (P[:, 2] < front + .07)
        if np.linalg.norm((wool - mane)[1:]) > 5: k[mine & (k == 85) & (P[:, 1] < head[1] + .08) & (tint(wool) < .7 * tint(mane))] = 170
        mine &= ~((k == 0) & (P[:, 1] > head[1] - .03)) & ~(("long" in wears) & (far(mane, (.45, 1, 1)) < far(wool, (.45, 1, 1))))
        if "long" not in wears: k[ring & (k == 170) & ~mine & (P[:, 2] > front + .07) & (P[:, 1] < head[1] + .06) & (tint(coat) < tint(wool))] = 255
        k[mine & ((k != 85) | (P[:, 1] < head[1] + .02))] = 170
        k[ring & (k == 0) & (P[:, 1] < head[1] - .06)] = 170
        # The collar behind it is the coat's.
        k[ring & (k == 170) & ~mine & (P[:, 2] > front + .07) & (P[:, 1] < head[1] + .03) & (far(coat, (.3, 1.6, 1.6)) < far(wool, (.3, 1.6, 1.6)))] = 255
        k[ring & (k == 255) & (P[:, 1] > head[1] - .07) & (np.abs(P[:, 0]) < .055) & (P[:, 2] < front + .1)] = 170
    # A shaved jaw in the shade is no beard: half of it shone like hair, with a hard edge.
    if not long and "bearded" not in wears: k[(k == 85) & (F[:, 0] > .4) & (P[:, 1] < head[1] + .22 * tall) & (P[:, 2] < front + .09)] = 0
    if long: k[(k == 85) & (F[:, 0] > .4) & (P[:, 1] < head[1] + .22 * tall) & (P[:, 2] < front + .07) & (far(skin, (0, 1, 1)) < .8 * far(mane, (0, 1, 1)))] = 0
    # Nor is it the coat, where no scarf reaches it.
    if "scarf" not in wears: k[(k > 85) & (F[:, 0] > .6) & (P[:, 1] > head[1] - .03) & (P[:, 2] < front + .10) & (far(skin, (0, 1, 1)) < far(coat, (0, 1, 1)))] = 0
    # Under a bob the tint tells the rim of the collar from the tips of the hair, light as both may be.
    if "bob" in wears and "scarf" not in wears: k[(k == 85) & (P[:, 1] < head[1] + .06) & (P[:, 2] > front + .035) & (far(coat, (0, 1, 1)) < .6 * far(mane, (0, 1, 1)))] = 255
    # In a fold the coat is dark, on its edge light, but its hue stays.
    hue = lambda c: (c[..., 1:] - 128) / np.maximum(c[..., :1], 12)
    tone = lambda c: np.linalg.norm(hue(C) - hue(c[None]), axis=1)
    own = hue(coat[None])[0]; strong = np.linalg.norm(own)
    if strong > .1:
        near = np.linalg.norm(hue(C) - own, axis=1)
        k[(k == 170) & (P[:, 1] < head[1] + (.02 if "scarf" in wears else .08)) & (P[:, 1] > hem) & (F[:, 1] < .5) & (near < (.4 if "scarf" in wears else .65) * strong)
          & ("scarf" not in wears or (near < .7 * np.linalg.norm(hue(C) - hue(wool[None]), axis=1)) & ~((np.abs(P[:, 0]) < .055) & (P[:, 1] > head[1] - .15)))] = 255
    if long and "scarf" in wears: k[(k == 85) & (P[:, 1] < head[1] - .14) & (P[:, 2] < front + .09)] = 255
    # With the hair in a knot the neck is bare behind the ear: dark as it is there, it has the tint of skin.
    if "knot" in wears: k[(k == 85) & (F[:, 0] > .4) & (P[:, 1] < head[1] + .42 * tall) & (P[:, 2] < front + .135) & (tone(skin) < tone(mane))] = 0
    ropes = np.zeros(len(P), bool)
    # The last strands of long hair lie on the back of the coat like ropes.
    if "long" in wears and coat[0] < 60:
        i = np.nonzero((np.abs(P[:, 0]) < .16) & (P[:, 1] < head[1] - .18) & (P[:, 1] > head[1] - .42) & (P[:, 2] > at["Spine2"][2] + .03) & (F[:, 2] < .5) & (k == 255))[0]
        x_, y_ = ((P[i, 0] + .2) / .004).astype(int), ((head[1] - P[i, 1]) / .004).astype(int)
        back = np.full((100, 130), np.nan); np.fmax.at(back, (x_, y_), P[i, 2])
        around = np.stack([np.roll(back, d, 0) for d in range(-9, 10)])
        around = np.median(np.nan_to_num(around, nan=9), 0)
        ropes[i[P[i, 2] > around[x_, y_] + .0035]] = True
    # Between the points of an open collar there is a throat, and beside it no more skin.
    if "open" in wears:
        k[(k > 85) & (np.abs(P[:, 0]) < .045) & (P[:, 1] > head[1] - .17) & (P[:, 1] < head[1]) & (P[:, 2] < front + .10) & (far(skin, (.1, 1, 1)) < far(coat, (.1, 1, 1)))] = 0
        k[(k == 0) & (P[:, 1] < head[1] + .07) & (P[:, 2] > front + .02) & (far(skin, (0, 1, 1)) > 11) & (C[:, 0] > 60)] = 170
        k[(k == 0) & (P[:, 1] < head[1] - .03) & (np.abs(P[:, 0]) > .064) & (F[:, 1] < .5) & (P[:, 1] > head[1] - .2)] = 255
    tidy(P, k, np.nonzero((P[:, 1] > head[1] - .36) & (F[:, 2] < .6))[0])
    k[ropes] = 85
    share = settle(P, C, k, head[1], ropes)
    m = np.stack([np.bincount(ix, share[:, i], size * size) for i in range(4)], 1).astype(np.float32)
    m = m.reshape(size, size, 4)
    ok = m.sum(-1) > 0
    m = np.stack([blur(m[..., i], 1.2) for i in range(4)], -1)
    known = m.sum(-1) > 1e-6
    return np.where(known, np.array([0, 85, 170, 255], np.float32)[m.argmax(-1)], 170), ok


def dyed(rgb, kind):
    """The painter left white spots where curls overlap: in dark hair they take the colour of the hair around them. Returns how many texels did."""
    hair = kind == 85
    if not hair.any(): return rgb, 0
    luma = rgb @ np.array([.2126, .7152, .0722], np.float32)
    mean = np.median(luma[hair])
    # Grey hair is meant to have white strands.
    tint = np.median(1 - rgb[hair].min(-1) / np.maximum(rgb[hair].max(-1), 1e-4))
    if mean > .10 or (mean > .03 and tint < .3): return rgb, 0
    spot = hair & (luma > max(4.5 * mean, .09)) & (rgb.min(-1) > .55 * rgb.max(-1))
    # Their rims are half white.
    wide = hair & (blur(spot.astype(np.float32), 2.0) > .04)
    good = (hair & ~wide).astype(np.float32)
    fill = np.stack([blur(rgb[..., i] * good, 10.0) for i in range(3)], -1) / np.maximum(blur(good, 10.0), 1e-4)[..., None]
    fill = np.where(blur(good, 10.0)[..., None] > .02, fill, np.median(rgb[hair], 0))
    # The strands stay visible as shade.
    out = np.where(wide[..., None], fill, rgb)
    if mean < .03:
        # Nearly black hair has no fair locks: what is left of them keeps its strands and loses its light.
        l = out @ np.array([.2126, .7152, .0722], np.float32); most = 2.5 * mean; over_ = hair & (l > most)
        calm = np.median(rgb[hair], 0) / mean * (most * (np.maximum(l, 1e-5) / most) ** .3)[..., None]
        out = np.where(over_[..., None], calm, out)
    return out.astype(np.float32), int(wide.sum())


def grey_through(rgb, kind):
    """Grey hair is grey down to the crown: the brown of the skin that the painter let through takes the tint of the hair and keeps its light."""
    hair = kind == 85
    if not hair.any(): return rgb
    tint = 1 - rgb.min(-1) / np.maximum(rgb.max(-1), 1e-4); usual = np.median(tint[hair])
    if usual > .3: return rgb
    hue = np.median(rgb[hair & (tint < usual * 1.2 + .02)], 0); hue = hue / (hue @ LUMA)
    share = np.clip(blur((hair & (tint > usual * 1.5 + .05)).astype(np.float32), 2.0) * 2, 0, 1) * hair
    return (rgb + ((rgb @ LUMA)[..., None] * hue - rgb) * share[..., None]).astype(np.float32)


def within(m, x, sigma):
    """`x` blurred over the texels of `m` alone, whatever lies beside them in the picture."""
    m = m.astype(np.float32); n = np.maximum(blur(m, sigma), 1e-3)
    return np.stack([blur(x[..., i] * m, sigma) / n for i in range(x.shape[-1])], -1)


def calm(rgb, nrm, kind, most):
    """Wool that the painter made of coarse dots, most of all where he did not see it well: what is above `most` of light and dark is made as faint
    as that, in the colour and in the relief."""
    coat = kind == 255
    l = np.log(np.maximum(rgb @ LUMA, 1e-3))[..., None]
    d = l - within(coat, l, 7.0)
    # A seam or the edge of a lapel is a long line: it is still there when the dots are gone.
    line = np.clip(np.abs(within(coat, l, 3.0) - within(coat, l, 12.0)) / .15 - 1, 0, 1)
    gain = np.minimum(1, most / np.sqrt(np.maximum(within(coat, d * d, 12.0), 1e-6)))
    gain = np.where(coat[..., None], gain + (1 - gain) * line, 1)
    n = np.where(coat[..., None], within(coat, nrm, 5.0), nrm)
    return (rgb * np.exp(d * (gain - 1))).astype(np.float32), (n + (nrm - n) * gain).astype(np.float32)


def less_red(rgb, kind, p, uv, t, crown, name):
    """Ears, noses and knuckles as after an hour of frost: what is redder than the face loses most of what it has too much, but for the lips."""
    size = len(rgb); skin = kind == 0
    _, (mx, my, half) = marks(name)
    c = p[t].mean(1); x, y = on_face(c, crown); front = front_of(p, crown, name)
    mouth = np.zeros((size, size), np.float32)
    lips_ = t[(np.abs(x - mx) < half + 3) & (np.abs(y - my) < 13) & (c[:, 2] < front + .045)]
    rng = np.random.default_rng(4); r = np.sort(rng.random((len(lips_), 400, 2)), 2)
    b = np.stack([r[..., 0], r[..., 1] - r[..., 0], 1 - r[..., 1]], -1)
    u = (np.einsum("tkc,tcd->tkd", b, uv[lips_]).reshape(-1, 2) * size).astype(int).clip(0, size - 1)
    mouth[u[:, 1], u[:, 0]] = 1
    mouth = np.clip(blur(mouth, 3.0) * 1.6, 0, 1)
    ratio = rgb[..., 0] / np.maximum(rgb[..., 1], 1e-3); usual = np.median(ratio[skin]) * 1.06
    s = np.where(ratio > usual, (np.maximum(ratio, usual) / usual) ** -.62, 1)
    s = 1 + (s - 1) * skin * (1 - mouth)
    out = rgb * np.stack([s, np.ones_like(s), np.ones_like(s)], -1)
    return (out * ((rgb @ LUMA) / np.maximum(out @ LUMA, 1e-4))[..., None]).astype(np.float32)


def even_hands(rgb, kind, p, uv, t, w, at):
    """The painter gave everybody hands a stop darker and redder than the face, as if frozen: they take most of the way to the colour of the face."""
    size = len(rgb)
    of = lambda *names: w[:, [i for i, n in enumerate(JOINTS) if any(k in n for k in names)]].sum(1)
    c, near = p[t].mean(1), lambda k: k[t].mean(1)
    tall = p[:, 1].max() - at["Head"][1]
    face = (near(of("Head")) > .8) & (np.abs(c[:, 0]) < .05) & (c[:, 1] > at["Head"][1] + .2 * tall) & (c[:, 1] < at["Head"][1] + .6 * tall) & (c[:, 2] < at["Head"][2])
    hand = near(of("Hand", "Finger")) > .5
    rng = np.random.default_rng(6)
    def seen(which, n):
        q = t[which]; a = np.linalg.norm(np.cross(p[q[:, 1]] - p[q[:, 0]], p[q[:, 2]] - p[q[:, 0]]), axis=1) + 1e-9
        f = q[rng.choice(len(q), n, p=a / a.sum())]; r = np.sort(rng.random((n, 2)), 1); b = np.stack([r[:, 0], r[:, 1] - r[:, 0], 1 - r[:, 1]], 1)
        u = ((uv[f] * b[..., None]).sum(1) * size).astype(int).clip(0, size - 1)
        m = np.zeros((size, size), np.float32); np.add.at(m, (u[:, 1], u[:, 0]), 1)
        return m > 0
    f, h = seen(face, 400_000) & (kind == 0), seen(hand, 1_500_000) & (kind == 0)
    if f.sum() < 500 or h.sum() < 500: return rgb
    gain = np.clip((np.median(rgb[f], 0) / np.median(rgb[h], 0)) ** .85, 1, 4)
    share = np.clip(blur(h.astype(np.float32), 3.0) * 2, 0, 1) * (kind == 0)
    return np.minimum(rgb * (1 + (gain - 1) * share[..., None]), .85).astype(np.float32)


def paint(name, src, q, p, uv, t, w, at, hem, long, wears, size=2048):
    """The pictures of one person: colour with what it shows in alpha, normals, and occlusion, roughness, metal."""
    kind, _ = kinds(q, p, uv, t, w, at, hem, long, size, wears)
    fit_ = lambda im: np.asarray(im.convert("RGB").resize((size, size), Image.LANCZOS))
    row = [f"gen/people/{src}.glb"]
    rgb = lin(fit_(q["col"]))
    rgb, spots = dyed(rgb, kind)
    if spots: print(f"{name}: {spots} white texels in the hair dyed", flush=True)
    rgb = grey_through(rgb, kind)
    rgb = even_hands(rgb, kind, p, uv, t, w, at)
    rgb = less_red(rgb, kind, p, uv, t, p[:, 1].max(), name)
    nrm = fit_(q["nrm"]).astype(np.float32) / 127.5 - 1
    if "wool" in wears: rgb, nrm = calm(rgb, nrm, kind, .05)
    levels = colour_mips(rgb)
    for l, m in zip(levels, chain(kind / 255)): l[..., 3] = to8(m)
    coat = (kind == 255)[..., None]
    save(f"{name}.col", "bc7s", levels, row, (rgb * coat).sum((0, 1)) / max(coat.sum(), 1))
    arm = fit_(q["orm"]).astype(np.float32) / 255
    # Skin is a little moist, hair calm, wool dull; leather keeps its shine.
    low = np.select([kind == 0, kind == 85, kind == 255], [.44, .55, .74], .5); high = np.select([kind == 0, kind == 85], [.60, .75], 1)
    arm = np.dstack([np.ones_like(kind), np.clip(arm[..., 1], low, high), np.zeros_like(kind)]).astype(np.float32)
    n, a = normal_arm_mips(nrm, arm)
    save(f"{name}.nrm", "bc5", n, row)
    save(f"{name}.arm", "bc7", a[1:], row)


def face_of(g, w, G, kind, ok, chin, long, wears):
    """The head alone, with the chin and what is seen of the neck, with long hair as far as it falls: for the same person without the coat. Cut
    along a smooth line, not from triangle to triangle: positions, normals, places in the picture, weights and triangles. `chin` is how high it is."""
    size = len(kind); ok = ok.astype(np.float32); there = np.maximum(blur(ok, 3.0), 1e-3)
    of = lambda m: (blur(m.astype(np.float32) * ok, 3.0) / there).clip(0, 1)
    bare, hair = of(kind < 170), of(kind == 85)
    z0, neck = G["Head"][2, 3], G["Head"][1, 3]
    seen = lambda m, uv: m[(uv[:, 1] * size).astype(int).clip(0, size - 1), (uv[:, 0] * size).astype(int).clip(0, size - 1)]

    def field(p, uv):
        x, y, z = np.abs(p[:, 0]), p[:, 1], p[:, 2]
        h, b = seen(hair, uv), seen(bare, uv)
        if "bearded" in wears: h = h * (z > z0 + .02)
        # Heads hang lower or higher: below every chin, and up to the ears at the nape. A rolled collar hides where it ends (cook/asset/collar.blood).
        jaw = neck - .075 + (.165 if "open" in wears else .11) * ((z - z0 + .055) / .06).clip(0, 1)
        jaw = np.maximum(jaw, np.where(z < z0 - .03, chin - .008, -9))
        falls = long * np.maximum((x - .06) / .01, (z - z0) / .01).clip(0, 1)
        end = jaw + (np.where(falls > .5, neck - .5, neck + (.02 if long else .078)) - jaw) * soft((h - .3) / .4)
        # Light cloth beside the neck passes for skin; but a broad jaw is as wide, and it had a hole.
        beside = np.maximum(np.maximum((np.where(z < z0 + .02, .09, .066) - x) / .01, (y - neck - .03) / .01), h * 4 - 2)
        return np.maximum(np.minimum(np.minimum(np.where((y < neck + .04) & (h < .3), (b - .8) * 5, 2 * b - 1), (y - end) / .02), beside), (y - neck - .16) / .02).clip(-1, 1)

    p, n, uv, t = g["p"], g["n"], g["uv"], g["t"]
    for _ in range(3):
        s = field(p, uv)
        e = np.sort(np.concatenate([t[:, [0, 1]], t[:, [1, 2]], t[:, [2, 0]]]), 1)
        near = np.tile((s[t].min(1) < .3) & (s[t].max(1) > -.3) & (s[t].min(1) < s[t].max(1)), 3)
        cut = near & (np.linalg.norm(p[e[:, 0]] - p[e[:, 1]], axis=1) > .0035)
        if not cut.any(): break
        key = np.unique((((p[e[:, 0]] + p[e[:, 1]]) / 2) * 1e6).round().astype(np.int64), axis=0, return_inverse=True)[1].reshape(-1)
        cut = np.bincount(key, cut)[key] > 0
        ids, at = np.unique(e[cut], axis=0, return_inverse=True)
        new = np.full(len(e), -1); new[cut] = len(p) + at.reshape(-1)
        p, n, uv, w = (np.concatenate([v, (v[ids[:, 0]] + v[ids[:, 1]]) / 2]) for v in (p, n, uv, w))
        t = split(t, new.reshape(3, -1).T)
    s = field(p, uv)
    # What crosses the line keeps the part on this side of it.
    over_ = s[t] > 0; whole = over_.all(1); part = over_.any(1) & ~whole
    P, N, U, W, out, made = [p], [n], [uv], [w], [t[whole]], {}
    count = len(p); more = []
    def mid(a, b):
        nonlocal count
        k = (min(a, b), max(a, b))
        if k not in made: made[k] = count; count += 1; more.append((*k, s[k[0]] / (s[k[0]] - s[k[1]])))
        return made[k]
    rest = []
    for tri, o in zip(t[part], over_[part]):
        k = int(np.argmax(o)) if o.sum() == 1 else int(np.argmin(o)); a, b, c = np.roll(tri, -k)
        if o.sum() == 1: rest.append([a, mid(a, b), mid(a, c)])
        else: q, r = mid(a, b), mid(a, c); rest += [[q, b, c], [q, c, r]]
    if more:
        m = np.array(more); i, j, f = m[:, 0].astype(int), m[:, 1].astype(int), m[:, 2:]
        for L, v in ((P, p), (N, n), (U, uv), (W, w)): L.append(v[i] * (1 - f) + v[j] * f)
        out.append(np.array(rest))
    p, n, uv, w, t = map(np.concatenate, (P, N, U, W, out))
    n = n / np.linalg.norm(n, axis=1, keepdims=True)
    # One piece: what hangs loose below it was a fold of the scarf.
    _, same = np.unique((p * 1e5).round(), axis=0, return_inverse=True); same = same.reshape(-1)
    q = same[t]; mark = np.arange(same.max() + 1)
    while True:
        old = mark.copy(); low = mark[q].min(1)
        for c in range(3): np.minimum.at(mark, q[:, c], low)
        if (mark == old).all(): break
    part = mark[q[:, 0]]
    used, new = np.unique(t[part == np.bincount(part).argmax()], return_inverse=True)
    return p[used], n[used], uv[used], w[used], new.reshape(-1, 3)


def person(row):
    name, src, don, metres, faces, bulk, top, wears = row
    p, n, uv, t, q = placed(src, float(metres), faces)
    D, Dn, W, F, skin = donor(don)
    at, hem, k = fit(spray(p, t), float(metres), skin, F)
    G = frames(at, F, k, float(bulk))
    w = weigh(p, n, t, hem, D, Dn, W, F, G, at, k)
    paint(name, src, q, p, uv, t, w, at, float(top) if top != "-" else hem, "Female" in name, wears)
    path = os.path.join(OUT, f"{name}.glb")
    full = path + ".full.glb"
    write_glb(full, p, n, uv, t)
    lab, chart = islands(uv, t, len(p))
    line, dark = lips(p, uv, p[:, 1].max(), name, q["col"])
    note, errors = "", []
    for i, share in enumerate((TRIANGLES / len(t), .4 * TRIANGLES / len(t), .13 * TRIANGLES / len(t), .018 * TRIANGLES / len(t))):
        file = path if i == 0 else path.replace(".glb", f".{i}.glb")
        tmp = file + ".tmp.glb"
        if reduce(full, tmp, min(1, share)) or i:
            _, _, e = level(full, tmp, min(1, share), (p, uv, t), lab, chart)
            if i: errors.append(max([e, *errors]))
        g = glb(tmp)[0]; os.remove(tmp)
        P = g["p"].astype(np.float64)
        rims = np.zeros(len(P))
        if i < 2:
            crown = p[:, 1].max()
            P, g["n"], g["uv"], g["t"], rims = open_mouth(*finer(P, g["n"].astype(np.float64), g["uv"].astype(np.float64), g["t"], crown, name), crown, name, line, dark)
            g["p"] = P
        W1 = features(P, w[nearest(P, p)], p[:, 1].max(), name, line, rims)
        write(file, P, g["n"], g["uv"], g["t"], W1, G)
        if i == 0:
            kind, ok = kinds(q, p, uv, t, w, at, float(top) if top != "-" else hem, "Female" in name, 1024, wears)
            P_, n_, uv_, w_, t_ = face_of({**g, "p": P}, W1, G, kind, ok, p[:, 1].max() - .03 - (marks(name)[1][1] + 52) / 1000, "long" in wears or "bob" in wears, wears)
            write(path.replace(".glb", ".face.glb"), P_, n_, uv_, t_, w_, G)
            # How light: all bare skin. What hue: cheeks and jaw, for the painter made hands redder.
            y, x = ((uv_[:, k] * 1024).astype(int).clip(0, 1023) for k in (1, 0))
            low = p[:, 1].max() - P_[:, 1]
            jaw = (kind[y, x] == 0) & (low > .14) & (low < .25) & (np.abs(P_[:, 0]) > .025) & (P_[:, 2] < G["Head"][2, 3] + .02)
            rgb = lin(np.asarray(q["col"].convert("RGB").resize((1024, 1024), Image.LANCZOS)))
            cheek = (kind[y, x] == 0) & (low > .10) & (low < .17) & (np.abs(P_[:, 0]) > .02) & (P_[:, 2] < G["Head"][2, 3] - .03)
            tone = float(np.median(rgb[kind == 0] @ LUMA)), np.median(rgb[y[jaw], x[jaw]], 0), np.median(rgb[y[cheek], x[cheek]], 0) * .88
        note += f" {len(g['t'])}"
    os.remove(full)
    print(f"{name}: hem {hem:.2f} hip {at['Pelvis'][1]:.2f}; triangles{note}; errors {[round(e * 1000, 1) for e in errors]} mm", flush=True)
    return name, errors, tone


def over(light, hue, own):
    """What makes skin of the colour `own` as light as `light`, and half way to the hue of `hue`: a throat is less rosy than a face."""
    k = np.sqrt(hue / own)
    return k * light / (own * k @ LUMA)


def main():
    want = set(sys.argv[1:])
    os.makedirs(OUT, exist_ok=True)
    rows = [l.rstrip("\n").split("\t") for l in open(os.path.join(ROOT, "tools/gen/people.tsv"))][1:]
    with ProcessPoolExecutor(4) as pool:
        done = list(pool.map(person, [r for r in rows if not want or r[0] in want]))
    if not want:
        with open(os.path.join(OUT, "levels.tsv"), "w") as f:
            f.write("person\tlod1\tlod2\tlod3\n" + "".join("\t".join([n, *(f"{v:.4f}" for v in e)]) + "\n" for n, e, _ in done))
        # The same people at home: whose body they have there, the colour of their skin over that of its throat and of its hands, and that colour itself.
        with open(os.path.join(OUT, "homes.tsv"), "w") as f:
            f.write("person\tdonor\tneck_r\tneck_g\tneck_b\thand_r\thand_g\thand_b\tskin_r\tskin_g\tskin_b\n")
            for n, _, s in done:
                donor_, *own = HOME["Female" in n]
                f.write("\t".join([n, donor_, *(f"{v:.3f}" for o in own for v in over(*s[:2], np.array(o))), *(f"{v:.3f}" for v in s[2])]) + "\n")


if __name__ == "__main__":
    main()
