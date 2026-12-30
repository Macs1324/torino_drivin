"""players.py: sampled instruments (data/raw/assets/instruments, all CC0) and a hall, for score.py. Everything is mono in, stereo out, 48 kHz."""
import os, re, subprocess
import numpy as np

RATE = 48000
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
SOURCE, STORE = os.path.join(ROOT, "data/raw/assets/instruments"), os.path.join(ROOT, "build/score")
STEPS = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}
# How long a note rings after its key is let go, and whether it is held (bowed or blown) at all.
RELEASE = {"piano": 0.35, "harp": 1.4, "glock": 2.0, "bass": 0.25, "clarinet": 0.09, "accordion": 0.07, "violin": 0.30, "viola": 0.32, "cello": 0.34}
# What the makers call C4, in octaves from ours.
OCTAVE = {"piano": 0, "harp": 0, "accordion": -1}
HELD = {"clarinet", "accordion", "violin", "viola", "cello"}


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def read(path):
    b = subprocess.run(["ffmpeg", "-v", "error", "-nostdin", "-i", path, "-ac", "1", "-ar", str(RATE), "-f", "f32le", "-"], check=True, stdout=subprocess.PIPE).stdout
    return np.frombuffer(b, "<f4").astype(np.float64)


def tune(x, named):
    """The true pitch of a sample whose name gives the note: players and reeds are a little off."""
    a = min(len(x) // 4, int(0.25 * RATE))
    n = 1 << 17
    s = x[a:a + min(int(1.6 * RATE), len(x) - a)]
    f = np.abs(np.fft.rfft(s * np.hanning(len(s)), n))
    f = np.log(f + f.max() * 1e-4) - np.log(f.max() * 1e-4)

    def comb(m):
        # Overtones must be there, and nothing halfway between them.
        k = np.arange(1, 9) * hz(m) * n / RATE
        k = k[k < n * 0.4]
        between = (np.arange(1, len(k) + 1) - 0.5) * hz(m) * n / RATE
        w = 1.0 / np.arange(1, len(k) + 1) ** 0.7
        near = lambda q: np.max([f[(q + d).astype(int)] for d in range(-2, 3)], 0)
        return ((near(k) - near(between)) * w).sum() / w.sum()

    return max(named + np.arange(-60, 61) / 100, key=comb)


def load(name):
    """All samples of an instrument: pitch, layer (0 soft, 1 louder) and sound, trimmed to the attack and as loud as each other."""
    folder, out = os.path.join(SOURCE, name), []
    if name == "accordion":
        folder = os.path.join(STORE, "accordion")
        if not os.path.isdir(folder):
            # Under another name until it is whole: a folder that a failed unpacking left behind would pass for an accordion without notes.
            os.makedirs(folder + ".part", exist_ok=True)
            from_7z(os.path.join(SOURCE, "accordion.7z"), folder + ".part")
            os.rename(folder + ".part", folder)
    kept = os.path.join(STORE, name + ".npz")
    if os.path.exists(kept):
        z = np.load(kept)
        return [(float(p), int(l), z[f"x{i}"].astype(np.float64)) for i, (p, l) in enumerate(z["keys"])]
    for f in sorted(os.listdir(folder)):
        m = re.search(r"[ _]([A-G])([#s]?)(\d)(?=[_. ])", f)
        if not m:
            continue
        named = 12 * (int(m[3]) + 1 + OCTAVE.get(name, 1)) + STEPS[m[1]] + (1 if m[2] else 0)
        x = read(os.path.join(folder, f))
        x -= x.mean()
        e = np.sqrt(np.convolve(x * x, np.ones(480) / 480, "same"))
        on = int(np.argmax(e > e.max() * (0.05 if name in HELD else 0.02)))
        x = x[max(0, on - 240):]
        pitch = tune(x, named)
        body = x[:int(1.2 * RATE)]
        x = x / np.sqrt((body ** 2).mean() + 1e-12) * 0.1
        x[:96] *= np.linspace(0, 1, 96)
        out.append((pitch, 1 if ("_mf_" in f and name == "piano") or "_v2_" in f else 0, x[:RATE * 9]))
    np.savez(kept, keys=np.array([(p, l) for p, l, _ in out]), **{f"x{i}": x.astype(np.float32) for i, (_, _, x) in enumerate(out)})
    return out


def from_7z(archive, folder):
    """Python has no reader for 7z, so tar or 7z must open the box of the accordion."""
    for tool in (["bsdtar", "-xf", archive, "-C", folder, "--strip-components", "1"], ["7z", "e", "-y", "-o" + folder, archive],
                 ["nix", "shell", "nixpkgs#libarchive", "-c", "bsdtar", "-xf", archive, "-C", folder, "--strip-components", "1"]):
        try:
            subprocess.run(tool, check=True, stdout=subprocess.DEVNULL)
            return
        except FileNotFoundError:
            continue
    raise SystemExit("bsdtar or 7z is needed to open " + archive)


BAND = {}


def play(name, midi, seconds, loud, slur=False, rng=None):
    """One note. `loud` 0 to 1 sets level, layer and brightness; `slur` starts it inside the sound, without a new attack."""
    if name not in BAND:
        BAND[name] = load(name)
    layers = {l for _, l, _ in BAND[name]}
    want = 1 if loud > 0.52 and 1 in layers else 0
    pitch, _, x = min((s for s in BAND[name] if s[1] == want), key=lambda s: abs(s[0] - midi))
    step = 2 ** ((midi - pitch) / 12)
    held = name in HELD
    n = int((seconds + RELEASE[name] * 4) * RATE)
    at = (int(0.11 * RATE) if slur and held else 0) + np.arange(n) * step
    if held:
        # A long note goes round inside the steady part of its sample, with a fade where it turns.
        a, b = int(0.35 * len(x)), int(0.78 * len(x))
        turn = int(0.25 * RATE)
        y = np.zeros(n)
        lap = b - a - turn
        k = np.maximum(0, np.floor((at - a - turn) / lap)).astype(int)
        p = at - k * lap
        t = np.clip((a + turn - p) / turn, 0, 1) * (k > 0)
        y = pick(x, p) * np.cos(t * np.pi / 2) + pick(x, p + lap) * np.sin(t * np.pi / 2)
    else:
        y = pick(x, at)
    t = np.arange(n) / RATE
    env = np.where(t < seconds, 1.0, np.exp(-(t - seconds) * 4.6 / RELEASE[name] / (1.0 if held else 1.6)))
    if held:
        rise = 0.05 if slur else {"clarinet": 0.05, "accordion": 0.04}.get(name, 0.16)
        env *= 1 - np.exp(-t / rise * 2.5)
        # A breath or a bow swells a little and falls away.
        env *= 0.80 + 0.20 * np.sin(np.pi * np.clip(t / max(seconds, 0.05), 0, 1)) ** 0.8
    y = y * env * loud ** 1.35
    # Softly played is also duller. Below the note there is only the noise of the room it was recorded in.
    return band(y, 0.72 * hz(midi), 900 + 9000 * loud ** 1.2 + 1.5 * hz(midi))


def pick(x, p):
    i = np.floor(p).astype(int)
    f = p - i
    g = lambda k: np.where((i + k >= 0) & (i + k < len(x)), x[np.clip(i + k, 0, len(x) - 1)], 0.0)
    a, b, c, d = g(-1), g(0), g(1), g(2)
    return b + 0.5 * f * (c - a + f * (2 * a - 5 * b + 4 * c - d + f * (3 * (b - c) + d - a)))


def band(x, lo, hi):
    n = 1 << int(np.ceil(np.log2(len(x) + 4096)))
    f = np.maximum(np.fft.rfftfreq(n, 1 / RATE), 0.1)
    return np.fft.irfft(np.fft.rfft(x, n) / np.sqrt((1 + (f / hi) ** 4) * (1 + (lo / f) ** 10)), n)[:len(x)]


def hall(seconds=2.1, seed=3):
    """The answer of a panelled hall: a few early reflections, then noise that dies away, high tones first."""
    rng = np.random.default_rng(seed)
    n = int(seconds * 1.6 * RATE)
    t = np.arange(n) / RATE
    f = np.fft.rfftfreq(n, 1 / RATE)
    out = np.zeros((n, 2))
    for c in range(2):
        noise = np.fft.rfft(rng.standard_normal(n))
        for lo, hi, t60 in ((60, 250, 1.0), (250, 900, 1.05), (900, 2600, 0.85), (2600, 6000, 0.55), (6000, 12000, 0.32)):
            w = 1 / (1 + (lo / np.maximum(f, 1)) ** 6) / (1 + (f / hi) ** 6)
            out[:, c] += np.fft.irfft(noise * w, n) * np.exp(-6.9 * t / (t60 * seconds)) * (1 - np.exp(-t / 0.02))
        for d, g in ((0.011, 0.5), (0.017, 0.42), (0.023, 0.36), (0.031, 0.3), (0.043, 0.22)):
            out[int((d + 0.0013 * c * (1 + d * 40)) * RATE), c] += g * 22
    return out / np.sqrt((out ** 2).sum(0))


def wet(x, ir):
    n = 1 << int(np.ceil(np.log2(len(x) + len(ir))))
    return np.fft.irfft(np.fft.rfft(x, n, axis=0) * np.fft.rfft(ir, n, axis=0), n, axis=0)[:len(x)]
