#!/usr/bin/env bash
# The long traffic runs that `blood test traffic` leaves out. Run from the root of the repository:
#   bash tests/run/TM/soak.sh [JOBS]
# 1. The real city has no faults: no dead ends, no unguarded crossings, no two greens that meet.
# 2. Ten minutes in the made-up town with eight seeds, with signals and without: no overlap, no standstill
#    of 150 s, nobody enters a junction without leave, no allocation.
# 3. Ten minutes at eight places of the real city, two seeds each. Vans may touch by 0.5 m of box in the
#    narrowest turns, a car may stand 240 s in a jam, a tram 150 s.
# 4. An automatic driver wins every mission on empty roads, with three seeds. (In live traffic it does not
#    always: `build/tmrun play 1 17 SEED 1` shows how it goes.)
set -u
jobs=${1:-4}
out=${OUT:-build/soak}
mkdir -p "$out"
blood build tmrun.main --release -o build/tmrun || exit 1
export OUT_DIR=$out
one() {
    name=$1; shift
    env "${@:1:3}" build/tmrun "${@:4}" > "$OUT_DIR/$name.txt" 2> "$OUT_DIR/$name.err"
    code=$?
    line=$(grep -h '^seed' "$OUT_DIR/$name.txt" | cut -d' ' -f3-18)
    if [ "$code" -eq 0 ]; then echo "ok    $name $line"; else echo "FAIL  $name (exit $code) $line"; fi
}
export -f one
{
    echo "faults A=0 A=0 A=0 faults"
    for seed in 0 1 2 3 4 5 6 7; do
        echo "town_$seed OVERLAP=0 STILL=150 TRAM_STILL=150 soak $seed 72000"
        echo "plain_$seed OVERLAP=0 STILL=150 TRAM_STILL=150 plain $seed 72000"
    done
    for place in Po:407:361 Nuova:-480:950 Vittorio:780:700 Statuto:-1180:-590 Palazzo:-188:-464 Madre:1000:900 LargoVE:-1100:650 Valentino:60:1450; do
        IFS=: read -r n x z <<< "$place"
        for seed in 5 7; do echo "${n}_$seed OVERLAP=0.5 STILL=240 TRAM_STILL=150 city $seed 72000 $x $z"; done
    done
    for seed in 1 2 3; do echo "missions_$seed A=0 A=0 A=0 play 1 17 $seed"; done
} | xargs -P "$jobs" -L 1 bash -c 'one "$@"' _ | tee "$out/summary.txt"
echo "$(grep -c '^ok' "$out/summary.txt") ok, $(grep -c '^FAIL' "$out/summary.txt") failed"
! grep -q '^FAIL' "$out/summary.txt"
