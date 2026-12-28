#!/usr/bin/env python3
"""bake.py [set...]: scans in data/raw/assets to block-compressed sets in data/cooked/tex. Skips sets whose recipe is unchanged."""
import hashlib, json, os, sys, time
from concurrent.futures import ProcessPoolExecutor
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from recipes import SETS

VERSION = 1


def settle(x, target):
    for _ in range(4):
        x = np.clip(x * (target / max(float(x.mean()), 1e-3)), 0.03, 1)
    return x


def one(name):
    src, longest, o = SETS[name]
    stamp = f"{OUT}/{name}.stamp"
    key = hashlib.sha256(json.dumps([VERSION, src, longest, o], sort_keys=True).encode()).hexdigest()
    if os.path.exists(stamp) and open(stamp).read() == key:
        return f"{name}: unchanged"
    t = time.time()
    s = Source(src)
    size = s.size(longest)
    x = s.colour(size)
    target = hexlin(o["to"]) if "to" in o else None
    x = recolour(x, target, o.get("sat", 1), o.get("contrast", 1), o.get("flat", 0))
    if target is None:
        x = np.clip(x * (0.5 / lum(x).mean()), 0, 1)
    mean = x.mean((0, 1))
    save(f"{name}.col", "bc7s", colour_mips(x), s.files, mean)
    del x
    arm = s.arm(size)
    arm[..., 1] = settle(arm[..., 1], o["rough"])
    if "metal" in o:
        arm[..., 2] = o["metal"]
    ns, arms = normal_arm_mips(s.normal(size), arm)
    save(f"{name}.nrm", "bc5", ns, s.files)
    save(f"{name}.arm", "bc7", arms, s.files)
    if o.get("height"):
        h = s.gray("hgt", size)
        lo, hi = np.percentile(h[::4, ::4], (0.2, 99.8))
        save(f"{name}.hgt", "bc4", [to8(l) for l in chain((h - lo) / max(hi - lo, 1e-4))], s.files)
    open(stamp, "w").write(key)
    return f"{name}: {size[0]}x{size[1]} {time.time() - t:.1f} s"


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    names = sys.argv[1:] or list(SETS)
    big = [n for n in names if SETS[n][1] > 2048]
    for n in big:
        print(one(n), flush=True)
    with ProcessPoolExecutor(WORKERS) as p:
        for line in p.map(one, [n for n in names if n not in big]):
            print(line, flush=True)
