#!/usr/bin/env bash
# The extras in the real renderer: show.sh OUTDIR SCRIPT.jsonl. The show scene uses extras.pak as its texture pack.
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd); cd "$root"
d=build/extras/show; mkdir -p "$d/data" "$1"
build/cook-asset extras-show
ln -sfn "$root/data/cooked/extras.pak" "$d/data/textures.pak"
ln -sfn "$root/data/cooked/shaders.pak" "$d/data/shaders.pak"
flock /home/macs/Code/torinosimulator/build/gpu.lock timeout 200 build/torino --data "$d/data" --scene "$d/show.geo" --headless 2560x1440 --fixed --mute --script "$2" --out "$1"
