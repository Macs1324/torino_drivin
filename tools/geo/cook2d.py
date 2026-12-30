#!/usr/bin/env python3
"""2D polygon stage of the city cook: GeoPackage, DTM, trees and OSM in, city2d.bin out.

Everything with rules about height, kerbs, lanes or facades is in cook/city. This file only does what GEOS and PROJ
are for: planar partition, triangulation, roof insets and reprojection. Run: python3 -I tools/geo/cook2d.py [OUT]
Coordinates out: x = E - 396500, z = 4991700 - N, integers in 1/128 m where a crack would show.
"""
import csv, json, math, os, sqlite3, struct, sys, time
import numpy as np, pyproj, shapely
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GEO = ROOT + "/data/raw/geo/"
OUT = sys.argv[1] if len(sys.argv) > 1 else ROOT + "/data/cooked/work/city2d.bin"
E0, N0, Q = 396500.0, 4991700.0, 128
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from outline import outline  # noqa: E402
BOX = outline()[1]  # the city a player can reach and the streets seen beyond it
OSM_SHIFT = (-0.513, 0.261)  # geodata.md 2.4
T0 = time.time()


def log(*a):
    print(f"{time.time() - T0:6.1f}s", *a, flush=True)


# ---- materials, levels, kinds: the same numbers as cook/city/raw.blood ----
MAT = dict(asphalt=0, slab=1, sett=2, pave=3, pave_asphalt=4, marble=5, grass=6, earth=7, court=8, water=9, trackbed=10,
           wall_top=11, stairs=12, kerb=13, sand=14, sport=15, deck=16)
ROAD, RAISED, RAMP, FLUSH, GREEN, WATER, STAIRS, NONE = range(8)  # level: which height step a polygon takes
VEHICLE, FOOT, ISLAND, RAIL, ARCADE, PASSAGE, COURT, PARK, RIVER, OTHER, CYCLE, SQUARE = range(12)  # kind
CITY, WET, LOW, SLOPE, TERRACE = range(5)  # terrain zone

SLAB_STREETS = ("VIA PO", "PIAZZA VITTORIO", "VIA PIETRO MICCA", "VIA CERNAIA", "VIA GIUSEPPE GARIBALDI", "VIA ROMA", "PIAZZA CASTELLO",
                "PIAZZA SAN CARLO", "PIAZZA S. CARLO", "PIAZZA CARLO FELICE", "VIA LAGRANGE", "VIA CARLO ALBERTO", "VIA ACCADEMIA", "PIAZZA GRAN MADRE")
# Points inside polygons that lie below a retaining wall: the Murazzi quays and the moat of Palazzo Madama.
LOW_AT = [(659, 1109), (696, 1071), (569, 1255), (511, 1341), (1365, 493), (675, 1074), (705, 1035), (86.7, 13.3), (66.7, 66.7)]
# Ramps from the river road to the quays: a point inside, the top end, the bottom end.
SLOPES = [((838, 886), (874.5, 848), (804.5, 924)), ((961, 757), (924.5, 797), (997.5, 721)), ((501, 1332), (455, 1395), (547, 1267))]
# Level squares on a hill, which the survey smears into its slope: outline, the gate where the way comes up, a point with the level.
TERRACES = [([(919.8, 1289.3), (945.2, 1259.9), (951.5, 1262.2), (957.5, 1266.6), (962.2, 1271.6), (957.2, 1276.8), (966.5, 1286.2), (962, 1300), (939, 1312)],
             (959.7, 1274.2), (938, 1284))]
# The churchyard of the Duomo stands on seven steps that the survey leaves out: a point of the front, its turn in degrees, then
# the platform before it from left to right and from back to front, and how far the steps run. `PODIUM` in cook/city/ground.blood has the same.
PODIUM, PODIUM_TURN, PODIUM_BOX, PODIUM_RUN = (-0.75, -250.45), 244.3, (-16.0, -0.2, 14.5, 3.8), 2.8
# Volumes replaced by hand-made meshes: name, point, radius that must contain the volume centroid.
LANDMARKS = [("mole", (631, 254), 30), ("palazzo_madama", (53, 26), 42), ("palazzo_reale", (105, -175), 34), ("gran_madre", (1093, 1005), 42),
             ("san_carlo", (-268, 456), 22), ("santa_cristina", (-241, 469), 20), ("porta_nuova", (-548, 1032), 110), ("san_lorenzo", (-26, -103), 14),
             ("cappella_sindone", (60, -222), 14), ("torre_littoria", (-99, 71), 14), ("duomo", (30, -240), 30)]

db = sqlite3.connect(f"file:{GEO}core_big.gpkg?mode=ro", uri=True)


def layer(name, *cols):
    """Geometries of a layer in world coordinates, and its attribute rows."""
    rows = db.execute(f'select geometria{"".join("," + c for c in cols)} from "{name}_ETRF2000"').fetchall()
    skip = (0, 32, 48, 48, 64)
    g = shapely.from_wkb([r[0][8 + skip[(r[0][3] >> 1) & 7]:] for r in rows])
    c = shapely.get_coordinates(g)
    g = shapely.set_coordinates(g, np.stack([np.round((c[:, 0] - E0) * Q) / Q, np.round((N0 - c[:, 1]) * Q) / Q], 1))
    return g, [r[1:] for r in rows]


def num(s):
    try:
        return float(s)
    except (TypeError, ValueError):
        return 0.0


# ---- roads first: street names decide paving ----
road_g, road_a = layer("010107_ELEMENTO_STRADALE", "NUMERO_CORSIE", "SENSO_DI_MARCIA", "CLASSE_DI_LARGHEZZA", "CLASSIFICA_FUNZIONALE_FRC",
                       "RESTRIZIONI_DI_ACCESSO", "TOPONIMO", "TIPO", "SEDE")
road_tree = shapely.STRtree(road_g)
names, name_id = [], {}


def name_of(s):
    s = " ".join((s or "").split())
    if s in ("", "nd"):
        s = ""
    if s not in name_id:
        name_id[s] = len(names)
        names.append(s)
    return name_id[s]


name_of("")


def street_near(g):
    return [road_a[i][5] or "" for i in road_tree.nearest(shapely.point_on_surface(g))]


# ---- ground polygons, highest priority first ----
src_g, src = [], []  # src: (mat, level, kind, priority)


def add(g, attrs):
    src_g.extend(g)
    src.extend(attrs)


def stone(fondo):
    return bool(fondo) and "lapideo" in fondo


g, a = layer("010201_SEDE_DI_TRASPORTO_SU_FERRO", "FONDO")
# Tram reservations are grass, station yards are ballast.
add(g, [(MAT["trackbed"] if r[0] == "pavimentato" else MAT["earth"] if q.area > 12000 else MAT["grass"], ROAD if r[0] == "pavimentato" else FLUSH, RAIL, 0) for q, r in zip(g, a)])

g, a = layer("010101_AREA_DI_CIRCOLAZIONE_VEICOLARE", "ZONA", "FONDO", "LIVELLO", "SEDE")
veh_name = street_near(g)
for q, r, s in zip(g, a, veh_name):
    m = MAT["asphalt"]
    if stone(r[1]):
        slab = s.startswith(SLAB_STREETS) and r[0] != "parcheggio"
        m = MAT["slab"] if slab else MAT["sett"]
    elif r[1] == "non pavimentato":
        m = MAT["earth"]
    add([q], [(m, ROAD, VEHICLE, 6 if r[3] == "in galleria" else 1)])

g, a = layer("010103_AREA_DI_CIRCOLAZIONE_CICLABILE", "FONDO")
add(g, [(MAT["slab"] if stone(r[0]) else MAT["asphalt"], ROAD, CYCLE, 2) for r in a])

g, a = layer("010102_AREA_DI_CIRCOLAZIONE_PEDONALE", "ZONA", "FONDO", "LIVELLO")
ped_name = street_near(g)
for q, r, s in zip(g, a, ped_name):
    z = r[0] or ""
    m = MAT["pave"] if stone(r[1]) else MAT["earth"] if r[1] == "non pavimentato" else MAT["pave_asphalt"]
    lv, k = FLUSH, FOOT
    if z == "area a porticato":
        m, lv, k = MAT["marble"] if s.startswith(("VIA ROMA", "PIAZZA S. CARLO", "PIAZZA CASTELLO", "PIAZZA CARLO FELICE")) else MAT["pave"], RAISED, ARCADE
        if s.startswith("VIA ROMA"):
            lv = FLUSH
    elif z in ("su marciapiede sopraelevato", "su salvagente"):
        lv = RAISED
    elif z == "scivolo pedonale":
        lv = RAMP
    elif z.startswith("percorsi a gradinate"):
        lv, m = STAIRS, MAT["stairs"]
    elif z == "galleria pedonale":
        k, m = PASSAGE, MAT["marble"]
    elif z.startswith("aree solo pedonali"):
        k = SQUARE
        if stone(r[1]) and s.startswith(("PIAZZA VITTORIO", "PIAZZA S. CARLO")):
            m = MAT["sett"]
    elif z == "su marciapiede a raso" and s.startswith("PIAZZA VITTORIO") and q.area > 300:
        m, k = MAT["sett"], SQUARE
    elif z == "vialetto":
        k = PARK
    add([q], [(m, lv, k, 3)])

g, a = layer("020205_MANUFATTO_DI_INFRASTRUTTURA_DI_TRASPORTO", "TIPO", "FONDO", "ALBERATE")
for q, r in zip(g, a):
    f = r[1] or ""
    if r[0] in ("spartitraffico", "rotatoria"):
        m = MAT["grass"] if "verde" in f else MAT["earth"] if "terra" in f else MAT["pave"] if stone(f) else MAT["pave_asphalt"]
        add([q], [(m, RAISED, ISLAND, 4)])
    elif r[0] == "zona di transito pedonale":
        add([q], [(MAT["pave"] if stone(f) else MAT["pave_asphalt"], ROAD, ISLAND, 4)])
    elif r[0].startswith("piazzale"):
        add([q], [(MAT["asphalt"], ROAD, OTHER, 7)])
    elif r[0] == "rampa":
        add([q], [(MAT["asphalt"], FLUSH, COURT, 5)])

g, a = layer("020401_MURO_DI_SOSTEGNO_E_RITENUTA_DEL_TERRENO", "TIPO")
add(g, [(MAT["wall_top"] if r[0].startswith("muro") else MAT["grass"], FLUSH, OTHER, 5) for r in a])
g, a = layer("020206_AREA_ATTREZZATA_DEL_SUOLO", "TIPO")
for q, r in zip(g, a):
    if r[0] in ("scala", "scala di sicurezza"):
        add([q], [(MAT["stairs"], STAIRS, OTHER, 4)])
    else:
        add([q], [(MAT["pave"] if "marciapiede" in r[0] or "rampa" in r[0] else MAT["court"], FLUSH, COURT, 6)])
g, a = layer("060401_AREA_VERDE", "TIPO")
add(g, [(MAT["sand"] if r[0] == "giochi bimbi" else MAT["grass"], GREEN, PARK, 7) for r in a])
for nm, m, k in (("020204_ATTREZZATURA_SPORTIVA", "sport", PARK), ("060101_BOSCO", "grass", PARK), ("060106_COLTURA_AGRICOLA", "grass", PARK),
                 ("010105_VIABILITA_MISTA_SECONDARIA", "earth", PARK), ("050304_AREA_IN_TRASFORMAZIONE_O_NON_STRUTTURATA", "earth", OTHER),
                 ("020502_ARGINE", "grass", PARK), ("050301_FORMA_NATURALE_DEL_TERRENO", "earth", PARK),
                 ("020505_OPERA_PORTUALE_E_DI_DIFESA_DELLE_COSTE", "pave", OTHER), ("020202_MANUFATTO_MONUMENTALE_E_DI_ARREDO_URBANO", "pave", OTHER)):
    g, _ = layer(nm)
    add(g, [(MAT[m], GREEN if m == "grass" else FLUSH, k, 8)] * len(g))
for nm in ("040101_AREA_BAGNATA_DI_CORSO_ACQUA", "040102_SPECCHIO_D'ACQUA", "020503_OPERA_IDRAULICA_DI_REGOLAZIONE"):
    g, _ = layer(nm)
    # Ponds and brooks lie in the ordinary terrain; only the Po and the Dora have a level of their own.
    big = shapely.buffer(shapely.union_all([q for q in g if q.area > 3000]), 30)
    add(g, [(MAT["water"], WATER, RIVER if nm[:6] == "020503" or (nm[:6] == "040101" and q.intersects(big)) or q.area > 3000 else OTHER, 9) for q in g])

def podium(grow):
    x0, z0, x1, z1 = PODIUM_BOX
    s, c = math.sin(math.radians(PODIUM_TURN)), math.cos(math.radians(PODIUM_TURN))
    return shapely.Polygon([(PODIUM[0] + x * c + z * s, PODIUM[1] - x * s + z * c) for x, z in
                            ((x0 - grow, z0 - grow), (x1 + grow, z0 - grow), (x1 + grow, z1 + grow), (x0 - grow, z1 + grow))])


add([podium(0)], [(MAT["slab"], FLUSH, SQUARE, -1)])
for i in range(4):  # a flight on each side, cut at the corners so that its treads run along it
    a, b = shapely.get_coordinates(podium(0)), shapely.get_coordinates(podium(PODIUM_RUN))
    add([shapely.Polygon([a[i], b[i], b[i + 1], a[i + 1]])], [(MAT["stairs"], STAIRS, SQUARE, -1)])
add([shapely.Polygon(p) for p, _, _ in TERRACES], [(MAT["court"], FLUSH, SQUARE, -1)] * len(TERRACES))
terrace = {len(src_g) - len(TERRACES) + n: len(SLOPES) + n for n in range(len(TERRACES))}

src_g, src = np.array(src_g), np.array(src)

# ---- buildings ----
vol_g, vol_a = layer("020101_UNITA_VOLUMETRICA", "TIPO_DI_PORZIONE", "ALTEZZA_VOLUME", "QUOTA_GRONDA", "QUOTA_SUOLO", "NUMERO_DI_PIANI", "CODICE_CENTROIDE")
bridge_g, bridge_a = layer("020301_PONTE_VIADOTTO_CAVALCAVIA", "TIPO", "NOME", "USO")
keep = np.array([r[2] == "stradale" or r[1] == "PASSERELLA FRANCO MELLANO" for r in bridge_a])
bridge_g, bridge_a = bridge_g[keep], [r for r, k in zip(bridge_a, keep) if k]
log("read", len(src_g), "ground polygons,", len(vol_g), "volumes")

# ---- planar partition ----
inside_src = shapely.intersects(src_g, BOX)
src_g, src = src_g[inside_src], src[inside_src]
inside = shapely.intersects(vol_g, BOX) & shapely.covers(BOX, shapely.centroid(vol_g))
vol_g, vol_a = vol_g[inside], [r for r, k in zip(vol_a, inside) if k]
# Cafe terraces and low boxes without a known height stand against the porticoes. As buildings they would take the place
# of the arches behind them.
min_g, min_a = layer("020106_EDIFICIO_MINORE", "TIPOLOGIA_EDILIZIA", "TIPOLOGIA_EDILIZIA", "EPOCA_DI_COSTRUZIONE", "STATO", "NOME")
i, j = shapely.STRtree(min_g).query(shapely.point_on_surface(vol_g), predicate="intersects")
gone = np.zeros(len(vol_g), bool)
kinds = np.array([min_a[q][0] for q in j])
gone[i[kinds == "dehor stabile"]] = True
low = i[(kinds == "basso fabbricato generico") & np.array([num(vol_a[q][1]) <= 0 for q in i])]
porch = vol_g[[r[0] == "soffitto di portico" for r in vol_a]]
gone[low[np.unique(shapely.STRtree(porch).query(vol_g[low], predicate="dwithin", distance=4.0)[0])]] = True
# So does a newsstand that leans on the arches: it would cut one of them in two.
stand = i[kinds == "chiosco"]
gone[stand[np.unique(shapely.STRtree(porch).query(vol_g[stand], predicate="dwithin", distance=0.3)[0])]] = True
# Sheds and meter boxes that stand alone on a lawn have no height, no use and no picture: bare boxes in a garden.
lawn = shapely.make_valid(src_g[src[:, 0] == MAT["grass"]])
house = shapely.STRtree(vol_g[np.setdiff1d(np.arange(len(vol_g)), i)])
box = np.unique(i[np.isin(kinds, ("basso fabbricato generico", "baracca", "garage, box auto")) & (shapely.area(vol_g[i]) < 80)])
box = np.setdiff1d(box, box[np.unique(house.query(vol_g[box], predicate="dwithin", distance=1.0)[0])])
ring = shapely.difference(shapely.buffer(vol_g[box], 1.5), vol_g[box])
a, b = shapely.STRtree(lawn).query(ring, predicate="intersects")
box = box[np.bincount(a, shapely.area(shapely.intersection(ring[a], lawn[b])), len(ring)) > 0.45 * shapely.area(ring)]
gone[box] = True
log("left out", len(box), "boxes on lawns")
log("left out", int(gone.sum()), "terraces and low boxes at porticoes,", round(float(shapely.area(vol_g[gone]).sum())), "m2")
vol_g, vol_a = vol_g[~gone], [r for r, k in zip(vol_a, gone) if not k]
lines = np.concatenate([shapely.boundary(src_g), shapely.boundary(vol_g), shapely.boundary(bridge_g), [BOX.boundary]])
faces = shapely.get_parts(shapely.polygonize(shapely.get_parts(shapely.unary_union(lines, grid_size=1 / Q))))
at = shapely.point_on_surface(faces)
vt = shapely.STRtree(vol_g)
f_vol = np.full(len(faces), -1)
i, j = vt.query(at, predicate="intersects")
f_vol[i] = j
k = shapely.intersects(at, BOX) | (f_vol >= 0)
faces, at, f_vol = faces[k], at[k], f_vol[k]

porch = np.array([r[0].startswith("soffitto") for r in vol_a])
f_open = (f_vol < 0) | porch[f_vol]
f_bridge = np.full(len(faces), -1)
i, j = shapely.STRtree(bridge_g).query(at, predicate="intersects")
f_bridge[i] = j
# A face takes the polygon of highest priority. Under a bridge the road polygon is the deck and the next one is the ground.
i, j = shapely.STRtree(src_g).query(at, predicate="intersects")
order = np.lexsort((shapely.area(src_g)[j], src[j, 3], i))
top, under = np.full(len(faces), -1), np.full(len(faces), -1)
for a, b in zip(i[order], j[order]):
    road = src[b, 3] <= 4
    if f_bridge[a] >= 0 and not road:
        if under[a] < 0:
            under[a] = b
    elif top[a] < 0:
        top[a] = b
log(len(faces), "faces; open without a polygon:", int((f_open & (top < 0) & (under < 0)).sum()), "area",
    round(shapely.area(faces[f_open & (top < 0) & (under < 0)]).sum()), "m2")

# A small hole in the pavement, where a kiosk or a low box was left out, is paved like what lies round it.
bare = np.flatnonzero(f_open & (f_vol < 0) & (top < 0) & (under < 0) & (shapely.area(faces) < 60))
i, j = shapely.STRtree(faces).query(faces[bare], predicate="touches")
edge = shapely.length(shapely.intersection(shapely.boundary(faces[bare[i]]), shapely.boundary(faces[j]))) * (top[j] >= 0) * (f_vol[j] < 0) * (f_bridge[j] < 0)
best = np.lexsort((edge, i))
last = best[np.append(np.diff(i[best]) > 0, True)]
paved = last[(edge[last] > 0.2) & (np.bincount(i, edge, len(bare))[i[last]] > 0.45 * shapely.length(faces[bare[i[last]]]))]
top[bare[i[paved]]] = top[j[paved]]
log("paved", len(paved), "small holes")

VOID = (MAT["court"], FLUSH, OTHER)
low = set(int(b) for p in LOW_AT for b in [_ for _ in shapely.STRtree(src_g).query(shapely.Point(p), predicate="intersects")])
slope = {}
for n, (p, _, _) in enumerate(SLOPES):
    for b in shapely.STRtree(src_g).query(shapely.Point(p), predicate="intersects"):
        slope[int(b)] = n
low -= set(slope)
kept = np.cumsum(inside_src) - 1
terrace = {int(kept[s]): n for s, n in terrace.items()}


def face_key(f):
    """(solid volume, cover volume, mat, level, kind, zone, slope, bridge) of the ground layer, then the deck mat or -1."""
    v, b = f_vol[f], f_bridge[f]
    solid = v if v >= 0 and not porch[v] else -1
    cover = v if v >= 0 and porch[v] else -1
    if solid >= 0:
        return (solid, -1, 0, NONE, OTHER, CITY, -1, -1, -1, 0)
    s = under[f] if b >= 0 else top[f]
    m, lv, k = tuple(src[s][:3]) if s >= 0 else VOID
    if b >= 0 and s < 0:
        m, lv, k = MAT["earth"], GREEN, PARK
    zone = WET if lv == WATER and k == RIVER else TERRACE if int(s) in terrace else LOW if int(s) in low else SLOPE if int(s) in slope else CITY
    dm, dl = -1, 0
    if b >= 0:
        t = top[f]
        dm, dl = (int(src[t][0]), int(src[t][1])) if t >= 0 else (MAT["pave"], RAISED)
        dl = RAISED if dl == RAISED else ROAD
    return (-1, int(cover), int(m), int(lv), int(k), zone, slope.get(int(s), terrace.get(int(s), -1)), int(b), dm, dl)


keys = [face_key(f) for f in range(len(faces))]
uniq = {}
gid = np.array([uniq.setdefault(k, len(uniq)) for k in keys])
# Dissolve equal neighbours, then drop vertices that do not matter. Shared borders stay shared.
order = np.argsort(gid, kind="stable")
cuts = np.flatnonzero(np.diff(gid[order])) + 1
cover = [shapely.coverage_union_all(faces[c]) if len(c) > 1 else faces[c[0]] for c in np.split(order, cuts)]
parts, owner = shapely.get_parts(cover, return_index=True)
before = shapely.get_num_coordinates(parts).sum()
simple = shapely.coverage_simplify(parts, 0.16)
c = shapely.get_coordinates(simple)
simple = shapely.set_coordinates(simple, np.round(c * Q) / Q)
ok = shapely.is_valid(simple) & (shapely.area(simple) > 0)
log("dissolved to", len(parts), "polygons,", before, "->", shapely.get_num_coordinates(simple).sum(), "vertices, invalid", int((~ok).sum()))
poly_key = [list(uniq)[o] for o in owner]

# ---- cut with grid lines and triangulate ----
key_arr = np.array(poly_key)
open_ = key_arr[:, 0] < 0
lines = [shapely.boundary(simple)]
for step, sel in ((8, open_),):
    b = shapely.bounds(simple[sel])
    which, seg = [], []
    for p, (x0, y0, x1, y1) in zip(np.flatnonzero(sel), b):
        for x in np.arange(math.floor(x0 / step) * step, x1 + step, step):
            seg.append(((x, y0 - 1), (x, y1 + 1)))
            which.append(p)
        for y in np.arange(math.floor(y0 / step) * step, y1 + step, step):
            seg.append(((x0 - 1, y), (x1 + 1, y)))
            which.append(p)
    lines.append(shapely.intersection(shapely.linestrings(np.array(seg)), simple[np.array(which)]))
lines = np.concatenate([shapely.get_parts(l) for l in lines])
lines = lines[shapely.get_dimensions(lines) == 1]
net = shapely.unary_union(lines, grid_size=1 / Q)
cells = shapely.get_parts(shapely.polygonize(shapely.get_parts(net)))
at = shapely.point_on_surface(cells)
i, j = shapely.STRtree(simple).query(at, predicate="intersects")
cell_poly = np.full(len(cells), -1)
cell_poly[i] = j
lost = (cell_poly < 0) & shapely.covers(BOX, at)
log(len(cells), "cells, outside every polygon:", int(lost.sum()), "area", round(shapely.area(cells[lost]).sum(), 2))
# The ground under the buildings, for what one sees past their feet: cut from the same net, so that it shares every corner with the paving.
k = cell_poly >= 0
k[k] = [poly_key[p][0] >= 0 for p in cell_poly[k]]
floor_t, own = shapely.get_parts(shapely.constrained_delaunay_triangles(cells[k]), return_index=True)
floor_xy = np.round(shapely.get_coordinates(floor_t).reshape(-1, 4, 2)[:, :3] * Q).astype("<i4").reshape(-1, 6)
floor_tris = np.column_stack([floor_xy, np.array([poly_key[p][0] for p in cell_poly[k]], "<i4")[own]]).astype("<i4")
log(len(floor_tris), "triangles under buildings")
k = (cell_poly >= 0)
k[k] = open_[cell_poly[k]]
cells, cell_poly = cells[k], cell_poly[k]
tri, own = shapely.get_parts(shapely.constrained_delaunay_triangles(cells), return_index=True)
tri_poly = cell_poly[own]
tc = shapely.get_coordinates(tri).reshape(-1, 4, 2)[:, :3]
ti = np.round(tc * Q).astype(np.int64)
assert np.abs(ti - tc * Q).max() == 0, "triangle vertex off the snap grid"
area2 = (ti[:, 1, 0] - ti[:, 0, 0]) * (ti[:, 2, 1] - ti[:, 0, 1]) - (ti[:, 2, 0] - ti[:, 0, 0]) * (ti[:, 1, 1] - ti[:, 0, 1])
flip = area2 > 0  # counter-clockwise seen from above with z south means negative area in (x, z)
ti[flip] = ti[flip][:, ::-1]
k = area2 != 0
ti, tri_poly = ti[k], tri_poly[k]
code = (ti[..., 0] + (1 << 20)) << 22 | (ti[..., 1] + (1 << 20))
uv, inv = np.unique(code, return_inverse=True)
tvtx = np.stack([(uv >> 22) - (1 << 20), (uv & ((1 << 22) - 1)) - (1 << 20)], 1).astype(np.int32)
tris = np.concatenate([inv.reshape(-1, 3), tri_poly[:, None]], 1).astype(np.uint32)
log(len(tris), "ground triangles,", len(tvtx), "vertices, area", round(np.abs(area2[k]).sum() / 2 / Q / Q), "of",
    round(shapely.area(simple[open_]).sum()))

# ---- polygon rings, used for walls ----
ring_rows, ring_xy, poly_rows = [], [], []
for p, q in enumerate(simple):
    first = len(ring_rows)
    for r in [q.exterior, *q.interiors]:
        xy = np.round(np.array(r.coords)[:-1] * Q).astype(np.int32)
        ring_rows.append((len(ring_xy), len(xy)))
        ring_xy.extend(xy.tolist())
    poly_rows.append([*poly_key[p], first, len(ring_rows) - first])

# ---- volume attributes ----
bld_g, bld_a = layer("020102_EDIFICIO", "TIPOLOGIA_EDILIZIA", "CATEGORIA_USO", "EPOCA_DI_COSTRUZIONE", "MONUMENTALE", "NOME")
nb = len(bld_g)
all_g, all_a = np.concatenate([bld_g, min_g]), bld_a + min_a
i, j = shapely.STRtree(all_g).query(shapely.point_on_surface(vol_g), predicate="intersects")
v_bld = np.full(len(vol_g), -1)
v_bld[i] = j


def epoch(s):
    """0 to 1918, 1 to 1945, 2 to 1960, 3 later, 4 unknown."""
    if not s or s == "non conosciuto":
        return 4
    y = int(s[:4])
    return 0 if y <= 1918 else 1 if y <= 1945 else 2 if y <= 1960 else 3


def floors(s):
    """'5+s' is five floors and an attic, '5+1' five and a setback floor, '3/2' three on one side."""
    s = s or ""
    head = s.replace("/", "+").split("+")
    n = int(head[0]) if head[0].isdigit() else 0
    return n, "+s" in s


h = np.array([num(r[1]) for r in vol_a])
eaves = np.array([num(r[2]) for r in vol_a])
soil = np.array([num(r[3]) for r in vol_a])
fl = np.array([floors(r[4])[0] for r in vol_a])
attic = np.array([floors(r[4])[1] for r in vol_a])
ep = np.array([epoch(all_a[b][2]) if b >= 0 else 4 for b in v_bld])
kind = np.array([all_a[b][0] if b >= 0 else "" for b in v_bld], dtype=object)
use = np.array([all_a[b][1] if b >= 0 else "" for b in v_bld], dtype=object)
area = shapely.area(vol_g)
a, b = vt.query(vol_g, predicate="intersects")
k = a < b
a, b = a[k], b[k]
shared = shapely.length(shapely.intersection(shapely.boundary(vol_g[a]), shapely.boundary(vol_g[b])))
k = shared > 0.5
a, b = a[k], b[k]
small = np.isin(kind, ("garage, box auto", "baracca", "chiosco", "capannone", "servizi igienici", "dehor stabile", "serra", "portico non sovracostruito", "galleria non sovracostruita"))
# A shed as high as a tower is a slip of the survey: a wrong height, or both levels a hundred metres too high.
i, j = vt.query(vol_g, predicate="dwithin", distance=40)
k = soil[j] > 0
order = np.lexsort((soil[j[k]], i[k]))
own, level = i[k][order], soil[j[k]][order]
at_ = np.searchsorted(own, np.arange(len(vol_g)), "left"), np.searchsorted(own, np.arange(len(vol_g)), "right")
around = np.where(at_[1] > at_[0], level[np.minimum((at_[0] + at_[1]) // 2, len(level) - 1)], soil)
off = np.where((soil > 0) & (np.abs(soil - around) > 25), soil - around, 0)
log("levels far from their neighbours:", [round(float(v), 1) for v in off[off != 0]])
soil, eaves = soil - off, eaves - np.where(eaves > 0, off, 0)
missing = eaves <= 0
guess = np.zeros(len(h))
near = [[] for _ in h]
for p, q in zip(a, b):
    near[p].append(q)
    near[q].append(p)
for v in np.flatnonzero(missing):
    seen = [h[q] for q in near[v] if not missing[q]]
    guess[v] = fl[v] * 3.4 + 1 if fl[v] else float(np.median(seen)) if seen and area[v] < 50 and v_bld[v] < nb else 3.0
h = np.where(missing, guess, h)
eaves = np.where(missing, soil + guess, eaves)
tall = np.maximum(h, np.where((eaves > 0) & (soil > 0), eaves - soil, 0))
slip = ((v_bld >= nb) | small) & ~porch & (tall > 8) & (tall > 1.6 * np.sqrt(area)) & (area < 60)
log("sheds with a wrong height:", [(round(float(tall[v]), 1), round(float(area[v]))) for v in np.flatnonzero(slip)])
h, eaves = np.where(slip, 3.0, h), np.where(slip, soil + 3.0, eaves)
log("heights estimated:", int(missing.sum()), "of which 50 m2 or more:", int((missing & (area >= 50)).sum()))
# A stair head or a lift house that stands on a roof as a bare box goes down to the roof around it.
rim = shapely.length(vol_g)
heads = 0
for v in np.flatnonzero((area < 60) & ~small & ~porch & (h > 6) & ~np.isin(kind, ("chiesa", "campanile", "castello", "palazzo a torre, grattacielo"))):
    side = {}
    for q in near[v]:
        if v_bld[q] == v_bld[v] or eaves[q] < eaves[v]: side[q] = shapely.length(shapely.intersection(shapely.boundary(vol_g[v]), shapely.boundary(vol_g[q])))
    low = [q for q in side if 0.8 < eaves[v] - eaves[q] < 9]
    if not low or any(np.hypot(vol_g[v].centroid.x - p[0], vol_g[v].centroid.y - p[1]) < r + 12 for _, p, r in LANDMARKS): continue
    if sum(side[q] for q in low) > 0.45 * rim[v]:
        d = eaves[v] - max(eaves[q] for q in low)
        h[v], eaves[v], heads = h[v] - d, eaves[v] - d, heads + 1
log("stair heads let down to the roof:", heads)
flat = small | (h < 6) | (area < 12) | ((ep == 3) & (v_bld < nb))
shore = np.array([-1] * len(h))
for n, (nm, p, r) in enumerate(LANDMARKS):
    c = shapely.get_coordinates(shapely.centroid(vol_g))
    hit = (np.hypot(c[:, 0] - p[0], c[:, 1] - p[1]) < r) & (v_bld < nb) & (h > 5)
    shore[hit & (shore < 0)] = n
    log("landmark", nm, int(hit.sum()), "volumes, tallest", round(float(h[hit].max()), 2) if hit.any() else None)


# ---- roofs ----
def inset(q, d):
    return q.buffer(-d, join_style="mitre", mitre_limit=5)


def tris_of(g):
    """Corners of a constrained Delaunay triangulation, shape (n, 3, 2)."""
    p = shapely.get_parts(np.atleast_1d(g))
    p = p[shapely.get_dimensions(p) == 2]
    if len(p) == 0:
        return np.zeros((0, 3, 2))
    return shapely.get_coordinates(shapely.constrained_delaunay_triangles(p)).reshape(-1, 4, 2)[:, :3]


def shape(q):
    return (shapely.get_num_geometries(q), int(shapely.get_num_coordinates(q)))


MAX_DEPTH = 8.0
# Houses whose eaves differ by less share one roof. More would leave a blind wall in the middle of it.
STEP = 1.2
OVER = 0.5


def roof(q):
    """Triangles (x, z, depth from the eaves line) of a roof of equal pitch: rings at every depth where the inset changes shape."""
    deep = MAX_DEPTH
    lo, hi = 0.0, MAX_DEPTH
    if inset(q, hi).is_empty:
        while hi - lo > 0.02:
            m = (lo + hi) / 2
            if inset(q, m).is_empty:
                hi = m
            else:
                lo = m
        deep = lo
    depth, last, s0 = [], 0.0, shape(q)
    for d in np.linspace(0, deep, max(2, int(math.ceil(deep / 0.9)) + 1))[1:]:
        s1 = shape(inset(q, d))
        if s1 != s0:
            lo, hi = last, d
            while hi - lo > 0.06:
                m = (lo + hi) / 2
                if shape(inset(q, m)) == s0:
                    lo = m
                else:
                    hi = m
            depth += [lo, hi]
        last, s0 = d, s1
    depth = sorted({round(d, 3) for d in depth + [deep] if 0.05 < d <= deep})
    out = []

    def fill(area, nxt, d0, d1):
        t = tris_of(area)
        c = t.reshape(-1, 2)
        on = shapely.distance(shapely.points(c), nxt) < 1e-6 if d1 is not None and not nxt.is_empty else np.zeros(len(c), bool)
        out.append(np.column_stack([c, np.where(on, d1 or 0.0, d0)]).reshape(-1, 3, 3))

    ring, d0 = q.buffer(OVER, join_style="mitre", mitre_limit=2.5), -OVER
    for d1 in [0.0] + depth:
        nxt = q if d1 == 0 else inset(q, d1)
        fill(ring.difference(nxt), nxt, d0, d1)
        ring, d0 = nxt, d1
        if ring.is_empty:
            break
    if not ring.is_empty:
        fill(ring, ring, d0, None)
    return np.concatenate(out)


log("roofs")
vol_poly = [[] for _ in vol_g]  # simplified outline of each volume: its solid polygon or the open polygons below it
for p, key in enumerate(poly_key):
    v = key[0] if key[0] >= 0 else key[1]
    if v >= 0:
        vol_poly[v].append(p)
outline = np.array([shapely.union_all(simple[ps]) if ps else shapely.Polygon() for ps in vol_poly])
parent = list(range(len(h)))


def find(v):
    while parent[v] != v:
        parent[v] = parent[parent[v]]
        v = parent[v]
    return v


for p, q in zip(a, b):
    if not flat[p] and not flat[q] and abs(eaves[p] - eaves[q]) < STEP and shore[p] == shore[q]:
        parent[find(p)] = find(q)
groups = {}
for v in range(len(h)):
    if not flat[v] and not outline[v].is_empty:
        groups.setdefault(find(v), []).append(v)
rv, rt, failed = [], [], []
for root, vs in groups.items():
    whole = shapely.union_all(outline[vs]).buffer(0.02, join_style="mitre").buffer(-0.02, join_style="mitre").simplify(0.12)
    try:
        t = np.concatenate([roof(q) for q in shapely.get_parts(whole) if q.area > 1])
        t = t[shapely.area(shapely.polygons(t[:, :, :2])) > 1e-4]
        if len(vs) == 1:
            rv.append(t)
            rt.append(np.full(len(t), vs[0]))
            continue
        # Cut the shared roof along volume borders. The eaves overhang goes to the first volume in reach.
        inner = shapely.union_all(outline[vs])
        grown = shapely.buffer(outline[vs], OVER * 2.5, join_style="mitre", mitre_limit=2.5)
        zones, taken = [], inner
        for n, v in enumerate(vs):
            zones.append(shapely.union(outline[v], grown[n].difference(taken)))
            taken = taken.union(grown[n])
        zones, tg = np.array(zones), shapely.polygons(t[:, :, :2])
        zi, ti_ = shapely.STRtree(tg).query(zones, predicate="intersects")
        piece = shapely.intersection(tg[ti_], zones[zi])
        whole_tri = shapely.area(piece) > shapely.area(tg[ti_]) * 0.9999
        rv.append(t[ti_[whole_tri]])
        rt.append(np.array(vs)[zi[whole_tri]])
        piece, zi, ti_ = piece[~whole_tri], zi[~whole_tri], ti_[~whole_tri]
        part, own_ = shapely.get_parts(piece, return_index=True)
        k = (shapely.get_dimensions(part) == 2) & (shapely.area(part) > 1e-3)
        part, own_ = part[k], own_[k]
        cut, own2 = shapely.get_parts(shapely.constrained_delaunay_triangles(part), return_index=True)
        if len(cut):
            xy = shapely.get_coordinates(cut).reshape(-1, 4, 2)[:, :3]
            src_t = t[ti_[own_[own2]]]
            e1, e2 = src_t[:, 1, :2] - src_t[:, 0, :2], src_t[:, 2, :2] - src_t[:, 0, :2]
            det = e1[:, 0] * e2[:, 1] - e1[:, 1] * e2[:, 0]
            r_ = xy - src_t[:, None, 0, :2]
            u = (r_[..., 0] * e2[:, None, 1] - r_[..., 1] * e2[:, None, 0]) / det[:, None]
            w = (e1[:, None, 0] * r_[..., 1] - e1[:, None, 1] * r_[..., 0]) / det[:, None]
            d = src_t[:, None, 0, 2] + u * (src_t[:, 1, 2] - src_t[:, 0, 2])[:, None] + w * (src_t[:, 2, 2] - src_t[:, 0, 2])[:, None]
            rv.append(np.concatenate([xy, np.clip(d, -OVER, MAX_DEPTH)[..., None]], 2))
            rt.append(np.array(vs)[zi[own_[own2]]])
    except Exception as e:  # keep the city whole: these volumes get a flat roof and are counted
        failed += vs
        log("roof failed", vs[:4], repr(e)[:120])
flat[failed] = True
for v in np.flatnonzero(flat):
    for q in shapely.get_parts(outline[v]):
        if q.is_empty:
            continue
        t = tris_of(q)
        rv.append(np.concatenate([t, np.zeros((len(t), 3, 1))], 2))
        rt.append(np.full(len(t), v))
rv, rt = np.concatenate(rv), np.concatenate(rt)
cross = (rv[:, 1, 0] - rv[:, 0, 0]) * (rv[:, 2, 1] - rv[:, 0, 1]) - (rv[:, 2, 0] - rv[:, 0, 0]) * (rv[:, 1, 1] - rv[:, 0, 1])
rv[cross > 0] = rv[cross > 0][:, ::-1]
roofs = np.zeros(len(rt), dtype=[("p", "<f4", (3, 3)), ("vol", "<u4")])
roofs["p"], roofs["vol"] = rv, rt
log(len(roofs), "roof triangles,", len(groups), "pitched groups, failed volumes", len(failed), "of", len(h))

vols = np.zeros(len(h), dtype=[("eaves", "<f4"), ("soil", "<f4"), ("height", "<f4"), ("area", "<f4"), ("building", "<i4"), ("src", "<u4"),
                               ("landmark", "<i2"), ("floors", "u1"), ("epoch", "u1"), ("use", "u1"), ("flags", "u1"), ("pad", "<u2")])
USE = [("culto", 1), ("chiesa", 1), ("campanile", 1), ("industriale", 2), ("garage", 3), ("commerciale", 4), ("istruzione", 5), ("amministrativo", 6), ("servizi", 6),
       ("ferroviario", 7), ("museo", 8), ("basso fabbricato", 9)]
for v in range(len(h)):
    b = v_bld[v]
    u = next((n for w, n in USE if w in (use[v] or "") or w in (kind[v] or "")), 0)
    mon = 0 <= b < nb and all_a[b][3] == "monumentale"
    fg = (1 if porch[v] else 0) | (2 if vol_a[v][0] == "soffitto di sottopassaggio" else 0) | (4 if attic[v] else 0) | (8 if flat[v] else 0) \
        | (16 if mon else 0) | (32 if missing[v] else 0) | (64 if kind[v] in ("chiesa", "campanile") else 0) | (128 if b >= nb or small[v] else 0)
    vols[v] = (eaves[v] - 238, soil[v] - 238, h[v], area[v], b, int(num(vol_a[v][5])), shore[v], min(fl[v], 255), ep[v], u, fg, 0)

# ---- roads ----
roads = np.zeros(len(road_g), dtype=[("first", "<u4"), ("count", "<u4"), ("name", "<u2"), ("lanes", "u1"), ("dir", "u1"), ("width", "u1"), ("cls", "u1"),
                                     ("access", "u1"), ("kind", "u1")])
rpts = []
ACCESS = {"accesso non conosciuto": 0, "accesso libero": 0, "limitazioni periodiche": 1, "divieto di transito": 2, "accesso a pagamento": 3, "transito fisicamente impedito": 4}
CLS = {"strada locale di grande importanza": 0, "strada di collegamento locale": 1, "strada locale": 2, "strada pedonale": 3}
KIND = {"tronco ordinario": 0, "controviale": 1, "rotatoria": 2, "piazza": 3, "parcheggio": 4, "tratto pedonale": 5}
for n, (q, r) in enumerate(zip(road_g, road_a)):
    q = q.simplify(0.05)
    xy = np.array(q.coords)
    lanes = int(r[0][0]) if r[0] and r[0][0].isdigit() else 0
    d = {"senso unico": 1, "doppio senso di marcia": 2, "divieto di accesso": 0}.get(r[1], 2)
    w = 1 if r[2] and "minore" in r[2] else 2 if r[2] and "compresa" in r[2] else 3
    roads[n] = (len(rpts), len(xy), name_of(r[5]), lanes, d, w, CLS.get(r[3], 2), ACCESS.get(r[4], 0), KIND.get(r[6], 0) | (128 if r[7] == "in galleria" else 0))
    rpts.extend(xy.tolist())

# ---- bridges, slopes, junction areas, monuments ----
bridges = np.zeros(len(bridge_g), dtype=[("a", "<f4", 2), ("b", "<f4", 2), ("width", "<f4"), ("name", "<u2"), ("piers", "<u2")])
pier_g, _ = layer("020301103_PONTE_SOSTEGNO", "TIPO")
for n, (q, r) in enumerate(zip(bridge_g, bridge_a)):
    c = np.array(q.minimum_rotated_rectangle.exterior.coords)[:4]
    if np.linalg.norm(c[1] - c[0]) < np.linalg.norm(c[2] - c[1]):
        c = np.roll(c, -1, 0)
    bridges[n] = ((c[0] + c[3]) / 2, (c[1] + c[2]) / 2, np.linalg.norm(c[3] - c[0]), name_of(r[1]), int(shapely.intersects(pier_g, q).sum()))
slopes = np.array([[*t, *b] for _, t, b in SLOPES + TERRACES], "<f4")
g, a = layer("010101_AREA_DI_CIRCOLAZIONE_VEICOLARE", "ZONA")
junction = g[[r[0] in ("incrocio", "rotatoria") for r in a]]
junction = shapely.make_valid(junction[shapely.intersects(junction, BOX)])
junction = shapely.get_parts(shapely.union_all(junction.tolist()).buffer(0.05))
junction = junction[shapely.covers(BOX, junction)]
jc, jr = shapely.get_coordinates(shapely.centroid(junction)), np.sqrt(shapely.area(junction) / math.pi)
junctions = np.column_stack([jc, jr]).astype("<f4")
jpts, jring = [], []
for q in junction:
    xy = np.array(q.exterior.simplify(0.3).coords)[:-1]
    jring.append((len(jpts), len(xy)))
    jpts.extend(xy.tolist())
g, a = layer("020202_MANUFATTO_MONUMENTALE_E_DI_ARREDO_URBANO", "TIPO", "NOME")
k = shapely.covers(BOX, shapely.centroid(g))
g, a = g[k], [r for r, q in zip(a, k) if q]
mons = np.zeros(len(g), dtype=[("p", "<f4", 2), ("r", "<f4"), ("kind", "<u2"), ("name", "<u2")])
for n, (q, r) in enumerate(zip(g, a)):
    mons[n] = ((q.centroid.x, q.centroid.y), math.sqrt(q.area / math.pi), 1 if r[0] == "fontana" else 0, name_of(r[1]))
g, _ = layer("020104_ELEMENTO_DI_COPERTURA")
g = shapely.make_valid(g[shapely.covers(BOX, g) & (shapely.area(g) > 2)])
t = shapely.get_parts(shapely.constrained_delaunay_triangles(g), return_index=True)
canopy = np.zeros(len(t[0]), dtype=[("p", "<f4", (3, 2)), ("id", "<u4")])
canopy["p"], canopy["id"] = shapely.get_coordinates(t[0]).reshape(-1, 4, 2)[:, :3], t[1]

# ---- trees ----
SPECIES = [("Aesculus", 0), ("Platanus", 1), ("Tilia", 2), ("Celtis", 3), ("Carpinus", 4), ("Acer", 5), ("Prunus", 6), ("Ulmus", 7), ("Cercis", 6), ("Ginkgo", 8),
           ("Pinus", 9), ("Cedrus", 9), ("Taxus", 9), ("Picea", 9), ("Thuja", 9), ("Cupressus", 9), ("Populus", 10), ("Quercus", 7), ("Magnolia", 4), ("Fraxinus", 5), ("Robinia", 3)]
rows = [r for r in csv.DictReader(open(GEO + "alberate.csv", encoding="latin-1"), delimiter=";") if r["WKT_GEOM"].startswith("POINT")]
xy = np.array([[float(v) for v in r["WKT_GEOM"][7:-1].split()] for r in rows])
e, n = pyproj.Transformer.from_crs(3003, 32632, always_xy=True).transform(xy[:, 0], xy[:, 1])
x, z = np.array(e) - E0, N0 - np.array(n)
k = np.flatnonzero(shapely.contains_xy(BOX, x, z))
trees = np.zeros(len(k), dtype=[("x", "<f4"), ("z", "<f4"), ("height", "<f4"), ("crown", "<f4"), ("stem", "<f4"), ("species", "<u4")])
for o, t in enumerate(k):
    r = rows[t]
    ht = num(r["ALTEZZA"].replace(",", ".")) or 12.0
    cr = num(r["DIAMMC"].replace(",", ".")) or ht * 0.5
    st = num(r["ALTEZZAI"].replace(",", ".")) or min(3.0, ht * 0.3)
    trees[o] = (x[t], z[t], min(ht, 40), min(cr, 25), min(st, ht * 0.7), next((s for w, s in SPECIES if r["SPECIE"].startswith(w)), 5))
i, j = vt.query(shapely.points(trees["x"], trees["z"]), predicate="intersects")
trees = np.delete(trees, np.unique(i))
log(len(trees), "trees;", len(np.unique(i)), "inside a building removed")

# ---- OpenStreetMap: kept in its own sections, never mixed into the city file ----
osm = json.load(open(GEO + "osm_big.json"))["elements"]
to_utm = pyproj.Transformer.from_crs(4326, 32632, always_xy=True)


def world(ps):
    e, n = to_utm.transform([p["lon"] for p in ps], [p["lat"] for p in ps])
    return np.column_stack([np.array(e) + OSM_SHIFT[0] - E0, N0 - np.array(n) - OSM_SHIFT[1]])


oway, opts = [], []
for w in osm:
    t = w["tags"] if "tags" in w else {}
    if w["type"] != "way" or "geometry" not in w:
        continue
    rail = t.get("railway") == "tram"
    if not rail and t.get("highway") not in ("residential", "tertiary", "secondary", "primary", "unclassified", "busway", "tertiary_link", "primary_link", "secondary_link", "pedestrian", "living_street"):
        continue
    p = world(w["geometry"])
    speed = int(t["maxspeed"]) if t.get("maxspeed", "").isdigit() else 0
    turns = 0
    for n, one in enumerate(t.get("turn:lanes", "").split("|")[:4]):
        turns |= sum(b for s, b in (("left", 1), ("through", 2), ("right", 4)) if s in one) << (4 * n)
    lanes = int(t["lanes"]) if t.get("lanes", "").isdigit() else 0
    # Lanes kept for buses, trams and taxis: a bit a lane from the left, forwards and backwards.
    one = t.get("oneway") == "yes"
    psv = [0, 0]
    for way, tail in enumerate(("", ":backward")):
        spec = t.get("psv:lanes" + tail) or t.get("bus:lanes" + tail) or (t.get("psv:lanes:forward") or t.get("bus:lanes:forward") if way == 0 else None)
        many = t.get("lanes:psv" + tail) or t.get("lanes:bus" + tail) or (t.get("lanes:psv:forward") or t.get("lanes:bus:forward") if way == 0 else None)
        if spec:
            psv[way] = sum(1 << n for n, w_ in enumerate(spec.split("|")[:4]) if w_ == "designated")
        elif many and many.isdigit() and (one or way == 1 or tail == "" and t.get("lanes:psv:forward")):
            own = lanes if one else max(lanes // 2, 1)
            psv[way] = sum(1 << n for n in range(max(own - int(many), 0), own))
    if t.get("highway") == "busway" or t.get("access") == "no" and t.get("psv") in ("yes", "designated"):
        psv = [15, 15]
    oway.append((len(opts), len(p), 1 if rail else 0, speed, lanes, 1 if one else 0, turns, 1 if t.get("service") else 0, psv[0], psv[1]))
    opts.extend(p.tolist())
oway = np.array(oway, "<i4")
KINDS = {"traffic_signals": 1, "crossing": 2, "bus_stop": 3, "street_lamp": 4, "tram_stop": 5, "bench": 6, "waste_basket": 7, "drinking_water": 8, "bicycle_parking": 9,
         "switch": 10, "stop": 11, "fountain": 12, "monument": 13, "memorial": 13, "subway_entrance": 14}
onode = []
nodes = [n for n in osm if n["type"] == "node" and n.get("tags")]
for n, p in zip(nodes, world(nodes)):
    t = n["tags"]
    k = next((KINDS[t[s]] for s in ("highway", "railway", "amenity", "historic") if t.get(s) in KINDS), 0)
    if k and shapely.contains_xy(BOX, *p):
        extra = 1 if t.get("crossing") == "traffic_signals" or t.get("crossing:signals") == "yes" else 0
        onode.append((p[0], p[1], k, extra))
onode = np.array(onode, "<f4")

# ---- terrain ----
dtm = np.array(Image.open(GEO + "dtm5.tif"), "<f4")  # corner E 394003 N 4993501, 5 m
assert dtm.shape == (899, 999) and dtm.min() > 200
info = np.array([394003 - E0, N0 - 4993501, 5, 999, 899], "<f4")

# ---- write, in the container of contract/pak.blood ----
M64 = (1 << 64) - 1


def pak_hash(b):
    h = 0x9E3779B97F4A7C15 ^ len(b)
    for i in range(0, len(b) - 7, 8):
        h = (h ^ int.from_bytes(b[i:i + 8], "little")) * 0xFF51AFD7ED558CCD & M64
        h ^= h >> 32
    assert len(b) % 8 == 0
    return h or 1


text = b"".join(s.encode() + b"\0" for s in names)
sections = [(1, np.array(poly_rows, "<i4")), (2, np.array(ring_rows, "<u4")), (3, np.array(ring_xy, "<i4")), (4, tvtx), (5, tris), (6, vols), (7, roofs),
            (8, info[None]), (9, (dtm - 238).reshape(-1)), (10, roads), (11, np.array(rpts, "<f4")), (12, np.frombuffer(text, "u1")), (13, bridges), (14, slopes),
            (15, junctions), (16, mons), (17, canopy), (18, trees), (19, oway), (20, np.array(opts, "<f4")), (21, onode), (22, np.array(jring, "<u4")), (23, np.array(jpts, "<f4")), (24, floor_tris)]
os.makedirs(os.path.dirname(OUT), exist_ok=True)
with open(OUT + ".tmp", "wb") as f:
    f.write(bytes(64))
    table = b""
    for kind_, arr in sections:
        f.write(bytes(-f.tell() % 256))
        size = arr.itemsize * (int(np.prod(arr.shape[1:])) if arr.ndim > 1 else 1)
        table += struct.pack("<IIQQQ", kind_, size, len(arr), f.tell(), 0)
        f.write(arr.tobytes())
    f.write(bytes(-f.tell() % 256))
    end = f.tell()
    f.write(table)
    f.seek(0)
    f.write(struct.pack("<4sIIIQQ", b"TC2D", 1, 0, len(sections), end, pak_hash(table)))
os.replace(OUT + ".tmp", OUT)
log("wrote", OUT, os.path.getsize(OUT) >> 20, "MB; streets", len(names))
