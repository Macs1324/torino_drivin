#!/usr/bin/env bash
# Compiles every shader into data/cooked/shaders.pak. Run inside the dev shell. Unchanged entries come from build/shaders.
# Usage: tools/shaders.sh [JOBS]
set -euo pipefail
cd "$(dirname "$0")/.."
exec python3 -I tools/shaders_pack.py "${1:-4}"
