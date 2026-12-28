#!/usr/bin/env bash
# build/ws.sh OWNER CMD...: runs CMD in the owner private copy with the dev shell and a private Blood store, at low priority
set -u
o=$1; shift; source "$(dirname "${BASH_SOURCE[0]}")/env.sh"; r=$TORINO_ROOT

export BLOOD_DB=$HOME/.cache/torinosimulator/db/w2-$o
cd "$r/build/w2/$o/ws" && exec nice -n 15 ionice -c 3 "$@"
