#!/usr/bin/env bash
# run.sh OUT_DIR: lets the clock run from 19:10 to 19:40 over the Po and checks that no cloud shines before the darkening sky. BIN: the program.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
BIN=$(realpath "${BIN:-$root/build/torino}"); export BIN
out=$(realpath -m "$1"); cd "${root%/build/w2/*}"
RES=1280x720 bash build/gpu.sh "$here/dusk.jsonl" "$out" | tail -1
exec bash build/shared.sh python3 -I "$here/dusk.py" "$out"
