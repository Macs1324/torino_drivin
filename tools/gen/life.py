#!/usr/bin/env python3
"""life.py: everything that life_sound.pak holds, into build/life/wav, and its list build/life/sound.tsv in the columns of sound.py.

Music comes from tools/score/score.py, places and things from tools/gen/life.tsv, steps are cut out one by one, spoken lines come from
tools/gen/talk.py. The lines get their ids here; tools/gen/spoken.tsv says which of them passed tests/run/S/talk_check.py, and
sound/spoken.blood is written from it, so that the game finds a line by its words.
"""
import json, os, re, subprocess, sys, wave
import numpy as np
sys.path.append(os.path.join(os.path.dirname(os.path.abspath(__file__)), "../score"))
import sound
from sound import RATE, ROOT, read, seam, trim

OUT = os.path.join(ROOT, "build/life/wav")
RAW = os.path.join(ROOT, "data/raw/gen/life")
FIRST_LINE = 400
sound.OUT = OUT


def steps(x, most):
    """The single steps of a walk: their onsets, each until just before the next, the ones of middling strength."""
    m = x.mean(1)
    e = np.sqrt(np.convolve(m * m, np.ones(480) / 480, "same"))[::48]
    floor = np.percentile(e, 30)
    peaks = [i for i in range(120, len(e) - 420) if e[i] == e[max(0, i - 300):i + 300].max() and e[i] > floor * 4]
    strong = np.array([e[i] for i in peaks])
    order = np.argsort(np.abs(np.log(strong / np.median(strong))))[:most]
    out = []
    for k in sorted(order):
        i = peaks[k]
        a = i
        while a > i - 90 and e[a] > max(e[i] * 0.06, floor * 1.3):
            a -= 1
        b = min(i + 420, peaks[k + 1] - 60 if k + 1 < len(peaks) else len(e) - 1)
        y = x[max(0, a * 48 - 96):b * 48].copy()
        y[:96] *= np.linspace(0, 1, 96)[:, None]
        n = len(y) // 2
        y[-n:] *= np.linspace(1, 0, n)[:, None] ** 1.6
        out.append(y)
    return out


def calm(x, over=13.0):
    """A place that comes back every half minute must not have one plate that everybody knows by then: peaks stay `over` dB above the whole."""
    n = RATE // 200
    m = len(x) // n
    e = np.abs(x[:m * n]).reshape(m, -1).max(1)
    g = np.minimum(1.0, np.sqrt((x * x).mean()) * 10 ** (over / 20) / (e + 1e-9))
    g = np.array([g[max(0, i - 2):i + 3].min() for i in range(m)])
    g = np.convolve(np.pad(g, 2, "edge"), np.ones(5) / 5, "valid")
    return x * np.interp(np.arange(len(x)), np.arange(m) * n + n / 2, g)[:, None]


def key(text):
    """FNV-1a over letters and digits: commas may change without losing the voice. `sound.voice_key` does the same."""
    h = 0x811C9DC5
    for b in text.encode():
        if b >= 0x80 or chr(b).isalnum():
            h = ((h ^ (b | 0x20)) * 0x01000193) & 0xFFFFFFFF
    return h


def places():
    for l in open(os.path.join(ROOT, "tools/gen/life.tsv")).read().splitlines()[1:]:
        name, first, count, kind, file, a, b, ch, chain = l.split("\t")
        x = read(f"{RAW}/{file}.flac", int(ch), chain)
        if float(b):
            x = x[int(float(a) * RATE):int(float(b) * RATE)]
        if kind == "step":
            cut = steps(x, int(count))
            assert len(cut) == int(count), f"{name}: {len(cut)} steps, not {count}"
            for i, y in enumerate(cut):
                sound.write(f"{name}_{i}", y)
                yield f"{name}_{i}", int(first) + i, "shot", int(ch), len(y), 0, file
            continue
        if kind == "loop":
            n = int(1.2 * RATE)
            x = seam(calm(x), 0, len(x) - n, 1.2)
        else:
            x = trim(x, db=-50, tail=min(0.25, len(x) / RATE / 4))
        sound.write(name, x)
        yield name, int(first), kind, int(ch), len(x), int(kind == "loop"), file


def music():
    for i, l in enumerate(open(os.path.join(ROOT, "tools/score/list.tsv")).read().split()):
        with wave.open(os.path.join(ROOT, f"build/score/wav/{l}.wav")) as w:
            n = w.getnframes()
            open(f"{OUT}/{l}.wav", "wb").write(open(os.path.join(ROOT, f"build/score/wav/{l}.wav"), "rb").read())
        yield l, 200 + i, "music", 2, n, 0, "tools/score/score.py"


def reeds():
    """The accordion under the player's fingers: every third note, held long enough for the longest of rules/busk.blood."""
    import players
    for i in range(16):
        x = players.play("accordion", 40 + 3 * i, 2.6, 0.7)
        sound.write(f"reed_{i}", np.asarray(x, "f4").reshape(len(x), -1)[:, :1])
        yield f"reed_{i}", 970 + i, "shot", 1, len(x), 0, "tools/score/players.py"


def lines():
    good = {l.split("\t")[0]: l.split("\t")[1] for l in open(os.path.join(ROOT, "tools/gen/spoken.tsv")).read().splitlines()[1:]}
    names = {}
    for f in ("main_a", "main_b", "side", "way"):
        names |= dict(re.findall(r"^@person (\w+) \| ([^|]+?) \|", open(os.path.join(ROOT, f"rules/tales/{f}.blood")).read(), re.M))
    table, id_ = [], FIRST_LINE
    for l in open(os.path.join(ROOT, "build/life/talk.tsv")).read().splitlines():
        clip, person, secs, text = l.split("\t")
        id_ += 1
        if clip not in good:
            continue
        x = read(os.path.join(ROOT, f"build/life/cut/{clip}.wav"), 1, "highpass=f=75:p=2")
        sound.write(clip, x)
        yield clip, id_, "voice", 1, len(x), 0, text
        who = names.get(person, person)
        word = good[clip]
        ms = round(len(x) / RATE * 1000)
        if word:
            table.append((key(who + word), id_, ms))
        if not word or person.startswith("keeper"):
            table.append((key(who + text if person.startswith("keeper") else text), id_, ms))
    table = sorted({k: (k, i, ms) for k, i, ms in table}.values())
    text = "/// Written by tools/gen/life.py: the spoken lines by the key of their Italian words (`voice_key`), with clip and milliseconds. Sorted by key.\nnamespace sound\n\n"
    text += f"priv const LINES: [[u32; 3]; {len(table)}] = [\n"
    for i in range(0, len(table), 6):
        text += "    " + ", ".join(f"[0x{k:08x}, {c}, {ms}]" for k, c, ms in table[i:i + 6]) + ",\n"
    text += "]\n"
    path = os.path.join(ROOT, "sound/spoken.blood")
    if not os.path.exists(path) or open(path).read() != text:
        open(path, "w").write(text)


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    with open(os.path.join(ROOT, "build/life/sound.tsv"), "w") as o:
        o.write("name\tid\tkind\tchannels\tframes\tlooped\tnote\n")
        for r in (*music(), *places(), *reeds(), *lines()):
            o.write("\t".join(map(str, r)) + "\n")
    print(sum(1 for _ in open(os.path.join(ROOT, "build/life/sound.tsv"))) - 1, "clips")
