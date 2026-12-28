#!/usr/bin/env bash
# loud.sh FILE...: integrated loudness, range, true peak and length of each file, one line a file
for f in "$@"; do
  s=$(ffmpeg -hide_banner -nostats -i "$f" -af ebur128=peak=true:framelog=quiet -f null - 2>&1)
  printf '%s\t%s\tI %s\tLRA %s\tpeak %s\n' "$f" "$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$f")" \
    "$(grep -oP '^\s+I:\s+\K\S+' <<<"$s" | tail -1)" "$(grep -oP '^\s+LRA:\s+\K\S+' <<<"$s" | tail -1)" "$(grep -oP '^\s+Peak:\s+\K\S+' <<<"$s" | tail -1)"
done
