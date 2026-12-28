#!/usr/bin/env bash
# run.sh OUT_DIR [--store] [--limit DB]: renders the ten views with the program BIN under the GPU guard and compares them with the golden ones.
# From the shared folder: BIN=build/torino bash tests/golden/L3/run.sh captures/golden
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=/home/macs/Code/torinosimulator
cd "$root"
out=$1; shift
bash build/gpu.sh "$here/views.jsonl" "$out" | tail -1
source build/devenv.sh > /dev/null 2>&1
exec python3 "$here/compare.py" "$out" "$@"
