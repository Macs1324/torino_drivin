#!/usr/bin/env bash
# Build tests/run/S/soundlab into build/soundlab, or run `blood ARGS` there: lab.sh test sound --release. The game workspace gives `sound` no entry, so its tools are built
# from copies of contract/ and sound/ in a small workspace of their own.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v blood >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
export BLOOD_DB=${LAB_DB:-$HOME/.cache/torinosimulator/db/S-lab-$(printf %s "$root" | cksum | cut -d" " -f1)} # One store for each checkout.
# Not under ~/.cache: Blood takes the nearest checkout above, which may be a home folder kept in git.
ws=${LAB_DIR:-$root/build/lab/sound}
mkdir -p "$ws"/{contract,sound,soundlab} "$root/build"
cp "$root/tests/run/S/workspace.blood.txt" "$ws/workspace.blood"
cp "$root/package.lock" "$ws/"
for p in contract sound; do find "$ws/$p" -name '*.blood' -delete; cp "$root/$p"/*.blood "$ws/$p/"; done
find "$ws/soundlab" -name '*.blood' -delete
cp "$root"/tests/run/S/soundlab/*.blood "$ws/soundlab/"
cd "$ws"
if [ $# -gt 0 ]; then blood "$@"; else blood build soundlab.main -o "$root/build/soundlab"; fi
