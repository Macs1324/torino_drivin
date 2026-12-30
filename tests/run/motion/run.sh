#!/usr/bin/env bash
# run.sh OUT_DIR: do edges break up in motion? Seven glides at 30 and 50 km/h and at a walk, each against the same place at rest.
# About a minute. BIN=path. It fails where the mean of broken edge pixels, a thousand, goes over the limit.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../../.." && pwd); cd "${root%/build/w2/*}"
out=$(realpath -m "$1"); mkdir -p "$out"; rm -f "$out"/*.png
SECS=140 bash build/gpu.sh "$here/edges.jsonl" "$out" --scale 0.6 --flags 256 2>&1 | tail -n 1
exec bash build/shared.sh python3 -I "$here/edges.py" "$out" 11.5
