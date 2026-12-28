#!/usr/bin/env bash
# build/gpu.sh SCRIPT OUTDIR [args]: a headless run of the shared game behind the GPU lock. BIN=path, SECS=limit, RES=WxH.
r=/home/macs/Code/torinosimulator; cd "$r" || exit 1
source build/devenv.sh >/dev/null 2>&1; export PATH="$r/build/guard/bin:$PATH"
s=$(realpath "$1"); mkdir -p "$2"; o=$(realpath "$2"); shift 2
b=$(realpath "${BIN:-build/torino}"); cd "${b%/build/*}" || exit 1
flock -w 900 "$r/build/gpu.lock" timeout "${SECS:-120}" "$b" --data data/cooked --headless "${RES:-2560x1440}" --fixed --mute --script "$s" --out "$o" "$@"
