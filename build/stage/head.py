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
BOX = shapely.box(-1600, -700, 1450, 1800)
OSM_SHIFT = (-0.513, 0.261)  # geodata.md 2.4
T0 = time.time()


def log(*a):
    print(f"{time.time() - T0:6.1f}s", *a, flush=True)


# ---- materials, levels, kinds: the same numbers as cook/city/raw.blood ----
MAT = dict(asphalt=0, slab=1, sett=2, pave=3, pave_asphalt=4, marble=5, grass=6, earth=7, court=8, water=9, trackbed=10,
           wall_top=11, stairs=12, kerb=13, sand=14, sport=15, deck=16)
ROAD, RAISED, RAMP, FLUSH, GREEN, WATER, STAIRS, NONE = range(8)  # level: which height step a polygon takes
VEHICLE, FOOT, ISLAND, RAIL, ARCADE, PASSAGE, COURT, PARK, RIVER, OTHER, CYCLE, SQUARE = range(12)  # kind
CITY, WET, LOW, SLOPE = range(4)  # terrain zone

SLAB_STREETS = ("VIA PO", "PIAZZA VITTORIO", "VIA PIETRO MICCA", "VIA CERNAIA", "VIA GIUSEPPE GARIBALDI", "VIA ROMA", "PIAZZA CASTELLO",
                "PIAZZA SAN CARLO", "PIAZZA S. CARLO", "PIAZZA CARLO FELICE", "VIA LAGRANGE", "VIA CARLO ALBERTO", "VIA ACCADEMIA", "PIAZZA GRAN MADRE")
# Points inside polygons that lie below a retaining wall: the Murazzi quays and the moat of Palazzo Madama.
LOW_AT = [(659, 1109), (696, 1071), (569, 1255), (511, 1341), (1365, 493), (675, 1074), (705, 1035), (86.7, 13.3), (66.7, 66.7)]
# Ramps from the river road to the quays: a point inside, the top end, the bottom end.
SLOPES = [((838, 886), (874.5, 848), (804.5, 924)), ((961, 757), (924.5, 797), (997.5, 721)), ((501, 1332), (455, 1395), (547, 1267))]
# Volumes replaced by hand-made meshes: name, point, radius that must contain the volume centroid.
LANDMARKS = [("mole", (631, 254), 30), ("palazzo_madama", (53, 26), 42), ("palazzo_reale", (105, -175), 34), ("gran_madre", (1093, 1005), 42),
             ("san_carlo", (-268, 456), 22), ("santa_cristina", (-241, 469), 20), ("porta_nuova", (-548, 1032), 110), ("san_lorenzo", (-26, -103), 14),
             ("cappella_sindone", (60, -222), 14), ("torre_littoria", (-99, 71), 14), ("duomo", (30, -240), 30)]

db = sqlite3.connect(f"file:{GEO}core.gpkg?mode=ro", uri=True)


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
