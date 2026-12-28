#!/usr/bin/env bash
# build/win.sh SCRIPT OUTDIR [args]: a run of the game in a real window behind the GPU lock. BIN=path, SECS=limit (at most 200),
# RES=WxH or full, WITH=script run beside the game once its window is there: it gets the window id and OUTDIR (see tests/run/E3).
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"; r=$TORINO_ROOT

s=$(realpath "$1"); mkdir -p "$2"; o=$(realpath "$2"); shift 2
[ -n "${WITH:-}" ] && WITH=$(realpath "$WITH")
b=$(realpath "${BIN:-build/torino}"); cd "${b%/build/*}" || exit 1
secs=${SECS:-90}; [ "$secs" -gt 200 ] && secs=200
if [ "${RES:-1600x900}" = full ]; then size=(); else size=(--window "${RES:-1600x900}"); fi
export b s o secs WITH
flock -o -w 1500 $TORINO_ROOT/build/gpu.lock bash -c '
  if [ -n "$WITH" ]; then
    ( for _ in $(seq 300); do
        id=$(niri msg --json windows | jq -r "[.[]|select(.app_id==\"torino\")][0].id // empty"); [ -n "$id" ] && break; sleep 0.1
      done
      [ -n "$id" ] && exec timeout -k 2 "$secs" bash "$WITH" "$id" "$o" ) > "$o/with.log" 2>&1 &
  fi
  timeout -k 5 "$secs" "$b" --data data/cooked --script "$s" --out "$o" "$@"; c=$?
  wait; exit $c' run "${size[@]}" "$@"
