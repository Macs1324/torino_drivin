#!/usr/bin/env bash
# Cooks the city into build/stage/cooked and renders the faulty places, without touching data/cooked.
set -eo pipefail
cd /home/macs/Code/torinosimulator; S=build/stage/cooked; O=$PWD/captures/w2-int/fixed
build/shared.sh python3 -I tools/geo/cook2d.py $S/work/city2d.bin 2>&1 | grep -E 'left out|wrote|rror'
build/shared.sh build/cook-city $S > build/stage/city.log 2>&1 || { tail -5 build/stage/city.log; exit 1; }
grep -c 'lanes,' build/stage/city.log
build/shared.sh build/cook-mesh city $S 2>&1 | tail -3
source build/devenv.sh >/dev/null 2>&1 || true; export PATH="$PWD/build/guard/bin:$PATH"
flock build/gpu.lock timeout 60 build/torino --data $S --headless 2560x1440 --fixed --mute --drive --script $O/s.jsonl --profile build/oldpak/profile --out $O 2>&1 | tail -2
magick montage $O/start.png $O/title.png -resize 1600x -tile 1x2 -geometry +2+2 -quality 90 $O/sheet.jpg
