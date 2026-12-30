#!/usr/bin/env bash
# run.sh OUT [FROM [TO]]: the whole main story by the keys of a player, one leg after the other. Each leg begins with the save that the one
# before left behind (OUT/profile; OUT/save.N is a copy). BIN and RES as for build/gpu.sh. Ends with the exit code of the leg that failed.
set -u
here=$(dirname "$(realpath "$0")"); root=$(realpath "$here/../../../.."); root=${TORINO_ROOT:-${root%/build/w2/*}}
out=$1; from=${2:-1}; to=${3:-99}; mkdir -p "$out"; out=$(realpath "$out")
if [ "$from" -gt 1 ]; then rm -rf "$out/profile"; cp -r "$out/save.$((from - 1))" "$out/profile"; else rm -rf "$out/profile"; fi
for n in $(seq "$from" "$to"); do
    [ -f "$here/$n.play" ] || break
    mkdir -p "$out/$n"
    python3 -I "$here/../play/make.py" "$here/$n.play" > "$out/$n/script.jsonl" || exit 1
    RES=${RES:-1280x720} SECS=${SECS:-150} bash "$root/build/gpu.sh" "$out/$n/script.jsonl" "$out/$n" --profile "$out/profile" > "$out/$n/log" 2>&1
    rc=$?
    echo "leg $n: exit $rc, $(grep -c '"ok":false' "$out/$n/log") steps not ok"
    grep '"ok":false' "$out/$n/log" | head -5
    [ $rc = 0 ] || exit $rc
    rm -rf "$out/save.$n"; cp -r "$out/profile" "$out/save.$n"
done
echo "the story was played"
