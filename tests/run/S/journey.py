#!/usr/bin/env python3
"""journey.py OUTDIR: loudness of a played way, between the dumps of its script: LUFS, peak, clipped samples, share of bands. Writes OUTDIR/mix.png.
A dump's tick over 120 is its second in mix.wav."""
import glob, json, os, sys, wave
import numpy as np
from PIL import Image
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import measure

out = sys.argv[1]
with wave.open(f"{out}/mix.wav") as w:
    sr, x = w.getframerate(), np.frombuffer(w.readframes(w.getnframes()), "<i2").reshape(-1, 2) / 32768.0
marks = []
for f in glob.glob(f"{out}/*.state.json"):
    s = json.load(open(f))
    marks.append((s["tick"] / 120.0, os.path.basename(f)[:-11]))
marks.sort()


def k_weighted(x):
    n = len(x)
    f = np.fft.rfftfreq(n, 1 / sr) + 1e-3
    # The two stages of BS.1770 as magnitudes: a low cut at 38 Hz and a shelf of 4 dB over 1.7 kHz.
    h = (f / 38.0) ** 2 / (1 + (f / 38.0) ** 2) * np.sqrt((1 + 2.51 * (f / 1682.0) ** 4) / (1 + (f / 1682.0) ** 4))
    return np.fft.irfft(np.fft.rfft(x, axis=0) * h[:, None], n, axis=0)


def lufs(x):
    y = k_weighted(x)
    b = int(0.4 * sr)
    p = np.array([(y[i:i + b] ** 2).mean(0).sum() for i in range(0, max(1, len(y) - b), b // 4)]) + 1e-12
    l = -0.691 + 10 * np.log10(p)
    g = p[l > -70]
    if not len(g): return -99.0
    g = g[-0.691 + 10 * np.log10(g) > -0.691 + 10 * np.log10(g.mean()) - 10]
    return -0.691 + 10 * np.log10(g.mean())


print(f"{'part':<14}{'from s':>8}{'LUFS':>8}{'peak dB':>9}{'clipped':>9}   share dB under 200 / to 2k / to 8k / over")
ends = [t for t, _ in marks[1:]] + [len(x) / sr]
for (t, name), e in zip(marks, ends):
    y = x[int(t * sr):int(e * sr)]
    if len(y) < sr: continue
    p = np.abs(np.fft.rfft(y.mean(1))) ** 2
    f = np.fft.rfftfreq(len(y), 1 / sr)
    b = [10 * np.log10(p[(f >= lo) & (f < hi)].sum() / p.sum() + 1e-9) for lo, hi in ((20, 200), (200, 2000), (2000, 8000), (8000, 24000))]
    print(f"{name:<14}{t:8.1f}{lufs(y):8.1f}{20 * np.log10(np.abs(y).max() + 1e-9):9.1f}{int((np.abs(y) > 0.999).sum()):9d}   " + " ".join(f"{v:6.1f}" for v in b))
s = measure.spectrogram(x.mean(1), sr, 2400, 600)
Image.fromarray(np.asarray(s).astype(np.uint8)).save(f"{out}/mix.png")
