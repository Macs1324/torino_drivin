#!/usr/bin/env bash
# run.sh [ARGS]: brings everything up to date and plays. What `just run` calls; works inside or outside the dev shell, from any folder.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd); cd "$root"
[[ -n ${TORINO_DEVSHELL:-} ]] || exec nix develop "$root" -c bash "$0" "$@"
export PATH="$root/build/guard/bin:$PATH"
mkdir -p build; [[ -e build/gpu.lock ]] || touch build/gpu.lock
missing=0; for f in city.geo land.geo actors.geo textures.pak people.pak extras.geo extras.pak land.pak lens.bin sound.pak front.pak map.pak horizon.pak torino.world places.geo places.pak rides.geo mat.pak anim.pak extras_sound.pak life_sound.pak cars.tsv; do [[ -s data/cooked/$f ]] || missing=1; done
if ((missing)); then echo "The city is not complete here: fetching open data (about 5 GB) and cooking the city. This takes a while; logs are in build/data."; bash tools/data.sh; fi
# Seconds when nothing changed. The guard refuses shaders older than their sources, so they come first.
if [[ ! -e data/cooked/shaders.pak || -n $(find shaders render/fx render/light render/frame.blood gpuabi -type f -newer data/cooked/shaders.pak -print -quit) ]]; then bash tools/shaders.sh 8 && touch data/cooked/shaders.pak; fi
if [[ ! -e data/cooked/front.pak || -n $(find front/data front/tools/pack.py -type f -newer data/cooked/front.pak -print -quit) ]]; then python3 -I front/tools/pack.py && touch data/cooked/front.pak; fi
# Cooking takes long, so nobody is made to wait for it here. Shaders and the front end were just brought up to date.
old=$(bash tools/data.sh --check | tr ' ' '\n' | grep -vxE 'shaders|front|build_.*' | tr '\n' ' ' || true)
if [[ -n ${old// } ]]; then echo "The city was cooked from older sources than these. It plays, but may lack the newest changes; \`just data\` cooks again: $old"; fi
BLOOD_DB=${BLOOD_DB:-${XDG_CACHE_HOME:-$HOME/.cache}/torinosimulator/db/run} blood build game.main --release -o build/torino
exec flock build/gpu.lock build/torino "$@"
