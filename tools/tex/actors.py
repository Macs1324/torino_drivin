#!/usr/bin/env python3
"""actors.py [cars] [people]: textures of the vehicles and avatars, with brand marks and foreign liveries painted out.

Every distinct picture is baked once. `actors.sets.tsv` ties a model's material to its images; cook.asset reads it.
"""
import glob, hashlib, os, re, struct, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from concurrent.futures import ProcessPoolExecutor
from PIL import ImageDraw, ImageFilter, ImageFont

# Materials that ship without their picture: paint, glass, plates and badges get a model of their own or are dropped.
SKIP = re.compile("Numberplate|GENERIC_BADGES|GLASS_CLEAN|^Logo|^Background|^Floor(Tiles|Chrome|Colour)$|^NumberPlate|^License|1616862037160|^Hardware|^Mirror|^Brake$|^Rim|^None", re.I)


def specks(m, least):
    """Flips every patch of a black and white picture smaller than `least` pixels, so lettering vanishes."""
    m = m.copy()
    seen = np.zeros(m.shape, bool)
    for y, x in zip(*np.nonzero(np.pad(m[:, 1:] != m[:, :-1], ((0, 0), (1, 0))))):
        for x0 in (x, x - 1):
            if seen[y, x0]: continue
            v, todo, patch = m[y, x0], [(y, x0)], []
            seen[y, x0] = True
            while todo:
                q = todo.pop(); patch.append(q)
                for r, c in ((q[0] + 1, q[1]), (q[0] - 1, q[1]), (q[0], q[1] + 1), (q[0], q[1] - 1)):
                    if 0 <= r < m.shape[0] and 0 <= c < m.shape[1] and not seen[r, c] and m[r, c] == v: seen[r, c] = True; todo.append((r, c))
            if len(patch) < least:
                r, c = np.array(patch).T; m[r, c] = not v
    return m


def police(im):
    """A made-up livery: deep blue and white, one word on each side. The source is stored upside down."""
    m = np.asarray(im.convert("L").filter(ImageFilter.MedianFilter(3))) > 128
    m = specks(specks(m, 4000), 4000)[..., None]
    blue = (18, 46, 98)
    out = Image.fromarray(np.where(m, np.array([232, 234, 232]), np.array(blue)).astype(np.uint8))
    f = ImageFont.truetype(f"{RAW}/font/saira/Saira[wdth,wght].ttf", 80)
    f.set_variation_by_axes([{b"Width": 110, b"Weight": 700}[a["name"]] for a in f.get_variation_axes()])
    for x, y in ((425, 570), (585, 845)):
        t = Image.new("L", (520, 100)); ImageDraw.Draw(t).text((260, 50), "PATTUGLIA", 255, f, "mm")
        t = t.transpose(Image.FLIP_TOP_BOTTOM).resize((182, 35), Image.LANCZOS)
        out.paste(blue, (x - 91, y - 17), t)
    return out


def tyre(im):
    """The side wall carried two logos."""
    a = np.asarray(im.convert("RGB")).copy()
    w = a.shape[1]
    a[:, :w // 9] = a[:, w - w // 11:] = np.median(a, (0, 1))
    return Image.fromarray(a)


def uniform(im):
    """Fills the national badges on both sleeves from the cloth above and below them."""
    a = np.asarray(im).astype(np.float32)
    k = a.shape[0] / 1024
    for x0, y0, x1, y1 in ((112, 507, 188, 565), (832, 501, 911, 579)):
        x0, y0, x1, y1 = (int(v * k) for v in (x0, y0, x1, y1))
        t = np.linspace(0, 1, y1 - y0)[:, None, None]
        n = max(2, int(8 * k))
        a[y0:y1, x0:x1] = a[y0 - n:y0, x0:x1].mean(0) * (1 - t) + a[y1:y1 + n, x0:x1].mean(0) * t
    return Image.fromarray(a.astype(np.uint8))


def scooter(im):
    d = ImageDraw.Draw(im)
    w = im.size[0]
    d.rectangle((0, w * .51, w * .485, w), fill=(236, 236, 232))
    d.rectangle((w * .695, w * .78, w * .80, w * .81), fill=(8, 10, 10))
    d.rectangle((w * .68, w * .55, w * .81, w * .585), fill=(150, 150, 146))
    return im


def tram(im):
    """Covers the arms of another city and its line number."""
    d = ImageDraw.Draw(im)
    s = im.size[0] / 1024
    for x, y in ((961, 634), (758, 622), (615, 1000)): d.ellipse(((x - 31) * s, (y - 31) * s, (x + 31) * s, (y + 31) * s), fill=(122, 0, 2, 255))
    for x, y in ((913, 638), (708, 626)): d.rectangle(((x - 11) * s, (y - 24) * s, (x + 11) * s, (y + 24) * s), fill=(226, 224, 218, 255))
    return im


EDIT = {("61766c1e", 5): police, ("91b031e0", 4): scooter, ("543c7d26", 3): tram, ("CarConce", 10): tyre, ("CarConce", 11): tyre, "m220_body_color": uniform}


def open_gltf(p):
    b = open(p, "rb").read()
    if p.endswith(".gltf"):
        return json.loads(b), None
    n = struct.unpack_from("<I", b, 12)[0]
    return json.loads(b[20:20 + n]), b[28 + n:]


def upright(n):
    """Flips green when that makes the map a better height field: the slopes of a real surface have no curl."""
    s = n[..., :2] / np.maximum(n[..., 2:], .2)
    dx_dy, dy_dx = np.diff(s[..., 0], axis=0)[:, :-1], np.diff(s[..., 1], axis=1)[:-1]
    # OpenGL: x = -dh/dx, y = +dh/d(row), so d(x)/d(row) = -d(y)/dx
    if np.abs(dx_dy + dy_dx).mean() > np.abs(dx_dy - dy_dx).mean():
        n = n * np.array([1, -1, 1], np.float32)
    return n


def acc(j, blob, k):
    a = j["accessors"][k]; v = j["bufferViews"][a["bufferView"]]
    t = {5121: "u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[a["componentType"]]
    n = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[a["type"]]
    at, step = v.get("byteOffset", 0) + a.get("byteOffset", 0), v.get("byteStride", 0) or n * np.dtype(t).itemsize
    return np.ndarray((a["count"], n), t, blob, at, (step, np.dtype(t).itemsize)).copy()


def clothes(who, mat, im):
    """What each pixel of a body is: 0 skin, .5 trousers, skirts and shoes, 1 whatever is worn above the belt."""
    j, blob = open_gltf(f"{ROOT}/data/cooked/work/people/{who}.glb")
    names = [j["nodes"][n]["name"] for n in j["skins"][0]["joints"]]
    hand = np.array(["Hand" in n or "Finger" in n for n in names])
    pos, uv, tri, held, low, high = [], [], [], [], 1e9, -1e9
    for m in j["meshes"]:
        for q in m["primitives"]:
            p = acc(j, blob, q["attributes"]["POSITION"]); low, high = np.minimum(low, p.min(0)), np.maximum(high, p.max(0))
            if j["materials"][q["material"]]["name"] != mat: continue
            tri.append(acc(j, blob, q["indices"]).reshape(-1, 3) + sum(map(len, pos))); pos.append(p); uv.append(acc(j, blob, q["attributes"]["TEXCOORD_0"]))
            w, jo = acc(j, blob, q["attributes"]["WEIGHTS_0"]).astype(float), acc(j, blob, q["attributes"]["JOINTS_0"])
            held.append((w * hand[jo]).sum(1) > .5 * w.sum(1))
    pos, uv, tri, held = np.concatenate(pos), np.concatenate(uv), np.concatenate(tri).astype(int), np.concatenate(held)
    up = int(np.argmax(high - low)); tall = (pos[:, up] - low[up]) / (high - low)[up]
    _, same = np.unique(np.round(np.c_[pos, uv * 1e3], 2), axis=0, return_inverse=True); same = same.reshape(-1)
    # Pieces of the atlas: what hangs together by corners.
    piece = np.arange(same.max() + 1); t = same[tri]
    while True:
        m = piece[t].min(1); new = piece.copy()
        for c in range(3): np.minimum.at(new, t[:, c], m)
        new = new[new]
        if (new == piece).all(): break
        piece = new
    piece = piece[same]
    a = np.asarray(im.convert("RGB")).astype(np.float32) / 255; h, w = a.shape[:2]
    out = Image.new("L", (w, h), 0); d = ImageDraw.Draw(out); hands = Image.new("L", (w, h), 0); dh = ImageDraw.Draw(hands)
    top = {k: np.quantile(tall[piece == k], .97) for k in np.unique(piece)}
    for x in tri:
        c = [(float(uv[i, 0] % 1.0001) * w, float(uv[i, 1] % 1.0001) * h) for i in x]
        v = 255 if top[piece[x[0]]] > .66 else 128
        d.polygon(c, fill=v, outline=v)
        if held[x].all(): dh.polygon(c, fill=255)
    out = np.asarray(out.filter(ImageFilter.MaxFilter(5))).astype(np.float32)
    # Skin is what looks like the hands do.
    ycc = np.asarray(im.convert("YCbCr")).astype(np.float32); s = ycc[np.asarray(hands) > 0]
    mid, wide = np.median(s, 0), np.clip(np.percentile(np.abs(s - np.median(s, 0)), 80, 0), (26, 4, 4), (34, 6, 6))
    skin = (np.abs(ycc - mid) < wide * (3, 2.4, 2.4)).all(-1) | (np.asarray(hands) > 0)
    skin = Image.fromarray((skin * 255).astype(np.uint8)).filter(ImageFilter.MedianFilter(13 if w > 512 else 7))
    return np.where(np.asarray(skin) > 127, 0, out)


def hair(im):
    """Dark hair on the picture of a head. Fair hair stays out: nothing tells it from skin."""
    y = np.asarray(im.convert("L").filter(ImageFilter.GaussianBlur(im.size[0] / 340))).astype(np.float32); h, w = y.shape
    face = np.median(y[int(.3 * h):int(.48 * h), int(.4 * w):int(.6 * w)])
    m = np.clip((.72 * face - y) / (.2 * face), 0, 1)
    m[int(.24 * h):int(.48 * h), int(.37 * w):int(.63 * w)] = 0   # eyes, brows and lips
    m[int(.6 * h):, :int(.36 * w)] = 0                            # mouth and eyeball
    return m * 255


def one(job):
    os.environ["TEX_THREADS"] = "2"
    kind, name, parts, sources, scale = job
    body = scale if kind == "col" else None
    made = body or any(e for _, e in parts)
    stamp = hashlib.md5(open(__file__, "rb").read() if made else name.encode()).hexdigest()
    if os.path.exists(f"{OUT}/{name}.json") and (not made or os.path.exists(f"{OUT}/{name}.stamp") and open(f"{OUT}/{name}.stamp").read() == stamp):
        return
    ims = []
    for data, edit in parts:
        im = None if data is None else Image.open(io.BytesIO(data) if isinstance(data, bytes) else data)
        if im is not None and edit:
            im = EDIT[edit](im.convert("RGBA" if im.mode == "RGBA" else "RGB"))
        ims.append(im)
    size = tuple(max(4, 1 << int(np.log2(min(1024, s)) + .3)) for s in next(i for i in ims if i is not None).size)
    fit = lambda im, mode: np.asarray(im.convert(mode).resize(size, Image.LANCZOS))
    if kind == "col":
        a = fit(ims[0], "RGBA") if ims[0].mode in ("RGBA", "LA", "PA") else None
        rgb = lin(fit(ims[0], "RGB"))
        al = None if a is None or a[..., 3].min() > 250 else a[..., 3].astype(np.float32) / 255
        w = np.ones(rgb.shape[:2]) if al is None else al + 1e-4
        levels = colour_mips(rgb, al, None if al is None else .5)
        if body:
            # Alpha says what is cloth; it does not weigh the colour.
            small = ims[0].convert("RGB").resize(size, Image.LANCZOS)
            worn = (hair(small) if body[1].endswith("_head") else clothes(*body, small)) / 255
            for l, m in zip(levels, chain(worn)): l[..., 3] = to8(m)
            top = (worn > .75)[..., None] if body[1].endswith("_body") else np.ones((*worn.shape, 1), bool)
            save(name, "bc7s", levels, sources, (rgb * top).sum((0, 1)) / max(top.sum(), 1))   # the mean of what gets a new colour
        else: save(name, "bc7s", levels, sources, (rgb * w[..., None]).sum((0, 1)) / w.sum())
    elif kind == "nrm":
        n = upright(fit(ims[0], "RGB").astype(np.float32) / 127.5 - 1)
        save(name, "bc5", normal_arm_mips(n)[0], sources)
    else:
        arm = np.ones((size[1], size[0], 3), np.float32)
        if ims[1] is not None: arm[..., 0] = fit(ims[1], "RGB")[..., 0] / 255
        if ims[0] is not None: arm[..., 1:] = fit(ims[0], "RGB")[..., 1:] / 255
        arm = np.clip(arm * np.array([1, *scale], np.float32), 0, 1)
        save(name, "bc7", [np.dstack([to8(x), np.full(x.shape[:2], 255, np.uint8)]) for x in chain(arm)], sources)
    if made: open(f"{OUT}/{name}.stamp", "w").write(stamp)


def cars(jobs, rows):
    for p in sorted(glob.glob(f"{RAW}/obj/hero/*.glb") + glob.glob(f"{RAW}/obj/car/*.glb") + glob.glob(f"{RAW}/obj/hero/*/*.gltf")):
        j, blob = open_gltf(p)
        key = os.path.basename(p).split(".")[0][:8]
        rel = os.path.relpath(p, RAW)

        def image(t):
            if t is None: return None
            i = j["textures"][t["index"]]["source"]
            im = j["images"][i]
            if "uri" in im: return open(os.path.join(os.path.dirname(p), im["uri"]), "rb").read(), (key, i)
            v = j["bufferViews"][im["bufferView"]]
            at = v.get("byteOffset", 0)
            return blob[at:at + v["byteLength"]], (key, i)

        for k, m in enumerate(j["materials"]):
            g = m.get("pbrMetallicRoughness", {})
            col, mr = image(g.get("baseColorTexture")), image(g.get("metallicRoughnessTexture"))
            nrm, occ = image(m.get("normalTexture")), image(m.get("occlusionTexture"))
            if SKIP.search(m.get("name", "")) or not (col or mr or nrm): continue
            names = {"col": "-", "nrm": "-", "arm": "-"}
            for kind, parts, scale in (("col", [col], None), ("nrm", [nrm], None), ("arm", [mr, occ if mr else None], (g.get("roughnessFactor", 1), g.get("metallicFactor", 1)))):
                if parts[0] is None: continue
                parts = [(None, None) if x is None else (x[0], x[1] if x[1] in EDIT else None) for x in parts]
                h = hashlib.md5(kind.encode() + repr(scale).encode() + b"|".join((a or b"") + repr(e).encode() for a, e in parts)).hexdigest()[:8]
                names[kind] = f"car_{h}.{kind}"
                jobs.setdefault(names[kind], (kind, names[kind], parts, [rel], scale))
            rows.append((key, m.get("name", ""), f"car_{key[:4]}_{k}", names["col"], names["nrm"], names["arm"]))


def people(jobs, rows):
    for d in sorted(glob.glob(f"{RAW}/rocketbox/Avatars/*/*")):
        who = os.path.basename(d)
        files = {os.path.basename(f)[:-4]: f for f in glob.glob(f"{d}/Textures/*.tga")}
        for n, f in sorted(files.items()):
            if not n.endswith("_color"): continue
            mat = n[:-6]
            nf = files.get(mat.replace("_opacity", "") + "_normal")
            col, nrm = f"ped_{mat}.col", "-"
            jobs[col] = ("col", col, [(f, n if n in EDIT else None)], [os.path.relpath(f, RAW)], (who, mat) if mat.endswith(("_body", "_head")) else None)
            if nf:
                nrm = f"ped_{mat.replace('_opacity', '')}.nrm"
                jobs[nrm] = ("nrm", nrm, [(nf, None)], [os.path.relpath(nf, RAW)], None)
            mat = mat.replace("_glasses_opacity", "_glasses")   # the model says it shorter
            rows.append((who, mat, f"ped_{mat}", col, nrm, "-"))


if __name__ == "__main__":
    jobs, rows = {}, []
    cars(jobs, rows)
    people(jobs, rows)
    with ProcessPoolExecutor(WORKERS) as p:
        list(p.map(one, jobs.values()))
    with open(f"{OUT}/actors.sets.tsv", "w") as f:
        f.write("model\tmaterial\tset\tcol\tnrm\tarm\n")
        for r in rows: f.write("\t".join(r) + "\n")
    print(len(jobs), "images,", len(rows), "sets")
