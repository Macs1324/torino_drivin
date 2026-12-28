#!/usr/bin/env bash
# Every 10 minutes: a hard-linked snapshot of all source, private copies and notes, flushed to disk. Keeps the newest 12.
set -u
root=$(cd "$(dirname "$0")/../.." && pwd)
scr=/tmp/claude-1000/s/421153787305/scratchpad
top=$HOME/.local/state/torinosimulator/backup
mkdir -p "$top"
last=$(ls -1d "$top"/2* 2>/dev/null | tail -1)
new="$top/$(date +%Y%m%d-%H%M%S)"
link=(); [ -n "$last" ] && link=(--link-dest="$last/tree")
rs=/run/current-system/sw/bin/rsync
mkdir -p "$new.part"
"$rs" -a "${link[@]}" --exclude=/.git --exclude=/data/raw --exclude=/data/cooked --exclude=/captures --exclude=/build/snapshots \
  --exclude='/build/w2/*/ws/build' --exclude='/build/w2/*/ws/data/cooked' --exclude=__pycache__ --max-size=30m "$root/" "$new.part/tree/"
if [ -d "$scr" ]; then
  link=(); [ -n "$last" ] && link=(--link-dest="$last/scratch")
  "$rs" -a "${link[@]}" --max-size=20m --include='/wave1-results.json' --include='/i.sh' --include='/wave[23]-*' --include='/wave[23]-*/**' --include='/review[23]/***' --include='/*.jsonl' \
    --include='/blood-src' --include='/blood-src/**' --exclude='*' "$scr/" "$new.part/scratch/"
fi
sync -f "$root" && mv "$new.part" "$new" && sync -f "$top"
ls -1d "$top"/2*[0-9] | head -n -12 | while read -r old; do case "$old" in "$HOME"/.local/state/torinosimulator/backup/2*) rm -r "${old:?}" ;; esac; done
