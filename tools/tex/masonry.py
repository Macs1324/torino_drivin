#!/usr/bin/env python3
"""masonry.py [old_brick] [quay]: weathered walls of 8 m a tile, written to build/land/tex.

They start from the baked sets of tools/tex/bake.py and add what repeats too visibly without: patches of other stone,
stains, repairs, and for the castle the square holes that its scaffolding left.
"""
import json, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import texlib
from texlib import *
from derive import fbm

BAKED, LAND = os.path.join(ROOT, "data/cooked/tex"), os.path.join(ROOT, "build/land/tex")
N = 4096


def load(name, times):
    """A baked set, repeated `times` along both sides of the new tile: linear colour, normal, arm, and where it came from."""
    texlib.OUT = BAKED
    out, src = [], []
    for what in ("col", "nrm", "arm"):
        v = texlib.view(f"{name}.{what}").convert("RGB").resize((N // times, N // times), Image.LANCZOS)
        a = np.tile(np.asarray(v), (times, times, 1))
        out.append(lin(a) if what == "col" else a.astype(np.float32) / 255)
        src += json.load(open(f"{BAKED}/{name}.{what}.json"))["sources"]
    texlib.OUT = LAND
    n = out[1] * 2 - 1
    n[..., 2] = np.sqrt(np.clip(1 - n[..., 0] ** 2 - n[..., 1] ** 2, 0, 1))
    return out[0], n, out[2], src


def mix(a, b, t):
    return a + (b - a) * t[..., None]


def write(name, x, n, arm, src):
    save(f"{name}.col", "bc7s", colour_mips(np.clip(x, 0, 1)), src, x.mean((0, 1)))
    ns, arms = (l[1:] for l in normal_arm_mips(n, arm))
    save(f"{name}.nrm", "bc5", ns, src)
    save(f"{name}.arm", "bc7", arms, src)
    print(name, "ok", flush=True)


def soft(x, lo, hi):
    t = np.clip((x - lo) / (hi - lo), 0, 1)
    return t * t * (3 - 2 * t)


def old_brick():
    x, n, arm, s0 = load("brick_roman", 4)
    y, m, brm, s1 = load("brick_palazzo", 4)
    y = y * (x.mean((0, 1)) / y.mean((0, 1))) * .8
    t = soft(fbm(N, 8, 5, 6, .6), .60, .66)
    x, n, arm = mix(x, y, t), mix(n, m, t), mix(arm, brm, t)
    # every few courses another firing
    course = np.repeat(np.repeat(np.random.default_rng(3).random((120, 32)), 35, 0)[:N], 128, 1).astype(np.float32)
    course = np.pad(course, ((0, N - course.shape[0]), (0, 0)), "wrap")
    x = x * (.72 + .5 * course)[..., None]
    x = x * (.55 + .8 * fbm(N, 4, 8, 6, .6))[..., None]
    # mortar smeared over, and soot
    smear = soft(fbm(N, 8, 12, 7, .62), .66, .8) * .55
    x = mix(x, np.broadcast_to(hexlin("8f8272"), x.shape), smear)
    soot = soft(fbm(N, 4, 19, 6, .6, stretch=.5), .5, .85) * .6
    x = x * (1 - soot * .65)[..., None]
    # putlog holes, 1.33 m apart
    r = np.random.default_rng(9)
    hole = np.zeros((N, N), np.float32)
    for i in range(6):
        for j in range(6):
            if r.random() < .12: continue
            cx, cy = int((i + .5 + r.uniform(-.12, .12)) * N / 6), int((j + .5) * N / 6 + r.integers(-1, 2) * 8)
            hole[cy - 32:cy + 32, cx - 29:cx + 29] = 1
    h = np.clip(blur(hole, 2.5), 0, 1)
    x = x * (1 - .93 * h)[..., None]
    gy, gx = np.gradient(blur(hole, 3.5))
    n[..., 0] += gx * 8; n[..., 1] -= gy * 8
    arm = arm.copy(); arm[..., 0] *= 1 - .8 * h; arm[..., 2] = 0
    grey = lum(x)[..., None]
    x = grey + (x - grey) * .92
    write("old_brick", x * (hexlin("6f4a39") / x.mean((0, 1))), n, arm, s0 + s1)


def quay():
    x, n, arm, s0 = load("stone_blocks", 4)
    y, m, brm, s1 = load("stone_ashlar", 4)
    y = y * (x.mean((0, 1)) / y.mean((0, 1)))
    t = soft(fbm(N, 6, 25, 5, .6), .5, .62)
    x, n, arm = mix(x, y, t * .6), mix(n, m, t * .5), mix(arm, brm, t)
    # blocks of different beds, half as tall as they are long
    rows, cols = 20, 10
    g = np.random.default_rng(4).random((rows, cols)).astype(np.float32)
    Y, X = np.mgrid[0:N, 0:N]
    row = Y * rows // N
    b = g[row, (X * cols // N + 0) % cols]
    x = x * (.78 + .44 * b)[..., None]
    x = x * (.6 + .75 * fbm(N, 4, 28, 7, .62))[..., None]
    rust = soft(fbm(N, 8, 31, 5, .6, stretch=.25), .62, .9) * .4
    x = mix(x, x * np.float32([1.15, .85, .6]), rust)
    moss = soft(fbm(N, 16, 33, 6, .65), .62, .85) * .45
    x = mix(x, np.broadcast_to(hexlin("4a4f36"), x.shape), moss)
    arm = arm.copy(); arm[..., 2] = 0
    write("quay_wall", x * (hexlin("8c857a") / x.mean((0, 1))), n, arm, s0 + s1)


if __name__ == "__main__":
    for k in sys.argv[1:] or ["old_brick", "quay"]: globals()[k]()
