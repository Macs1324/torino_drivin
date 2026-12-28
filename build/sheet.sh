#!/usr/bin/env bash
# build/sheet.sh OUT.jpg COLS WIDTH FILES...
source "$(dirname "${BASH_SOURCE[0]}")/env.sh"
o=$1 c=$2 w=$3; shift 3; magick montage "$@" -resize ${w}x -tile ${c}x -geometry +4+4 -background black "$o" 2>&1 || montage "$@" -resize ${w}x -tile ${c}x -geometry +4+4 "$o"
