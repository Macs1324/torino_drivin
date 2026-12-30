"""Tables of frame times from `perf` files. python3 -I report.py [--gate MS99 MSMAX] [--passes] [--others FILE] NAME.frames.jsonl ...
With --others, what others.py wrote during the runs, the time other programs held the GPU during a frame is taken out of its total;
the times of single passes keep it.
With --most FILE, a table of scene names and the most their p50 may be, a scene over its own number fails too, and one that is
not in the table: the middle picture hardly feels what else the machine does, so it tells a dearer picture from a busy hour.
A file is one scene. With --gate the exit code is 1 when p99 or the slowest frame of a scene is over the limits, or a list overflowed."""
import bisect, json, sys

def line(name, xs):
    v = sorted(xs)
    at = lambda q: v[min(len(v) * q // 100, len(v) - 1)]
    return f"{name:14}{sum(v) / len(v):8.2f}{at(50):8.2f}{at(95):8.2f}{at(99):8.2f}{v[-1]:8.2f}"

args, gate, passes, others, most = sys.argv[1:], None, False, None, None
if args[:1] == ["--gate"]: gate, args = (float(args[1]), float(args[2])), args[3:]
if args[:1] == ["--most"]: most, args = {k: float(v) for k, v in (x.split() for x in open(args[1]) if x.strip() and x[0] != "#")}, args[2:]
if args[:1] == ["--passes"]: passes, args = True, args[1:]
if args[:1] == ["--others"]: others, args = args[1], args[2:]
seen = [tuple(map(int, x.split())) for x in open(others) if x.count(" ") == 2 and x.endswith("\n")] if others else []
times = [t for t, _, _ in seen]
# Nanoseconds a count of the card's clock.
unit = (times[-1] - times[0]) / max(seen[-1][2] - seen[0][2], 1) if len(seen) > 9 else 0

def held(at):
    """Milliseconds that others had held the GPU by the time `at`."""
    i = bisect.bisect(times, at)
    if not unit or i == 0: return 0.0
    if i == len(times): return seen[-1][1] * unit * 1e-6
    (t0, n0, _), (t1, n1, _) = seen[i - 1], seen[i]
    # The counter moved during the last part of the gap.
    return (n0 + max(0.0, n1 - n0 - (t1 - at) / unit)) * unit * 1e-6

bad = []
print(f"{'':14}{'avg':>8}{'p50':>8}{'p95':>8}{'p99':>8}{'max':>8}")
for f in args:
    rows = [json.loads(x) for x in open(f) if x.strip()]
    name = f.split("/")[-1].removesuffix(".frames.jsonl")
    taken = [held(r["begin_ns"] + r["gpu_ms"] * 1e6) - held(r["begin_ns"]) for r in rows]
    gpu = [r["gpu_ms"] - t for r, t in zip(rows, taken)]
    late = [r["interval_ms"] for r in rows if r["missed"]]
    lost = [r for r in rows if r.get("overflow", 0)]
    small = min(r["scale"] for r in rows)
    print(line(name, gpu), f" {len(rows)} frames, {sum(x > 14 for x in gpu)} over 14 ms, {sum(x > 16 for x in gpu)} over 16, scale {sum(r['scale'] for r in rows) / len(rows):.2f} (least {small:.2f}), cpu {sum(r['cpu_ms'] for r in rows) / len(rows):.1f}, {len(late)} late, {len(lost)} overflowed, {rows[-1]['vram_mb']} MB" + (f", others {sum(taken) / len(rows):.1f} ms a frame, with them max {max(r['gpu_ms'] for r in rows):.1f}" if unit else ""))
    if passes:
        for p in sorted({p for r in rows for p in r["gpu"]}, key=lambda p: -sum(r["gpu"].get(p, 0) for r in rows)): print(line("  " + p, [r["gpu"].get(p, 0) for r in rows]))
    v = sorted(gpu)
    p99 = v[min(len(v) * 99 // 100, len(v) - 1)]
    if most is not None and v[len(v) // 2] > most.get(name, 0): bad.append(f"{name} (p50 {v[len(v) // 2]:.2f}, at most {most.get(name, 0):.2f})")
    if gate and (p99 > gate[0] or v[-1] > gate[1] or lost): bad.append(name)
if bad: print("over the limit:", ", ".join(bad)); sys.exit(1)
