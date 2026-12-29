#!/usr/bin/env bash
# Builds the packer in a small workspace of its own (as tests/run/S/lab.sh does) and packs: soundpack.sh [LIST WAVDIR PAK].
# Without arguments data/cooked/extras_sound.pak.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v blood >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
export BLOOD_DB=$HOME/.cache/torinosimulator/db/A2-lab-$(printf %s "$root" | cksum | cut -d" " -f1) # One store for each checkout.
ws=$root/build/lab/soundpack
mkdir -p "$ws"/{contract,sound,soundpack}
cp "$root/tests/run/A2/workspace.blood.txt" "$ws/workspace.blood"
cp "$root/package.lock" "$ws/"
for p in contract sound; do find "$ws/$p" -name '*.blood' -delete; cp "$root/$p"/*.blood "$ws/$p/"; done
cp "$root"/tests/run/A2/soundpack/*.blood "$ws/soundpack/"
(cd "$ws" && blood build soundpack.main --release -o "$root/build/soundpack")
cd "$root"
list=${1:-build/extras/sound.tsv}
build/soundpack "$list" "${2:-build/extras/wav}" "${3:-data/cooked/extras_sound.pak}" | tee "$(dirname "$list")/loudness.tsv"
