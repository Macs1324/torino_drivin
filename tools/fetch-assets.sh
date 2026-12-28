#!/usr/bin/env bash
# fetch-assets.sh [--check] [prefix]: downloads what data/manifest/assets.tsv lists into data/raw/assets and checks
# every size and SHA-256. Files already right are kept. `--check` downloads nothing. A file without a row is an error.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
manifest=$root/data/manifest/assets.tsv
out=$root/data/raw/assets
check=0
[[ ${1:-} == --check ]] && { check=1; shift; }
prefix=${1:-}
export out check

one() {
  IFS=$'\t' read -r dest url bytes sum _ <<<"$1"
  case $dest in /*|*..*) echo "bad path $dest"; return 1;; esac
  local f=$out/$dest
  good() { [[ -f $1 && $(stat -c %s "$1") == "$bytes" && $(sha256sum <"$1") == "$sum  -" ]]; }
  good "$f" && return 0
  ((check)) && { echo "missing or changed: $dest"; return 1; }
  mkdir -p "$(dirname "$f")"
  curl -fsSL --retry 3 --proto '=https' -A 'curl' -o "$f.part" "$url" || { echo "download failed: $dest"; rm -f "$f.part"; return 1; }
  good "$f.part" || { echo "wrong checksum: $dest"; rm -f "$f.part"; return 1; }
  mv "$f.part" "$f"
}
export -f one

status=0
tail -n +2 "$manifest" | awk -F'\t' -v p="$prefix" 'index($1, p) == 1' | tr '\n' '\0' | xargs -0 -P 4 -I{} bash -c 'one "$1"' _ {} || status=1
stray=$(LC_ALL=C comm -13 <(tail -n +2 "$manifest" | cut -f1 | LC_ALL=C sort) <(cd "$out" && find . -type f ! -name '*.part' -printf '%P\n' | LC_ALL=C sort))
[[ -z $stray ]] || { echo "files without a licence row:"; echo "$stray"; status=1; }
((status)) || echo "assets: every file matches its row"
exit $status
