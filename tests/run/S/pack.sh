#!/usr/bin/env bash
# data/raw/assets -> data/cooked/sound.pak. Needs build/soundlab (see lab.sh).
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v ktx >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
tmp=$(mktemp -d)
trap 'rm -r "$tmp"' EXIT
cut_one() {
    IFS=$'\t' read -r name kind start length channels hp source <<<"$1"
    span=(); [ "$length" = 0 ] || span=(-t "$length")
    ffmpeg -v error -nostdin -ss "$start" "${span[@]}" -i "$root/data/raw/assets/$source" \
        -af "highpass=f=$hp:p=2" -ac "$channels" -ar 48000 -c:a pcm_f32le "$tmp/$name.wav"
}
export -f cut_one; export root tmp
tail -n +2 "$root/tests/run/S/clips.tsv" | tr '\n' '\0' | xargs -0 -P4 -I{} bash -c 'cut_one "$1"' _ {}
mkdir -p "$root/data/cooked"
"$root/build/soundlab" pack "$root/tests/run/S/clips.tsv" "$tmp" "$root/data/cooked/sound.pak"
