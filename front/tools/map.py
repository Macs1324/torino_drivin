#!/usr/bin/env python3
"""Build map.pak, the drawn map of the centre, from the city's topographic data. Format: docs/formats-front.md.

    ogr2ogr writes the layers below to build/front-map/*.json; then: python3 -I front/tools/map.py [out.pak]
"""
import json, math, os, re, struct, subprocess, sys
import shapely
from shapely.geometry import LineString, MultiLineString, box, shape
from shapely.ops import linemerge, unary_union

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pack import ROOT, write_pak

SRC = os.path.join(ROOT, "data/raw/geo/core_wide.gpkg")
TMP = os.path.join(ROOT, "build/front-map")
LAYERS = {"010107": "010107_ELEMENTO_STRADALE", "020102": "020102_EDIFICIO", "040101": "040101_AREA_BAGNATA_DI_CORSO_ACQUA",
          "060401": "060401_AREA_VERDE", "060101": "060101_BOSCO"}
E0, N0 = 396500.0, 4991700.0
CLIP = box(394700, 4988950, 398250, 4992900)
BLOCK, WATER, PARK = 0, 1, 2
PEDESTRIAN, LOCAL, MAIN, AVENUE = 0, 1, 2, 3
EDGES = []
SMALL = {"di", "del", "della", "dei", "degli", "delle", "da", "e", "al", "alla", "d"}
# String key order from PLACE_SANCARLO in strings.txt, with positions in EPSG:32632.
PLACES = ["PIAZZA S. CARLO", "PIAZZA CASTELLO", "PIAZZA VITTORIO VENETO", (395952, 4990780), (397370, 4990900), (397560, 4990712),
          (397131, 4991446), (396850, 4989900), "PIAZZA CARIGNANO", "PIAZZA STATUTO"]


def load(key):
    path = os.path.join(TMP, key + ".json")
    if not os.path.exists(path) or os.path.getmtime(path) < os.path.getmtime(SRC):
        os.makedirs(TMP, exist_ok=True)
        if os.path.exists(path):
            os.remove(path)
        subprocess.run(["ogr2ogr", "-f", "GeoJSON", path, SRC, LAYERS[key] + "_ETRF2000"], check=True)
    with open(path, encoding="utf-8") as f:
        return [(x["properties"], shape(x["geometry"])) for x in json.load(f)["features"] if x["geometry"]]


def nice(s):
    # The city writes final accents as apostrophes: CITTA'.
    s = re.sub(r"([AEIOU])'(?=\s|$)", lambda m: "ÀÈÌÒÙ"["AEIOU".index(m[1])], s)
    out = []
    for i, w in enumerate(re.sub(r"\bS\.\s*", "SAN ", s).split()):
        if re.fullmatch(r"[IVX]+", w):
            out.append(w)
        elif i and w.lower() in SMALL:
            out.append(w.lower())
        else:
            out.append(re.sub(r"(^|['’.-])(\w)", lambda m: m[1] + m[2].upper(), w.lower()).replace("'", "’"))
    return " ".join(out).replace("San Stefano", "Santo Stefano")


def xz(p):
    return p[0] - E0, N0 - p[1]


def triangles(geom, kind, out):
    n = 0
    for g in getattr(geom, "geoms", [geom]):
        if g.is_empty or g.geom_type != "Polygon":
            continue
        # Edges keep the area on their right on screen, so the reader can soften the outer side.
        g = shapely.geometry.polygon.orient(g, -1)
        for ring in [g.exterior, *g.interiors]:
            c = [xz(q) for q in ring.coords]
            EDGES.extend((kind, a, b) for a, b in zip(c, c[1:]))
        for t in shapely.constrained_delaunay_triangles(g).geoms:
            p = [xz(c) for c in t.exterior.coords[:3]]
            out.append((kind, p))
            n += 1
    return n


def main():
    out = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "data/cooked/map.pak")
    tris = []
    built = unary_union([g.buffer(1.5, join_style="mitre") for _, g in load("020102")]).buffer(-1.5, join_style="mitre")
    built = shapely.make_valid(built.simplify(1.6))
    blocks = [g for g in getattr(built, "geoms", [built]) if g.geom_type == "Polygon" and g.area > 120]
    blocks = [shapely.Polygon(g.exterior, [r for r in g.interiors if shapely.Polygon(r).area > 90]) for g in blocks]
    print("block triangles", sum(triangles(g, BLOCK, tris) for g in blocks))
    river = unary_union([g for _, g in load("040101")]).intersection(CLIP).simplify(1.5)
    print("water triangles", triangles(river, WATER, tris))
    green = unary_union([g.buffer(4) for _, g in load("060401") + load("060101")]).buffer(-4).simplify(3).difference(river)
    park = [g for g in green.geoms if g.area > 2500]
    print("park triangles", sum(triangles(g, PARK, tris) for g in park))

    roads = {}
    for p, g in load("010107"):
        walk = p["CLASSIFICA_FUNZIONALE_FRC"] == "strada pedonale" or p["SENSO_DI_MARCIA"] == "divieto di accesso"
        big = p["CLASSIFICA_FUNZIONALE_FRC"] == "strada locale di grande importanza"
        name = p["TOPONIMO"] or ""
        kind = PEDESTRIAN if walk else AVENUE if big and name.startswith("CORSO") or "scorrimento" in p["CLASSIFICA_TECNICO-FUNZIONALE"] else MAIN if big else LOCAL
        roads.setdefault((kind, nice(name)), []).append(g)
    names, pts, recs, labels, by_name = [""], [], [], [], {}
    for (kind, name), gs in sorted(roads.items()):
        if name not in names:
            names.append(name)
        n = names.index(name)
        m = linemerge(MultiLineString([LineString(c.coords) for g in gs for c in getattr(g, "geoms", [g])]))
        for line in getattr(m, "geoms", [m]):
            c = [xz(q) for q in line.simplify(0.8).coords]
            recs.append((len(pts), len(c), kind, n))
            pts += c
            by_name.setdefault(name, []).append((line.length, kind, line))
    for name, ls in by_name.items():
        if not name:
            continue
        total, (_, kind, line) = sum(l[0] for l in ls), max(ls, key=lambda l: l[0])
        # Lay the label along the straightest long piece.
        c = [xz(q) for q in line.simplify(6).coords]
        a, b = max(zip(c, c[1:]), key=lambda s: math.dist(*s))
        ang = math.atan2(b[1] - a[1], b[0] - a[0])
        ang = ang + math.pi if ang <= -math.pi / 2 + 0.05 else ang - math.pi if ang > math.pi / 2 + 0.05 else ang
        labels.append(((a[0] + b[0]) / 2, (a[1] + b[1]) / 2, ang, min(math.dist(a, b) * 1.15, total), names.index(name), kind))
    labels.sort(key=lambda l: (-l[5], -l[3]))
    raw = {}
    for p, g in load("010107"):
        raw.setdefault(p["TOPONIMO"], []).append(g)
    places = []
    for q in PLACES:
        if isinstance(q, str):
            assert q in raw, q
            c = unary_union(raw[q]).envelope.centroid
            q = (c.x, c.y)
        places.append(xz(q))
    print(len(recs), "roads,", len(pts), "points,", len(labels), "labels,", [tuple(map(round, p)) for p in places])
    text, offs = bytearray(), bytearray()
    for n in names:
        b = n.encode()
        offs += struct.pack("<II", len(text), len(b))
        text += b
    tris.sort(key=lambda t: t[0])
    write_pak(out, b"TMAP", 1, [
        (1, 8, b"".join(struct.pack("<ff", *p) for p in pts)),
        (2, 12, b"".join(struct.pack("<IIHH", *r) for r in recs)),
        (3, 28, b"".join(struct.pack("<I6f", k, *p[0], *p[1], *p[2]) for k, p in tris)),
        (4, 24, b"".join(struct.pack("<4fII", *l) for l in labels)),
        (5, 8, bytes(offs)), (6, 1, bytes(text)),
        (7, 8, b"".join(struct.pack("<ff", *p) for p in places)),
        (8, 20, b"".join(struct.pack("<I4f", k, *a, *b) for k, a, b in EDGES))])
    print(out, os.path.getsize(out), "bytes,", len(tris), "triangles,", len(EDGES), "edges")


if __name__ == "__main__":
    main()
