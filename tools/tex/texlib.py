"""Pixel work shared by the bakes: loading, recolouring, mip chains and block encoding.

Colour goes to BC7 through the pinned `ktx` (UASTC, then transcode). Normals, heights and masks are encoded to
BC5 and BC4 here: on a 4K normal map this scored 37 dB against 30 dB for the UASTC route (docs/formats-tex.md).
"""
import io, json, os, struct, subprocess, tempfile, zipfile
import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None
ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RAW = os.path.join(ROOT, "data/raw/assets")
OUT = os.path.join(ROOT, "data/cooked/tex")
THREADS = os.environ.get("TEX_THREADS", "4")
# Bakes side by side: each holds up to 3 GB, so a small machine runs three.
WORKERS = max(3, min(10, (os.cpu_count() or 4) // 3))

_x = np.arange(256, dtype=np.float32) / 255
S2L = np.where(_x <= 0.04045, _x / 12.92, ((_x + 0.055) / 1.055) ** 2.4).astype(np.float32)


def lin(c8):
    return S2L[c8]


def srgb(x):
    x = np.clip(x, 0, 1)
    return np.where(x <= 0.0031308, x * 12.92, 1.055 * np.power(x, 1 / 2.4, dtype=np.float32) - 0.055)


def to8(x):
    return (np.clip(x, 0, 1) * 255 + 0.5).astype(np.uint8)


def hexlin(h):
    return np.array([S2L[int(h[i:i + 2], 16)] for i in (0, 2, 4)], np.float32)


def lum(x):
    return x[..., 0] * 0.2126 + x[..., 1] * 0.7152 + x[..., 2] * 0.0722


# --- sources -------------------------------------------------------------------------------------------------

def _fit(im, size):
    w, h = size
    if im.size != (w, h):
        if im.mode.startswith("I;16"):
            im = im.convert("I").convert("F")
        im = im.resize((w, h), Image.LANCZOS)
    return np.asarray(im)


def gray(im):
    """One channel as 0..1, from 8 or 16 bits."""
    if im.mode in ("I;16", "I;16B", "I"):
        a = np.asarray(im.convert("I") if im.mode != "I;16" else im).astype(np.float32) / 65535
        return Image.fromarray(a, "F")
    return Image.fromarray(np.asarray(im.convert("L")).astype(np.float32) / 255, "F")


class Source:
    """An ambientCG zip (`acg:Name`) or a Poly Haven folder (`ph:name`). Remembers which files it read."""

    def __init__(self, spec):
        self.kind, self.name = spec.split(":")
        self.files = []
        if self.kind == "acg":
            f = [x for x in os.listdir(f"{RAW}/acg") if x.split("_")[0] == self.name][0]
            self.files.append(f"acg/{f}")
            self.zip = zipfile.ZipFile(f"{RAW}/acg/{f}")

    def open(self, what):
        if self.kind == "acg":
            tail = {"col": "Color", "nrm": "NormalGL", "rough": "Roughness", "ao": "AmbientOcclusion",
                    "metal": "Metalness", "hgt": "Displacement", "opacity": "Opacity", "scatter": "Scattering"}[what]
            n = [x for x in self.zip.namelist() if x.rsplit(".", 1)[0].endswith("_" + tail)]
            return Image.open(io.BytesIO(self.zip.read(n[0]))) if n else None
        tail = {"col": "_diff", "nrm": "_nor_gl_", "arm": "_arm_", "hgt": "_disp_"}.get(what)
        d = f"{RAW}/tex/{self.name}"
        n = [x for x in sorted(os.listdir(d)) if tail and tail in x]
        if not n:
            return None
        self.files.append(f"tex/{self.name}/{n[0]}")
        return Image.open(f"{d}/{n[0]}")

    def size(self, longest):
        im = self.open("col")
        w, h = im.size
        k = min(1, longest / max(w, h))
        return int(w * k), int(h * k)

    def colour(self, size):
        im = self.open("col")
        im.draft("RGB", size)
        return lin(_fit(im.convert("RGB"), size))

    def normal(self, size):
        im = self.open("nrm")
        return _fit(im.convert("RGB"), size).astype(np.float32) / 127.5 - 1

    def gray(self, what, size):
        im = self.open(what)
        return None if im is None else _fit(gray(im), size)

    def arm(self, size):
        if self.kind == "ph":
            return _fit(self.open("arm").convert("RGB"), size).astype(np.float32) / 255
        out = np.zeros((size[1], size[0], 3), np.float32)
        ao, r, m = self.gray("ao", size), self.gray("rough", size), self.gray("metal", size)
        out[..., 0] = 1 if ao is None else ao
        out[..., 1] = r
        out[..., 2] = 0 if m is None else m
        return out


def blur(x, sigma):
    """Wrapping gaussian through the FFT, one channel."""
    h, w = x.shape
    fy, fx = np.fft.fftfreq(h)[:, None], np.fft.rfftfreq(w)[None]
    g = np.exp(-2 * (np.pi * sigma) ** 2 * (fx * fx + fy * fy)).astype(np.float32)
    return np.fft.irfft2(np.fft.rfft2(x) * g, (h, w)).astype(np.float32)


def recolour(x, target=None, sat=1.0, contrast=1.0, flat=0.0):
    """Linear RGB in and out. `flat` removes that share of the blotches wider than 1/8 tile, so repeats do not show."""
    y = np.maximum(lum(x), 1e-4)
    if sat != 1:
        x = np.maximum(y[..., None] + (x - y[..., None]) * sat, 0)
    if flat:
        step = max(1, x.shape[1] // 256)
        small = blur(y[::step, ::step], 256 / 16)
        big = np.asarray(Image.fromarray(small).resize((x.shape[1], x.shape[0]), Image.BICUBIC))
        x = x * ((y.mean() / np.maximum(big, 1e-4)) ** flat)[..., None]
    m = x.mean((0, 1))
    if contrast != 1:
        y = np.maximum(lum(x), 1e-4)
        x = x * ((y / y.mean()) ** (contrast - 1))[..., None]
    if target is not None:
        for _ in range(3):   # clipping moves the mean, so settle it
            x = np.clip(x * (target / np.maximum(x.mean((0, 1)), 1e-5)), 0, 1)
    return x.astype(np.float32)


# --- mips ----------------------------------------------------------------------------------------------------

def half(x):
    h, w = x.shape[:2]
    if h > 1:
        x = (x[0::2] + x[1::2]) * 0.5
    if w > 1:
        x = (x[:, 0::2] + x[:, 1::2]) * 0.5
    return x


def chain(x):
    out = [x]
    while max(out[-1].shape[:2]) > 1:
        out.append(half(out[-1]))
    return out


def colour_mips(rgb, alpha=None, cutoff=None):
    """8-bit RGBA levels. Averages in linear light, weighted by alpha; `cutoff` keeps the alpha-tested area constant."""
    a = np.ones(rgb.shape[:2], np.float32) if alpha is None else alpha.astype(np.float32)
    levels = []
    pm = rgb * np.maximum(a, 1e-3)[..., None]
    w = np.maximum(a, 1e-3)
    cover = (a > cutoff).mean() if cutoff else None
    while True:
        rgb8 = to8(srgb(pm / w[..., None]))
        al = np.where(w <= 1e-3, 0, w) if alpha is not None else w
        if cutoff and levels:
            t = np.quantile(al, 1 - cover) if 0 < cover < 1 else cutoff
            al = np.clip(al * (cutoff / max(float(t), 0.05)), 0, 1)
        levels.append(np.dstack([rgb8, to8(al)]))
        if max(w.shape) == 1:
            return levels
        pm, w = half(pm), half(w)


def normal_arm_mips(n, arm=None):
    """Normal levels as unit xy in 0..255, and ARM levels whose roughness grows as the normals below it spread."""
    n = n / np.maximum(np.linalg.norm(n, axis=-1, keepdims=True), 1e-4)
    ns, arms = [], []
    a = arm
    while True:
        r = np.clip(np.linalg.norm(n, axis=-1), 1e-3, 1)
        u = n / r[..., None]
        ns.append(to8(u[..., :2] * 0.5 + 0.5))
        if arm is not None:
            alpha2 = a[..., 1] ** 4
            spread = np.clip((1 - r * r) / np.maximum(3 * r - r ** 3, 1e-3), 0, 0.18)
            arms.append(np.dstack([to8(a[..., 0]), to8(np.clip(alpha2 + 2 * spread, 0, 1) ** 0.25), to8(a[..., 2]),
                                   np.full(r.shape, 255, np.uint8)]))
            a = half(a)
        if max(r.shape) == 1:
            return ns, arms
        n = half(n)


# --- blocks --------------------------------------------------------------------------------------------------

_ORDER = np.array([1, 7, 6, 5, 4, 3, 2, 0], np.uint64)
_SHIFT = np.arange(16, dtype=np.uint64) * np.uint64(3)


def _pad4(x):
    h, w = x.shape[:2]
    return np.pad(x, ((0, -h % 4), (0, -w % 4)) + ((0, 0),) * (x.ndim - 2), "edge")


def bc4(ch):
    ch = _pad4(ch)
    h, w = ch.shape
    b = ch.reshape(h // 4, 4, w // 4, 4).swapaxes(1, 2).reshape(-1, 16).astype(np.int32)
    hi, lo = b.max(1), b.min(1)
    r = np.maximum(hi - lo, 1)[:, None]
    m = _ORDER[np.clip(((b - lo[:, None]) * 14 + r) // (2 * r), 0, 7)]
    m[hi == lo] = 0
    bits = (m << _SHIFT).sum(1, dtype=np.uint64)
    return hi.astype(np.uint64) | lo.astype(np.uint64) << np.uint64(8) | bits << np.uint64(16)


def bc5(xy):
    return np.stack([bc4(xy[..., 0]), bc4(xy[..., 1])], 1)


def bc7(levels, is_srgb, quality="2"):
    with tempfile.TemporaryDirectory(prefix="tex") as d:
        names = []
        for i, l in enumerate(levels):
            names.append(f"{d}/{i}.raw")
            l.tofile(names[-1])
        h, w = levels[0].shape[:2]
        run = lambda *a: subprocess.run(["ktx", *a], check=True, stderr=subprocess.PIPE)
        run("create", "--raw", "--format", "R8G8B8A8_SRGB" if is_srgb else "R8G8B8A8_UNORM", "--width", str(w), "--height", str(h),
            "--levels", str(len(levels)), "--encode", "uastc", "--uastc-quality", quality, "--threads", THREADS, *names, f"{d}/u.ktx2")
        run("transcode", "--target", "bc7", f"{d}/u.ktx2", f"{d}/b.ktx2")
        b = open(f"{d}/b.ktx2", "rb").read()
    vk, _, kw, kh, _, _, _, n, sc = struct.unpack_from("<9I", b, 12)
    assert vk == (146 if is_srgb else 145) and (kw, kh, n, sc) == (w, h, len(levels), 0), (vk, kw, kh, n, sc)
    at = [struct.unpack_from("<2Q", b, 80 + 24 * i) for i in range(n)]
    return b"".join(b[o:o + s] for o, s in at)


# --- output --------------------------------------------------------------------------------------------------

def save(name, fmt, levels, sources, mean=None):
    """Writes `name.blk` (all levels, largest first) and `name.json`. fmt: bc7s, bc7, bc5, bc4."""
    os.makedirs(OUT, exist_ok=True)
    if fmt in ("bc7", "bc7s"):
        data = bc7(levels, fmt == "bc7s")
    else:
        data = b"".join((bc5(l) if fmt == "bc5" else bc4(l)).tobytes() for l in levels)
    h, w = levels[0].shape[:2]
    m = [1, 1, 1] if mean is None else [round(float(v), 5) for v in mean]
    with open(f"{OUT}/{name}.blk", "wb") as f:
        f.write(data)
    with open(f"{OUT}/{name}.json", "w") as f:
        json.dump({"name": name, "format": fmt, "width": w, "height": h, "mips": len(levels), "bytes": len(data),
                   "mean": m, "sources": sorted(set(sources))}, f)


_DXGI = {"bc7s": 98, "bc7": 98, "bc5": 83, "bc4": 80}


def view(name, level=0):
    """Decodes a baked image with Pillow's own block decoder, to look at what ships."""
    j = json.load(open(f"{OUT}/{name}.json"))
    w, h, at = j["width"], j["height"], 0
    bpb = 8 if j["format"] == "bc4" else 16
    size = lambda i: ((max(1, w >> i) + 3) // 4) * ((max(1, h >> i) + 3) // 4) * bpb
    level = min(level, j["mips"] - 1)
    for i in range(level):
        at += size(i)
    with open(f"{OUT}/{name}.blk", "rb") as f:
        f.seek(at)
        data = f.read(size(level))
    w, h = max(1, w >> level), max(1, h >> level)
    head = b"DDS " + struct.pack("<7I", 124, 0x81007, h, w, len(data), 0, 1) + bytes(44) + struct.pack("<2I4s5I", 32, 4, b"DX10", 0, 0, 0, 0, 0)
    head += struct.pack("<5I", 0x1000, 0, 0, 0, 0) + struct.pack("<5I", _DXGI[j["format"]], 3, 0, 1, 0)
    im = Image.open(io.BytesIO(head + data))
    im.load()
    return im
