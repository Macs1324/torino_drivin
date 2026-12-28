#!/usr/bin/env bash
# Plays the frozen, tested build in build/play. Holds the GPU lock and parks the test runs that wait for it; they go on afterwards.
r=/home/macs/Code/torinosimulator; cd "$r" || exit 1
source build/devenv.sh >/dev/null 2>&1
[ -e build/gpu.hold ] && { echo "The GPU is on hold after a fault: $(cat build/gpu.hold)"; exit 1; }
parked=()
for p in $(pgrep -x flock); do
  tr '\0' ' ' < /proc/$p/cmdline 2>/dev/null | grep -q '^/run/current-system/sw/bin/flock .*gpu.lock' || continue
  [ -z "$(pgrep -P "$p")" ] && kill -STOP "$p" 2>/dev/null && parked+=("$p")
done
trap 'for p in "${parked[@]}"; do kill -CONT "$p" 2>/dev/null; done' EXIT
trap 'exit 130' INT TERM HUP
echo "Waiting for the running GPU test to end (at most about 3 minutes)..."
exec 9<build/gpu.lock
/run/current-system/sw/bin/flock -w 260 9 || { echo "The GPU did not get free."; exit 1; }
# A run that began under an older lock file ends first.
for _ in $(seq 100); do pgrep -x torino >/dev/null || break; sleep 2; done
echo "Starting."; since=$(date +%s); cd build/play || exit 1
build/torino --data data/cooked --profile "$r/build/play/profile" --out "$r/build/play/out" "$@" 9<&-
code=$?
journalctl -k --no-pager --since "@$since" 2>/dev/null | grep -qE 'amdgpu.*(page fault|ring .* timeout|GPU reset begin)' && echo "a play session faulted the GPU at $(date +%H:%M:%S)" | tee "$r/build/gpu.hold"
exit $code
