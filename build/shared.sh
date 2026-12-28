#!/usr/bin/env bash
# Runs a command in the shared tree with the dev shell and its own Blood database.
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"

export BLOOD_DB=$HOME/.cache/torinosimulator/db/main
exec nice -n 5 "$@"
