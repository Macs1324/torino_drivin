#!/usr/bin/env bash
# build/sheet.sh OUT.jpg COLS WIDTH FILES...
cd /home/macs/Code/torinosimulator; source build/devenv.sh >/dev/null 2>&1
o=$1 c=$2 w=$3; shift 3; magick montage "$@" -resize ${w}x -tile ${c}x -geometry +4+4 -background black "$o" 2>&1 || montage "$@" -resize ${w}x -tile ${c}x -geometry +4+4 "$o"
