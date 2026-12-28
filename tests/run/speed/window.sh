#!/usr/bin/env bash
# Beside window.jsonl in build/nest.sh (WITH=, FLOAT=1): when the steady part is timed, changes the window's size and goes in and out of fullscreen.
o=$1
until [ -e "$o/steady.summary.json" ]; do sleep 0.2; done
sleep 2
for size in "1920 1080" "1280 720" "2200 1200"; do swaymsg "[title=\"Sotto i portici\"] resize set $size"; echo "$size at $(date +%s.%N)"; sleep 3; done
swaymsg '[title="Sotto i portici"] fullscreen enable'; sleep 3; swaymsg '[title="Sotto i portici"] fullscreen disable'; sleep 2
swaymsg -t get_tree | grep -E '"(width|height)"' | tail -4
