#!/usr/bin/env bash
# fbx.sh: Rocketbox FBX files to GLB in data/cooked/work/people, for cook.asset. Clips in the `static` folder get an `s_` prefix.
set -euo pipefail
root=$(cd "$(dirname "$0")/../.." && pwd)
out=$root/data/cooked/work/people
mkdir -p "$out"
find "$root/data/raw/assets/rocketbox" -name '*.fbx' | LC_ALL=C sort | while read -r f; do
  n=$(basename "$f" .fbx); n=${n%.max}
  [[ $f == *motextr_static* ]] && n=s_$n
  [[ $out/$n.glb -nt $f ]] || assimp export "$f" "$out/$n.glb" -fglb2 </dev/null >/dev/null
done
echo "$(find "$out" -name '*.glb' | wc -l) models and clips"
