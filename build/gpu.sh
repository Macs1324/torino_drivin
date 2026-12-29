#!/usr/bin/env bash
# build/gpu.sh SCRIPT OUTDIR [args]: a headless run of the shared game behind the GPU lock. BIN=path, SECS=limit, RES=WxH.
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"; r=$TORINO_ROOT

s=$(realpath "$1"); mkdir -p "$2"; o=$(realpath "$2"); shift 2
b=$(realpath "${BIN:-build/torino}"); cd "${b%/build/*}" || exit 1
# -o: a game that hangs while it exits must not keep the lock.
flock -o -w 900 "$r/build/gpu.lock" timeout "${SECS:-120}" "$b" --data data/cooked --headless "${RES:-2560x1440}" --fixed --mute --script "$s" --out "$o" "$@"
