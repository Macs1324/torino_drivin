# Run inside `nix develop`. Each parallel worker sets its own BLOOD_DB: commands sharing a store cancel each other.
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
    blood test {{ARGS}}

build:
    mkdir -p build
    blood build game.main -o build/torino

run *ARGS: build
    flock build/gpu.lock build/torino {{ARGS}}

shaders:
    bash tools/shaders.sh

# Raw map data to torino.world and shell.bin, then to city.geo. The second half depends on the first.
cook-city:
    python3 -I tools/geo/cook2d.py
    blood build cook.city.main --release -o build/cook-city && build/cook-city
    blood build cook.mesh.main --release -o build/cook-mesh && build/cook-mesh city data/cooked

# The ten fixed viewpoints, to captures/NAME
views NAME:
    mkdir -p captures/{{NAME}}
    flock build/gpu.lock build/torino --headless 2560x1440 --fixed --script tests/views/all.jsonl --out captures/{{NAME}}
