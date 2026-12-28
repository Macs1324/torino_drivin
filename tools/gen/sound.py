#!/usr/bin/env python3
"""sound.py: cuts the generated recordings for the sound bank, into build/extras/wav, and writes build/extras/sound.tsv.

tools/gen/clips.tsv: music plays once; a theme loops, its loop points are searched here; a loop is an even bed; a shot is trimmed.
tools/gen/voices.tsv: one row a spoken line. `from` and `to` come from the transcript; the cut moves to the quietest place nearby.
"""
import os, subprocess, sys, wave
import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
RAW, OUT, RATE = os.path.join(ROOT, "data/raw/gen"), os.path.join(ROOT, "build/extras/wav"), 48000


def read(path, channels, chain="anull"):
    b = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-i", path, "-af", chain, "-ac", str(channels), "-ar", str(RATE), "-f", "f32le", "-"], check=True, stdout=subprocess.PIPE).stdout
    return np.frombuffer(b, "<f4").reshape(-1, channels).copy()


def write(name, x):
    p = np.abs(x).max()
    y = np.round(x * (0.89 / max(p, 1e-6)) * 32767).astype("<i2")
    with wave.open(f"{OUT}/{name}.wav", "wb") as w:
        w.setnchannels(x.shape[1]); w.setsampwidth(2); w.setframerate(RATE)
        w.writeframes(y.tobytes())


def level(x, win=480):
    n = len(x) // win
    return np.sqrt((x[:n * win].mean(1).reshape(n, win) ** 2).mean(1) + 1e-12)


def trim(x, db=-48, lead=0.01, tail=0.12):
    """Cuts silence from both ends, relative to the loudest place, and fades the last bit."""
    e = level(x)
    on = np.nonzero(e > e.max() * 10 ** (db / 20))[0]
    a, b = max(0, int(on[0] * 480 - lead * RATE)), min(len(x), int((on[-1] + 1) * 480 + tail * RATE))
    x = x[a:b].copy()
    f, g = min(len(x) // 4, int(0.004 * RATE)), min(len(x) // 3, int(tail * RATE))
    x[:f] *= np.linspace(0, 1, f)[:, None]
    x[-g:] *= np.linspace(1, 0, g)[:, None] ** 1.5
    return x


def features(x):
    """Log spectrum in 40 bands, 100 frames a second."""
    m, hop, n = x.mean(1), 480, 4096
    m = np.pad(m, (0, n))
    f = np.lib.stride_tricks.sliding_window_view(m, n)[::hop][:len(x) // hop] * np.hanning(n)
    s = np.abs(np.fft.rfft(f, axis=1)).astype(np.float32)
    e = np.unique(np.geomspace(3, n // 3, 61).astype(int))
    b = np.stack([s[:, i:j].mean(1) for i, j in zip(e[:-1], e[1:])], 1)
    b = np.log(b + b.mean() * 0.02)
    return (b - b.mean(0)) / (b.std(0) + 1e-6)


def loop(x, least, ahead=400):
    """The longest good loop: the 4 s after its end sound like the 4 s after its start. Returns start, end in samples and the likeness."""
    f = features(x)
    n, best = len(f), (-9, 0, 0)
    ahead = min(ahead, n // 5)
    w = f / np.linalg.norm(f, axis=1, keepdims=True)
    for lag in range(int(least * 100), n - ahead - 50):
        c = (w[:n - lag] * w[lag:]).sum(1)
        s = np.concatenate([[0], np.cumsum(c)])
        r = (s[ahead:] - s[:-ahead]) / ahead
        # not within the first half second, nor over the closing fade
        r = r[50:max(51, n - lag - ahead - 30)]
        k = int(r.argmax())
        score = r[k] + 0.05 * lag / n
        if score > best[0]:
            best = (float(score), 50 + k, 50 + k + lag, float(r[k]))
    a, b = best[1] * 480, best[2] * 480
    # line the two up to the sample
    m, L = x.mean(1), 9600
    ref, span = m[a:a + L], m[b - 960:b + L + 960]
    c = np.correlate(span, ref, "valid")
    b += int(c.argmax()) - 960
    return a, b, best[3]


def seam(x, a, b, seconds=0.08):
    """x[a:b] that can repeat: what would follow the end fades into the start."""
    n = min(int(seconds * RATE), len(x) - b)
    t = np.linspace(0, np.pi / 2, n)[:, None]
    y = x[a:b].copy()
    y[:n] = y[:n] * np.sin(t) ** 2 + x[b:b + n] * np.cos(t) ** 2
    return y


FILTERS = {
    "-": "highpass=f=70:p=2",
    # the ceiling speaker of a tram
    "pa": "highpass=f=260:p=2,lowpass=f=5200:p=2,equalizer=f=1800:t=q:w=1:g=4,acompressor=threshold=-22dB:ratio=3:attack=5:release=80",
    # a hand radio: narrow, squeezed hard, driven into its own limit
    "radio": "highpass=f=380:p=2,highpass=f=300:p=2,lowpass=f=2900:p=2,lowpass=f=3200:p=2,acompressor=threshold=-30dB:ratio=8:attack=2:release=60:makeup=8dB,volume=6dB,asoftclip=type=tanh",
}


def spoken(rows):
    files = {}
    rng = np.random.default_rng(5)
    tail = trim(read(f"{RAW}/sfx/squelch.wav", 1, "highpass=f=300,lowpass=f=3400")[int(1.07 * RATE):], tail=0.02)
    tail *= 0.35 / np.abs(tail).max()
    for name, id_, file, a, b, flt, text in rows:
        if file not in files:
            files[file] = read(f"{RAW}/voice/{file}", 1)
        x = files[file]
        e = level(x)

        def quiet(t):
            if t * RATE >= len(x) - 480 or t == 0:
                return min(len(x), int(t * RATE))
            i = int(t * 100)
            lo = max(0, i - 45)
            k = np.convolve(e[lo:i + 12], np.ones(9) / 9, "same")
            return (lo + int(k.argmin())) * 480

        y = trim(x[quiet(float(a)):quiet(float(b))], db=-42, lead=0.03, tail=0.1)
        write("tmp", y)
        y = read(f"{OUT}/tmp.wav", 1, FILTERS[flt])
        if flt == "radio":
            y /= np.abs(y).max()
            n = int(0.09 * RATE)
            y = np.concatenate([np.zeros((n, 1), "f4"), y, np.zeros((int(0.05 * RATE), 1), "f4")])
            hiss = np.convolve(rng.standard_normal(len(y)), [0.25, 0.5, 0.25], "same")[:, None]
            y = np.concatenate([y + hiss * 0.012, tail]).astype("f4")
        write(name, y)
        yield name, id_, "voice", 1, len(y), 0, text
    os.remove(f"{OUT}/tmp.wav")


def clips(rows):
    for name, id_, kind, file, a, b, ch, hp in rows:
        x = read(f"{RAW}/{file}", int(ch), f"highpass=f={hp}:p=2")
        if float(b):
            x = x[int(float(a) * RATE):int(float(b) * RATE)]
        note = file
        if kind == "music":
            x = trim(x, db=-60, tail=0.4)
        elif kind == "shot":
            x = trim(x, tail=min(0.12, len(x) / RATE / 4))
        elif kind == "loop":
            n = RATE
            x = seam(x, 0, len(x) - n, 1.0)
        else:
            s, e, like = loop(x, len(x) / RATE * 0.5)
            note = f"{file} from {s / RATE:.3f} s to {e / RATE:.3f} s, likeness {like:.2f}"
            x = seam(x, s, e)
        write(name, x)
        yield name, id_, kind, int(ch), len(x), int(kind in ("loop", "theme")), note


if __name__ == "__main__":
    os.makedirs(OUT, exist_ok=True)
    table = lambda f: [l.split("\t") for l in open(os.path.join(ROOT, "tools/gen", f)).read().splitlines()[1:]]
    with open(os.path.join(ROOT, "build/extras/sound.tsv"), "w") as o:
        o.write("name\tid\tkind\tchannels\tframes\tlooped\tnote\n")
        for r in (*clips(table("clips.tsv")), *spoken(table("voices.tsv"))):
            o.write("\t".join(map(str, r)) + "\n")
            print(*r[:3], f"{r[4] / RATE:.2f} s", r[6] if r[2] != "voice" else "", flush=True)
