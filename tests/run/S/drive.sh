#!/usr/bin/env bash
# One three-minute mix of nine scenes under each dynamic range preset: loudness, range and peak. drive.sh OUTDIR
set -euo pipefail
root=$(cd "$(dirname "$0")/../../.." && pwd)
command -v ktx >/dev/null || source "$root/build/devenv.sh" >/dev/null 2>&1
for range in 0 1 2; do
    d=$1/range$range; mkdir -p "$d"
    "$root/build/soundlab" render "$root/data/cooked/sound.pak" "$d" 20 $range idle arcades beside_arcade traffic rain_night tram gears_pulce crash cabin >"$d/timing.txt"
    (cd "$d" && for s in idle arcades beside_arcade traffic rain_night tram gears_pulce crash cabin; do echo "file '$s.wav'"; done >list.txt
     ffmpeg -v error -y -f concat -i list.txt -c copy drive.wav)
    ffmpeg -hide_banner -nostats -i "$d/drive.wav" -af ebur128=peak=true -f null - 2>&1 | sed -n '/Summary/,$p' | awk -v r=$range '/ I:/{i=$2} /LRA:/{l=$2} /Peak:/{p=$2} END{print "range " r ": " i " LUFS, LRA " l ", " p " dBTP"}'
done
