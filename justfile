# `just run` plays, and builds or fetches whatever is missing first. Works in or outside `nix develop`; the other recipes want the dev shell.
# Each parallel worker sets its own BLOOD_DB: commands sharing a store cancel each other.
set shell := ["bash", "-euo", "pipefail", "-c"]

default:
    @just --list

# Regenerate the shared structs from abi/gpu.abi
abi:
    python3 -I abi/gen.py

# Fail if generated structs are stale or laid out differently in Blood, C or SPIR-V
abi-check:
    mkdir -p build
    python3 -I abi/gen.py --check
    python3 -I abi/gen.py --probe > build/abi_probe.slang
    slangc build/abi_probe.slang -target spirv -profile spirv_1_6 -fvk-use-scalar-layout -entry main -stage compute -o build/abi_probe.spv
    spirv-val --target-env vulkan1.3 --scalar-block-layout build/abi_probe.spv
    spirv-dis build/abi_probe.spv | python3 -I abi/gen.py --spirv
    printf '#include "ts_types.h"\n' | clang -std=c23 -Wall -Werror -Inative/c -x c -c - -o /dev/null

test *ARGS:
    blood test --timeout 150 {{ARGS}}

build:
    mkdir -p build
    blood build game.main -o build/torino

run *ARGS:
    bash tools/run.sh {{ARGS}}

# Everything in data/cooked, from open sources and the tracked paid files. Skips what is up to date; name steps to force them.
data *STEPS:
    bash tools/data.sh {{STEPS}}

# Are all paid files present, unchanged and tracked in git?
check-paid:
    bash tools/gen/check.sh

shaders:
    bash tools/shaders.sh

# The city alone, after a change in its rules or meshes
cook-city:
    bash tools/data.sh city2d city geo_city

