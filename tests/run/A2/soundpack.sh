#!/usr/bin/env bash
# Builds the packer in a small workspace of its own (as tests/run/S/lab.sh does) and writes data/cooked/extras_sound.pak.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v blood >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
export BLOOD_DB=$HOME/.cache/torinosimulator/db/A2-lab
ws=$HOME/.cache/torinosimulator/soundpack
mkdir -p "$ws"/{contract,sound,soundpack}
cp "$root/tests/run/A2/workspace.blood.txt" "$ws/workspace.blood"
cp "$root/package.lock" "$ws/"
for p in contract sound; do find "$ws/$p" -name '*.blood' -delete; cp "$root/$p"/*.blood "$ws/$p/"; done
cp "$root"/tests/run/A2/soundpack/*.blood "$ws/soundpack/"
(cd "$ws" && blood build soundpack.main --release -o "$root/build/soundpack")
cd "$root"
build/soundpack build/extras/sound.tsv build/extras/wav data/cooked/extras_sound.pak | tee build/extras/loudness.tsv
