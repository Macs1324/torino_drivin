#!/usr/bin/env bash
# Render the listening scenes and measure them: scenes.sh OUTDIR [SCENE...]. Set RANGE=0|1|2 for another dynamic range.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v ktx >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
out=$1; shift
mkdir -p "$out"
"$root/build/soundlab" render "$root/data/cooked/sound.pak" "$out" "${SECONDS_EACH:-20}" "${RANGE:-1}" "$@" | tee "$out/timing.txt"
files=(); while read -r name _; do [ "$name" = all ] || files+=("$out/$name.wav"); done <"$out/timing.txt"
printf '%s\n' "${files[@]}" | xargs -P4 -n4 python3 -I "$root/tests/run/S/measure.py" "$out" | sort | uniq
