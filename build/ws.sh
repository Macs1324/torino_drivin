#!/usr/bin/env bash
# build/ws.sh OWNER CMD...: runs CMD in the owner private copy with the dev shell and a private Blood store, at low priority
set -u
o=$1; shift; r=/home/macs/Code/torinosimulator
source "$r/build/devenv.sh" >/dev/null 2>&1
export PATH="$r/build/guard/bin:$PATH" BLOOD_DB=$HOME/.cache/torinosimulator/db/w2-$o
cd "$r/build/w2/$o/ws" && exec nice -n 15 ionice -c 3 "$@"
