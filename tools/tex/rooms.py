#!/usr/bin/env python3
"""rooms.py: two atlases of rooms seen through a window, for interior mapping. 4 x 4 rooms, 512 pixels each.

Room space: x and y in -1..1 on the window plane z = 0, back wall at z = 2. A point inside projects to
uv = 0.5 + 0.5 * p.xy * 2 / (2 + p.z). `.col` holds daylit colour in RGB and lamp light in alpha; `.dep` holds z / 2.
"""
import os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from texlib import *
from concurrent.futures import ProcessPoolExecutor

N, SS = 512, 2
c = lambda *v: np.array([S2L[int(x)] for x in v], np.float32)
WOOD, DARKWOOD, WHITE_, GREY, BRASS = c(150, 108, 70), c(78, 52, 36), c(226, 222, 212), c(128, 126, 122), c(178, 140, 72)


class Room:
    def __init__(self, seed, wall, floor, ceiling=WHITE_, lamp=(0, 0.62, 1.0), strength=1.0):
        self.r = np.random.default_rng(seed)
        self.wall, self.floor, self.ceiling, self.lamp, self.strength = wall, floor, ceiling, np.array(lamp, np.float32), strength
        self.boxes, self.stripe, self.parquet = [], 0, True

    def box(self, x0, y0, z0, x1, y1, z1, colour, kind=0):
        """kind: 0 plain, 1 books, 2 goods on shelves, 3 picture, 4 glowing."""
        self.boxes.append((np.array([x0, y0, z0], np.float32), np.array([x1, y1, z1], np.float32), colour, kind))

    # furniture
    def table(self, x, z, w, d, h=-0.45, colour=WOOD):
        self.box(x - w, h - 0.04, z - d, x + w, h, z + d, colour)
        for sx in (-1, 1):
            for sz in (-1, 1):
                self.box(x + sx * (w - .04) - .02, -1, z + sz * (d - .04) - .02, x + sx * (w - .04) + .02, h - .04, z + sz * (d - .04) + .02, colour)

    def chair(self, x, z, colour, back=1):
        self.box(x - .11, -.68, z - .11, x + .11, -.64, z + .11, colour)
        self.box(x - .11, -.64, z + back * .11 - .015, x + .11, -.30, z + back * .11 + .015, colour)
        for sx in (-1, 1):
            for sz in (-1, 1): self.box(x + sx * .09 - .012, -1, z + sz * .09 - .012, x + sx * .09 + .012, -.68, z + sz * .09 + .012, colour)

    def sofa(self, x, z, w, colour):
        self.box(x - w, -1, z - .2, x + w, -.70, z + .2, colour); self.box(x - w, -.7, z + .12, x + w, -.38, z + .22, colour)
        self.box(x - w - .07, -1, z - .2, x - w, -.52, z + .22, colour); self.box(x + w, -1, z - .2, x + w + .07, -.52, z + .22, colour)

    def shelves(self, x0, x1, z0, z1, top=0.55, kind=1, n=6, colour=DARKWOOD, base=-1.0):
        self.box(x0, base, z1 - .02, x1, top, z1, colour)
        for i in range(n + 1):
            y = base + (top - base) * i / n
            self.box(x0, y - .012, z0, x1, y + .012, z1, colour)
            if i < n: self.box(x0 + .02, y + .012, z0 + .05, x1 - .02, y + (top - base) / n * .82, z1 - .02, WHITE_, kind)
        for x in (x0, x1): self.box(x - .015, base, z0, x + .015, top, z1, colour)

    def picture(self, x, y, w, h, z=1.99):
        self.box(x - w, y - h, z - .025, x + w, y + h, z, BRASS if self.r.random() < .5 else DARKWOOD)
        self.box(x - w * .85, y - h * .85, z - .035, x + w * .85, y + h * .85, z - .02, WHITE_, 3)

    def door(self, x, colour=WHITE_):
        self.box(x - .25, -1, 1.97, x + .25, .42, 2, colour); self.box(x - .20, -.9, 1.955, x + .20, -.35, 1.98, colour * .9); self.box(x - .20, -.25, 1.955, x + .20, .34, 1.98, colour * .9)

    def pendant(self, r=.12):
        x, y, z = self.lamp
        self.box(x - .008, y + .02, z - .008, x + .008, 1, z + .008, c(40, 40, 40)); self.box(x - r, y + .015, z - r, x + r, y + .11, z + r, c(250, 236, 205), 4)

    def curtains(self, colour):
        for s in (-1, 1): self.box(min(s * .72, s), -1, .02, max(s * .72, s), 1, .09, colour)

    # tracing
    def hit(self, o, d):
        """Nearest hit: t, id (-1 the shell), normal axis and sign."""
        with np.errstate(divide="ignore", invalid="ignore"):
            inv = 1 / np.where(np.abs(d) < 1e-7, 1e-7, d)
            lo, hi = np.array([-1, -1, 0], np.float32), np.array([1, 1, 2], np.float32)
            far = np.maximum((lo - o) * inv, (hi - o) * inv)
            ax = far.argmin(1); t = far[np.arange(len(o)), ax]
            idx = np.full(len(o), -1)
            sign = -np.sign(d[np.arange(len(o)), ax])
            for i, (a, b, _, _) in enumerate(self.boxes):
                t0, t1 = (a - o) * inv, (b - o) * inv
                n, f = np.minimum(t0, t1), np.maximum(t0, t1)
                e = n.max(1); m = (e > 1e-4) & (e < f.min(1)) & (e < t)
                if m.any():
                    t = np.where(m, e, t); idx[m] = i; ax[m] = n[m].argmax(1); sign[m] = -np.sign(d[m, ax[m]])
        return t, idx, ax, sign

    def blocked(self, o, d, dist):
        inv = 1 / np.where(np.abs(d) < 1e-7, 1e-7, d)
        out = np.zeros(len(o), bool)
        for a, b, _, k in self.boxes:
            if k == 4: continue
            t0, t1 = (a - o) * inv, (b - o) * inv
            e = np.minimum(t0, t1).max(1)
            out |= (e > 1e-3) & (e < np.maximum(t0, t1).min(1)) & (e < dist)
        return out

    def albedo(self, p, idx, ax, sign):
        out = np.empty((len(p), 3), np.float32)
        s = idx == -1
        fl, ce = s & (ax == 1) & (sign > 0), s & (ax == 1) & (sign < 0)
        wall = s & (ax != 1)
        u = np.where(ax == 0, p[:, 2], p[:, 0])
        w = np.repeat(self.wall[None], len(p), 0)
        if self.stripe: w = w * (0.86 + 0.14 * (np.floor(u / self.stripe) % 2))[:, None]
        w = np.where((p[:, 1] < -.90)[:, None], WHITE_ * .8, w)
        out[wall] = w[wall]
        row = np.floor((p[:, 0] + 1) / .09); plank = np.floor(p[:, 2] / .6 + row * .37)
        k = np.sin(row * 12.9898 + plank * 78.233) * 43758.5453; k = k - np.floor(k)
        if not self.parquet: k = ((np.floor(p[:, 0] / .2) + np.floor(p[:, 2] / .2)) % 2)
        out[fl] = (self.floor * (0.75 + .4 * k)[:, None])[fl]
        out[ce] = self.ceiling
        for i, (a, b, col, kind) in enumerate(self.boxes):
            m = idx == i
            if not m.any(): continue
            q = p[m]
            if kind in (1, 2):
                w0 = .022 if kind == 1 else .075
                g = np.floor(np.where(ax[m] == 0, q[:, 2], q[:, 0]) / w0)
                h = np.sin(g * 91.7 + i * 17.3) * 43758.5453; h = h - np.floor(h)
                h2 = np.sin(g * 37.1 + i * 5.1) * 23421.631; h2 = h2 - np.floor(h2)
                pal = np.stack([c(120, 34, 30), c(34, 52, 84), c(48, 74, 50), c(190, 164, 118), c(92, 60, 38), c(202, 196, 180), c(168, 110, 40), c(60, 58, 60)])
                v = pal[(h * 8).astype(int)]
                top = (q[:, 1] - a[1]) / (b[1] - a[1]) > .62 + .38 * h2
                v = np.where(top[:, None], c(24, 20, 18), v)
                f = (np.where(ax[m] == 0, q[:, 2], q[:, 0]) / w0) % 1
                out[m] = v * (0.55 + .45 * np.clip(np.minimum(f, 1 - f) * 8, 0, 1))[:, None]
            elif kind == 3:
                n = np.sin(q[:, 0] * 23 + i) * np.cos(q[:, 1] * 19 + i * 2) + .6 * np.sin(q[:, 1] * 41 + q[:, 0] * 30)
                out[m] = np.where((n > .3)[:, None], c(116, 96, 66), np.where((q[:, 1] > (a[1] + b[1]) / 2)[:, None], c(140, 154, 160), c(70, 84, 56)))
            else: out[m] = col
        return out

    def render(self):
        n = N * SS
        g = (np.arange(n, dtype=np.float32) + .5) / n * 2 - 1
        X, Y = np.meshgrid(g, -g)
        d = np.stack([X.ravel(), Y.ravel(), np.full(n * n, 2, np.float32)], 1); o = np.repeat(np.array([[0, 0, -2]], np.float32), n * n, 0) + d
        l = np.linalg.norm(d, axis=1, keepdims=True); d /= l
        t, idx, ax, sign = self.hit(o, d)
        p = o + d * t[:, None]
        nrm = np.zeros_like(p); nrm[np.arange(len(p)), ax] = sign
        al = self.albedo(p, idx, ax, sign)
        q = p + nrm * 2e-3
        ao, day, lamp = np.zeros(len(p), np.float32), np.zeros(len(p), np.float32), np.zeros(len(p), np.float32)
        for k in range(12):
            v = self.r.normal(size=p.shape).astype(np.float32); v /= np.linalg.norm(v, axis=1, keepdims=True); v = v + nrm; v /= np.maximum(np.linalg.norm(v, axis=1, keepdims=True), 1e-4)
            ao += ~self.blocked(q, v, .5)
        for k in range(8):
            w = np.stack([self.r.uniform(-.8, .8, len(p)), self.r.uniform(-.8, .9, len(p)), np.zeros(len(p))], 1).astype(np.float32) - q
            dist = np.linalg.norm(w, axis=1); w /= dist[:, None]
            f = np.maximum((w * nrm).sum(1), 0) * np.maximum(-w[:, 2], 0) / np.maximum(dist, .25) ** 2
            day += f * ~self.blocked(q, w, dist)
            w = self.lamp + self.r.uniform(-.09, .09, p.shape).astype(np.float32) - q
            dist = np.linalg.norm(w, axis=1); w /= dist[:, None]
            lamp += np.maximum((w * nrm).sum(1), 0) / np.maximum(dist, .2) ** 2 * ~self.blocked(q, w, dist)
        ao, day, lamp = ao / 12, day / 8, lamp / 8
        lamp = np.clip((lamp * .30 + .16 * ao) * self.strength, 0, 1)
        glow = np.zeros(len(p), bool)
        for i, b in enumerate(self.boxes): glow |= (idx == i) & (b[3] == 4)
        lamp[glow] = 1
        rgb = al * (.35 * ao + .85 * day + .06)[:, None]
        f = lambda x: x.reshape(n // SS, SS, n // SS, SS, -1).mean((1, 3))
        return f(np.clip(rgb, 0, 1)), f(lamp)[..., 0], f(p[:, 2] / 2)[..., 0]


def home(i):
    walls = [c(206, 196, 170), c(188, 196, 184), c(196, 170, 150), c(214, 208, 196), c(160, 172, 180), c(200, 180, 130), c(176, 150, 140), c(220, 214, 200)]
    r = Room(i, walls[i % 8], [WOOD, c(120, 80, 50), c(168, 132, 92)][i % 3], strength=.8 + .1 * (i % 5))
    k = i % 16
    sofa = [c(96, 40, 38), c(50, 66, 84), c(150, 138, 116), c(60, 74, 52)][i % 4]
    if k in (0, 5, 10): r.sofa(-.1, 1.65, .55, sofa); r.table(-.1, 1.0, .3, .16, -.72); r.picture(-.1, .22, .36, .22); r.shelves(.72, .98, .9, 1.9); r.pendant()
    elif k in (1, 9): r.table(0, 1.1, .5, .28); [r.chair(x, z, DARKWOOD, b) for x in (-.28, .28) for z, b in ((.72, -1), (1.5, 1))]; r.picture(.55, .2, .18, .26); r.door(-.6); r.pendant(.16); r.box(-.98, -1, .5, -.72, -.35, 1.3, DARKWOOD)
    elif k in (2, 11): r.shelves(-.98, .98, 1.72, 1.98, .72); r.table(.1, 1.05, .45, .2, -.42, DARKWOOD); r.chair(.1, 1.4, sofa); r.box(-.12, -.42, .98, .16, -.20, 1.0, c(20, 20, 22)); r.pendant(.1)
    elif k in (3, 12): r.box(-.6, -1, .8, .3, -.62, 1.95, WHITE_); r.box(-.6, -.62, 1.5, .3, -.5, 1.9, WHITE_); r.box(-.62, -.62, .8, .32, -.57, 1.5, sofa); r.box(-.64, -1, 1.94, .34, -.1, 1.99, DARKWOOD); r.box(.45, -1, 1.7, .7, -.55, 1.95, WOOD); r.picture(-.15, .3, .3, .18); r.pendant(.12); r.stripe = .12
    elif k in (4, 13): r.parquet = False; r.floor = c(190, 184, 172); r.box(-.98, -1, 1.6, .98, -.35, 1.99, WHITE_); r.box(-.98, -.35, 1.58, .98, -.31, 1.99, c(90, 90, 92)); r.box(-.98, .15, 1.75, .4, .6, 1.99, WHITE_); r.box(.6, -.31, 1.7, .9, .5, 1.99, c(200, 202, 204)); r.table(-.1, .9, .35, .22); r.chair(-.35, .9, DARKWOOD); r.pendant()
    elif k in (6, 14): r.door(.5); r.picture(-.4, .2, .3, .3); r.box(-.98, -1, 1.2, -.7, -.3, 1.8, DARKWOOD); r.box(-.95, -.3, 1.4, -.8, .0, 1.55, BRASS); r.pendant(.18)
    elif k in (7,): r.parquet = True; [r.table(x, z, .3, .16, -.45, GREY) for x in (-.5, .5) for z in (.8, 1.5)]; [r.chair(x, z + .3, c(40, 42, 46)) for x in (-.5, .5) for z in (.8, 1.5)]; [r.box(x - .13, -.42, z, x + .13, -.18, z + .02, c(16, 16, 18)) for x in (-.5, .5) for z in (.8, 1.5)]; r.lamp = np.array([0, .9, 1.0], np.float32); r.box(-.7, .93, .4, .7, .97, .6, WHITE_, 4); r.box(-.7, .93, 1.3, .7, .97, 1.5, WHITE_, 4)
    elif k == 8: r.curtains(c(196, 186, 164)); r.sofa(0, 1.6, .5, sofa); r.picture(0, .25, .4, .2); r.pendant(.14)
    else: r.stripe = .2; r.curtains(c(110, 44, 40)); r.shelves(-.7, .1, 1.72, 1.98, .5); r.chair(.45, 1.3, sofa); r.box(.62, -1, 1.5, .80, -.5, 1.7, WOOD); r.pendant(.1)
    if i % 5 == 1: r.curtains(c(214, 208, 192))
    return r.render()


def shop(i):
    walls = [c(210, 200, 176), c(120, 44, 40), c(58, 78, 66), c(226, 222, 212), c(70, 58, 50), c(196, 182, 150), c(80, 96, 116), c(228, 210, 190)]
    r = Room(100 + i, walls[i % 8], [c(150, 146, 138), c(110, 74, 48), c(200, 196, 186)][i % 3], strength=1.15)
    r.parquet = i % 3 == 1
    for z in (.35, 1.1, 1.7): r.box(-.75, .95, z - .03, .75, .98, z + .03, WHITE_, 4)
    r.lamp = np.array([0, .88, .9], np.float32)
    k = i % 8
    if k == 0:      # cafe
        r.box(-.95, -1, 1.35, .55, -.35, 1.6, DARKWOOD); r.box(-.97, -.35, 1.32, .57, -.30, 1.62, c(210, 206, 198)); r.shelves(-.9, .9, 1.85, 1.98, .7, 2, 4, DARKWOOD, -.2); r.table(-.5, .55, .2, .2, -.45, BRASS); r.chair(-.8, .55, DARKWOOD); r.table(.5, .7, .2, .2, -.45, BRASS); r.chair(.8, .7, DARKWOOD)
    elif k == 1:    # books
        r.shelves(-.98, -.72, .4, 1.9, .7); r.shelves(.72, .98, .4, 1.9, .7); r.shelves(-.7, .7, 1.8, 1.98, .75, 1, 7); r.table(0, .7, .45, .25); r.box(-.4, -.45, .5, .4, -.36, .9, WHITE_, 1)
    elif k == 2:    # clothes
        for x in (-.7, .7): r.box(x - .02, .1, .5, x + .02, .13, 1.7, BRASS); [r.box(x - .13, -.55, z, x + .13, .1, z + .05, [c(60, 66, 90), c(170, 150, 120), c(96, 40, 44), c(40, 42, 44)][j % 4]) for j, z in enumerate(np.arange(.55, 1.7, .11))]
        r.box(-.35, -1, .3, .35, -.75, .6, WHITE_); r.box(-.12, -.75, .38, .12, .0, .5, c(150, 60, 50)); r.box(-.06, .02, .40, .06, .18, .5, c(220, 196, 170)); r.picture(0, .3, .3, .3)
    elif k == 3:    # pastry counter
        r.box(-.9, -1, .7, .9, -.45, 1.0, c(230, 222, 206)); r.box(-.88, -.42, .72, .88, -.30, .98, WHITE_, 2); r.box(-.9, -.24, .7, .9, -.21, 1.0, c(190, 206, 206)); r.shelves(-.95, .95, 1.8, 1.98, .65, 2, 5, WHITE_)
    elif k == 4:    # pharmacy
        r.shelves(-.98, .98, 1.78, 1.98, .7, 2, 7, WHITE_); r.box(-.6, -1, 1.0, .6, -.35, 1.25, WHITE_); r.box(-.62, -.35, .98, .62, -.31, 1.27, c(60, 140, 100)); r.shelves(-.98, -.8, .4, 1.5, .3, 2, 5, WHITE_)
    elif k == 5:    # antiques
        r.table(-.4, .8, .3, .2, -.4, DARKWOOD); r.chair(.4, .7, c(96, 40, 38)); r.box(-.5, -.4, .75, -.3, -.05, .85, BRASS); r.box(.5, -1, 1.4, .95, .2, 1.95, DARKWOOD); r.picture(-.5, .3, .3, .25); r.picture(.1, .35, .2, .2); r.pendant(.2)
    elif k == 6:    # shoes
        [r.shelves(x0, x1, z0, z1, .4, 2, 6, WHITE_) for x0, x1, z0, z1 in ((-.98, -.78, .3, 1.9), (.78, .98, .3, 1.9), (-.7, .7, 1.8, 1.98))]; r.box(-.25, -1, .8, .25, -.7, 1.2, c(96, 40, 38))
    else:           # closed: roller blind half down
        r.box(-1, .1, .03, 1, 1, .05, c(178, 172, 158)); r.table(0, 1.0, .5, .25); r.strength = .5
    return r.render()


def bake(name, fn, first):
    with ProcessPoolExecutor(3) as p:
        rooms = list(p.map(fn, range(16)))
    rgb, al, dep = np.zeros((4 * N, 4 * N, 3), np.float32), np.zeros((4 * N, 4 * N), np.float32), np.zeros((4 * N, 4 * N), np.float32)
    for i, (a, b, d) in enumerate(rooms):
        y, x = i // 4 * N, i % 4 * N
        rgb[y:y + N, x:x + N], al[y:y + N, x:x + N], dep[y:y + N, x:x + N] = a, b, d
    # alpha is data here, so it must not weight the colour of the mips
    levels = [np.dstack([to8(srgb(c)), to8(a)]) for c, a in zip(chain(rgb), chain(al))][:10]
    save(f"{name}.col", "bc7s", levels, [], (1, 1, 1))
    save(f"{name}.dep", "bc4", [to8(x) for x in chain(dep)][:10], [])


if __name__ == "__main__":
    bake("rooms", home, 0)
    bake("shops", shop, 0)
