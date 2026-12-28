"""Builds data/cooked/shaders.pak (container: contract/pak.blood, magic TSPV, version 1).

A pipeline is one line in a .slang file:
    //# pipe NAME compute=ENTRY push=N [subgroup=64]
    //# pipe NAME mesh=ENTRY [frag=ENTRY] color=R32U,RGBA8 depth=D32F test=GREATER_EQUAL write=1 cull=BACK push=N
    //# pipe NAME vert=ENTRY frag=ENTRY color=RGBA8 blend=ALPHA push=N
`push` counts the u32 words after the 16-byte head {frame, pass}.

Sections: 1 names (text, one a line), 2 PipelineDesc (64 B), 3 first word and word count (8 B), 4 SPIR-V words,
5 byte offsets of the FrameData fields (text, "name offset" a line), 6 the layout stamp (u32).
The stamp covers every struct and slot that the CPU side writes. It also goes into render/core/stamp.blood, so a program and a
pak that disagree about a block refuse to start: read with the wrong layout, a block's pointers hang the GPU.
"""
import concurrent.futures, hashlib, pathlib, re, struct, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "build" / "shaders"
PAK = ROOT / "data" / "cooked" / "shaders.pak"
FLAGS = ["-target", "spirv", "-profile", "spirv_1_6", "-fvk-use-scalar-layout", "-fvk-use-entrypoint-name", "-matrix-layout-row-major", "-O2",
         "-warnings-disable", "39001,41012"]  # The descriptor arrays are seen as several image types on purpose.
MASK = (1 << 64) - 1


def enum(prefix):
    """NAME -> value of `prefix_NAME`, from the generated ABI and the bridge."""
    text = (ROOT / "gpuabi/types.blood").read_text() + (ROOT / "native/native.blood").read_text()
    return {m[1]: int(m[2], 0) for m in re.finditer(rf"const {prefix}_(\w+): u32 = (\w+)", text)}


def pak_hash(b):
    h = 0x9E3779B97F4A7C15 ^ len(b)
    whole = len(b) // 8
    for (x,) in struct.iter_unpack("<Q", b[: whole * 8]):
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    for x in b[whole * 8:]:
        h = ((h ^ x) * 0xFF51AFD7ED558CCD) & MASK
        h ^= h >> 32
    return h or 1


def container(magic, sections):
    out, table = bytearray(64), b""
    for kind, size, data in sections:
        assert len(data) % size == 0
        out += bytes(-len(out) % 256)
        table += struct.pack("<IIQQQ", kind, size, len(data) // size, len(out), pak_hash(data))
        out += data
    out += bytes(-len(out) % 256)
    out[:32] = struct.pack("<4sIIIQQ", magic, 1, 0, len(sections), len(out), pak_hash(table))
    return bytes(out + table)


def run(cmd):
    r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True)
    if r.returncode:
        sys.exit(f"{' '.join(map(str, cmd))}\n{r.stdout}{r.stderr}")
    return r.stdout + r.stderr


def closure(path, seen):
    if path not in seen:
        seen.add(path)
        for inc in re.findall(r'^#include "(.+?)"', path.read_text(), re.M):
            closure((path.parent / inc).resolve(), seen)
    return seen


def layout_stamp():
    """Changes when a struct shared with the CPU, or a slot number, changes. Comments and spacing do not count."""
    text = ""
    for name in ("shared/types.slang", "shared/slots.slang", "shared/frame.slang", "light/data.slang", "fx/fx.slang"):
        code = re.sub(r"//.*", "", (ROOT / "shaders" / name).read_text())
        found = re.findall(r"^struct \w+\s*\{.*?\};|^static const uint .*?;", code, re.M | re.S)
        assert found, f"{name} has no struct and no constant"
        text += " ".join(" ".join(found).split())
    return int.from_bytes(hashlib.sha256(text.encode()).digest()[:4], "little")


def mark_flat(spv):
    """Slang leaves PerPrimitiveEXT off fragment inputs (shader-slang/slang issue 7019). Adds it where the mesh output has it."""
    PER_PRIMITIVE, LOCATION, INPUT = 5271, 30, 1
    code = spv.read_bytes()
    w = struct.unpack(f"<{len(code) // 4}I", code)
    place, flat, inputs, last, at = {}, set(), set(), 0, 5
    while at < len(w):
        n, op = w[at] >> 16, w[at] & 0xFFFF
        if op == 71:
            last = at + n
            if w[at + 2] == LOCATION:
                place[w[at + 1]] = w[at + 3]
            elif w[at + 2] == PER_PRIMITIVE:
                flat.add(w[at + 1])
        elif op == 59 and w[at + 3] == INPUT:
            inputs.add(w[at + 2])
        at += n
    where = {place[v] for v in flat if v in place}
    more = [x for v in sorted(inputs - flat) if place.get(v) in where for x in (3 << 16 | 71, v, PER_PRIMITIVE)]
    out = w[:last] + tuple(more) + w[last:]
    spv.write_bytes(struct.pack(f"<{len(out)}I", *out))


def main(jobs):
    OUT.mkdir(parents=True, exist_ok=True)
    fmt, pipe, cull, blend, depth, topo = (enum(p) for p in ("FMT", "PIPE", "CULL", "BLEND", "DEPTH", "TOPOLOGY"))
    pipes = []
    for path in sorted((ROOT / "shaders").rglob("*.slang")):
        for line in re.findall(r"^//# pipe (.+)$", path.read_text(), re.M):
            name, *rest = line.split()
            pipes.append((name, path, dict(x.split("=") for x in rest)))
    names = [p[0] for p in pipes]
    assert len(set(names)) == len(names), "a pipeline name appears twice"

    # Slot numbers are written twice, once in each language.
    want = dict(re.findall(r"static const uint ((?:IMG|DBG|FLAG|TEX)_\w+) = (\w+);", (ROOT / "shaders/shared/slots.slang").read_text()))
    have = dict(re.findall(r"pub const ((?:IMG|DBG|FLAG|TEX)_\w+): u32 = (\w+)", (ROOT / "render/slots.blood").read_text()))
    if want != have:
        sys.exit(f"slots.slang and slots.blood differ: {sorted(set(want.items()) ^ set(have.items()))}")

    def build(p):
        name, path, o = p
        entries = [o[k] for k in ("compute", "mesh", "vert", "frag") if k in o]
        key = hashlib.sha256(repr((FLAGS, entries, mark_flat.__code__.co_code)).encode())
        for f in sorted(closure(path, set())):
            key.update(f.read_bytes())
        spv, stamp = OUT / f"{name}.spv", OUT / f"{name}.key"
        if not (spv.exists() and stamp.exists() and stamp.read_text() == key.hexdigest()):
            log = run(["slangc", path, *FLAGS, *sum((["-entry", e] for e in entries), []), "-o", spv])
            if "warning" in log:
                print(log.strip())
            if "mesh" in o and "frag" in o:
                mark_flat(spv)
            run(["spirv-val", "--target-env", "vulkan1.3", "--scalar-block-layout", spv])
            stamp.write_text(key.hexdigest())
            print(f"compiled {name}")
        return spv.read_bytes()

    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        codes = list(pool.map(build, pipes))
    descs, spans, words = b"", b"", b""
    for (name, _, o), code in zip(pipes, codes):
        kind = pipe["COMPUTE"] if "compute" in o else pipe["MESH"] if "mesh" in o else pipe["GRAPHICS"]
        colors = [fmt[c] for c in o["color"].split(",")] if "color" in o else []
        test = depth[o["test"]] | (depth["CLAMP"] if o.get("clamp") else 0) if "test" in o else 0
        descs += struct.pack("<16I", kind, len(colors), fmt[o["depth"]] if "depth" in o else 0, cull[o["cull"]] if "cull" in o else 0,
                             *(colors + [0] * 4)[:4], blend[o["blend"]] if "blend" in o else 0, test, int(o.get("write", 0)),
                             topo[o["topology"]] if "topology" in o else 0, 16 + 4 * int(o.get("push", 4)), int(o.get("subgroup", 0)), 0, 0)
        spans += struct.pack("<II", len(words) // 4, len(code) // 4)
        words += code

    # Every module that reads FrameData must agree, since all come from one struct; take the first.
    layout = ""
    for name in names:
        dis = run(["spirv-dis", "--no-color", "--raw-id", OUT / f"{name}.spv"])
        m = re.search(r'OpName (%\d+) "FrameData\w*"', dis)
        if m:
            member = dict(re.findall(rf'OpMemberName {m[1]} (\d+) "(\w+)"', dis))
            layout = "".join(f"{member[i]} {at}\n" for i, at in re.findall(rf"OpMemberDecorate {m[1]} (\d+) Offset (\d+)", dis))
            break
    assert layout, "no shader names FrameData"
    stamp = layout_stamp()
    mark = ROOT / "render/core/stamp.blood"
    line = f"/// Written by tools/shaders_pack.py: the block layouts this program was built for.\nnamespace render.core\n\npub const LAYOUT_STAMP: u32 = {stamp}\n"
    if not mark.exists() or mark.read_text() != line:
        mark.write_text(line)
        print("render/core/stamp.blood changed: build the game again")
    text = "".join(n + "\n" for n in names).encode()
    data = container(b"TSPV", [(1, 1, text), (2, 64, descs), (3, 8, spans), (4, 4, words), (5, 1, layout.encode()), (6, 4, struct.pack("<I", stamp))])
    PAK.parent.mkdir(parents=True, exist_ok=True)
    tmp = PAK.with_suffix(".tmp")
    tmp.write_bytes(data)
    tmp.replace(PAK)
    print(f"{PAK.relative_to(ROOT)}: {len(pipes)} pipelines, {len(data)} bytes")


main(int(sys.argv[1]))
