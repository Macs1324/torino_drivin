#!/usr/bin/env bash
# S11: light that comes through walls. A closed room in a sunny field must stay below 2 % of the open sky's light.
# Run from the repo in the dev shell: bash tests/golden/R2/leak.sh [OUT]. View "gi" is linear, 1 = open ground.
set -euo pipefail
out=${1:-captures/w2-R2/leak}; mkdir -p "$out"
flock build/gpu.lock timeout 200 build/torino --headless 1280x720 --fixed --scene test --script tests/golden/R2/leak.jsonl --out "$out" >/dev/null
mean=$(magick "$out/room.gi.png" -colorspace RGB -format '%[fx:mean]' info:)
most=$(magick "$out/room.gi.png" -colorspace RGB -resize 40x -format '%[fx:maxima]' info:)
echo "closed room: mean $mean, brightest patch $most of open ground"
awk -v m="$mean" -v x="$most" 'BEGIN { exit !(m <= 0.02 && x <= 0.05) }' || { echo "FAIL: more than 2 % (patch 5 %)"; exit 1; }
