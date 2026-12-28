#!/usr/bin/env bash
# Runs a command in the shared tree with the dev shell and its own Blood database.
cd /home/macs/Code/torinosimulator || exit 1
source build/devenv.sh >/dev/null 2>&1
export BLOOD_DB=$HOME/.cache/torinosimulator/db/shared PATH="$PWD/build/guard/bin:$PATH"
exec nice -n 5 "$@"
