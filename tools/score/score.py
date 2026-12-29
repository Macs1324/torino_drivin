#!/usr/bin/env python3
"""score.py [NAME...]: the music of the life on foot, written out note by note and played by the samples of players.py into build/score/wav.

One theme of sixteen bars and its answer of eight, in three-four time, is in every piece. The same tune stands over two sets of chords: F major by day,
D minor in the evening and in the rain. PIECES lists what the game plays; `sound/theme.blood` decides when.
"""
import os, sys, wave
from concurrent.futures import ProcessPoolExecutor
import numpy as np
import players
from players import RATE, STEPS

OUT = os.path.join(players.STORE, "wav")


def note(s):
    return 12 * (int(s[-1]) + 1) + STEPS[s[0]] + s.count("#") - s.count("b")


def line(text):
    """'A4:2 G4 -:1' as (beat, beats, pitch); a length holds until the next one."""
    out, at, n = [], 0.0, 1.0
    for w in text.split():
        name, _, d = w.partition(":")
        n = float(d) if d else n
        if name != "-":
            out.append((at, n, note(name)))
        at += n
    return out, at


THEME = line("A4:2 G4:1 F4:2 A4:1 D5:2 C5:1 A4:3 Bb4:2 A4:1 G4:2 E4:1 F4:2 G4:1 G4:3 "
             "A4:2 G4:1 F4:2 A4:1 D5:2 F5:1 E5:3 D5:2 C5:1 Bb4:2 D5:1 A4:1 G4 E4 F4:3")[0]
ANSWER = line("F5:2 E5:1 C5:3 D5:2 C5:1 A4:3 Bb4:2 D5:1 A4:2 F4:1 G4:3 A4:3")[0]
# One chord a bar: bass, then the notes above it.
DAY = "F2.A3.C4.F4 D3.A3.C4.F4 Bb2.A3.D4.F4 A2.A3.C4.F4 G2.Bb3.D4.F4 C3.Bb3.E4.G4 D3.A3.D4.F4 C3.G3.C4.F4 F2.A3.C4.E4 D3.A3.C4.F4 Bb2.Bb3.D4.F4 A2.A3.C#4.G4 D3.A3.D4.F4 Bb2.F3.D4.F4 C3.Bb3.D4.E4 F2.A3.C4.F4".split()
DUSK = "D3.A3.C4.E4 Bb2.A3.D4.F4 G2.Bb3.D4.A4 D3.A3.D4.F4 G2.Bb3.D4.F4 E3.G3.Bb3.D4 D3.A3.D4.F4 A2.G3.D4.E4 D3.A3.C4.E4 Bb2.A3.D4.F4 G2.Bb3.D4.F4 A2.G3.C#4.E4 D3.A3.D4.F4 G2.Bb3.D4.F4 A2.G3.C#4.E4 D3.A3.D4.F4".split()
ANSWER_CHORDS = "D3.A3.D4.A4 A2.A3.C4.E4 Bb2.Bb3.D4.F4 F2.A3.C4.F4 G2.Bb3.D4.G4 D3.A3.D4.F4 E3.G3.Bb3.D4 A2.G3.C#4.E4".split()


class Piece:
    """Notes on staves; bars count from 0, beats within them from 0."""

    def __init__(self, bpm, seed, shift=0, sway=0.012):
        self.bpm, self.rng, self.shift, self.sway = bpm, np.random.default_rng(seed), shift, sway
        self.notes, self.slows, self.bars = [], [], 0

    def add(self, who, bar, beat, beats, pitch, loud, slur=False, leads=False):
        self.notes.append((bar * 3 + beat, beats, who, pitch + self.shift, loud, slur, leads))
        self.bars = max(self.bars, int(np.ceil((bar * 3 + beat + beats) / 3)))

    def tune(self, who, bar, notes, loud, up=0, first=0, last=99, sung=True):
        """Bars `first` to `last` of a tune, so that `first` falls on `bar`. Phrases of four bars rise and fall; the last note of each is short of a breath."""
        end = None
        for at, n, p in notes:
            b = at / 3
            if not first <= b < last:
                continue
            arc = np.sin(np.pi * ((b % 4) + 0.6) / 4.4)
            stress = 0.05 if at % 3 == 0 else 0.0
            closes = (at + n) % 12 == 0
            self.add(who, bar + b - first, 0, n * (0.86 if closes else 1.0) + (0.04 if sung and not closes else 0), p + up, loud * (0.80 + 0.22 * arc + stress), sung and end == at and b % 4 != 0, True)
            end = at + n

    def chords(self, bar, chords, how, loud, first=0, last=99, who="piano", up=0):
        for k, c in enumerate(chords[first:last]):
            v = [note(x) + up for x in c.split(".")]
            how(self, who, bar + k, v, loud, k)

    def slow(self, bar, share):
        """The bar before `bar` takes `share` longer, and gives the time back to nobody."""
        self.slows.append((bar, share))

    def seconds(self, beat):
        t = beat
        for bar, share in self.slows:
            u = np.clip((beat - (bar * 3 - 3)) / 3, 0, 1)
            t += share * 3 * u ** 2
        # A pulse that leans: the second beat comes a little early, as waltzes have it.
        return t * 60 / self.bpm

    def render(self, wet=0.32, warm=9000.0, under=6.0, hall_s=2.1):
        end = self.seconds(self.bars * 3) + 5.0
        # The tune and what goes with it, each dry and into the hall.
        bus = np.zeros((2, 2, int(end * RATE), 2))
        for beat, beats, who, pitch, loud, slur, leads in sorted(self.notes, key=lambda n: n[0]):
            place, (dry, send) = PLACES[who], bus[0 if leads else 1]
            late = self.rng.normal(0, self.sway) * (0.5 if slur else 1)
            if who in ("violin", "viola", "cello"):
                late -= 0.05
            t = max(0.0, self.seconds(beat) + late + (-0.012 if beat % 3 == 1 else 0) + 0.25)
            n = self.seconds(beat + beats) - self.seconds(beat)
            v = float(np.clip(loud * (1 + self.rng.normal(0, 0.05)), 0.05, 1.0))
            y = players.play(who, pitch, n, v, slur) * place[1]
            i = int(t * RATE)
            y = y[:len(dry) - i]
            a = (place[0] + 1) * np.pi / 4
            # What sits left arrives there a little earlier.
            lag = int(abs(place[0]) * 14)
            for c, g in ((0, np.cos(a)), (1, np.sin(a))):
                d = lag if (place[0] > 0) == (c == 0) else 0
                m = len(y) - d
                dry[i + d:i + d + m, c] += y[:m] * g
                send[i + d:i + d + m, c] += y[:m] * g * place[2]
        power = lambda x: (np.diff(x[0], axis=0) ** 2 + 1e-12).sum(1).reshape(-1)[:len(x[0]) // RATE * RATE].reshape(-1, RATE).mean(1)
        a, b = power(bus[0]), power(bus[1])
        both = (a > a.max() * 0.02) & (b > b.max() * 0.02)
        # Heard over 500 Hz or so, the tune stands `under` decibels before the rest.
        bus[1] *= np.sqrt(np.median(a[both]) / np.median(b[both])) * 10 ** (-under / 20)
        dry, send = bus.sum(0)
        x = dry + players.wet(send, players.hall(hall_s)) * wet
        x = np.stack([players.band(x[:, c], 34, warm) for c in range(2)], 1)
        fade = int(2.5 * RATE)
        x[-fade:] *= (np.cos(np.linspace(0, np.pi, fade)) * 0.5 + 0.5)[:, None]
        return x


# Where each sits (-1 left, 1 right), its level, and how far into the hall.
PLACES = {"piano": (-0.12, 1.0, 0.8), "harp": (0.38, 0.85, 1.1), "glock": (0.45, 0.30, 1.6), "bass": (0.10, 0.80, 0.5), "clarinet": (0.22, 0.95, 1.0),
          "accordion": (-0.28, 0.62, 0.9), "violin": (-0.45, 0.55, 1.3), "viola": (0.18, 0.55, 1.3), "cello": (0.42, 0.75, 1.1)}


# ---- ways to play a chord

def waltz(p, who, bar, v, loud, k):
    p.add(who, bar, 0, 0.95, v[0], loud * 0.95)
    for b in (1, 2):
        for x in v[1:3] if (k + b) % 3 else v[2:4]:
            p.add(who, bar, b, 0.42, x, loud * (0.62 if b == 1 else 0.52))


def arch(p, who, bar, v, loud, k):
    """Quavers up and down the chord."""
    order = [v[0], v[1], v[2], v[3], v[2], v[1]] if k % 2 == 0 else [v[0], v[2], v[3], v[1] + 12, v[3], v[2]]
    for i, x in enumerate(order):
        p.add(who, bar, i / 2, 2.6 - i * 0.35, x, loud * (0.95 if i == 0 else 0.60 + 0.08 * np.sin(i)))


def spread(p, who, bar, v, loud, k):
    """One chord, rolled, and silence."""
    for i, x in enumerate(v):
        p.add(who, bar, i * 0.09, 2.85 - i * 0.09, x, loud * (0.9 - 0.08 * i))


def bare(p, who, bar, v, loud, k):
    p.add(who, bar, 0, 2.9, v[0], loud)
    if k % 2:
        p.add(who, bar, 1.5, 1.4, v[2], loud * 0.6)


def drops(p, who, bar, v, loud, k):
    """Single high notes that fall where they like."""
    for b in range(6):
        if p.rng.random() < (0.72 if b else 0.4):
            p.add(who, bar, b / 2 + p.rng.normal(0, 0.03), 0.9, v[1 + int(p.rng.integers(3))] + 12 * int(1 + p.rng.integers(2)), loud * p.rng.uniform(0.45, 1.0))


def pad(p, who, bar, v, loud, k):
    """Strings: each voice in the instrument that has it."""
    for name, x, g in (("cello", v[0] + (12 if v[0] < 38 else 0), 1.0), ("viola", v[1], 0.85), ("viola", v[2], 0.8), ("violin", v[3], 0.75)):
        p.add(name, bar, 0, 3.12, x, loud * g, k % 4 != 0)


def plucked(p, who, bar, v, loud, k):
    p.add("bass", bar, 0, 1.6, v[0] - (0 if v[0] < 44 else 12), loud)
    if k % 4 == 3:
        p.add("bass", bar, 2, 0.8, v[0] - 5 if v[0] > 40 else v[0] + 7, loud * 0.7)


# ---- the pieces

def morning(p, seed):
    if seed == 1:
        p.chords(0, DAY, arch, 0.40, 0, 2, who="harp")
        p.tune("clarinet", 2, THEME, 0.52)
        p.chords(2, DAY, waltz, 0.40)
        p.chords(6, DAY, plucked, 0.42, 4, 16)
        p.tune("violin", 10, THEME, 0.30, 0, 8, 16)
        p.slow(18, 0.35)
        p.tune("glock", 18, THEME, 0.34, 24, 0, 2)
        p.chords(18, DAY, arch, 0.34, 0, 2, who="harp")
        p.tune("clarinet", 20, ANSWER, 0.50)
        p.chords(20, ANSWER_CHORDS, pad, 0.34)
        p.chords(20, ANSWER_CHORDS, arch, 0.36)
        p.slow(28, 0.4)
        p.tune("clarinet", 28, THEME, 0.48, 0, 8, 16)
        p.tune("accordion", 28, THEME, 0.30, -5, 12, 15)
        p.chords(28, DAY, waltz, 0.38, 8, 15)
        p.slow(36, 0.6)
        p.chords(35, DAY, spread, 0.40, 15, 16)
        p.chords(36, DAY, spread, 0.34, 15, 16, who="harp", up=12)
    else:
        p.chords(0, DAY, spread, 0.36, 0, 4)
        p.tune("glock", 2, THEME, 0.30, 24, 2, 4)
        p.tune("piano", 4, THEME, 0.55, 12, 0, 8)
        p.chords(4, DAY, arch, 0.33, 0, 8)
        p.tune("clarinet", 13, THEME, 0.50, 0, 8, 16)
        p.chords(12, DAY, spread, 0.30, 8, 9, who="harp")
        p.chords(13, DAY, waltz, 0.38, 8, 16)
        p.chords(13, DAY, pad, 0.27, 8, 16)
        p.slow(21, 0.6)
        p.chords(21, DAY, spread, 0.32, 0, 1, who="harp", up=12)


def walk(p, seed):
    if seed == 1:
        p.chords(0, DAY, waltz, 0.42, 0, 2)
        p.chords(0, DAY, plucked, 0.48, 0, 2)
        p.tune("accordion", 2, THEME, 0.55)
        p.chords(2, DAY, waltz, 0.40)
        p.chords(2, DAY, plucked, 0.46)
        p.tune("clarinet", 18, ANSWER, 0.50)
        p.chords(18, ANSWER_CHORDS, plucked, 0.46)
        p.chords(18, ANSWER_CHORDS, waltz, 0.38)
        p.slow(26, 0.25)
        p.tune("accordion", 26, THEME, 0.52, 0, 8, 16)
        p.tune("clarinet", 26, THEME, 0.36, -5, 8, 11)
        p.chords(26, DAY, waltz, 0.40, 8, 15)
        p.chords(26, DAY, plucked, 0.46, 8, 15)
        p.slow(34, 0.5)
        p.chords(33, DAY, spread, 0.42, 15, 16)
    elif seed == 2:
        p.tune("clarinet", 0, THEME, 0.45, 0, 0, 4)
        p.chords(4, DAY, plucked, 0.50, 4, 8)
        p.chords(4, DAY, waltz, 0.36, 4, 8)
        p.tune("clarinet", 8, THEME, 0.52, 0, 8, 16)
        p.chords(8, DAY, plucked, 0.48, 8, 16)
        p.chords(8, DAY, waltz, 0.38, 8, 16)
        p.tune("piano", 16, ANSWER, 0.50, 12, 0, 4)
        p.chords(16, ANSWER_CHORDS, plucked, 0.46)
        p.tune("accordion", 20, ANSWER, 0.50, 0, 4, 8)
        p.chords(20, ANSWER_CHORDS, waltz, 0.36, 4, 8)
        p.slow(24, 0.5)
        p.tune("clarinet", 24, THEME, 0.44, 0, 12, 16)
        p.chords(24, DAY, bare, 0.36, 12, 16)
        p.slow(28, 0.5)
    else:
        p.chords(0, ANSWER_CHORDS, arch, 0.40)
        p.tune("accordion", 0, ANSWER, 0.42)
        p.chords(0, ANSWER_CHORDS, plucked, 0.40)
        p.slow(8, 0.35)
        p.tune("piano", 8, THEME, 0.56, 12, 0, 8)
        p.chords(8, DAY, waltz, 0.36, 0, 8)
        p.tune("clarinet", 16, THEME, 0.50, 0, 8, 16)
        p.chords(16, DAY, waltz, 0.38, 8, 16)
        p.chords(16, DAY, plucked, 0.46, 8, 16)
        p.slow(24, 0.6)
        p.tune("glock", 24, THEME, 0.28, 24, 0, 2)
        p.chords(24, DAY, spread, 0.32, 0, 2, who="harp")


def dusk(p, seed):
    if seed == 1:
        p.chords(0, DUSK, pad, 0.34, 0, 2)
        p.tune("clarinet", 2, THEME, 0.46)
        p.chords(2, DUSK, pad, 0.32)
        p.chords(2, DUSK, bare, 0.34)
        p.slow(18, 0.4)
        p.tune("cello", 18, ANSWER, 0.52, -12)
        p.chords(18, ANSWER_CHORDS, arch, 0.36)
        p.slow(26, 0.5)
        p.tune("clarinet", 26, THEME, 0.40, 0, 12, 16)
        p.chords(26, DUSK, pad, 0.28, 12, 16)
        p.slow(30, 0.5)
        p.chords(30, DUSK, spread, 0.30, 0, 1)
    else:
        p.chords(0, DUSK, arch, 0.38, 0, 2)
        p.tune("accordion", 2, THEME, 0.40, 0, 0, 8)
        p.chords(2, DUSK, arch, 0.36, 0, 8)
        p.tune("violin", 11, THEME, 0.44, 0, 8, 16)
        p.chords(10, DUSK, spread, 0.32, 8, 9)
        p.chords(11, DUSK, pad, 0.30, 8, 16)
        p.chords(11, DUSK, arch, 0.34, 8, 16)
        p.slow(19, 0.6)
        p.tune("piano", 19, THEME, 0.40, 12, 0, 4)
        p.slow(23, 0.5)
        p.chords(23, DUSK, spread, 0.28, 0, 1)


def rain(p, seed):
    if seed == 1:
        p.chords(0, DUSK, drops, 0.34, 0, 4)
        p.chords(4, DUSK, drops, 0.32)
        p.chords(4, DUSK, bare, 0.34)
        p.tune("clarinet", 4, THEME, 0.42, 0, 0, 4)
        p.tune("piano", 8, THEME, 0.42, 0, 4, 8)
        p.tune("clarinet", 12, THEME, 0.44, 0, 8, 16)
        p.chords(12, DUSK, pad, 0.24, 8, 16)
        p.slow(20, 0.5)
        p.chords(20, DUSK, drops, 0.26, 0, 3, who="harp")
        p.chords(20, DUSK, spread, 0.28, 0, 1)
    else:
        p.chords(0, ANSWER_CHORDS, drops, 0.32, who="harp")
        p.chords(0, ANSWER_CHORDS, bare, 0.34)
        p.tune("cello", 0, ANSWER, 0.44, -12, 0, 4)
        p.tune("piano", 4, ANSWER, 0.44, 0, 4, 8)
        p.slow(8, 0.3)
        p.chords(8, DUSK, drops, 0.30, 0, 8)
        p.chords(8, DUSK, bare, 0.34, 0, 8)
        p.tune("accordion", 8, THEME, 0.34, 0, 0, 8)
        p.slow(16, 0.5)
        p.tune("piano", 16, THEME, 0.40, 12, 12, 16)
        p.chords(16, DUSK, spread, 0.28, 12, 16)
        p.slow(20, 0.5)


def night(p, seed):
    """Two bars of silence after each phrase: the city has the word."""
    at = 0
    parts = ((0, 4), (4, 8), (8, 12), (12, 16)) if seed == 1 else ((8, 12), (0, 4), (12, 16))
    for i, (a, b) in enumerate(parts):
        p.tune("piano", at, THEME, 0.42, 0 if i % 2 == 0 else 12, a, b)
        p.chords(at, DUSK, spread if i % 2 == 0 else bare, 0.30, a, b, up=-12 if seed == 2 and i == 0 else 0)
        if i % 2:
            p.tune("cello", at + 3, THEME, 0.34, -12, 2, 4)
            p.chords(at, DUSK, pad, 0.18, a, b)
        p.slow(at + b - a, 0.35)
        at += b - a + 2
    p.chords(at, DUSK, spread, 0.24, 0, 1)


def home(p, seed):
    p.chords(0, DAY, bare, 0.34, 0, 2)
    p.tune("accordion", 2, THEME, 0.40, 0, 0, 8)
    p.chords(2, DAY, spread, 0.32, 0, 8)
    p.tune("piano", 10, THEME, 0.46, 0, 8, 16)
    p.chords(10, DAY, arch, 0.30, 8, 16)
    p.slow(18, 0.5)
    p.tune("glock", 18, ANSWER, 0.26, 12, 0, 4)
    p.chords(18, ANSWER_CHORDS, spread, 0.28, 0, 4, who="harp")
    p.tune("accordion", 22, ANSWER, 0.36, 0, 4, 8)
    p.chords(22, ANSWER_CHORDS, bare, 0.30, 4, 8)
    p.slow(26, 0.5)
    p.tune("piano", 26, THEME, 0.40, 0, 12, 16)
    p.tune("glock", 26, THEME, 0.18, 24, 12, 16)
    p.chords(26, DAY, spread, 0.28, 12, 16)
    p.slow(30, 0.6)


def ending(p, seed):
    """Everybody who came: one after the other they take up the tune, then a step higher all together."""
    p.tune("piano", 0, THEME, 0.40, 0, 0, 8)
    p.chords(0, DUSK, spread, 0.28, 0, 8)
    p.slow(8, 0.3)
    p.tune("clarinet", 8, THEME, 0.46, 0, 8, 16)
    p.chords(8, DUSK, arch, 0.32, 8, 16)
    p.chords(12, DUSK, pad, 0.24, 12, 16)
    p.tune("accordion", 16, ANSWER, 0.46)
    p.chords(16, ANSWER_CHORDS, arch, 0.34)
    p.chords(16, ANSWER_CHORDS, pad, 0.30)
    p.chords(20, ANSWER_CHORDS, plucked, 0.40, 4, 8)
    p.slow(24, 0.4)
    p.tune("clarinet", 24, THEME, 0.50)
    p.tune("violin", 24, THEME, 0.40, 0, 0, 8)
    p.chords(24, DAY, waltz, 0.40)
    p.chords(24, DAY, plucked, 0.46)
    p.chords(24, DAY, pad, 0.34)
    p.slow(40, 0.5)
    p.shift = 2
    p.tune("violin", 40, THEME, 0.56, 0, 0, 16)
    p.tune("accordion", 40, THEME, 0.50, 0, 0, 16)
    p.tune("cello", 40, THEME, 0.42, -12, 0, 8)
    p.tune("glock", 48, THEME, 0.30, 24, 8, 16)
    p.chords(40, DAY, arch, 0.46, 0, 15)
    p.chords(40, DAY, plucked, 0.52, 0, 15)
    p.chords(40, DAY, pad, 0.44, 0, 15)
    p.slow(55, 0.4)
    p.slow(56, 0.8)
    p.chords(55, DAY, pad, 0.42, 15, 16)
    p.chords(55, DAY, spread, 0.46, 15, 16)
    p.tune("piano", 57, THEME, 0.36, 0, 0, 2)
    p.add("piano", 59, 0, 5, note("F3"), 0.30)
    p.add("piano", 59, 0.2, 5, note("C4"), 0.26)
    p.add("piano", 59, 0.4, 5, note("F4"), 0.28)
    p.slow(59, 0.6)


def page(p, seed):
    """A page of the notebook: the first five notes, and out."""
    for i, (b, x) in enumerate(((0, "A4"), (0.5, "G4"), (1, "F4"), (1.5, "A4"), (2, "D5"))):
        p.add("harp", 0, b, 3, note(x) + 12, 0.46)
        if i == 4:
            p.add("glock", 0, b, 3, note(x) + 24, 0.22)
    p.add("clarinet", 0, 2, 2.6, note("D5"), 0.34)
    p.chords(0, ["Bb2.F3.A3.D4"], spread, 0.26)


def done(p, seed):
    """A chapter is over: how the tune comes home."""
    p.tune("clarinet", 0, THEME, 0.46, 0, 12, 16)
    p.tune("accordion", 0, THEME, 0.32, -5, 12, 14)
    p.chords(0, DAY, waltz, 0.36, 12, 15)
    p.slow(3, 0.4)
    p.chords(3, DAY, spread, 0.38, 15, 16)


# name: who writes it, version, beats a minute, share of the hall, how bright
PIECES = {
    "life_morning_1": (morning, 1, 100, 0.30, 11000), "life_morning_2": (morning, 2, 92, 0.34, 10000),
    "life_walk_1": (walk, 1, 126, 0.22, 11000), "life_walk_2": (walk, 2, 118, 0.22, 11000), "life_walk_3": (walk, 3, 112, 0.26, 10500),
    "life_dusk_1": (dusk, 1, 76, 0.40, 8000), "life_dusk_2": (dusk, 2, 80, 0.38, 8500),
    "life_rain_1": (rain, 1, 82, 0.42, 9000), "life_rain_2": (rain, 2, 78, 0.42, 8500),
    "life_night_1": (night, 1, 63, 0.48, 5200), "life_night_2": (night, 2, 60, 0.50, 5000),
    "life_home": (home, 1, 84, 0.20, 7500), "life_ending": (ending, 1, 88, 0.40, 11000),
    "life_page": (page, 1, 96, 0.40, 10000), "life_done": (done, 1, 92, 0.34, 10000),
}


def make(name):
    how, version, bpm, wet, warm = PIECES[name]
    p = Piece(bpm, sum(name.encode()))
    how(p, version)
    x = p.render(wet, warm)
    x *= 0.89 / np.abs(x).max()
    with wave.open(f"{OUT}/{name}.wav", "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(np.round(x * 32767).astype("<i2").tobytes())
    return f"{name}\t{len(x) / RATE:.1f} s\t{len(p.notes)} notes"


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    for n in players.RELEASE:
        players.load(n)
    with ProcessPoolExecutor(4) as e:
        for r in e.map(make, sys.argv[1:] or PIECES):
            print(r, flush=True)
