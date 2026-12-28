#!/usr/bin/env python3
"""Pictures of the cooked map: the shell from above with lanes, junctions, tram tracks, signals and trees on it.

  mapview.py OUT.png [--at X Z --span METRES] [--size PIXELS] [--bare]
Needs build/shellview (clang -O2 tools/geo/shellview.c -lm -o build/shellview)."""
import argparse
import pathlib
import struct
import subprocess
import tempfile

import numpy as np
from PIL import Image, ImageDraw

ROOT = pathlib.Path(__file__).resolve().parents[2]
COOKED = ROOT / "data/cooked"
U, F, H, B = "<u4", "<f4", "<u2", "u1"
LANE = np.dtype([(n, U) for n in ("first", "count")] + [(n, F) for n in ("len", "width", "speed")] + [(n, U) for n in ("next", "nexts", "left", "right", "junction")]
                + [("name", H), ("flags", H), ("turn", B), ("class", B), ("group", H)])
TREE = np.dtype([(n, F) for n in ("x", "y", "z", "height", "crown", "stem")] + [("species", H), ("flags", H), ("seed", U)])
PROP = np.dtype([(n, F) for n in ("x", "y", "z", "yaw", "size")] + [("kind", H), ("variant", H), ("link", U)])
JUNCTION = np.dtype([("pos", F, 3), ("radius", F), ("ring", U), ("count", U)])
TRACK = np.dtype([("first", U), ("count", U), ("len", F), ("next", U), ("nexts", U), ("flags", U)])
HEAD = np.dtype([("pos", F, 3), ("yaw", F), ("group", U), ("kind", U)])
WIRE = np.dtype([("a", F, 3), ("b", F, 3), ("sag", F), ("kind", U)])
CROSSING = np.dtype([("lane", U), ("s", F), ("signalled", U)])


def sections(path):
    b = np.memmap(path, np.uint8, "r")
    n, = struct.unpack_from("<I", bytes(b[:64]), 12)
    table, = struct.unpack_from("<Q", bytes(b[:64]), 16)
    out = {}
    for i in range(n):
        kind, size, count, off, _ = struct.unpack("<IIQQQ", bytes(b[table + i * 32:table + i * 32 + 32]))
        out[kind] = b[off:off + size * count]
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("--at", nargs=2, type=float, default=(-75, 550))
    ap.add_argument("--span", type=float, default=3150)
    ap.add_argument("--size", type=int, default=3600)
    ap.add_argument("--bare", action="store_true")
    a = ap.parse_args()
    mpp = a.span / a.size
    x0, z0 = a.at[0] - a.span / 2, a.at[1] - a.span / 2
    with tempfile.NamedTemporaryFile(suffix=".ppm") as t:
        subprocess.run([ROOT / "build/shellview", COOKED / "shell.bin", t.name, str(a.size), str(a.size), "top", str(x0), str(z0), str(mpp)], check=True)
        im = Image.open(t.name).copy()
    if not a.bare:
        overlay(ImageDraw.Draw(im), lambda x, z: ((x - x0) / mpp, (z - z0) / mpp), 1 / mpp)
    im.save(a.out)


def overlay(d, at, scale):
    c, o = sections(COOKED / "torino.world"), sections(COOKED / "torino_osm.world")
    lanes, pts = np.frombuffer(c[13], LANE), np.frombuffer(c[14], F).reshape(-1, 4)
    fine = scale > 2
    for t in np.frombuffer(c[9], TREE):
        x, y = at(t["x"], t["z"])
        r = max(1, scale * (0.3 if fine else 1.2))
        d.ellipse((x - r, y - r, x + r, y + r), fill=(40, 120, 40))
    for n, l in enumerate(lanes):
        p = [at(q[0], q[2]) for q in pts[l["first"]:l["first"] + l["count"]]]
        f = l["flags"]
        colour = (150, 150, 150) if f & 4 else (255, 150, 230) if f & 1 and f & 32 else (255, 60, 60) if not f & 32 else (110, 230, 255) if f & 2 else (255, 255, 255)
        d.line(p, fill=colour, width=1 if f & 1 else max(1, round(scale * 0.4)))
        if fine and not f & 1:
            e, g = np.array(p[-1]), np.array(p[-2])
            v = (e - g) / max(np.hypot(*(e - g)), 1e-6)
            s = np.array((-v[1], v[0])) * scale * 0.9
            d.polygon([tuple(e), tuple(e - v * scale * 2 + s), tuple(e - v * scale * 2 - s)], fill=colour)
    tracks, tp = np.frombuffer(o[32], TRACK), np.frombuffer(o[33], F).reshape(-1, 4)
    for t in tracks:
        d.line([at(q[0], q[2]) for q in tp[t["first"]:t["first"] + t["count"]]], fill=(255, 220, 0), width=max(1, round(scale * 0.3)))
    if not fine:
        return
    for w in np.frombuffer(o[41], WIRE):
        if w["kind"]:
            d.line([at(w["a"][0], w["a"][2]), at(w["b"][0], w["b"][2])], fill=(0, 0, 0))
    for p in np.frombuffer(c[10], PROP):
        x, y = at(p["x"], p["z"])
        r = scale * 0.5
        d.rectangle((x - r, y - r, x + r, y + r), fill=(255, 240, 120) if p["kind"] > 1 else (200, 60, 200))
    for h in np.frombuffer(o[36], HEAD):
        x, y = at(h["pos"][0], h["pos"][2])
        r = scale * 0.6
        d.ellipse((x - r, y - r, x + r, y + r), fill=(0, 220, 0) if h["group"] % 2 == 0 else (230, 0, 0), outline=(0, 0, 0))


main()
