#!/usr/bin/env bash
# run.sh OUT_DIR [--hero | --ultra | --cost] [game args]: times the program BIN at the bridge by day and with a low sun, and in the views 04, 15, 17 and 18, with --hero the whole hero
# route too, and prints average, p50, p95, p99 and the slowest frame of every pass. Fails when a scene has p99 over 14 ms, a frame over
# 16 ms without the share of other programs, or a list of the culling that is over full. From the shared folder: BIN=build/torino bash tests/run/speed/run.sh captures/speed
# --ultra: six views at 3440 x 1440 and at 3840 x 2160 nine places on foot and in rooms and the drive over Piazza Vittorio and the bridge as the lamps come on at 3440 x 1440, with the preset Ultra instead; every frame has to fit 60 Hz, so p99 and maximum are 16.6 ms, on foot and on the drive p99 is 14.
# --cost: what a picture really costs. The other runs let the picture shrink until it is fast enough, so a dearer frame shows there as a softer one.
# Here it keeps two thirds of 3440 x 1440 with the preset Ultra, and no scene may have a p50 over its own number in cost.txt. Lower a number when it is won.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
main=${root%/build/w2/*}
out=$(realpath -m "$1"); shift
BIN=$(realpath "${BIN:-$root/build/torino}"); export BIN
hero=0; [ "${1:-}" = --hero ] && { hero=1; shift; }
cd "$main"
rm -f "$out"/*/*.frames.jsonl
mkdir -p "$out"
# Ends the test with 3 when the helper died: then the share of other programs is not known and no number says anything.
stop() { kill $others 2>/dev/null || { echo "not measured: others.py ended before the runs did"; exit 3; }; }
python3 -I "$here/others.py" "$out/others.txt" "$out/" & others=$!
trap 'kill $others 2>/dev/null || true' EXIT
# The last line of a run counts what the lists lost over the whole of it, between the timed scenes too.
rm -f "$out/last.txt"
last() { tail -1 | tee -a "$out/last.txt"; }
whole() { ! grep -v "overflow 0," "$out/last.txt" || { echo "a list was over full, or a run did not end"; return 1; }; }
if [ "${1:-}" = --cost ]; then
  shift
  export RES=3440x1440 SECS=150; fixed="--preset ultra --scale 0.66 --flags 256"
  bash build/gpu.sh "$here/ultra.jsonl" "$out/ultra" $fixed "$@" | last
  bash build/gpu.sh "$here/life.jsonl" "$out/life" $fixed "$@" | last
  bash build/gpu.sh "$here/bridge.jsonl" "$out/drive" $fixed --autopilot tests/routes/bridge_dusk.json "$@" | last
  stop; code=0
  bash build/shared.sh python3 -I "$here/report.py" --most "$here/cost.txt" --passes --others "$out/others.txt" "$out"/*/*.frames.jsonl || code=1
  whole || code=1
  exit $code
fi
if [ "${1:-}" = --ultra ]; then
  shift
  for res in 3440x1440 3840x2160; do RES=$res SECS=150 bash build/gpu.sh "$here/ultra.jsonl" "$out/$res" --preset ultra "$@" | last; done
  # The dearest places on foot: a crowd in rain, the panes of a cafe, the river, the square before the wooded hill, a shop from outside and inside, and the foyer of the Mole.
  RES=3440x1440 SECS=150 bash build/gpu.sh "$here/life.jsonl" "$out/life" --preset ultra "$@" | last
  RES=3440x1440 SECS=150 bash build/gpu.sh "$here/bridge.jsonl" "$out/drive" --preset ultra --autopilot tests/routes/bridge_dusk.json "$@" | last
  stop; code=0
  for res in 3440x1440 3840x2160 life drive; do echo "$res"; bash build/shared.sh python3 -I "$here/report.py" --gate $([[ $res = [ld]* ]] && echo 14 || echo 16.6) 16.6 --passes --others "$out/others.txt" "$out/$res"/*.frames.jsonl || code=1; done
  whole || code=1
  exit $code
fi
SECS=150 bash build/gpu.sh "$here/bridge.jsonl" "$out/bridge" --autopilot tests/routes/bridge.json "$@" | last
SECS=150 bash build/gpu.sh "$here/views.jsonl" "$out/views" "$@" | last
SECS=150 bash build/gpu.sh "$here/bridge.jsonl" "$out/dusk" --autopilot tests/routes/bridge_dusk.json "$@" | last
[ $hero = 1 ] && SECS=420 bash build/gpu.sh "$here/../G/hero.jsonl" "$out/hero" --autopilot tests/routes/hero.json "$@" | last
stop
bash build/shared.sh python3 -I "$here/report.py" --gate 14 16 --passes --others "$out/others.txt" "$out"/*/*.frames.jsonl || code=1
whole || code=1
exit ${code:-0}
