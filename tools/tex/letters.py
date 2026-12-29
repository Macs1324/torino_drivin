"""Writes cook/mesh/letters.blood: the letters of modelled signs as triangles, from the fonts Cinzel, Barlow, Oleo Script and Limelight (SIL OFL 1.1).
Run it in the dev shell after a change here: python3 tools/tex/letters.py

A letter is text: two digits of its advance, two of the number of points, four a point (x, y), then two a corner of each triangle.
Digits are base 64 from '0' on, without the backslash. A capital is ONE high and stands on zero."""
import math, os
import shapely
from shapely.geometry import Polygon
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.ttLib import TTFont
from fontTools.varLib.instancer import instantiateVariableFont
from texlib import RAW, ROOT

ONE, LOW = 1000, 1000
FACES = [("SERIF", "font/display/Cinzel[wght].ttf", 700, 0.012), ("SANS", "font/barlow/Barlow-Medium.ttf", 0, 0.014), ("BOLD", "font/barlow/Barlow-Bold.ttf", 0, 0.014),
         ("SCRIPT", "font/display/OleoScript-Bold.ttf", 0, 0.018), ("DECO", "font/display/Limelight-Regular.ttf", 0, 0.014)]
# After the tilde: capitals and small letters with an accent, in the order of `accent` in text.blood.
ACCENTS = "ÀÈÉÌÒÙàèéìòù"
DIGITS = [chr(48 + i) if 48 + i < 92 else chr(49 + i) for i in range(64)]


def two(n):
    assert 0 <= n < 4096, n
    return DIGITS[n >> 6] + DIGITS[n & 63]


def rings(glyphs, name, step=8):
    """The outlines of a letter as closed lines of points."""
    pen, out, line = DecomposingRecordingPen(glyphs), [], []
    glyphs[name].draw(pen)
    for op, a in pen.value:
        if op == "moveTo": line = [a[0]]
        elif op == "lineTo": line.append(a[0])
        elif op == "curveTo":
            p, (b, c, d) = line[-1], a
            for i in range(1, step + 1):
                t = i / step; u = 1 - t
                line.append(tuple(u**3 * p[k] + 3 * u * u * t * b[k] + 3 * u * t * t * c[k] + t**3 * d[k] for k in (0, 1)))
        elif op == "qCurveTo":
            offs, end = list(a[:-1]), a[-1]
            # A ring without a point of its own begins half way between two others.
            if end is None: end = tuple((offs[-1][k] + offs[0][k]) / 2 for k in (0, 1)); line = [end]
            for i, q in enumerate(offs):
                p = line[-1]
                e = end if i == len(offs) - 1 else tuple((q[k] + offs[i + 1][k]) / 2 for k in (0, 1))
                for j in range(1, step + 1):
                    t = j / step; u = 1 - t
                    line.append(tuple(u * u * p[k] + 2 * u * t * q[k] + t * t * e[k] for k in (0, 1)))
        elif op in ("closePath", "endPath"):
            if len(line) > 2: out.append(line)
    return out


def area(r): return sum(a[0] * b[1] - b[0] * a[1] for a, b in zip(r, r[1:] + r[:1])) / 2


def letter(glyphs, name, k, tol):
    """The shape of a letter, a capital being 1 high."""
    rs = [[(x * k, y * k) for x, y in r] for r in rings(glyphs, name)]
    if not rs: return None
    # In a font the holes run against the outlines.
    way = math.copysign(1, area(max(rs, key=lambda r: abs(area(r)))))
    solid = shapely.union_all([Polygon(r).buffer(0) for r in rs if area(r) * way > 0])
    holes = [Polygon(r).buffer(0) for r in rs if area(r) * way < 0]
    return (solid.difference(shapely.union_all(holes)) if holes else solid).simplify(tol)


def packed(shape, advance):
    points, tris = {}, []
    if shape is not None:
        for t in shapely.constrained_delaunay_triangles(shape).geoms:
            c = list(t.exterior.coords)[:3]
            if area(c) < 0: c.reverse()
            tris += [points.setdefault((round(x * ONE) + LOW, round(y * ONE) + LOW), len(points)) for x, y in c]
    return two(round(advance * ONE)) + two(len(points)) + "".join(two(x) + two(y) for x, y in points) + "".join(two(i) for i in tris), len(tris) // 3


def main():
    out = ["/// Letters of the fonts Cinzel, Barlow, Oleo Script and Limelight (SIL OFL 1.1) as triangles, for `text.blood`. Made by tools/tex/letters.py: do not edit.", "namespace cook.mesh", ""]
    for face, file, weight, tol in FACES:
        f = TTFont(os.path.join(RAW, file))
        if weight: f = instantiateVariableFont(f, {"wght": weight})
        glyphs, cmap, k = f.getGlyphSet(), f.getBestCmap(), 1 / f["OS/2"].sCapHeight
        rows, n = [], 0
        for c in list(range(32, 127)) + [ord(x) for x in ACCENTS]:
            name = cmap.get(c, cmap[32])
            s, t = packed(letter(glyphs, name, k, tol), glyphs[name].width * k)
            assert '"' not in s and "$" not in s
            rows.append(f'    "{s}"'); n = max(n, t)
        out += [f"/// From the space to the tilde, then the letters with an accent.", f"const {face}: [str; {len(rows)}] = ["] + rows + ["]", ""]
        print(face, "most triangles of a letter", n)
    open(os.path.join(ROOT, "cook/mesh/letters.blood"), "w").write("\n".join(out))


if __name__ == "__main__": main()
