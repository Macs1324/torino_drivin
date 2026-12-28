#!/usr/bin/env bash
# Build the telemetry tool in build/trace-V and run one scenario: trace.sh NAME CAR [ARGS] > out.csv
# The tool is not a workspace member, so it is built next to copies of the packages it needs.
set -eu
root=$(cd "$(dirname "$0")/../../.." && pwd)
dest="$root/build/trace-V"
source "$root/build/devenv.sh" >/dev/null 2>&1
export BLOOD_DB=$HOME/.cache/torinosimulator/db/V-tool
mkdir -p "$dest"
for p in vehicle world contract; do
    mkdir -p "$dest/$p"
    rsync -a --delete --exclude '*_tests.blood' "$root/$p/" "$dest/$p/"
done
rsync -a --delete "$root/tests/run/V/tool/" "$dest/tool/"
echo 'Workspace { members: ["tool", "vehicle", "world", "contract"] }' > "$dest/workspace.blood"
cd "$dest"
if [ "${1:-}" = build ]; then
    [ -f package.lock ] || blood pkg lock
    exec blood build vehicle_trace.main -o "$dest/trace"
fi
exec "$dest/trace" "$@"
