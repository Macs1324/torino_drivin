#!/usr/bin/env bash
# data.sh [STEP...]: everything in data/cooked from the open sources, steps that do not depend on each other side by side. Run inside the dev shell.
# A finished step is skipped until the content of its inputs changes; name steps to force them. Logs: build/data/STEP.log.
#   data.sh --check           cooks nothing, prints the steps whose inputs are not those of the last cook
#   data.sh --only STEP...    cooks these steps and no other, whatever else is old
#   data.sh --stamp STEP...   cooks nothing, notes that what lies in data/cooked was made from the present inputs (after cooking a step by hand)
# What was paid for (data/raw/gen) comes with the repository; tools/gen/check.sh says if it is whole.
set -uo pipefail
cd "$(dirname "$0")/.."
log=build/data; db=${XDG_CACHE_HOME:-$HOME/.cache}/torinosimulator/db
mkdir -p $log data/cooked/work build/land/tex build/mat/tex "$db"
mode=cook; case ${1:-} in --check|--only|--stamp) mode=${1#--}; shift;; esac
force=" $* "
[[ $mode != check ]] || { list=$(mktemp); trap 'rm -f "$list"' EXIT; }
# step NAME "INPUTS" COMMAND: runs once per state of its inputs (names and content, tools/stamps.py).
step() {
  local n=$1 in=$2 key; shift 2
  if [[ $mode == check ]]; then printf '%s\t%s\t%s\n' "$n" "$in" "$*" >> "$list"; return 0; fi
  if [[ $mode == stamp || $mode == only ]] && [[ $force != *" $n "* ]]; then return 0; fi
  key=$(python3 -I tools/stamps.py key "$*" $in) || return 1
  if [[ $mode == stamp ]]; then echo "$key" > "$log/$n.done"; echo "stamped $n"; return 0; fi
  if [[ $force != *" $n "* && -e $log/$n.done && $(<"$log/$n.done") == "$key" ]]; then echo "= $n"; return 0; fi
  local t=$SECONDS
  if bash -euo pipefail -c "$*" > "$log/$n.log" 2>&1; then echo "$key" > "$log/$n.done"; echo "+ $n $((SECONDS - t)) s"
  else echo "FAILED $n, see $log/$n.log"; tail -n 8 "$log/$n.log"; return 1; fi
}
# From an empty folder the cook would make an empty pack without a word: the steps that pack pictures look first.
# all: waits for every job, fails if one did.
all() { local bad=0 p; for p in $(jobs -p); do wait "$p" || bad=1; done; ((bad == 0)) || exit 1; }
tool() { step "build_$1" "$2 contract world native gpuabi package.lock" "BLOOD_DB=$db/tool-$1 blood build $3 --release -o build/$1"; }

if [[ $mode == cook ]]; then
  bash tools/gen/check.sh || exit 1
  [[ -e data/raw/geo/core_big.gpkg ]] || bash tools/fetch-geo.sh > $log/fetch_geo.log 2>&1 &
  bash tools/fetch-assets.sh > $log/fetch_assets.log 2>&1 &
fi
tool cook-city cook/city cook.city.main &
tool cook-mesh cook/mesh cook.mesh.main &
tool cook-asset "cook actors" cook.asset.main &
step shaders "shaders tools/shaders_pack.py gpuabi" "bash tools/shaders.sh 8" &
step front "front/tools/pack.py front/data" "python3 -I front/tools/pack.py" &
step dem "render/atmos/horizon.py tools/geo/outline.py world/map.blood" 'mkdir -p data/raw/geo/dem; for n in 44 45 46; do for e in 05 06 07 08 09; do echo "$n $e"; done; done | xargs -P5 -L1 bash -c '"'"'f=data/raw/geo/dem/N$0E0$1.tif; k=Copernicus_DSM_COG_30_N$0_00_E0$1_00_DEM; [ -s $f ] || { curl -fsSL --retry 3 -A curl -o $f.part https://copernicus-dem-90m.s3.amazonaws.com/$k/$k.tif && mv $f.part $f; }'"'"'; python3 render/atmos/horizon.py data/raw/geo/dem' &
all

T=tools/tex/texlib.py
( step city2d "tools/geo/cook2d.py tools/geo/outline.py world/map.blood data/raw/geo/core_big.gpkg data/raw/geo/osm_big.json data/raw/geo/alberate.csv data/raw/geo/dtm5.tif" "python3 -I tools/geo/cook2d.py" &&
  step city "build/cook-city data/cooked/work/city2d.bin" "build/cook-city" &&
  step hill "tools/geo/hill.py tools/geo/suburbs.py tools/geo/outline.py data/cooked/horizon.pak data/cooked/shell.bin data/raw/geo/dtm10_wide.tif" "python3 -I tools/geo/hill.py" ) &
step map "front/tools/map.py data/raw/geo/core_big.gpkg" "python3 -I front/tools/map.py" &
( step tex_scans "tools/tex/bake.py tools/tex/recipes.py $T" "python3 tools/tex/bake.py" &&
  step tex_street "tools/tex/street.py $T" "python3 tools/tex/street.py" ) &
( step tex_drawn "tools/tex/draw.py $T" "python3 tools/tex/draw.py"; step tex_derived "tools/tex/derive.py $T" "python3 tools/tex/derive.py" ) &
( step people "tools/tex/fbx.sh data/raw/assets/rocketbox" "bash tools/tex/fbx.sh" &&
  step tex_actors "tools/tex/actors.py $T data/cooked/work/people" "python3 tools/tex/actors.py" &&
  step made_people "tools/gen/people.py tools/gen/people.tsv tools/gen/faces.tsv $T data/raw/gen/people" "python3 tools/gen/people.py" ) &
step tex_foliage "tools/tex/foliage.py $T" "for k in crown_plane crown_lime crown_elm crown_chestnut crown_needle canopy turf; do python3 tools/tex/foliage.py \$k & p=\"\${p:-} \$!\"; done; for k in \$p; do wait \$k; done" &
( step extras_tex "tools/tex/gen.py tools/tex/rooms.py $T data/raw/gen data/manifest/gen.tsv" "for k in 'rooms.py' 'gen.py models' 'gen.py prints' 'gen.py fascias' 'gen.py boards' 'gen.py fronts' 'gen.py art' 'gen.py journal'; do python3 tools/tex/\$k & p=\"\${p:-} \$!\"; done; for k in \$p; do wait \$k; done" &&
  step extras "build/cook-asset tools/gen build/extras/tex" "python3 tools/gen/prep.py; python3 tools/gen/goods.py; build/cook-asset extras" ) &
step extras_sound "tools/gen tools/score data/raw/gen tests/run/A2 sound" "python3 tools/gen/sound.py; bash tests/run/A2/soundpack.sh; python3 tools/score/score.py; python3 tools/gen/talk.py; python3 tools/gen/life.py; bash tests/run/A2/soundpack.sh build/life/sound.tsv build/life/wav data/cooked/life_sound.pak" &
step sound "tests/run/S sound" "bash tests/run/S/lab.sh; bash tests/run/S/pack.sh" &
all
step tex_places "tools/tex/places.py $T" "python3 tools/tex/places.py" &
step tex_masonry "tools/tex/masonry.py $T" "python3 tools/tex/masonry.py" &
step tex_faces "tools/tex/faces.py data/cooked/torino_osm.world tools/tex/draw.py $T data/cooked/torino.world" "for k in gneiss porphyry wear street fall markings; do python3 tools/tex/faces.py \$k & p=\"\${p:-} \$!\"; done; for k in \$p; do wait \$k; done" &
all
step geo_city "build/cook-mesh data/cooked/shell.bin data/cooked/torino.world data/cooked/extras.geo" "build/cook-mesh city data/cooked" &
( step textures "build/cook-asset data/cooked/tex" "build/cook-asset textures" && step people_tex "build/cook-asset build/people/tex" "ls build/people/tex/*.json > /dev/null; build/cook-asset people" &&
  step moves "tools/tex/unpack_glb.py data/raw/assets/m2m" "python3 -I tools/tex/unpack_glb.py build/moves data/raw/assets/m2m/*.glb" &&
  step actors "build/cook-asset data/cooked/tex data/cooked/work/people build/people build/moves cook/asset" "build/cook-asset actors anim" ) &
step geo_places "build/cook-mesh game/rooms.blood data/cooked/shell.bin data/cooked/torino.world data/cooked/extras.geo" "cp -p game/rooms.blood build/rooms.blood; build/cook-mesh places data/cooked game/rooms.blood; ! cmp -s build/rooms.blood game/rooms.blood || mv build/rooms.blood game/rooms.blood" &
step places_tex "build/cook-asset build/places/tex" "ls build/places/tex/*.json > /dev/null; build/cook-asset places" &
step rides "build/cook-mesh data/cooked/extras.geo" "build/cook-mesh rides data/cooked" &
step geo_land "build/cook-mesh build/land/hill.bin data/cooked/shell.bin data/cooked/torino.world data/cooked/extras.geo" "build/cook-mesh land data/cooked" &
step land_tex "build/cook-asset build/land/tex" "ls build/land/tex/*.json > /dev/null; build/cook-asset land" &
step mat_tex "build/cook-asset build/mat/tex" "ls build/mat/tex/*.json > /dev/null; build/cook-asset mat" &
all
# Where the lens cannot be: cut from the finished geometry.
step lens "build/cook-mesh data/cooked/torino.world data/cooked/torino_osm.world data/cooked/places.tsv data/cooked/places.geo data/cooked/land.geo data/cooked/city.geo" "build/cook-mesh lens data/cooked" || exit 1
# No look at the ground from where one can stand may pass through it.
step holes "build/cook-mesh data/cooked/torino.world data/cooked/torino_osm.world data/cooked/places.tsv data/cooked/places.geo data/cooked/land.geo data/cooked/city.geo" "build/cook-mesh holes data/cooked" || exit 1
case $mode in
  check) python3 -I tools/stamps.py check "$list" $log;;
  cook) echo "data/cooked is complete";;
esac
