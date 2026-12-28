"""The container of contract/pak.blood, written from Python."""
import struct

MASK = (1 << 64) - 1


def pak_hash(b):
    h = 0x9E3779B97F4A7C15 ^ len(b)
    b8 = len(b) // 8
    for (x,) in struct.iter_unpack("<Q", b[: b8 * 8]):
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    for x in b[b8 * 8:]:
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    return h or 1


def container(magic, version, sections):
    out, table = bytearray(64), b""
    for kind, size, data in sections:
        out += bytes(-len(out) % 256)
        table += struct.pack("<IIQQQ", kind, size, len(data) // size, len(out), pak_hash(data))
        out += data
    out += bytes(-len(out) % 256)
    out[:32] = struct.pack("<4sIIIQQ", magic, version, 0, len(sections), len(out), pak_hash(table))
    return bytes(out + table)
