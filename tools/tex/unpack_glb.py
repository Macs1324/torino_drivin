"""Writes GLB files whose buffers are packed with EXT_meshopt_compression as plain ones, which cook-asset reads.

python3 -I tools/tex/unpack_glb.py OUTDIR FILE.glb...   Attributes only (animations have nothing else); filters QUATERNION and EXPONENTIAL.
"""
import json
import math
import pathlib
import struct
import sys


def vertices(src, count, stride):
    """meshoptimizer's vertex codec, version 0."""
    if src[0] != 0xA0:
        raise ValueError(f"codec {src[0]:#x}")
    at, size = 1, min(256, (8192 // stride) & ~15)
    last = list(src[len(src) - stride:])
    out = bytearray(count * stride)
    for first in range(0, count, size):
        n = min(size, count - first)
        groups = (n + 15) // 16
        for k in range(stride):
            head = src[at:at + (groups + 3) // 4]
            at += len(head)
            row = []
            for g in range(groups):
                mode = head[g // 4] >> (g % 4 * 2) & 3
                if mode == 0:
                    row += [0] * 16
                elif mode == 3:
                    row += src[at:at + 16]
                    at += 16
                else:
                    bits = 2 * mode
                    top = (1 << bits) - 1
                    packed = src[at:at + 2 * bits]
                    at += 2 * bits
                    for b in packed:
                        for i in range(8 // bits):
                            v = b >> (8 - bits * (i + 1)) & top
                            if v == top:
                                v = src[at]
                                at += 1
                            row.append(v)
            p = last[k]
            for i in range(n):
                v = row[i]
                p = p + (-(v & 1) ^ (v >> 1)) & 255
                out[(first + i) * stride + k] = p
            last[k] = p
    return bytes(out)


def plain(data, how, stride):
    if how in (None, "NONE"):
        return data
    if how == "EXPONENTIAL":
        words = struct.unpack(f"<{len(data) // 4}i", data)
        return struct.pack(f"<{len(words)}f", *(((w & 0xFFFFFF) - (w << 1 & 0x1000000)) * 2.0 ** (w >> 24) for w in words))
    if how == "QUATERNION" and stride == 8:
        out = []
        for x, y, z, w in struct.iter_unpack("<4h", data):
            s = math.sqrt(0.5) / (w | 3)
            q = [x * s, y * s, z * s]
            q.append(math.sqrt(max(0.0, 1.0 - sum(v * v for v in q))))
            r = [0.0] * 4
            for i, v in zip((1, 2, 3, 0), q):
                r[(w & 3) + i & 3] = v
            out += [round(v * 32767) for v in r]
        return struct.pack(f"<{len(out)}h", *out)
    raise ValueError(how)


def unpack(path, out):
    b = path.read_bytes()
    n = struct.unpack("<I", b[12:16])[0]
    root = json.loads(b[20:20 + n])
    src = b[28 + n:]
    data = bytearray()
    for v in root["bufferViews"]:
        c = v.get("extensions", {}).get("EXT_meshopt_compression")
        if c:
            if c["mode"] != "ATTRIBUTES":
                raise ValueError(c["mode"])
            part = src[c.get("byteOffset", 0):][:c["byteLength"]]
            raw = plain(vertices(part, c["count"], c["byteStride"]), c.get("filter"), c["byteStride"])
            del v["extensions"]
        else:
            raw = src[v.get("byteOffset", 0):][:v["byteLength"]]
        v.update(buffer=0, byteOffset=len(data), byteLength=len(raw))
        data += raw + bytes(-len(raw) % 4)
    root["buffers"] = [{"byteLength": len(data)}]
    for k in ("extensionsUsed", "extensionsRequired"):
        root[k] = [e for e in root.get(k, []) if e != "EXT_meshopt_compression"]
        if not root[k]:
            del root[k]
    head = json.dumps(root, separators=(",", ":")).encode()
    head += b" " * (-len(head) % 4)
    (out / path.name).write_bytes(struct.pack("<4sIIII", b"glTF", 2, 28 + len(head) + len(data), len(head), 0x4E4F534A) + head + struct.pack("<II", len(data), 0x004E4942) + data)


if __name__ == "__main__":
    to = pathlib.Path(sys.argv[1])
    to.mkdir(parents=True, exist_ok=True)
    for f in sys.argv[2:]:
        unpack(pathlib.Path(f), to)
