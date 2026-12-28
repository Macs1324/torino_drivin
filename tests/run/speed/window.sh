#!/usr/bin/env bash
# Beside window.jsonl in build/nest.sh (WITH=, FLOAT=1): when the steady part is timed, changes the window's size and goes in and out of fullscreen.
o=$1
# F13 does nothing in the game, but its way to the picture is timed. The odd gap keeps the taps from falling in step with the frames.
# One wtype for all: each start of it brings a new keyboard with a new keymap, and reading that costs the game 30 ms.
taps=(); for _ in $(seq 200); do taps+=(-k F13 -s 137); done
wtype "${taps[@]}" & keys=$!
until [ -e "$o/steady.summary.json" ]; do sleep 0.2; done
kill $keys 2>/dev/null
sleep 2
for size in "1920 1080" "1280 720" "2200 1200"; do swaymsg "[title=\"Sotto i portici\"] resize set $size"; echo "$size at $(date +%s.%N)"; sleep 3; done
swaymsg '[title="Sotto i portici"] fullscreen enable'; sleep 3; swaymsg '[title="Sotto i portici"] fullscreen disable'; sleep 2
swaymsg -t get_tree | grep -E '"(width|height)"' | tail -4
