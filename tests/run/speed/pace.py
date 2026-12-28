"""Pace of a window from `perf` files: python3 -I pace.py NAME.frames.jsonl ... Milliseconds; latency is from a key to the picture that shows it, where one came."""
import json, sys

def spread(xs):
    v = sorted(xs)
    at = lambda q: v[min(len(v) * q // 100, len(v) - 1)]
    return f"p1 {at(1):.1f}, p50 {at(50):.1f}, p99 {at(99):.1f}, max {v[-1]:.1f}" if v else "never measured"

for f in sys.argv[1:]:
    rows = [json.loads(x) for x in open(f) if x.strip()]
    keys = [r["latency_ms"] for r in rows if r["latency_ms"]]
    print(f"{f.split('/')[-1].removesuffix('.frames.jsonl')}: {len(rows)} frames, {sum(r['missed'] for r in rows)} missed; interval {spread([r['interval_ms'] for r in rows])}; latency of {len(keys)} events {spread(keys)}; scale {sum(r['scale'] for r in rows) / len(rows):.2f}, {rows[-1]['vram_mb']} MB")
