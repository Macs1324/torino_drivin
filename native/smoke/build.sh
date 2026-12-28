#!/usr/bin/env bash
# Compiles smoke.slang into build/smoke/*.spv. Run inside the dev shell, from the repository root.
set -euo pipefail
out=build/smoke
mkdir -p "$out"
one() {
    local name=$1; shift
    slangc native/smoke/smoke.slang -target spirv -profile spirv_1_6 -fvk-use-scalar-layout -fvk-use-entrypoint-name -matrix-layout-row-major "$@" -o "$out/$name.spv"
    spirv-val --target-env vulkan1.3 --scalar-block-layout "$out/$name.spv"
}
one sky -entry sky
one trace -entry trace
one tri -entry tri_mesh -entry tri_frag
one bar -entry bar_vert -entry bar_frag
