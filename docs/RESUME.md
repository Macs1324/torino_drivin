# Resuming after a crash or reboot

1. Read this, then `docs/ARCHITECTURE.md` and `docs/wave2-owners.md`.
2. Source lives in the shared tree and, unpublished, in `build/w2/OWNER/ws` (owners P3, L3, N3, W3, C3, E3). Nothing is committed.
3. Snapshots: `~/.local/state/torinosimulator/backup/DATE/{tree,scratch}`, newest 12, made every 10 minutes by the user timer `torino-backup.timer`. The timer is transient. After a reboot start it again:
   `systemd-run --user --unit=torino-backup --on-active=10min --on-unit-active=10min --property=Nice=15 /run/current-system/sw/bin/bash $PWD/build/guard/backup.sh`
4. If `/tmp/claude-1000/...` is gone, copy `scratch/` from the newest snapshot to the path the scripts expect, or change the path in the workflow script.
5. Wave 3 (workflow `wf_f58b11a0-910`, script `torino-wave-3-wf_f58b11a0-910.js` in the Claude project folder) was cut off on 28 December 2026 at about 01:20 by a GPU fault. No owner had finished. P3 and L3 had published all their source; what N3, W3, C3 and E3 had not published is on the branches `wip/n3`, `wip/w3`, `wip/c3`, `wip/e3`. Each has two commits: the base the owner last merged from, then the owner's own changes. Bring one in with `git cherry-pick wip/n3` (only the last commit) and run `blood check` and `tools/shaders.sh`. The review and the rest of each task are still to do.
6. Paid fal output is in `data/raw/gen`, with costs in `spend.tsv`. Never buy an item twice.

## GPU safety

- 27 December 2026, 19:22 and 19:23: a half-merged R2 build page-faulted in async compute. The driver reset the card and that killed niri. On this machine a GPU fault can take the desktop down.
- `build/ws.sh` puts `build/guard/bin/flock` first in PATH. It refuses GPU work while `build/gpu.hold` exists and creates that file after a GPU fault.
- While the user plays, `build/gpu.hold` exists and a `flock build/gpu.lock sleep infinity` process keeps the lock. To give the GPU back: remove the file and stop that process.
- After merging render code: rebuild `shaders.pak`, check that slot and scope numbers are unique, and run one short frame before anything long.
- 27 December 2026, 22:44: a run of the reference path tracer (`--flags 32`) page-faulted; the desktop survived. Cause unproven; evidence in `build/evidence/fault-2244`. Since then rays with an unsound start or direction are refused in `shaders/light/rays.slang`, the crash text names the buffers next to the fault, and the lock wrapper refuses `--flags 32`. The live game then ran over 45,000 frames without a fault.
- Headless GPU runs go through `build/gpu.sh SCRIPT OUTDIR [args]`.
- 28 December 2026, 01:20: the card faulted a third time, during a run in the hidden sway desktop (`build/nest.sh`), and was reset with VRAM loss. The run was live play, not the reference mode. Cause unknown and not yet looked into; `build/gpu.hold` is in place. Several owners' copies, which may have held half-finished render code, were in use. Until it is explained treat every build after `main` of 00:15 (the frozen one in `build/play`) as suspect.
- The save on closing the window (`Game.closed`) passes `blood check`, but `build/closetest.sh` never saw it work: one run ended without a save for an unknown reason, the next was stopped by the hold.

## On another machine

- Not in git: `data/raw` (7.8 GB; `data/raw/gen` was paid for and cannot be made again for free), `data/cooked` (5 GB; can be cooked again from `data/raw`), `captures`, `build` except its scripts. Copy the first two.
- The helper scripts in `build/` and some notes name the absolute path `/home/macs/Code/torinosimulator`. Keep that path, or replace it.
- `build/devenv.sh` is made by `nix print-dev-env > build/devenv.sh`.
- The renderer needs Vulkan 1.3 with ray queries and mesh shaders. All timings so far are from a Radeon RX 6750 XT.
