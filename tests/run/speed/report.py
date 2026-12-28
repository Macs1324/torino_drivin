"""Tables of frame times from `perf` files. python3 -I report.py [--gate MS99 MSMAX] [--passes] NAME.frames.jsonl ...
A file is one scene. With --gate the exit code is 1 when p99 or the slowest frame of a scene is over the limits, or a list overflowed."""
import json, sys

def line(name, xs):
    v = sorted(xs)
    at = lambda q: v[min(len(v) * q // 100, len(v) - 1)]
    return f"{name:14}{sum(v) / len(v):8.2f}{at(50):8.2f}{at(95):8.2f}{at(99):8.2f}{v[-1]:8.2f}"

args, gate, passes = sys.argv[1:], None, False
if args[:1] == ["--gate"]: gate, args = (float(args[1]), float(args[2])), args[3:]
if args[:1] == ["--passes"]: passes, args = True, args[1:]
bad = []
print(f"{'':14}{'avg':>8}{'p50':>8}{'p95':>8}{'p99':>8}{'max':>8}")
for f in args:
    rows = [json.loads(x) for x in open(f) if x.strip()]
    name = f.split("/")[-1].removesuffix(".frames.jsonl")
    gpu = [r["gpu_ms"] for r in rows]
    late = [r["interval_ms"] for r in rows if r["missed"]]
    lost = [r for r in rows if r.get("overflow", 0)]
    small = min(r["scale"] for r in rows)
    print(line(name, gpu), f" {len(rows)} frames, {sum(x > 14 for x in gpu)} over 14 ms, {sum(x > 16 for x in gpu)} over 16, scale {sum(r['scale'] for r in rows) / len(rows):.2f} (least {small:.2f}), cpu {sum(r['cpu_ms'] for r in rows) / len(rows):.1f}, {len(late)} late, {len(lost)} overflowed, {rows[-1]['vram_mb']} MB")
    if passes:
        for p in sorted({p for r in rows for p in r["gpu"]}, key=lambda p: -sum(r["gpu"].get(p, 0) for r in rows)): print(line("  " + p, [r["gpu"].get(p, 0) for r in rows]))
    v = sorted(gpu)
    if gate and (v[min(len(v) * 99 // 100, len(v) - 1)] > gate[0] or v[-1] > gate[1] or lost): bad.append(name)
if bad: print("over the limit:", ", ".join(bad)); sys.exit(1)
