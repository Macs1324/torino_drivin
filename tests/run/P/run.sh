#!/usr/bin/env bash
# Every check of the bridge on this machine. Run inside the dev shell with a BLOOD_DB of your own.
# Usage: tests/run/P/run.sh [--window]   (--window also opens a real window for a few seconds)
set -euo pipefail
ulimit -c 0
cd "$(dirname "$0")/../../.."
out=build/smoke
mkdir -p "$out"
bash native/smoke/build.sh
clang -std=c23 -Wall -Wextra -Werror -fno-strict-aliasing -fsanitize=address,undefined -g -Inative/c \
    tests/run/P/platform_test.c native/c/ts_platform.c -lSDL3 -o "$out/platform_test"
ASAN_OPTIONS=detect_leaks=0 "$out/platform_test"
# A private workspace of two packages: native/smoke is not a member of the real one, and other packages cannot break this.
if [ "${SMOKE_BUILT:-0}" = 0 ]; then
    mkdir -p "$out/ws"
    cp -r --remove-destination gpuabi native "$out/ws/"
    printf 'Workspace {\n    members: ["gpuabi", "native", "native/smoke"]\n}\n' > "$out/ws/workspace.blood"
    (cd "$out/ws" && blood check && blood lint native/native.blood native/smoke/smoke.blood && blood build native.smoke.main -o ../smoke)
fi
gpu() { flock build/gpu.lock timeout 120 "$@"; }
# No display at all: the loader is opened directly.
gpu env -u DISPLAY -u WAYLAND_DISPLAY "$out/smoke" "$out" "$out" headless
"$out/smoke" "$out" "$out" audio 10
rm -f "$out/crash/crash.txt" "$out/crash/stream.bin"
if gpu "$out/smoke" "$out" "$out" trap 2> "$out/trap.log"; then echo "the trap run must fail"; exit 1; fi
grep -q 'Blood trap ended' "$out/crash/crash.txt" && [ "$(head -c 4 "$out/crash/stream.bin")" = TSCR ]
rm -f "$out/crash/crash.txt"
"$out/smoke" "$out" "$out" hang > "$out/hang.log" 2>&1 & pid=$!
for _ in $(seq 100); do grep -q ready "$out/hang.log" && break; sleep 0.1; done
kill -SEGV $pid
if wait $pid; then echo "the killed run must fail"; exit 1; fi
grep -qi 'segmentation\|signal' "$out/crash/crash.txt"
echo "crash files: ok"
# A machine with only a software driver gets a sentence, not a crash.
if env -u DISPLAY -u WAYLAND_DISPLAY VK_LOADER_DRIVERS_SELECT='*lvp*' "$out/smoke" "$out" "$out" plain 2> "$out/nogpu.log"; then echo "llvmpipe was accepted"; exit 1; fi
tail -1 "$out/nogpu.log" | cut -c1-400
if [ "${1:-}" = --window ]; then gpu "$out/smoke" "$out" "$out" window 600; fi
echo "native: all checks passed"
