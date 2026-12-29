#!/usr/bin/env bash
# run.sh OUT_DIR: does anything flash? Moving cameras with and without culling, also while the picture size jumps, then still cameras
# before Palazzo Reale at eight distances, and four views as large as a screen of today has them. About two minutes. BIN=path.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd); root=$(cd "$here/../../.." && pwd); cd "${root%/build/w2/*}"
out=$(realpath -m "$1"); fail=0
go() { mkdir -p "$out/$1"; rm -f "$out/$1"/*.png; SECS=100 bash build/gpu.sh "$here/$2" "$out/$1" ${4:---scale 0.77} --flags "$3" 2>&1 | tail -n 1 | cut -c1-120; }
# Colours go by number: new cooked data between two runs changes them all.
bin=$(realpath "${BIN:-build/torino}"); data=${bin%/build/*}/data/cooked # as build/gpu.sh finds it
cooked() { stat -Lc '%n %s %Y' "$data"/*.geo "$data"/*.pak | grep -v shaders.pak | cksum; }
before=$(cooked)
# 4 no culling, 256 a fixed size, 512 a size that jumps
go fixed glide.jsonl 256; go fixed_all glide.jsonl 260; go jump glide.jsonl 512; go jump_all glide.jsonl 516; go still still.jsonl 256
export RES=3840x2160; go wide wide.jsonl 256 "--preset ultra"; go wide_all wide.jsonl 260 "--preset ultra"
[ "$before" = "$(cooked)" ] || { echo "$data changed during the runs: nothing was compared, run again"; exit 2; }
bash build/shared.sh python3 -I "$here/check.py" culling "$out/fixed" "$out/fixed_all" || fail=1
bash build/shared.sh python3 -I "$here/check.py" culling "$out/jump" "$out/jump_all" || fail=1
bash build/shared.sh python3 -I "$here/check.py" culling "$out/wide" "$out/wide_all" || fail=1
bash build/shared.sh python3 -I "$here/check.py" still "$out/still" || fail=1
exit $fail
