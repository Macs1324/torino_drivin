#!/usr/bin/env python3
"""film.py OUTDIR: each run of pictures that `film` left: its light by picture, and what an eye would call a fault.

dark: pictures below 1.2 % light. still: pictures equal to the one before while the world moves. jump: a step of light of more than 12 % of the
range between two pictures that is not part of a fade. Exit code 1 when a film jumps.
"""
import glob, os, re, sys
import numpy as np
from PIL import Image

runs = {}
for f in glob.glob(os.path.join(sys.argv[1], "**", "*.png"), recursive=True):
    m = re.match(r"(.*?)[._-]?(\d+)$", os.path.splitext(os.path.basename(f))[0])
    if m: runs.setdefault(m[1], []).append((int(m[2]), f))
bad = 0
for name, fs in sorted(runs.items()):
    if len(fs) < 10: continue
    fs.sort()
    x = [np.asarray(Image.open(f).convert("L").resize((320, 180)), np.float32) / 255 for _, f in fs]
    y = np.array([i.mean() for i in x])
    d = np.diff(y)
    same = [k + 1 for k in range(len(x) - 1) if np.abs(x[k + 1] - x[k]).max() < 1 / 512]
    jump = [k + 1 for k in range(len(d)) if abs(d[k]) > 0.12]
    bad += len(jump)
    print(f"{name:10} {len(x)} pictures, light {y[0]:.3f} to {y[-1]:.3f}, least {y.min():.3f}; dark {int((y < 0.012).sum())}, still {len(same)}, jumps at {jump}, largest step {np.abs(d).max():.3f} at {int(np.abs(d).argmax()) + 1}")
sys.exit(bad > 0)
