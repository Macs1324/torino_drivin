#!/usr/bin/env python3
"""Build front.pak (SDF fonts, kerning, strings, credits) and front/keys.blood. Format: docs/formats-front.md.

    python3 -I front/tools/pack.py [out.pak]
"""
import csv, os, struct, sys
import numpy as np
from fontTools.ttLib import TTFont
from fontTools.varLib import instancer
from fontTools.pens.recordingPen import DecomposingRecordingPen
from shapely.geometry import Polygon
from shapely.ops import unary_union

HERE = os.path.dirname(os.path.abspath(__file__))
FRONT = os.path.dirname(HERE)
ROOT = os.path.dirname(FRONT)
M = (1 << 64) - 1
PAGE = 2048
RANGE = 8.0  # texels from fully outside to fully inside

ASCII = "".join(chr(c) for c in range(32, 127))
LATIN = "".join(chr(c) for c in range(0xA1, 0x100) if c != 0xAD) + "ŒœŸŠšŽžĂăĂőűŐŰ"
PUNCT = "–—‘’“”„…•·€←→↑↓×−≈°′″‹›"
TEXT = ASCII + LATIN + PUNCT
NUM = "0123456789:.,+-−×% RNPkmhLvsVia'’/€GoGO"
# id order is fixed: front/text.blood names these FONT_*.
FONTS = [
    ("saira.ttf", dict(wght=500, wdth=100), 144, NUM),
    ("saira.ttf", dict(wght=600, wdth=112), 88, TEXT),
    ("saira.ttf", dict(wght=600, wdth=100), 72, TEXT),
    ("saira.ttf", dict(wght=450, wdth=100), 56, TEXT),
    ("saira.ttf", dict(wght=500, wdth=88), 56, TEXT),
    ("saira.ttf", dict(wght=500, wdth=100), 56, TEXT),
    ("michroma.ttf", None, 128, "TORINO "),
]


def pak_hash(b):
    h = 0x9E3779B97F4A7C15 ^ len(b)
    n = len(b) // 8
    for w in struct.unpack_from("<%dQ" % n, b):
        h = ((h ^ w) * 0xFF51AFD7ED558CCD) & M
        h ^= h >> 32
    for c in b[n * 8:]:
        h = ((h ^ c) * 0xFF51AFD7ED558CCD) & M
        h ^= h >> 32
    return h or 1


def write_pak(path, magic, version, sections):
    out, table = bytearray(64), []
    for kind, size, data in sections:
        out += bytes(-len(out) % 256)
        table.append(struct.pack("<IIQQQ", kind, size, len(data) // size, len(out), pak_hash(data)))
        out += data
    out += bytes(-len(out) % 256)
    at, t = len(out), b"".join(table)
    out += t
    struct.pack_into("<4sIIIQQ", out, 0, magic, version, 0, len(table), at, pak_hash(t))
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + ".tmp", "wb") as f:
        f.write(out)
    os.replace(path + ".tmp", path)


def flatten(rec):
    """Contours as point lists, curves cut to chords well under a texel."""
    done, cur = [], []
    for op, a in rec:
        if op == "moveTo":
            cur = [a[0]]
        elif op == "lineTo":
            cur.append(a[0])
        elif op == "qCurveTo":
            pts = list(a)
            if pts[-1] is None:  # closed contour with no on-curve point
                pts = pts[:-1]
                start = ((pts[-1][0] + pts[0][0]) / 2, (pts[-1][1] + pts[0][1]) / 2)
                cur = [start]
                pts.append(start)
            p0 = cur[-1]
            for i in range(len(pts) - 1):
                c = pts[i]
                e = pts[i + 1] if i == len(pts) - 2 else ((c[0] + pts[i + 1][0]) / 2, (c[1] + pts[i + 1][1]) / 2)
                for k in range(1, 13):
                    t = k / 12
                    cur.append(((1 - t) ** 2 * p0[0] + 2 * t * (1 - t) * c[0] + t * t * e[0],
                                (1 - t) ** 2 * p0[1] + 2 * t * (1 - t) * c[1] + t * t * e[1]))
                p0 = e
        elif op == "curveTo":
            p0, (c1, c2, e) = cur[-1], a
            for k in range(1, 17):
                t = k / 16
                u = 1 - t
                cur.append(tuple(u ** 3 * p0[j] + 3 * u * u * t * c1[j] + 3 * u * t * t * c2[j] + t ** 3 * e[j] for j in (0, 1)))
        elif op in ("closePath", "endPath"):
            if len(cur) > 2:
                done.append(cur)
            cur = []
    return done


def area(c):
    return sum(c[i - 1][0] * c[i][1] - c[i][0] * c[i - 1][1] for i in range(len(c))) / 2


def merged(contours):
    """Union of the filled contours less the holes: variable fonts draw overlapping parts."""
    g = Polygon()
    for c in sorted(contours, key=lambda c: -abs(area(c))):
        p = Polygon(c).buffer(0)
        g = unary_union([g, p]) if area(c) < 0 else g.difference(p)
    out = []
    for p in getattr(g, "geoms", [g]):
        if not p.is_empty:
            out.append(list(p.exterior.coords))
            out += [list(r.coords) for r in p.interiors]
    return out


def sdf(rings, x0, y1, w, h, scale):
    """Exact signed distance in texels at each texel centre, top row first."""
    a = np.concatenate([np.array(r[:-1]) for r in rings]).astype(np.float64)
    b = np.concatenate([np.array(r[1:]) for r in rings]).astype(np.float64)
    px = x0 + (np.arange(w) + 0.5) / scale
    py = y1 - (np.arange(h) + 0.5) / scale
    gx, gy = np.meshgrid(px, py)
    gx, gy = gx.ravel()[:, None], gy.ravel()[:, None]
    d = b - a
    best = np.full(gx.shape[0], np.inf)
    inside = np.zeros(gx.shape[0], bool)
    for s in range(0, len(a), 64):
        A, D, Bp = a[s:s + 64], d[s:s + 64], b[s:s + 64]
        t = np.clip(((gx - A[:, 0]) * D[:, 0] + (gy - A[:, 1]) * D[:, 1]) / np.maximum((D ** 2).sum(1), 1e-12), 0, 1)
        q = (gx - A[:, 0] - t * D[:, 0]) ** 2 + (gy - A[:, 1] - t * D[:, 1]) ** 2
        best = np.minimum(best, q.min(1))
        cross = (A[:, 1] > gy) != (Bp[:, 1] > gy)
        with np.errstate(divide="ignore", invalid="ignore"):
            xi = A[:, 0] + (gy - A[:, 1]) / D[:, 1] * D[:, 0]
        inside ^= (np.count_nonzero(cross & (gx < xi), axis=1) & 1).astype(bool)
    dist = np.sqrt(best) * scale
    v = np.where(inside, dist, -dist) / RANGE + 0.5
    return (np.clip(v, 0, 1) * 255 + 0.5).astype(np.uint8).reshape(h, w)


def substitutions(font, tag):
    """Single substitutions of one GSUB feature."""
    out, g = {}, font["GSUB"].table if "GSUB" in font else None
    if g:
        for r in g.FeatureList.FeatureRecord:
            if r.FeatureTag == tag:
                for i in r.Feature.LookupListIndex:
                    for st in g.LookupList.Lookup[i].SubTable:
                        st = getattr(st, "ExtSubTable", st)
                        out.update(getattr(st, "mapping", {}) or {})
    return out


def kerning(font, names):
    """Pair adjustments among `names`, first matching subtable of each lookup, summed over lookups."""
    want, pairs = set(names), {}
    if "GPOS" not in font:
        return pairs
    g = font["GPOS"].table
    looks = {i for r in g.FeatureList.FeatureRecord if r.FeatureTag == "kern" for i in r.Feature.LookupListIndex}
    for li in sorted(looks):
        seen = {}
        for st in g.LookupList.Lookup[li].SubTable:
            st = getattr(st, "ExtSubTable", st)
            if st.LookupType != 2:
                continue
            for gi, left in enumerate(st.Coverage.glyphs):
                if left not in want:
                    continue
                if st.Format == 1:
                    for r in st.PairSet[gi].PairValueRecord:
                        if r.SecondGlyph in want:
                            seen.setdefault((left, r.SecondGlyph), getattr(r.Value1, "XAdvance", 0) or 0)
                else:
                    recs = st.Class1Record[st.ClassDef1.classDefs.get(left, 0)].Class2Record
                    for right in want:
                        v = recs[st.ClassDef2.classDefs.get(right, 0)].Value1
                        seen.setdefault((left, right), getattr(v, "XAdvance", 0) or 0)
        for k, v in seen.items():
            pairs[k] = pairs.get(k, 0) + v
    return pairs


class Pages:
    def __init__(self):
        self.pages, self.x, self.y, self.row = [np.zeros((PAGE, PAGE), np.uint8)], 0, 0, 0

    def add(self, img):
        h, w = img.shape
        if self.x + w + 1 > PAGE:
            self.x, self.y, self.row = 0, self.y + self.row + 1, 0
        if self.y + h + 1 > PAGE:
            self.pages.append(np.zeros((PAGE, PAGE), np.uint8))
            self.x = self.y = self.row = 0
        self.pages[-1][self.y:self.y + h, self.x:self.x + w] = img
        at = (len(self.pages) - 1, self.x, self.y)
        self.x += w + 1
        self.row = max(self.row, h)
        return at


def bake_fonts():
    pages, frec, grec, krec, ng, nk = Pages(), b"", bytearray(), bytearray(), 0, 0
    for file, axes, em, chars in FONTS:
        font = TTFont(os.path.join(FRONT, "fonts", file))
        if axes:
            font = instancer.instantiateVariableFont(font, axes)
        upm, cmap, gs = font["head"].unitsPerEm, font.getBestCmap(), font.getGlyphSet()
        # The tabular digits live at U+E030..E039, so a layout can ask for either form.
        tnum = substitutions(font, "tnum")
        codes = {c: cmap[c] for c in sorted({ord(c) for c in chars}) if c in cmap}
        missing = [chr(c) for c in sorted({ord(c) for c in chars}) if c not in cmap]
        if missing:
            print(file, axes, "lacks", "".join(missing))
        for d in range(10):
            if 48 + d in codes:
                codes[0xE030 + d] = tnum.get(codes[48 + d], codes[48 + d])
        items, scale = [], em / upm
        for code in sorted(codes):
            name = codes[code]
            pen = DecomposingRecordingPen(gs)
            gs[name].draw(pen)
            rings = merged(flatten(pen.value))
            page = box = uv = None
            if rings:
                xs = [p[0] for r in rings for p in r]
                ys = [p[1] for r in rings for p in r]
                pad = (RANGE / 2 + 1) / scale
                x0, y1 = min(xs) - pad, max(ys) + pad
                w, h = int(np.ceil((max(xs) + pad - x0) * scale)), int(np.ceil((y1 - min(ys) + pad) * scale))
                page, u, v = pages.add(sdf(rings, x0, y1, w, h, scale))
                box = (x0 / upm, -y1 / upm, x0 / upm + w / em, -y1 / upm + h / em)
                uv = (u, v, u + w, v + h)
            items.append((code, page or 0, gs[name].width / upm, box or (0, 0, 0, 0), uv or (0, 0, 0, 0)))
        first = ng
        for code, page, adv, box, uv in items:
            grec += struct.pack("<IIf4f4HI", code, page, adv, *box, *uv, 0)
        ng += len(items)
        index = {}
        for i, it in enumerate(items):
            index.setdefault(codes[it[0]], []).append(i)
        ks = sorted((i, j, v) for (l, r), v in kerning(font, index).items() if v for i in index[l] for j in index[r])
        for i, j, v in ks:
            krec += struct.pack("<HHf", i, j, v / upm)
        os2, hh = font["OS/2"], font["hhea"]
        frec += struct.pack("<6f6I", em, RANGE, hh.ascent / upm, -hh.descent / upm, (os2.sCapHeight or 700) / upm,
                            (os2.sxHeight or 500) / upm, first, len(items), nk, len(ks), 0, 0)
        nk += len(ks)
        print(f"{file} {axes} em {em}: {len(items)} glyphs, {len(ks)} pairs")
    last = pages.pages[-1]
    prec, texels = b"", b""
    for i, p in enumerate(pages.pages):
        if i == len(pages.pages) - 1:
            p = last[:min(PAGE, (pages.y + pages.row + 4) // 4 * 4)]
        prec += struct.pack("<IIQ", p.shape[1], p.shape[0], len(texels))
        texels += p.tobytes()
    print(len(pages.pages), "pages,", len(texels), "texels")
    return frec, bytes(grec), bytes(krec), prec, texels


def read_strings():
    rows, at, seen = {}, 0, set()
    with open(os.path.join(FRONT, "data", "strings.txt"), encoding="utf-8") as f:
        for n, line in enumerate(f, 1):
            line = line.rstrip("\n")
            if not line.strip() or line.startswith("#"):
                continue
            if line.startswith("@"):
                want = int(line[1:])
                assert want >= at, f"line {n}: id {want} is already taken"
                at = want
                continue
            part = [p.strip() for p in line.split("|")]
            assert len(part) == 3, f"line {n}: need key | it | en"
            key, it, en = part
            assert key not in seen, f"line {n}: {key} twice"
            assert key == "NONE" or (it and en), f"line {n}: {key} lacks a language"
            assert it.count("{}") == en.count("{}"), f"line {n}: {key} has different inserts"
            seen.add(key)
            rows[at] = (key, it.replace("'", "’"), en.replace("'", "’"))
            at += 1
    return rows


def credits():
    """Lines of `#heading` or text. Grouped by licence, then by attribution."""
    out = ["#Linguaggio e strumenti / Language and tools", "Blood, Vulkan, SDL3, Slang", "#Dati della città / City data",
           "Città di Torino, Geoportale: DB Topografico. CC BY 4.0", "Regione Piemonte: modello digitale del terreno. CC BY 4.0",
           "© OpenStreetMap contributors. ODbL 1.0", "#Caratteri / Typefaces", "Saira: The Saira Project Authors. SIL OFL 1.1",
           "Michroma: The Michroma Project Authors. SIL OFL 1.1"]
    path = os.path.join(ROOT, "docs/research/assets-manifest.tsv")
    groups = {}
    if os.path.exists(path):
        with open(path, encoding="utf-8") as f:
            for r in csv.DictReader(f, delimiter="\t"):
                if r["dest"].startswith("font/"):
                    continue
                groups.setdefault(r["licence"], []).append(r["attribution"])
    for lic in sorted(groups, key=lambda k: (k.startswith("CC0"), k)):
        names = sorted(set(groups[lic]))
        out.append("#" + lic)
        if len(names) > 40:
            hosts = sorted({n.split("/")[2] if n.startswith("http") else n.split(":")[0] for n in names})
            names = [f"{h}: {sum(h in n for n in names)}" for h in hosts][:40]
        out += names
    return "\n".join(out).encode()


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "data/cooked/front.pak")
    rows = read_strings()
    keys = "\n".join(f"{i} {rows[i][0]}" for i in sorted(rows)).encode()
    stamp = pak_hash(keys) & 0xFFFFFFFF
    n = max(rows) + 1
    offs, text = bytearray(), bytearray()
    for i in range(n):
        _, it, en = rows.get(i, ("", "", ""))
        for s in (it, en):
            b = s.encode()
            offs += struct.pack("<II", len(text), len(b))
            text += b
    with open(os.path.join(FRONT, "keys.blood"), "w", encoding="utf-8") as f:
        f.write("/// String keys. Made by front/tools/pack.py from front/data/strings.txt; do not edit.\nnamespace front\n\n")
        f.write(f"/// Must equal the number stored in front.pak.\npub const STRINGS_STAMP: u32 = {stamp}\n\n")
        for i in sorted(rows):
            f.write(f"pub const S_{rows[i][0]}: u16 = {i}\n")
    frec, grec, krec, prec, texels = bake_fonts()
    write_pak(out, b"TFNT", 1, [(1, 48, frec), (2, 40, grec), (3, 8, krec), (4, 16, prec), (5, 1, texels),
                                (6, 16, bytes(offs)), (7, 1, bytes(text)), (8, 4, struct.pack("<I", stamp)), (9, 1, credits())])
    print(out, os.path.getsize(out), "bytes,", len(rows), "strings")


if __name__ == "__main__":
    main()
