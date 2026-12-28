#!/usr/bin/env python3
"""measure.py OUTDIR FILE.wav...: loudness, true peak, clicks and a spectrogram sheet for each file.

Clicks: samples whose 32-tap linear-prediction error is over 12 times the local (20 ms) error level and over -50 dBFS.
Seam: mean prediction error at block starts (every 256 frames) against elsewhere; 1.00 means no block edges.
"""
import subprocess, sys, os, re, wave
import numpy as np
from PIL import Image, ImageDraw

def load(path):
    raw = open(path, 'rb').read()
    at = raw.index(b'data')
    fmt = raw.index(b'fmt ')
    ch, sr = np.frombuffer(raw, '<u2', 1, fmt + 10)[0], np.frombuffer(raw, '<u4', 1, fmt + 12)[0]
    n = int(np.frombuffer(raw, '<u4', 1, at + 4)[0])
    return np.frombuffer(raw, '<f4', n // 4, at + 8).reshape(-1, ch).astype(np.float64), int(sr)

def loudness(path):
    t = subprocess.run(['ffmpeg', '-hide_banner', '-nostats', '-i', path, '-af', 'ebur128=peak=true', '-f', 'null', '-'],
                       capture_output=True, text=True).stderr.split('Summary:')[1]
    return [float(re.search(k + r':\s+(-?[\d.]+|-inf)', t)[1]) for k in ('I', 'LRA', 'Peak')]

def residual(x):
    n = 1 << int(np.ceil(np.log2(2 * len(x))))
    r = np.fft.irfft(np.abs(np.fft.rfft(x, n)) ** 2)[:33]
    r[0] = r[0] * 1.0001 + 1e-9
    m = np.array([[r[abs(i - j)] for j in range(32)] for i in range(32)])
    a = np.linalg.solve(m, r[1:33])
    return x - np.convolve(np.concatenate([[0], a]), x)[:len(x)]

def clicks(x, sr):
    e, found = np.abs(residual(x)), []
    w = sr // 50
    level = np.sqrt(np.convolve(e * e, np.ones(w) / w, 'same')) + 1e-9
    for i in np.nonzero((e > 12 * level) & (e > 10 ** (-50 / 20)))[0]:
        if not found or i - found[-1] > sr // 100: found.append(int(i))
    k = np.arange(len(e)) % 256
    return found, float(e[(k == 0)].mean() / e[(k > 8) & (k < 248)].mean())

LO, HI = 25.0, 20000.0
def spectrogram(x, sr, w=1500, h=420):
    n = 8192
    pad = np.concatenate([np.zeros(n // 2), x, np.zeros(n)])
    cols = np.linspace(0, len(x) - 1, w).astype(int)
    out = np.zeros((h, w))
    freqs = LO * (HI / LO) ** (np.arange(h)[::-1] / (h - 1))
    spec = {}
    for size, lo, hi in ((8192, 0, 300), (2048, 300, 2500), (512, 2500, 1e9)):
        win = np.hanning(size)
        idx = cols[:, None] + n // 2 - size // 2 + np.arange(size)
        s = 20 * np.log10(np.abs(np.fft.rfft(pad[idx] * win, axis=1)) * 2 / win.sum() + 1e-7)
        f = freqs[(freqs >= lo) & (freqs < hi)] * size / sr
        k = np.minimum(f.astype(int), size // 2 - 1)
        t = f - k
        # Longer windows spread noise thinner; this puts the three bands on one noise level.
        out[(freqs >= lo) & (freqs < hi)] = (s[:, k] * (1 - t) + s[:, k + 1] * t).T + 10 * np.log10(size / 2048)
    v = np.clip((out + 105) / 85, 0, 1)
    stops = np.array([[4, 6, 20], [40, 20, 90], [150, 40, 100], [235, 105, 50], [252, 235, 150]], float)
    p = v * 4
    i = np.minimum(p.astype(int), 3)
    return (stops[i] + (stops[i + 1] - stops[i]) * (p - i)[..., None]).astype(np.uint8)

def sheet(path, out, title):
    x, sr = load(path)
    m = x.mean(1)
    g = Image.new('RGB', (1580, 640), (14, 16, 20))
    d = ImageDraw.Draw(g)
    d.text((60, 6), title, fill=(230, 230, 230))
    g.paste(Image.fromarray(spectrogram(m, sr)), (60, 24))
    for f in (30, 60, 100, 200, 500, 1000, 2000, 5000, 10000, 20000):
        y = 24 + int(419 * (1 - np.log(f / LO) / np.log(HI / LO)))
        d.text((6, y - 6), f'{f}', fill=(170, 170, 170)); d.line((54, y, 60, y), fill=(170, 170, 170))
    for c in range(2):
        cx, base = x[:, min(c, x.shape[1] - 1)], 490 + c * 80
        b = np.array_split(cx, 1500)
        for i, s in enumerate(b): d.line((60 + i, base - 36 * s.max(), 60 + i, base - 36 * s.min()), fill=(120, 180, 220))
        d.line((60, base - 36, 1560, base - 36), fill=(60, 60, 60)); d.line((60, base + 36, 1560, base + 36), fill=(60, 60, 60))
    secs = len(m) / sr
    for t in range(0, int(secs) + 1, max(1, int(secs // 20))):
        px = 60 + int(1500 * t / secs); d.text((px, 612), f'{t}', fill=(170, 170, 170)); d.line((px, 444, px, 450), fill=(170, 170, 170))
    g.save(out)

def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    print(f'{"file":26} {"LUFS":>6} {"LRA":>5} {"dBTP":>6} {"clicks":>6} {"seam":>5} {"L/R corr":>8}')
    for p in sys.argv[2:]:
        x, sr = load(p)
        assert np.isfinite(x).all(), p
        i, lra, tp = loudness(p)
        c, seam = clicks(x[:, 0], sr)
        corr = float(np.corrcoef(x[:, 0], x[:, -1])[0, 1])
        name = os.path.splitext(os.path.basename(p))[0]
        print(f'{name:26} {i:6.1f} {lra:5.1f} {tp:6.1f} {len(c):6d} {seam:5.2f} {corr:8.2f}   ' + ' '.join(f'{k / sr:.2f}' for k in c[:12]), flush=True)
        sheet(p, os.path.join(out, name + '.png'), f'{name}   {i:.1f} LUFS   LRA {lra:.1f}   {tp:.1f} dBTP   clicks {len(c)}')
main()
