#!/usr/bin/env python3
"""street.py [rail|kerb|stain]: strips drawn for the city, on scanned stone and plaster."""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from draw import bleed
from derive import fbm


def normal_of(h, metres_x, metres_y):
    """Tangent space normals of a height field in metres, y up."""
    dx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * h.shape[1] / (2 * metres_x)
    dy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * h.shape[0] / (2 * metres_y)
    return np.dstack([-dx, dy, np.ones_like(h)]).astype(np.float32)


def noise(h, w, cells, seed, octaves=4):
    n = max(h, w)
    return fbm(n, cells, seed, octaves)[:h, :w]


def step(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def write(name, rgb, al, n, arm, sources, mean, cutoff=None):
    if al is not None: bleed(rgb, al)
    save(f"{name}.col", "bc7s", colour_mips(rgb, al, cutoff), sources, mean)
    ns, arms = normal_arm_mips(n, arm)
    save(f"{name}.nrm", "bc5", ns, sources)
    save(f"{name}.arm", "bc7", arms, sources)
    print(name, rgb.shape[1], rgb.shape[0], flush=True)


def rail():
    """0.24 m across, 1.92 m along: joint, head, groove, lip, joint. The head's middle lies 0.078 m from the left."""
    w, h = 128, 1024
    x = (np.arange(w, dtype=np.float32)[None] + .5) / w * 0.24 + np.zeros((h, 1), np.float32)
    n1, n2 = noise(h, w, 32, 3), noise(h, w, 128, 4)
    x = x + (n1 - .5) * 0.004
    head = step(x, .049, .053) * (1 - step(x, .103, .107))
    lip = step(x, .145, .148) * (1 - step(x, .163, .166))
    groove = step(x, .104, .108) * (1 - step(x, .143, .147))
    run = step(x, .058, .066) * (1 - step(x, .092, .100))    # where the wheels polish it
    joint = hexlin("4a4844") * (0.75 + 0.5 * n2)[..., None]
    steel = hexlin("8d8a86") * (0.85 + 0.25 * n1)[..., None] * (1 - run[..., None]) + hexlin("c3c4c6") * run[..., None]
    old = hexlin("5e5148") * (0.7 + 0.6 * n2)[..., None]
    c = joint * (1 - head - lip - groove)[..., None] + steel * head[..., None] + old * lip[..., None] + hexlin("161514") * groove[..., None]
    edge = .018 + .018 * noise(h, w, 16, 7)
    al = ((x > edge) & (x < .24 - .030 - .024 * noise(h, w, 16, 8))).astype(np.float32)
    y = head * .004 + lip * .003 - groove * .02 + n2 * .0008
    arm = np.dstack([1 - .7 * groove, .75 - .2 * head - .28 * run - .1 * lip, np.clip(head * .55 + run * .45, 0, 1)]).astype(np.float32)
    write("rail", c.astype(np.float32), al, normal_of(y.astype(np.float32), .24, 1.92), arm, [], (1, 1, 1), .5)


def kerb():
    """2 x 2 m of granite kerbstones, one metre long each, joints along v."""
    n = 1024
    s = Source("acg:Granite001A")
    c = recolour(s.colour((n, n)), hexlin("8f8b84"), 0.35, 0.9, 0.5)
    x = (np.arange(n, dtype=np.float32)[None] + .5) / n * 2 + np.zeros((n, 1), np.float32)
    f = np.abs((x + .5) % 1.0 - .5) + (noise(n, n, 32, 5) - .5) * .008
    joint = 1 - step(f, .006, .013)
    round_ = 1 - step(f, .012, .035)
    tone = 0.9 + 0.2 * ((x >= 1).astype(np.float32))
    dirt = 0.72 + 0.4 * noise(n, n, 6, 9, 6)
    c = c * (tone * dirt * (1 - .72 * joint))[..., None]
    arm = s.arm((n, n)); arm[..., 0] = 1 - .6 * joint; arm[..., 1] = np.clip(.62 + .2 * joint + .1 * (dirt - .9), 0, 1); arm[..., 2] = 0
    nn = s.normal((n, n)); nn[..., :2] *= .6
    nn[..., :2] += normal_of((-round_ * .006 - joint * .01).astype(np.float32), 2, 2)[..., :2] * .8
    write("kerb", c.astype(np.float32), None, nn, arm, s.files, c.mean((0, 1)))


def stain():
    """Plaster below sills: 4 m along by 1 m down, dark and pale runs that fade out. Clean plaster has the mean colour."""
    w, h = 2048, 512
    s = Source("acg:Plaster001")
    c = recolour(s.colour((2048, 2048)), None, 0.5, 0.8, 0.5)[:h]
    base = c.mean((0, 1))
    r = np.random.default_rng(17)
    v = (np.arange(h, dtype=np.float32)[:, None] + .5) / h
    cols = np.convolve(np.pad(r.random(w) ** 4, 32, "wrap"), np.hanning(17) / np.hanning(17).sum(), "same")[32:-32]
    cols = cols / cols.max()
    wide = np.asarray(fbm(w, 32, 5)[0])
    reach = np.clip(.12 + .95 * wide * (.25 + cols), .05, .97)[None]
    s1 = np.clip(1 - v / reach, 0, 1) ** .8 * (.25 + .75 * cols)[None]
    soft = np.clip(1 - v / .35, 0, 1) ** 1.5 * (.35 + .5 * wide)[None]
    d = np.clip(s1 * .62 + soft * .30, 0, .72) * (.7 + .5 * noise(h, w, 64, 6))
    c = c * (1 - d)[..., None] * (1 + np.array([.03, 0, -.05], np.float32) * d[..., None])
    arm = np.dstack([1 - .2 * d, np.full_like(d, .92), np.zeros_like(d)]).astype(np.float32)
    nn = s.normal((2048, 2048))[:h]
    write("stain", c.astype(np.float32), None, nn, arm, s.files, base)


if __name__ == "__main__":
    for n in sys.argv[1:] or ["rail", "kerb", "stain"]:
        globals()[n]()
