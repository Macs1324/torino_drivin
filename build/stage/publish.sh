set -e
source "$(dirname "${BASH_SOURCE[0]}")/../env.sh"; S=build/stage/cooked; D=data/cooked; K=build/stage/previous; mkdir -p $K
for f in torino.world torino_osm.world shell.bin city.geo work/city2d.bin; do
  ln -f $D/$f $K/$(basename $f); cp $S/$f $D/$f.new; cmp $S/$f $D/$f.new; done
for f in torino.world torino_osm.world shell.bin city.geo work/city2d.bin; do mv $D/$f.new $D/$f; done
echo published
