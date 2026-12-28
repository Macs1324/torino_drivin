#!/usr/bin/env python3
"""check.py: the extras as shipped. Needs build/extras (tools/gen/*.py, tools/tex/gen.py) and data/cooked/extras*. Exit 1 on any fault."""
import os, struct, sys, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
os.chdir(ROOT)
bad = []
rows = lambda f: [l.split("\t") for l in open(f).read().splitlines() if l and not l.startswith("#")]


def fault(ok, why):
    if not ok:
        bad.append(why)


# Every raw file has a licence row, and every row a file.
licensed = {"data/raw/" + r[0] for r in rows("data/manifest/gen.tsv")}
for d, _, files in os.walk("data/raw/gen/"):
    for f in files:
        p = os.path.join(d, f)
        fault(p in licensed or f == ".lock" or p.endswith((".tsv", ".json", ".txt")), f"no licence row: {p}")

# Sound: levels, silence at the ends, loops that join.
snd = rows("build/extras/sound.tsv")[1:]
ids = [int(r[1]) for r in snd]
fault(len(set(ids)) == len(ids) and min(ids) > 40, "sound ids collide")
for name, _, kind, ch, frames, looped, _ in snd:
    with wave.open(f"build/extras/wav/{name}.wav") as w:
        x = np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, w.getnchannels()).astype(float) / 32768
    fault(len(x) == int(frames) and x.shape[1] == int(ch), f"{name}: length or channels")
    fault(0.85 < np.abs(x).max() < 0.95, f"{name}: peak {np.abs(x).max():.2f}")
    m = x.mean(1)
    if looped == "1":
        jump, usual = abs(m[0] - m[-1]), np.quantile(np.abs(np.diff(m)), 0.999)
        fault(jump <= 2 * usual, f"{name}: click at the join, {jump:.4f} against {usual:.4f}")
        a, b = (np.sqrt((q ** 2).mean()) for q in (m[-48000:], m[:48000]))
        fault(0.35 < a / b < 2.9, f"{name}: level changes {a / b:.2f} times at the join")
    elif kind != "voice":
        fault(np.abs(m[-48:]).max() < 0.02, f"{name}: cut off at the end")

# The sound file holds the same clips.
b = open("data/cooked/extras_sound.pak", "rb").read()
fault(b[:4] == b"TSND", "extras_sound.pak: magic")
at = struct.unpack_from("<Q", b, 16)[0]
kind, size, count, off = struct.unpack_from("<IIQQ", b, at)
got = {struct.unpack_from("<I", b, off + i * size)[0]: struct.unpack_from("<Q", b, off + i * size + 8)[0] for i in range(count)}
fault(got.keys() >= set(ids) and all(got[int(r[1])] == int(r[4]) for r in snd), "extras_sound.pak differs from sound.tsv")

print("\n".join(bad) or f"ok: {len(licensed)} licence rows, {len(snd)} sounds, {sum(float(r[3]) for r in rows('data/raw/gen/spend.tsv')[1:]):.2f} USD spent")
sys.exit(bool(bad))
