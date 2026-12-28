# TORINO / Sotto i portici

A realistic driving game in the real centre of Torino, written in [Blood](docs/ARCHITECTURE.md) with its own Vulkan renderer.

## Play

    just run

This works from any shell; it enters the Nix dev shell by itself. Without `just`: `bash tools/run.sh`. Only Nix with flakes is needed.

The first run downloads open map data and textures (about 5 GB) and cooks the city, using about 12 GB of disk. Later runs start in seconds. Logs of the first run are in `build/data`.

**Graphics card:** Vulkan 1.3 with mesh shaders and ray query: AMD RX 6000 or newer, NVIDIA RTX 20 or newer, Intel Arc. Tested on an AMD RX 6750 XT and an Intel Arc Pro B60. 8 GB of memory is advised.

**Windows:** `nix develop .#windows` builds `torino.exe`. It has only been tried under Wine, not on real Windows.

## Work on it

| Command | What it does |
|---|---|
| `just data [STEP...]` | brings `data/cooked` up to date; named steps are forced |
| `just shaders` | compiles the shaders |
| `just test game` | runs the tests of one package |
| `just check-paid` | checks that every paid asset is present, unchanged and tracked in git |
| `bash build/gpu.sh SCRIPT OUTDIR` | renders pictures without a window; scripts are in `docs/handoff/scripts` |
| `bash build/nest.sh SCRIPT OUTDIR` | the same in a window on a private desktop |

`build/gpu.hold` appears when the kernel reports a GPU fault, and blocks further runs. Read it before removing it.

More: [architecture](docs/ARCHITECTURE.md), [progress and open points](docs/PROGRESS.md), [history](docs/HANDOFF.md), [paid assets](docs/extras.md).
