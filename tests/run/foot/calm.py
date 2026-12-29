#!/usr/bin/env python3
"""calm.py DIR: how calm the camera was in each `track` of a script. Prints the most and the usual change of speed from picture to picture,
of the place in m/s and of the look in degrees a second, and how many pictures jump. Fails if any does."""
import glob, json, os, re, sys
import numpy as np

runs, bad = {}, 0
for f in glob.glob(os.path.join(sys.argv[1], "*.state.json")):
    m = re.match(r"(.+?)(\d+)\.state\.json$", os.path.basename(f))
    if m: runs.setdefault(m[1], []).append((int(m[2]), f))
for name, files in sorted(runs.items()):
    if len(files) < 20: continue
    s = [json.load(open(f)) for _, f in sorted(files)]
    p = np.array([[x["camera." + k] for k in "xyz"] for x in s])
    look = np.degrees(np.unwrap(np.array([[x["camera.yaw"], x["camera.pitch"]] for x in s]), axis=0))
    v, w = np.diff(p, axis=0) * 60, np.diff(look, axis=0) * 60
    a, b = np.linalg.norm(np.diff(v, axis=0), axis=1), np.linalg.norm(np.diff(w, axis=0), axis=1)
    jump = np.nonzero((a > .6) | (b > 40))[0]
    bad += len(jump)
    print(f"{name}: {len(s)} pictures, {np.linalg.norm(v, axis=1).mean():.2f} m/s, its change most {a.max():.3f} usual {np.median(a):.4f}, up and down most {np.abs(np.diff(v[:, 1])).max():.3f}; "
          f"turn most {np.abs(w).max():.1f} deg/s, its change most {b.max():.1f} usual {np.median(b):.2f}; {len(jump)} jump {list(map(int, jump[:12]))}")
    slip = np.array([x["foot.slip"] for x in s])
    print(f"   the standing foot slides at {np.median(slip):.3f} m/s, one picture in ten at more than {np.quantile(slip, .9):.3f}")
sys.exit(bad > 0)
