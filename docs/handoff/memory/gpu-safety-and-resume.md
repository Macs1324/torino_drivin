---
name: gpu-safety-and-resume
description: Our GPU faults crash the user's desktop; the user games alongside the build; how to resume after a crash or reboot
metadata:
  type: project
---

On 2026-12-27 a bad render build faulted the GPU twice and crashed the user's niri session. The user then asked for the session to be crash- and reboot-proof, and said they play games while the work runs.

**Why:** the RX 6750 XT recovers from a fault only by a full reset, which wipes VRAM and kills the compositor.
**How to apply:** no GPU programs while `build/gpu.hold` exists; remove it only when the user says they are done playing or a fault is explained. Run heavy work at low priority. Resume steps are in `docs/RESUME.md` in the repo. The cursor-noise workaround is a temporary niri config (`~/.cache/torinosimulator/niri-no-cursor-plane.kdl`), not in the NixOS config. See [[build-permissions]].

On 2026-12-27 at about 22:25 the user said they were done playing, and the GPU was released. Likely cause of the crash (fits the log, not proven): a shaders.pak older than the program, so constant blocks were read with the wrong layout. The pak now carries a layout stamp, and the lock wrapper `build/guard/bin/flock` refuses stale paks and re-creates the hold after a fault.

At 22:44 the reference path tracer (`--flags 32`) faulted once more (cause unproven, evidence in `build/evidence/fault-2244`); that mode is now refused by the lock wrapper. Run GPU programs only through `build/gpu.sh`.
