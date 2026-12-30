# TORINO / Sotto i portici: architecture

Date: 2026-12-27. This file decides. The reports in `docs/research/` hold the evidence and the detailed numbers.
**Where this file and a report disagree, this file wins.**

Tags: **[ran]** seen in a run or measured today (command output or log exists). **[R]** from a report, see that report for its own
evidence. **[D]** design value, free to tune. **[Sn]** depends on spike n in section 14 and is not yet proven.
No code sample here has been through the Blood compiler. Treat names and fields as binding and syntax as provisional.

## 0. The design in twelve lines

1. Blood owns all game and renderer policy. A small C23 file set (`native/`) makes every Vulkan and SDL3 call and holds no policy.
2. Blood sends C one flat command stream per frame. The stream is plain data, so it is testable without a GPU.
3. **The whole city is resident in VRAM. There is no tile streaming and no texture streaming.** Section 2.1 has the numbers.
4. Minimum GPU: Vulkan 1.3 with mesh shaders and ray query (RDNA2, RTX 20, Arc or newer). No renderer fallback paths; a clear message box instead.
5. Visibility buffer, compute material resolve, probe GI by ray query, screen-space then ray-traced reflections, FSR 3.1.4 to 2560x1440.
6. Far buildings, ray hits and BVH all use one shell mesh with one analytic facade shader. No baked facade atlases.
7. Simulation is a fixed 120 Hz pure function of `(state, TickInput)`. The player car takes 4 substeps (480 Hz).
8. Every discrete controller is a pure `step(state, action)` in a package with no FFI. The game and the model checker call the same function.
9. All offline data goes through one container format. Python and GEOS do 2D polygon work, Blood does everything after that.
10. The agent drives the game with a file-based control channel and scripts, always through the same input path as a player.
11. `contract/` freezes the types between modules. Only the integrator edits it.
12. Every milestone ends in a runnable build plus one command that passes or fails.

## 1. State of the ground

| Fact | Evidence |
|---|---|
| Blood 0.0.25 builds and runs from the flake; edit-to-test about 0.5 s and a small release build about 2 s on hello-sized programs | [ran] by the toolchain spike, `scratchpad/hello-blood/a.log` |
| Blood calls C, C creates a Vulkan 1.4 device with mesh shader and ray query on this GPU | [ran], `hello-blood/vk.log` |
| `pkg/verify` proves a small traffic-light model and catches a planted bug (3 tests, 3.6 s) | [ran], `hello-blood/model.log` |
| Cross-built `.exe` with SDL3 and Vulkan creates a device under Wine on the real GPU, with no Microsoft files | [ran], `winbuild/r2.log`; recipe is `nix/windows.nix` |
| 10 FSR 3.1.4 GLSL passes compile to valid SPIR-V; not executed | [R rendering] |
| Clipped city GeoPackage, DTM, trees, OSM and all 735 assets are downloaded | [R geodata, assets]; they are **only in `/tmp`**, see M0 |
| Free disk is 65 GB (not 84) | [ran] `df` |

`scratchpad` means `/tmp/claude-1000/s/421153787305/scratchpad`. It is temporary. Nothing in a build may read from it.

Constraints that shape the work: nothing global on the machine; the game process stays under 2.5 GB system RAM; no Microsoft licence has been
accepted, so no `xwin`; paid generation (fal, at most USD 30) is run by the coordinator only, and only when CC0 or procedural fails.

## 2. Contradictions between the reports, resolved

### 2.1 Streaming: removed

Rendering wants 128 m tiles streamed at 600 m radius. Geodata says geometry streaming is unnecessary. I measured the city with GEOS on `core.gpkg` [ran]:

| Quantity | Value |
|---|---|
| Street-facing wall length / mean eaves height | 187 km / 18.3 m |
| Street facade area | 3.43 M m2 |
| Windows at 3.2 m bays and 3.5 m storeys, ground floor excluded | about 223,000 |
| Ground polygon boundary vertices, five classes | 570,937 |

So about 450,000 facade module instances (windows with shutters, balconies, cornice and arcade bays) [D estimate]. At 64 bytes that is 29 MB. Shells,
ground, roofs, trees and modules fit the 900 MB geometry row. All selected textures fit about 2.4 GB if small props use 1K and ground uses 4K [D estimate, S7].
**Decision: load everything behind the loading screen.** This deletes tile IO, residency feedback, eviction and pop-in. Cards under 8 GB drop mip 0 of every texture.
If S7 shows more than 7 GB, lower prop resolution first. Do not add streaming.

### 2.2 The rest

| Topic | Reports say | Decision |
|---|---|---|
| Tone map | GT7 (rendering), AgX (feel) | **GT7.** MIT source is downloaded, licence chain is clean, hue of tail lights holds. Feel's grade table stays, applied before the operator; all baked to one 32^3 LUT per look key |
| Motion blur | 180 or 90 degrees | **90**, slider to 0, off for the player's body in chase |
| Exposure | ignore top 2 % or 3 % | Bottom 60 %, top 3 %; EV 2 to 15.5; 0.5 s to bright, 1.3 s to dark |
| Frames in flight | 2 or 1 | **2 slots, at most 1 finished frame queued.** One strict frame cannot reach 60: CPU 5 ms + GPU 12.5 ms = 17.5 ms > 16.6. The next CPU frame overlaps the GPU, and input is sampled as late as pacing allows. Latency target becomes p50 50 ms, p95 65 ms [S9] |
| GPU gates | several | Average <= 12.5, p95 <= 13.5, p99 <= 15.0 ms, no presented interval over 16.7 ms after warm-up |
| Physics rate | 120 Hz x 4, or "240 minimum" | 120 Hz tick, 480 Hz player, 240 Hz pursuing police |
| Body axes | x forward, z up, or engine Y up | World: x east, y up, z south. The vehicle solver keeps its own frame (x forward, y left, z up). One function converts: `body(f,l,u) -> (-l, u, -f)` in a `-Z` forward model. Nobody else touches the solver frame |
| Camera | 5.2 m, FOV 62-74, or 6.9 m, vFOV 40-49 | Feel report, section 4 |
| Steering | exponent 1.6, or blend 0.55 | Feel's curve and rate limits; vehicle's grip-based maximum angle |
| Assist presets | two name sets | Turista = Casual, Sportivo = Sport (default), Pilota = Simulation; values from the vehicle table |
| Reset key | 1.0 or 0.8 s | 0.8 s hold, only under 2 m/s |
| Fonts | Barlow or Saira + Michroma | UI: **Saira** only. Wordmark: Michroma. In-world road signs: Barlow Condensed |
| Facade numbers | assets or torino-look | torino-look kits, palette and shutter odds. Footprint and eaves from city data win over kit heights: scale storeys, never the arcade |
| Tree coordinates | "looks like EPSG:3003", or confirmed | EPSG:3003 to 32632 through GDAL. Confirmed by overlap test [R geodata] |
| Lamp positions | generated or listed by type | Generated by rule; type by street from torino-look section 8; snap to OSM where present |
| Grip multipliers | two tables | One table in section 6.4 |
| Vulkan linkage | link `vulkan`, or load through SDL | `SDL_Vulkan_LoadLibrary`, `VK_NO_PROTOTYPES`, link only SDL3 |
| Windows C sources | prebuilt `ts_native.lib` | **Superseded.** `nix/windows.nix` compiles `c_sources` directly; one `common: Link` serves both systems |
| Vulkan level | 1.3 baseline, shaders checked for 1.4 | API 1.3, SPIR-V 1.6; recheck shaders with `--target-env vulkan1.3` |
| Fallbacks (no mesh shader, no ray query, baked probes) | kept | **Dropped.** They double the test matrix for hardware below the target |
| Transient memory aliasing | wanted | Dropped. All targets together are about 440 MB |
| Facade atlas for far LOD | wanted | Dropped for the analytic shell shader (section 7.4) |
| Radiance cache in GI | wanted from the start | Second step, only if probes alone fail their gate (section 7.5) |
| Vehicle BLAS refit | on crash | Dropped. Dents are too small to matter in reflections |
| Roofs | straight skeleton | Mitred inset rings plus constrained triangulation from GEOS. Tested on one L-shaped roof [ran]; no skeleton code to write |
| Via Roma, Piazza San Carlo | all agree | Pedestrian, no ambient traffic, driving there adds heat |

Also checked today: the city layer of architectural details holds only 123 balconies, so balconies stay rule-generated. Its cover layer holds 1,423 canopies; import them [ran].

## 3. Repository layout and ownership

One agent owns each row and writes only there. Agents work in separate git worktrees with their own Blood store (`BLOOD_DB`), and share `data/` by symlink.

| Owner | Paths | Content |
|---|---|---|
| **I** integrator | `workspace.blood`, `flake.nix`, `nix/`, `justfile`, `contract/`, `abi/`, `gpuabi/`, `game/`, `docs/` | Frozen types, generated ABI, main loop, automation, final merges |
| **P** platform | `native/` | C bridge and its Blood service |
| **W** world | `world/`, `tools/geo/`, `cook/city/` | Map import, TOWR writer and reader, collision and lane queries |
| **K** kits | `cook/mesh/`, `cook/kit/`, `cook/landmark/`, `cook/tree/`, `cook/prop/` | Procedural meshes: facades, arcades, landmarks, trees, lamps, tram |
| **A** assets | `cook/asset/`, `tools/tex/`, `tools/fetch-assets.sh`, `data/manifest/`, `LICENSES/` | GLB, textures, avatars, clips, audio files, fonts, credits |
| **R1** render core | `render/core/`, `render/geom/`, `render/frame.blood`, `shaders/core/`, `shaders/geom/`, `shaders/material/` | Stream, barriers, culling, visibility, resolve, materials, path-traced reference |
| **R2** light | `render/light/`, `shaders/light/` | Shadows, GI, reflections, clustered lights, AO, wetness |
| **R3** atmosphere, post | `render/atmos/`, `render/post/`, `shaders/atmos/`, `shaders/post/` | Sky, clouds, fog, particles, rain, TAAU, FSR, tone map, exposure |
| **V** vehicle | `vehicle/` | Tyres, drivetrain, contacts, damage, assists |
| **T** traffic | `traffic/` | Lanes, signals, trams, pedestrians |
| **M** missions | `rules/` | Police, missions, economy, saves |
| **S** sound | `sound/` | Synthesis, mix, reverb, music |
| **F** front end | `front/`, `render/ui/`, `shaders/ui/` | HUD, menus, map, text, camera rigs, haptics |

Shared-file rules:
- `render/frame.blood` calls every pass function from day one. M0 ships each as an empty stub in its owner's file, so owners fill files and never edit the caller.
- A contract change is a request to I with the exact field and reason. I merges it, regenerates, and tells the users of that type.
- Tests sit beside the code (`foo_tests.blood`). Goldens live in `tests/golden/<owner>/`. Routes and scripts live in `tests/run/<owner>/`.
- **Only one process may use the GPU for timing.** Every recipe that launches the game takes `flock build/gpu.lock`.

Dependencies, strictly downward:

```text
game -> front sound render rules traffic vehicle -> world -> contract -> math
render, sound, game -> native -> gpuabi          cook -> world(format) contract gpuabi image
```

`contract world vehicle traffic rules front` and the DSP in `sound` have `caps: []` or only what they need, no `ffi`, and run in the VM. External packages: `math`,
`image`, `audio` (DSP blocks only) and `verify` (tests only), all `.Blood` at the pinned release. Not used: `pkg/ui`, `pkg/gpu`, VMA.

## 4. The bridge: `native/`

### 4.1 Service

One process has one window and one device, so there is no context handle. Every status is `i32`: 0 ok, 1 skip this frame, 2 resized, 3 device lost, negative = error, text through `last_error`.

```blood
pub shareable extern service Native {
    fn open(title: str, d: OpenDesc, mut caps: DeviceCaps) -> i32 = "ts_open"
    fn close() = "ts_close"
    fn poll(mut ev: [InputEvent]) -> u64 = "ts_poll"                        // main thread only
    fn begin_frame(mut info: FrameInfo) -> i32 = "ts_begin_frame"           // pace, fence, acquire
    fn upload(offset: u64, bytes: [u8]) -> i32 = "ts_upload"                 // current slot, bounds-checked copy
    fn submit(cmds: [GpuCmd], data: [u8]) -> i32 = "ts_submit"               // record, submit, present
    fn buffer_create(slot: u32, d: BufferDesc, mut address: [u64]) -> i32 = "ts_buffer_create"
    fn image_create(slot: u32, d: ImageDesc) -> i32 = "ts_image_create"
    fn accel_create(slot: u32, d: AccelDesc, mut info: AccelInfo) -> i32 = "ts_accel_create"
    fn pipeline_create(slot: u32, d: PipelineDesc, spirv: [u8]) -> i32 = "ts_pipeline_create"  // any worker
    fn destroy(kind: u32, slot: u32) -> i32 = "ts_destroy"                  // immediate; Blood proves safety
    fn readback(slot: u32, offset: u64, mut out: [u8]) -> i32 = "ts_readback"
    fn timings(mut rows: [GpuTiming]) -> u64 = "ts_timings"                 // newest completed frame
    fn memory(mut m: MemoryInfo) = "ts_memory"
    fn now_ns() -> u64 = "ts_now_ns"
    fn audio_open(rate: u32, frames: u32, channels: u32) -> i32 = "ts_audio_open"
    fn audio_wait(max_ms: u32) -> i32 = "ts_audio_wait"                      // blocks its one dedicated job
    fn audio_push(xs: [f32]) -> u64 = "ts_audio_push"                        // returns underruns so far
    fn rumble(pad: u32, low: f32, high: f32, ms: u32) = "ts_rumble"
    fn cursor(mode: u32) = "ts_cursor"
    fn message_box(title: str, text: str) = "ts_message_box"
    fn last_error(mut out: [u8]) -> u64 = "ts_last_error"
}
```

Rules:
- Blood picks every slot number. C keeps fixed tables: 4,096 buffers, 16,384 images, 4,096 acceleration structures, 256 pipelines.
- C copies whatever it keeps. No Blood pointer survives a call.
- No foreign thread enters Blood. The SDL audio callback and Vulkan debug messenger stay in C and use lock-free rings.
- Destroy safety is Blood's job: `retire(slot, last_use_frame)` calls `destroy` when `info.completed_frame >= last_use_frame`. Model 3 checks it. In debug builds C aborts on a violation.
- Allocator in C: 256 MB blocks per memory type with a free list; render targets and anything over 64 MB get dedicated memory.
- Resizable BAR is off on this machine, so static data goes through staging in the upload ring. Ring: 2 slots x 16 MB in play, 2 x 64 MB while loading.
- A crash handler writes the last command stream and last 256 log lines to `crash/`. A Blood trap ends the process without running `defer`.

### 4.2 Records

`abi/gpu.abi` is a small text schema: struct, field, type. `abi/gen.py` writes `gpuabi/types.blood`, `native/c/ts_types.h` and `shaders/shared/types.slang` from it, each with size and offset
assertions. Generated files are committed and `just abi-check` fails when they are stale. Allowed types: `u32 i32 f32 u64` and fixed arrays of `f32`/`u32`. Fields must be naturally aligned with no implicit padding. Slang uses scalar layout. [S2]

```text
GpuCmd       64  op pipeline push_at push_len u32 | a b c d u64 | x y z w u32
InputEvent   32  kind device u32 | code i32 | value f32 | t_ns id u64
FrameInfo    64  frame completed_frame target_present_ns refresh_ns u64 | width height slot flags u32 | last_present_ns last_input_id u64
GpuTiming    24  scope queue u32 | begin_ns end_ns u64          (both queues on one calibrated clock)
GpuBarrier   32  kind slot before after base_mip mips base_layer layers u32
PassTargets  96  color[4] {slot load clear_rgba8 mip} u32 | depth_slot depth_load depth_layer width height flags pad[2] u32
AccelBuild   64  kind slot count flags u32 | vertices indices instances scratch u64 | stride max_vertex pad[2] u32
```

Opcodes. Unused fields must be zero. `data` offsets point into the frame's byte array.

| Op | Fields |
|---|---|
| `BATCH` | x queue (0 graphics, 1 async), y and z = 1 + index of batches to wait for (0 = none). Starts a command buffer |
| `BARRIERS` | a data offset of `[GpuBarrier]`, x count |
| `RASTER_BEGIN` / `RASTER_END` | a data offset of `PassTargets` |
| `VIEWPORT` | x y w h as pixels |
| `DISPATCH` / `DISPATCH_INDIRECT` | x y z / a buffer, b offset |
| `DRAW` | x vertices, y instances (full-screen, UI, particles) |
| `DRAW_MESH_INDIRECT_COUNT` | a args buffer, b offset, c count buffer, d offset, x max draws, y stride |
| `COPY_BUFFER` | a src, b offset, c dst, d offset, x bytes (src 0 = upload ring) |
| `COPY_TO_IMAGE` / `COPY_FROM_IMAGE` | a buffer, b offset, c image, x mip, y layer, z width, w height |
| `FILL` | a buffer, b offset, x bytes, y value |
| `ACCEL_BUILD` | a data offset of `[AccelBuild]`, x count |
| `SCOPE_BEGIN` / `SCOPE_END` | x scope id: writes a timestamp and a debug label |
| `PRESENT` | a image: copy to swapchain, or nothing when headless |

Barrier states are ours, not Vulkan flags: `NONE XFER_SRC XFER_DST SAMPLED_CS SAMPLED_GFX STORAGE_R STORAGE_W STORAGE_RW COLOR DEPTH_RW DEPTH_R INDIRECT ACCEL_BUILD ACCEL_READ HOST_READ PRESENT`.
One table in C maps each to stage, access and layout. Images used by both queues are created with concurrent sharing, so there are no ownership transfers.

Binding: one descriptor set for everything. Binding 0 sampled images, 1 storage images (one per mip, first index chosen in `ImageDesc`), 2 a fixed table of 16 samplers, 3 two TLAS slots. All buffers are reached by address.
Push constants: `{frame: u64, pass: u64}` plus at most 48 bytes.

### 4.3 Manifest

`symbols: ["ts_*"]`, `common: Link { c_sources: [...], include_dirs: ["c"], c_flags: ["-std=c23", "-Wall", "-fno-strict-aliasing"], libs: ["SDL3"] }`, `windows: Link { ld_flags: ["-Wl,/SUBSYSTEM:WINDOWS"] }`.
No `long`, `long double` or `__thread` in the bridge.

## 5. `contract/`: the types between modules

Pure data, all `@derive(Copy)` where possible, positions in metres from world origin. World origin: EPSG:32632 E 396500, N 4991700, H 238.

```blood
/// One tick of input. Also the replay record. 40 bytes.
pub struct TickInput {
    steer: i16, throttle: u16, brake: u16, clutch: u16, look_x: i16, look_y: i16   // full scale = 1.0
    buttons: u32                                                                  // BTN_* bits, held state
    cmd: u32, a: i32, b: i32, c: i32, d: i32                                       // 0 = none; CMD_* world commands, millimetres
    pad: u32
}

pub struct Pose { pos: math.Vec3, rot: math.Quat }                                // model space: -Z forward

pub struct WheelView { pose: Pose, spin: f32, slip: f32, load: f32, travel: f32, surface: u8, depth_mm: u8 }

pub struct VehicleView {
    id: u32, model: u16, paint: u16, pose: Pose, vel: math.Vec3, yaw_rate: f32
    rpm: f32, throttle: f32, torque: f32, gear: i8, lights: u16, wheels: [WheelView; 4], dents: u32, dirt: f32
}

pub struct ActorView { id: u32, model: u16, clip: u16, phase: f32, pose: Pose, vel: math.Vec3, tint: u32 }

pub struct Weather { rain: f32, wet: f32, puddle: f32, cloud: f32, haze_km: f32, fog: f32, wind: math.Vec2, temperature: f32 }
pub struct SkyTime { day_of_year: u16, minute: f32, sun_dir: math.Vec3, moon_dir: math.Vec3 }

/// Everything a viewer may know about one tick. The game keeps the last two and interpolates.
pub struct SimView {
    tick: u32, hash: u64, time: SkyTime, weather: Weather, player: VehicleView
    vehicles: Vec<VehicleView>, trams: Vec<ActorView>, people: Vec<ActorView>
    signals: Vec<u8>                                    // one SIG_* per signal group
    rules: RulesView                                    // heat, phase, mission, objective, money, timers
    events: Vec<SimEvent>                               // this tick only
}
pub struct SimEvent { kind: u32, id: u32, other: u32, tick: u32, pos: math.Vec3, power: f32 }
```

Frame-side types (built by `game` and `front`, consumed by `render` and `sound`):

```blood
pub struct Camera { pose: Pose, vfov: f32, near: f32, focus_m: f32, aperture: f32, shutter: f32, ev_bias: f32, cut: bool }
pub struct DynInstance { mesh: u32, material: u32, seed: u32, flags: u32, now: math.Transform, prev: math.Transform }
pub struct Light { kind: u32, pos: math.Vec3, dir: math.Vec3, lumens: f32, kelvin: f32, range: f32, cone: f32, shadow: u32 }
pub struct RenderScene {
    cam: Camera, prev_cam: Camera, time: SkyTime, weather: Weather, seconds: f64, dt: f32
    instances: Vec<DynInstance>, bones: Vec<math.Mat4>, lights: Vec<Light>, emitters: Vec<Emitter>, trails: Vec<TrailPoint>
    dents: Vec<Dent>, quality: Quality, debug_view: u32, reset_history: bool
}
pub struct UiVertex { x: f32, y: f32, u: f32, v: f32, rgba: u32, image: u32 }       // pixels, display space, after tone map
pub struct UiList { vertices: Vec<UiVertex>, runs: Vec<UiRun> }                    // UiRun: first, count, clip rectangle, mode
pub struct SoundScene { listener: Pose, player: VehicleView, near: Vec<VehicleView>, trams: Vec<ActorView>, space: Acoustics, weather: Weather, events: Vec<SimEvent>, mix: MixState, music: MusicCue }
pub struct Acoustics { width_l: f32, width_r: f32, height: f32, open: f32, covered: bool, column_gate: f32 }
```

Module entry points. These signatures are the parallel-work boundary.

| Module | Function |
|---|---|
| world | `World.load(bytes, osm_bytes) -> World fails`; `ground(w, x, z, y_hint) -> GroundHit { y, normal, surface, flags }`; `walls(w, box, mut out: Vec<WallSeg>)`; `ray(w, from, to) -> Option<f32>`; `sphere_sweep(w, from, to, r) -> f32`; `acoustics(w, pos) -> Acoustics`; `lane_near(w, pos, dir) -> Option<LanePos>`; `route(w, from, to, mut out: Vec<u32>)` |
| vehicle | `step(mut c: Car, p: CarParams, w: world.World, ctl: Controls, grip: f32)` one 120 Hz tick; `assist(input, c, p, preset) -> Controls`; `contacts(mut cars: [Car], w, mut ev)` |
| traffic | `step(mut t: Traffic, w, obstacles: [Obstacle], clock, mut ev)`; `signal_step(s: Signal, a: SignalAct) -> Option<Signal>` |
| rules | `step(mut r: Rules, w, seen: RulesInput, ev: [SimEvent], cmd, mut out: Vec<RulesCmd>)`; `pursuit_step`, `mission_step`, `save_step` pure |
| front | `ui_step(s: UiState, e: UiEvent) -> UiState` pure; `draw(s, view, scene_info, mut out: UiList)`; `camera_step(mut rig, a: SimView, b: SimView, alpha, look, dt, w) -> Camera` |
| render | `Renderer.load(pack) -> Renderer`; `frame(mut r, scene: RenderScene, ui: UiList, info: FrameInfo)`; `capture(mut r, aov: u32)` |
| sound | `run(ch, bank)` on its own job; `ch` carries the newest `SoundScene` |
| game | `tick(mut g: Sim, i: TickInput)` in the fixed order below |

Tick order: apply `cmd` -> clock and weather -> signals -> traffic decisions (gather, then apply by id) -> player assist -> vehicles x substeps -> contacts -> pedestrians -> rules -> hash every 120 ticks -> publish `SimView`.
`GroundHit` comes from the same triangles that are drawn. The simulation never reads wall time, frame rate, camera or audio.

## 6. Data formats and asset pipeline

### 6.1 Container

Every cooked file uses it. Little-endian, sections aligned to 256 bytes.

```text
Header  64 B: magic[4] | version u32 | flags u32 | sections u32 | table_off u64 | content_hash u64 | pad[32]
Section 32 B: kind u32 | elem_size u32 | count u64 | offset u64 | hash u64
```

The reader rejects a wrong magic, version, element size, hash or out-of-range offset. One reader and one writer, both in `contract/pak.blood`, with a round-trip property test.

| File | Magic | Written by | Read by | Content |
|---|---|---|---|---|
| `torino.world` | `TOWR` | cook/city | world | Geodata section 6 tables: tiles, volumes, rings, walls, trees, props, road graph, zones, names, plus collision below. City and regional data only |
| `torino_osm.world` | `TOWR` | cook/city | world | Tram tracks, signal and stop positions, speed and turn tags. ODbL, kept separate, published with its script |
| `city.geo`, `actors.geo` | `TGEO` | cook | render | Meshes, meshlets, instances, cells, materials, static lights, shell geometry, skeletons |
| `anim.pak` | `TANM` | cook/asset | render, game | Clips sampled at 30 Hz, quaternion i16x4, root motion |
| `textures.pak` | `TTEX` | tools/tex, cook/asset | render | BC7 colour (sRGB) and ARM, BC5 normals, BC4 height and masks, all mips, one record per image |
| `sound.pak` | `TSND` | cook/asset | sound | QOA-coded 48 kHz clips, loop points, loudness |
| `front.pak` | `TFNT` | cook/asset | front | SDF glyph atlases, metrics, pair kerning, icons, string tables in Italian and English |
| `shaders.pak` | `TSPV` | `just shaders` | render | SPIR-V by name and pipeline record |

Additions to `TOWR`: `CollVtx (8 B)`: x y z i16 at 1/128 m, surface u8, flags u8. `CollTri (6 B)`: three u16, per tile. `WallSeg (24 B)`: ax az bx bz f32, y0 y1 i16 at 1/128 m, kind u16, id u16. `Cell (16 B)`: first and count into triangle and wall index lists, 8 m grid.
Kerbs are walls with height under 0.2 m and kind `KERB`.

### 6.2 `TGEO` records

```text
Vertex   16 B: pos i16x3 | tangent u16 (angle 15 bits, sign 1) | normal_oct i16x2 | uv f16x2
Mesh     48 B: origin f32x3 | scale f32 | first_meshlet[4] u32 | meshlet_count[4] u16 | lod_error[2] f32 (LOD1, LOD2; LOD3 = 4x LOD2)
Meshlet  32 B: vertex_off u32 | tri_off u32 | verts u8 | tris u8 | material u16 | centre i16x3 | radius u16 | cone i8x4 | mesh u32 | pad u32
Instance 64 B: transform f32x12 (rows) | mesh u32 | tint_rgba8 u32 | seed u32 | flags u32
Cell     32 B: centre f32x3 | radius f32 | first_instance u32 | count u32 | flags u32 | pad u32      (64 instances per cell)
Material 64 B: albedo normal arm height u32 | tint f32x4 | uv_scale f32 | porosity f32 | puddle f32 | model u32 | params f32x4
Shell    16 B: vertex as above, plus per-triangle u32 (kit 6 bits, storey count 5, bay count 9, state 12) in a side array
```

Triangle indices are three `u8` packed in a `u32`. Meshlets hold at most 64 vertices and 64 triangles. Tile meshes use `scale = 1/128` with the tile centre as origin, so neighbours decode identically.
Meshes are built by the cook with meshoptimizer's C interface (`libmeshoptimizer.so` exists in nixpkgs 1.3 [ran]; linking it from Blood is S5).

### 6.3 Stages

```text
data/raw (pinned by sha256)
  -> tools/geo/cook2d.py   GDAL + GEOS: clip, snap to 1/128 m, constrained triangulation, roof inset rings, CSV/binary
  -> cook city             terrain, kerbs, collision, lane graph, facade grammar -> torino*.world, instances
  -> cook mesh             kits, landmarks, trees, props -> LODs, meshlets -> city.geo
  -> cook asset            GLB, avatars, clips, fonts, sound -> actors.geo, anim, sound, front
  -> tools/tex/bake.sh     ktx create --encode uastc, ktx transcode --target bc7|bc5|bc4 -> textures.pak
data/cooked (git-ignored, about 3 to 4 GB)
```

- Each stage writes `stage.json` with input and output hashes; unchanged inputs skip the stage. `just cook` runs all; `just cook-city` and others run one.
- Python is limited to file conversion and polygon operations. Anything with rules or tests is Blood.
- Texture transcode targets exist in the pinned ktx-tools [ran, help text]. BC quality and time are S6. Run at most 4 encoders at once because of RAM.
- Avatars: `assimp` FBX to GLB, then the cook bakes helper nodes away. Tested on one avatar and one clip [R assets].
- Cook fails the build on: NaN, open ground edges, a lane point off a vehicle polygon, a tree or lamp in a lane or building, disconnected drivable graph, a tile over its triangle budget, a file without a licence row.
- New flake packages: `gdal`, `assimp`, `meshoptimizer`, `ffmpeg-headless`, `python fonttools`. Reason: each performs one conversion no current tool does.

Content decisions: facade kits A, B, C, D1, D2, E, F, G, H from torino-look section 12; landmarks from geodata section 7; Mole, Gran Madre, Palazzo Madama, twin churches and Porta Nuova are parametric scripts. The 2023 orthophoto and Commons photos are private references and never ship.

Cars. The physics table and the meshes come from different reports; this joins them. In-game names are ours, CC BY credits name the originals.

| In-game | Physics set | Mesh |
|---|---|---|
| Pulce S (start) | Pulce S | `97b15b06` |
| Monviso GT | Monviso GT | Khronos CarConcept, logos removed |
| Sangone 8 | Sangone 8 | `3ab97705`, grille and lamps reshaped |
| Stura e-Quadro | Stura e-Quadro | `bf29aca0` (wheels must be split) |
| Police | Stura e-Quadro | `61766c1e`, fictional livery |

Wheelbase, track and wheel radius are read from the scaled mesh for rendering **and** physics; golden tests keep the report's table values.

### 6.4 Surface table [D]

| Surface | Grip dry | Grip wet | | Surface | Grip dry | Grip wet |
|---|---|---|---|---|---|---|
| Asphalt | 1.00 | 0.70 | | Tram rail | 0.55 | 0.25 |
| Stone slab | 0.85 | 0.50 | | Painted line | 0.90 | 0.50 |
| Porphyry sett, cobble | 0.82 | 0.48 | | Gravel | 0.60 | 0.55 |
| Polished marble | 0.75 | 0.35 | | Grass / soil | 0.45 | 0.35 |

Leaves multiply by 0.7. The same `surface` byte selects grip, tyre sound, haptics, particles, porosity and puddles.

## 7. Renderer

### 7.1 Recording model

An immediate-mode graph, because stored closures in Blood cannot capture:

```blood
g.batch(.Graphics, wait: [])
g.pass("resolve", SCOPE_RESOLVE)
g.use(vis, .SAMPLED_CS); g.use(gb0, .STORAGE_W)      // emits the needed barrier from tracked state
g.dispatch(PIPE_RESOLVE, params, x, y, 1)
```

`use` compares with the last state of that resource and appends one barrier group per pass. There is no culling, reordering or aliasing.
`check_stream(cmds, data) -> Vec<Hazard>` is a separate, simple hazard oracle written without looking at the graph. It runs in tests over **every** combination of pass toggles and both queue modes.

### 7.2 Frame graph and budget

The order of the passes is in `render/record.blood`, who waits for whom across the two queues in `render/core/plan.blood`, which a model checks. Measured on an Intel Arc Pro B60 with the preset Ultra at 0.66 of 3440 x 1440 (2270 x 950, 2.16 million pixels), all on one queue (`--no-async`), quietest quarter of the pictures, milliseconds. Rain: view 09, a car close by. Dusk: Piazza Vittorio towards the river, crowd, lamps burning.

| Batch | Scope | Work | Rain | Dusk |
|---|---|---|---:|---:|
| 1, async | sky | tables of the air a part a picture, clouds, mirrored sky | 0.89 | 0.57 |
| 1 | rays | top level of the ray scene, built anew from some thousand rows | 0.82 | 0.88 |
| 1 | cover | lamps by cells of 8 m, what rain meets first | 0.15 | 0.12 |
| 1 | probes | rays of the probes that are due | 0.35 | 0.32 |
| 2, graphics | cull1, truth, load | cells, instances, meshlets of all views | 0.30 | 0.31 |
| 2 | vis1 | visibility buffer of what was seen before | 0.47 | 1.36 |
| 2 | cull2, vis2, pyramid | what came into view, depth pyramid | 0.15 | 0.11 |
| 3, graphics | shadows | cascades: near ones in place, far ones in parts, movers every picture | 0.54 | 0.50 |
| 4, async, waits for 2 | sort, resolve | tiles by material, then what each pixel is made of | 1.40 | 2.07 |
| 5, graphics, waits for 4 and 1 | gi | bounce rays, mirror rays and AO side by side, half size | 1.41 | 1.09 |
| 5 | gi_clean, mirror_clean | history and five rounds of the filter, mirrors at full size | 1.42 | 1.29 |
| 5 | fog, shade | froxels, all light | 2.22 | 1.67 |
| 5 | horizon, glass, particles | what lies over the lit picture | 0.46 | 0.20 |
| 5 | taa | upscale to the size of the screen | 0.99 | 0.99 |
| 5 | blur, bloom, exposure, final | motion, glow, metering, tone | 1.01 | 1.00 |
| | **Sum** | | **12.6** | **12.5** |

With two queues the same pictures take 12.2 and 11.7 ms: the cores are busy nearly all the time already, so work moved between queues wins little. A pass on the async queue runs beside another and its own time grows by that: **`sky` or `cover` of a run with async says nothing about their cost.** Compare single passes with `--no-async`.

What a picture costs grows as 4.8 ms + 12.7 ms x scale² by day at the bridge. From the minute the street lamps burn, `shade`, `fog` and `gi` cost up to 1.5 ms more, though the sky is still bright: every pixel under an arcade or in a square stands in the reach of several lamps. `vis1` goes with the crowd and the trees across the river.

Tried on this card in December 2026, measured in pairs, and left out:

| Idea | What came of it |
|---|---|
| lamps of a tile read once into group memory for its 64 pixels | shade +0.5 ms |
| neighbourhood of the upscaler in group memory | taa +0.07 ms |
| triangles without a pixel, and backs, thrown out by the mesh program | vis1 +0.25 to +0.85 ms |
| a lamp's greatest possible light tested before its beam | shade +0.1 ms |
| ray scene built for fast building; things in it to 60 m, not 230 m | none; -0.1 ms |
| clouds after the ray scene, materials on the graphics queue | -0.2 ms in the rain, +0.1 ms elsewhere |
| crowns to 3.1 pixels of error | -0.25 ms, but trees across the river show gaps |
| people and cars to 1.5 pixels of error | -0.05 ms |
| probes beside the materials, the sky's parts for the eye alone beside the bounce rays | rooms -0.02 to -0.15 ms, outdoors 0 to +0.4 ms |
| `mirror_clean` beside the first round of `gi_clean`, `exposure` beside `bloom` | -0.02 to -0.05 ms, within the noise |
| froxels behind the depth pyramid renewed one in eight | none: all of `fog` is 0.2 ms |
| colours of the upscaler in 16 bits | taa +0.82 ms |
| nine depths of the upscaler by four gathers | taa +0.18 ms |
| no ray over the river for a high moon | none |
| every compute shader 16 threads wide, or every one 32 | +0.8 to +1.3 ms, +0.9 to +1.4 ms: the large ones spill at 32. Single passes gain, see below |
| `taa` 32 wide, also re-ordered so that nothing spills | taa +0.02 to +0.09 ms: it waits for its textures |
| `rays`, `cover`, `expose`, `bounce`, walls of `resolve`, `shade` 32 wide | 0 to +0.02 ms |
| lamps of a pixel cell by cell for a whole group (`WaveReadLaneFirst`) | shade +0.02 to +0.09 ms |
| places and ranges of the lamps within the grid of cells | shade +0.05 to +0.07 ms |
| lamps passed over four by four before the loop, also one loop for all lamps of a group | shade -0.2 ms in one street of 16 to 32 lamps, +0.1 to +0.2 ms at dusk on the square |

What helped in the same wave: a headlamp counts only in the cells it can light (`lamp_grid`; `shade` -0.1 to -0.3 ms, and the one lamp whose shadow a pixel asks for is chosen from fewer that give nothing, which had the square in the rain one level of 255 too bright); what nine neighbours tell is worked out once a pixel of the small picture and not of the large one (`taa_near`, read by `taa` and `final`); the widest blur once a tile (`blur_wide`); no shadow asked for a moon or sun that stays under one step of the screen (-0.15 to -0.2 ms at dusk and under rain clouds). `//# pipe NAME compute=X subgroup=32` in a shader sets its width; measure each one, with `--no-async`, where a pass repeats to 0.01 ms.

Group memory with its barriers is dear on this card. Look at the picture and at `tests/run/speed/run.sh OUT --cost` before believing in a gain.

Notes:
- `--no-async` puts all batches on one queue. The image must match within the noise tolerance.
- Dynamic scale: target 10.9 ms, drop at once. The floor is the setting, but a large screen may go down to 2.15 million pixels (`least_share`), 0.66 at 3440 x 1440. Below that it goes only when other programs hold the card (`yielding_share`). A new size starts near the floor and grows.
- `taa_turned` answers once for 3 x 3 pixels whether the light turned; it borrows the raw AO image, which nobody reads after the lighting.
- Gather, mirror and AO share no images they write, so they run side by side without barriers and are timed together as `gi`.
- The list `late things` has room for all that stands (`MAX_LATE`): from within a tram or behind a wall everything in view may be hidden at once.

CPU per frame: input 0.1, simulation 2.0, view and scene 1.0, UI 0.3, stream 0.7, copy 0.4, C replay 0.5 = **5.0 ms**; gate p99 8 ms. Main thread plus fork-join bursts, at most 10 parallel regions. No separate render thread.

If over budget, dynamic scale comes first. Never cut exposure, shadows under cars or GI entirely.

### 7.3 Geometry and materials

- Two-phase occlusion as in the rendering report. Cells of 64 instances are culled first, then instances, then meshlets. Visible meshlets append to a buffer, drawn as split 2D mesh dispatches (65,535 groups per dimension limit).
- LOD by projected error under 1 pixel, dithered over 0.25 s. Facade modules disappear into the shell at about 250 m; arch openings are real geometry in the shell at every distance.
- `Vis` R32: 26-bit visible meshlet, 6-bit triangle. Material models: standard, car paint, window interior, foliage. Four compute pipelines, tile-classified.
- One Slang function, `eval_material(hit) -> Surface`, serves the resolve pass and the path-traced reference. Real-time ray hits use the cheaper `eval_shell`.
- Every vertex change (skinning, dents, wind) is one shared function used by mesh shader and resolve, or the barycentrics break.
- Ground: 3-scale breakup, four 4K sets, world-projected; lane paint, manholes and grime are decals in the resolve pass.

### 7.4 The shell

Per 128 m tile: ground, roof, walls, arcade floors, back walls and vaults, about 3 M triangles in total [D, S7]. Wall triangles carry kit, storey and bay counts. `eval_shell(uv, kit, seed)` draws windows, shutters, cornices and lit rooms analytically from the same `FacadeKit` buffer and
the same hash as the modules, so near and far agree on which window is lit and which shutter is closed. Uses: raster beyond 250 m, cascade 4, all ray queries (one static BLAS per tile, 525 at most), probes and the far shadow map. Horizon mountains and hills are one extra ring mesh.

### 7.5 Light

- **Sun:** four 2048^2 D16 cascades at 12, 40, 130, 450 m with cached static layers, a 1024^2 far map, contact shadows, one 512^2 cloud shadow.
- **GI step 1 (M4):** 16^3 probes x 6 cascades from 2 m spacing, 1,024 probes per frame, 64 rays each. A hit is shaded by `eval_shell` with one shadow ray plus last frame's probes. Half-resolution gather, one short ray per pixel, SH2, temporal cap 32 frames.
- **GI step 2, only if needed:** hashed radiance cache. Trigger: the closed-room or arcade test leaks more than 2 % of outside radiance, or viewpoint 1 scores under 3/5 for indirect light.
- **Lights:** world-space cascaded grid, 1,024 lights, 24 per cell. Static lamps bake shadows into a 4096^2 atlas, 4 refreshes per frame. Lanterns 3000 K, lumens from torino-look section 8.
- **Lamps have shape:** what hangs over a street or square and gives over 4000 lm is `LIGHT_STREET`: most of its light goes down in a pool, a fifth of an even lamp's to the side and up (`street_optic` in shaders/light/light.slang, the same total). Lanterns of arcades shine every way.
- **Light a film lends by night:** `film_light` in shaders/light/shade.slang gives people near the camera a soft warm light from beside the lens, measured against the exposure, so a face in a talk (`Camera.fill` 1) never falls under its floor; the hero gets less, the crowd a trace, by day nobody any.
- **Clouds after sunset** follow the sky behind them (never over 1.1 times it, `tests/run/sky/run.sh`), with brighter sides towards the afterglow and softer rims. The debug view `clouds` shows how much a cloud hides.
- **Reflections:** roughness under 0.35 only; march the depth pyramid, then one ray; the player's car skips the march.
- **Wetness:** `weather.wet` and `puddle` drive roads, facades and cars. Arcades stay dry through a 1 m top-down cover map, which the rain particles and tyre sound also use.

### 7.6 Atmosphere, image, upscale

Hillaire LUTs, quarter-resolution clouds from a 2D weather map plus 3D noise, 160x90x64 fog. Sun azimuth in grid space is true azimuth + 0.93 degrees.
TAAU ships first and stays selectable. FSR host logic is ported to Blood as one fixed permutation (HDR, reversed depth, render-size motion, sharpening). Adopt FSR as default only if it beats TAAU on the 64-sample reference for viewpoints 2, 4 and 6 and costs at most 1.4 ms.
Order after upscale: exposure, motion blur, bloom, tone map with look LUT, grain, dither, UI. Depth of field only in photo mode, garage and intros.

### 7.7 Memory plan

| VRAM | MB |
|---|---:|
| Textures, all resident | 2,400 |
| Meshes, meshlets, instances | 900 |
| BLAS, TLAS, scratch | 420 |
| Render and output targets, histories, no aliasing | 440 |
| FSR | 106 |
| Shadow maps | 115 |
| Probes, grid, fog, sky, LUTs | 170 |
| Rings and readback | 200 |
| Reserve | 500 |
| **Total** | **5,251** (hard cap 8,000) |

System RAM: map 60, sound bank 200, simulation 100, staging 160, code and driver 600, reserve; cap 2,500 MB. No CPU copy of meshes or textures after upload.

## 8. Game modules

**Vehicle.** Equations, constants and golden figures: vehicle report sections 3 to 6. Three open items the owner must close: per-axle TCS targets on the e-Quadro, kerb contact, and wall sliding. Kerbs are the highest risk [S8].

**Traffic.** 60 near and 150 far cars, IDM and MOBIL, decisions at 10 Hz in SoA arrays. At most 6 traffic cars become rigid bodies on contact. Trams 13 and 15 on Via Po, invented headways and operator marks. Pedestrians always dodge and cannot be hit.

**Rules.** Heat 0-5, search on last-known position, three police roles, ZTL camera fines, 12 story missions plus taxi, delivery and time trials, as data in `rules/missions.blood`. Economy: money buys the three other cars and paints.

**Saves.** Three slots, JSON. Write `slot.tmp`, flush, rename over `slot.json`, keep `slot.bak`. Save on mission end, purchase, pause and every 120 s.

**Front.** 17 screens, HUD, settings and accessibility floor from the feel report sections 7 to 9. `ui_step` is pure; drawing reads state. Text in Italian and English from one table, with a lint that both exist. Camera rigs live here because feel owns them.

**Sound.** One long-lived job: wait for ring space, take the newest `SoundScene`, mix 256 frames. Target 2 to 3 blocks of latency [S4]. Player engine, tyres, impacts and siren are synthesised; ambience, doors, trams and music are recordings. Portico reverb from `Acoustics`. Nobody has listened to any downloaded audio yet, so automated checks (loudness, peaks, clicks) are not proof of quality.

**World clock.** One day lasts 48 real minutes [D]. Default start: 17 October 2026, 16:40, clear.

Not in version 1: wheel and force feedback, DualSense triggers, HDR10, frame generation, stochastic lights, cockpit view, languages beyond Italian and English. Cockpit view returns only if two hero interiors score 80.

## 9. Automation

### 9.1 Command line

```text
torino [--data DIR] [--profile DIR] [--window WxH | --headless WxH] [--preset low|medium|high|ultra]
       [--script FILE] [--control DIR] [--replay FILE] [--record FILE] [--autopilot ROUTE.json]
       [--fixed] [--frames N] [--seed N] [--out DIR] [--mute] [--no-async] [--validate]
```

`--fixed`: each rendered frame advances exactly 2 ticks and all time comes from the tick count. Runs are repeatable and independent of machine speed. Without it, time is real; use that for timing.
`--headless` renders the same frame with no window or swapchain [S3]. `--mute` renders sound to `out/mix.wav`.
Exit codes: 0 pass, 2 an assertion failed, 3 GPU not supported, 4 data missing or corrupt, 101 Blood trap.

### 9.2 Commands

A script is a file of JSON lines. The live channel is the same language: the game reads new lines appended to `DIR/in.jsonl` every frame and appends one reply per command to `DIR/out.jsonl`. No sockets, same on Windows, and usable with `echo` and `tail`.

```json
{"id":1,"at":{"tick":240},"do":"axis","throttle":0.8,"steer":-0.2,"hold_ticks":180}
{"id":2,"do":"key","key":"Escape"}
{"id":3,"after":2,"wait_frames":8,"do":"shot","name":"pause","aov":["final","depth","normal"]}
```

| `do` | Fields | Effect |
|---|---|---|
| `key`, `pad`, `mouse`, `text` | key or button, `hold_ticks` | Injected as `InputEvent` at the same point as real devices |
| `axis` | steer, throttle, brake, look | Same, analogue |
| `world` | any of teleport `[x,z,heading]`, minute, day, weather preset, car, traffic density, mission | Becomes `TickInput.cmd`, so replays contain it |
| `camera` | sidecar file or fields | Fixed camera until `camera: null` |
| `shot` | name, aov list, `warmup` (default 64) | PNG plus sidecar |
| `burst` | name, frames | Consecutive frames for stability checks |
| `reference` | name, samples | Path-traced image of the same view |
| `perf` | `start`, or `stop` with name | JSON files, section 9.4 |
| `flags` | `set`: the switches of `--flags` | From the next picture on, to compare two ways of drawing in one run |
| `view` | debug view name | Visibility ID, LOD, normals, roughness, motion, cascades, probes, ray distance, reactive mask, history age |
| `dump` | name | Full state JSON |
| `assert` | path, op, value | For example `player.speed_kmh > 80`; failure sets exit code 2 |
| `wait` | ticks, frames, or condition with timeout | Orders later lines |
| `quit` | | Clean exit |

Reply: `{"id":3,"ok":true,"frame":812,"tick":1624,"file":"out/pause.png"}` or `{"id":3,"ok":false,"error":"..."}`.

### 9.3 Replay and capture

- `.trep`: container with header (seed, build hash, data hash, start save), run-length coded `[TickInput]`, and a state hash every 120 ticks. Playback stops at the first differing hash and dumps both states.
- Guarantee: same binary, same data, same hash. Linux against Windows is measured in M7, not promised.
- `--autopilot` follows a route with a small steering controller and emits normal `TickInput`. Perf routes use it, so tuning the car does not invalidate them.
- Sidecar `name.json`: `{view, camera:{pos,rot,vfov,ev_bias,focus,aperture}, car, pose, minute, day, weather, seed, build, preset, size}`. Photo mode writes the same file. The ten canonical viewpoints are `tests/views/01..10.json`.
- Captures are 2560x1440 `final`, PNG through `pkg/image`, plus requested buffers.

### 9.4 Timing output

`perf stop` writes `name.frames.jsonl` and `name.summary.json`:

```json
{"frame":812,"tick":1624,"gpu_ms":11.9,"cpu_ms":4.7,"interval_ms":16.67,"latency_ms":44.1,"scale":1.0,
 "gpu":{"vis1":0.78,"resolve":1.44},"cpu":{"sim":1.6,"scene":0.8},"draws":41,"tris":2310000,"vram_mb":5120,"missed":0}
```

```json
{"build":"...","route":"hero_day_wet","gpu":"RADV NAVI22","frames":18000,"gpu_ms":{"avg":0,"p50":0,"p95":0,"p99":0,"max":0},
 "cpu_ms":{},"interval_ms":{},"latency_ms":{},"passes":{"vis1":{"avg":0,"p99":0,"budget":0.8}},"missed_presents":0,
 "pipelines_created":0,"ram_mb":0,"vram_mb":0,"audio_underruns":0,"gate":"pass","failed":[]}
```

Gate thresholds live in `tests/gates.json`. A pass more than 20 % over its row fails.

The fixed speed scenes are the bridge stretch and the views 04, 15, 17 and 18: `BIN=build/torino bash tests/run/speed/run.sh OUT [--hero | --ultra]` prints a table per scene and pass and fails at a p99 over 14 ms, a frame over 16 ms, or a full culling list. `overflow` counts the lists over full; `meshlets` lists those drawn for the camera, the five cascades and the part of a far cascade in the making; the program's last line names the fullest list.

After a jump the last picture stays for twelve frames: five draw the clouds and shadows, one the light of the sky, four the probes, two the finished picture. `Renderer.holding` says so.

### 9.5 Recipes

`just build`, `just run`, `just test`, `just models`, `just cook`, `just shaders`, `just shot VIEW [LOOK]`, `just perf ROUTE`, `just compare NAME` (against golden, prints image error and a side-by-side file),
`just sheet` (contact sheet of all views), `just measure NAME` (helpers from feel section 12.4), `just win` (cross-build), `just win-smoke` (Wine), `just gate MILESTONE`.

## 10. Tests

| Layer | Where | What |
|---|---|---|
| Unit and property | VM, every package | Container round trip, tyre friction bound, mirror symmetry, no free energy, lane graph validity, text layout, IDM no overlap |
| Models | VM, section 11 | Controllers |
| Physics golden | native | Vehicle report section 6 figures within 3 %, 240 against 960 Hz convergence, 60 s hash equality, 200 fuzz runs finite |
| Stream | VM | Hazard oracle over all toggle combinations; barrier states legal; no slot used after retire |
| Image | GPU, headless, `--fixed` | White furnace, grey card, culling on equals off, cached shadows equal uncached, closed room black, async on equals off, goldens with tolerance |
| Route | GPU, windowed | Perf gates on three routes; 30-minute soak with no trap, no growth over 50 MB, no traffic car stationary over 90 s |
| Front end | headless | Script visits all 17 screens in both languages at 100 and 200 % text; clipped-text check |
| Audio | `--mute` to WAV | -24 +/-2 LUFS, peak <= -1 dBTP, no underrun, no click over 6 dB in 2 ms |
| Windows | Wine | Start, load, drive a 60 s script, exit 0. Says nothing about speed on Windows |
| Quality | agent review | Feel section 12: eight gates, then 100 points with a pixel region for every deduction |

No image test demands exact equality once temporal passes run, except the culling and shadow-cache comparisons, which disable them.

## 11. Model checking

Each model wraps the shipped `step` function. Every one needs: `try_explore(...).verdict.assert_proved()`, `conform` against the shipped code when the model has its own transition logic, and a mutation gate with `assert_all_break`. `Bounded` counts as failure. Cap 250,000 states per model.
State structs use small integers and `@derive(Copy, Eq, Hash)`.

| # | Controller, file | Safety | Progress | Mutants that must be caught | Owner |
|---|---|---|---|---|---|
| 1 | Junction signal, `traffic/signal.blood`: road stages, pedestrian stage, tram request | No conflicting greens; clearance kept; yellow never skipped; minimum green | Every stage served under constant tram requests | drop clearance; tram twice in a row; skip yellow; short green | T |
| 2 | Gearbox, `vehicle/gearbox.blood`, speed may change in any phase | No engaged over-rev; no reverse while moving forward | Neutral at rest reachable | drop the **synchronise** guard; reverse guard; double engage | V |
| 3 | Frame life cycle, `render/core/frames.blood`: 2 slots, 3 images, resize, lost, semaphores, retire | No reset or destroy while the GPU uses it; semaphore reused only after its wait | Idle and freed reachable | free at submit; reuse semaphore; recreate in flight | R1 |
| 4 | Batch graph, `render/core/graph.blood`, async on and off | No read before its writer signals | No deadlock | drop a wait; swap wait order | R1 |
| 5 | Boot loader, `render/core/loader.blood`: ring space, fences, failure, cancel | Ring never overwritten while pending; staging budget kept | Ready or reported failure | early reuse; leak on cancel | R1 |
| 6 | Pursuit, `rules/pursuit.blood` | Heat positive if and only if wanted; never busted unseen; unit cap | Clear reachable | busted while unseen; heat kept after clear | M |
| 7 | Mission, `rules/mission.blood`, with pause, retry, quit | Reward exactly once if won; no timer while paused | Free roam reachable | pay on retry; timer in pause | M |
| 8 | Save writer, `rules/save.blood`, crash after any step | A complete old or new save always exists | Write finishes | rename before flush; delete backup first | M |
| 9 | UI flow, `front/flow.blood`: 17 screens, modals, device lost | Back goes one level; simulation frozen in menus; one writer; focus valid | Every screen has an exit | lose return target; tick in pause | F |
| 10 | Tram and road at a junction block, `traffic/block.blood` | Never both in the block | Both pass eventually | release early | T |

Liveness uses `spec.liveness` with stated fairness, not mere reachability. Models use shortened timers with timers as parameters; the shipped values get a property test. Each model prints its Mermaid chart to `docs/models/`.
The Python prototypes bound sizes: models 1, 2, 6 and 7 had 17 to 517 states, the simpler frame model 3,468 [R vehicle].

## 12. Milestones

Each ends with `just gate Mn` returning 0 on this machine. The build stays runnable on `main` between milestones. Reviews by eye follow the rubric and are recorded in `docs/reviews/`.

| M | Runnable result | `just gate Mn` checks |
|---|---|---|
| **M0 Foundation** | Window and headless mode show a lit test scene through the command stream. All stubs exist. Raw data copied out of `/tmp` into `data/raw` and hash-checked | Script takes a shot; headless and windowed frames equal; validation layers silent; perf JSON valid; models 3 and 4 proved; spikes S1 to S7 answered in `docs/spikes.md`; Windows build starts under Wine |
| **M1 Grey city** | Drive Pulce S over the real map: shells, ground, sun, chase camera, speed readout, engine tone, collisions | Autopilot finishes Piazza Castello, Via Po, Piazza Vittorio, bridge; replay hash equal twice; physics goldens pass; model 2 proved; GPU avg <= 6 ms; no lane point off road; Piazza Vittorio falls 7.2 m +/-0.5 |
| **M2 Hero route** | Same route with materials, kits A and B, arcades, slabs, rails, cascades, sky, day cycle, TAAU, exposure, GT7, hero car paint | Furnace and grey tests; culling equality; views 4 and 5 at noon >= 60 points with no rejected gate; GPU avg <= 9 ms |
| **M3 Living city** | Traffic, signals, trams, wires, trees, lamps and headlights, title, pause and settings, first sound mix | Models 1, 9, 10 proved; 10-minute headless traffic run with no overlap; night view 4 lamps do not pop; screens script passes; hero route day and night GPU avg <= 11 ms |
| **M4 Light and weather** | GI, reflections, wetness, puddles, clouds, fog, rain, async compute | Closed room and arcade leak tests; async equality; blue-hour rain view 4 >= 70; day-wet and night-wet pass the full GPU gate |
| **M5 Whole city** | All kits, landmarks, pedestrians, props, horizon, all cars, FSR decision | Ten views at five looks >= 70 average, none under 60; load <= 12 s cold; VRAM <= 7 GB, RAM <= 2.5 GB; three perf routes pass |
| **M6 Complete game** | Police, 12 missions, garage, map, photo mode, saves, results, music, portico reverb, haptics, accessibility, both languages, credits | Models 6, 7, 8 proved; scripts finish every mission by autopilot or forced objectives; audio gates; all 17 screens at 200 % text |
| **M7 Release** | Linux and Windows folders with licences | Ten views >= 80, hero views >= 88, each category >= 60 %; 30-minute soak; no missed present after warm-up in three routes; Windows script exits 0 under Wine; every shipped file has a licence row |

Order inside a milestone: contract change, stubs, parallel work, merge, gate. What can run in parallel:

| M | Parallel owners |
|---|---|
| M0 | I (contract, ABI, game loop), P (bridge), R1 (stream, models), W (geo spike), A (copy, textures spike), K (mesh builder) |
| M1 | W, V, R1, F (camera, text), S (engine), T (lane graph) |
| M2 | K, A, R1 (resolve), R2 (shadows), R3 (sky, TAAU, tone map), V (kerbs, assists) |
| M3 | T, R2 (lights), K (trees, tram, lamps), F, S, M (pursuit and mission steps, untuned) |
| M4 | R2, R3, R1 (reference path tracer, async), S (surface sounds), K (kits C, D) |
| M5 | K, A, T (pedestrians), R3 (FSR), I (loading, memory) |
| M6 | M, F, S, V (damage), W (audio probes, zones) |
| M7 | All, one fix at a time from the lowest rubric score |

Cut list, in order, if a gate stays red after two attempts: FSR (keep TAAU), kits H and D2, photo-mode extras, third radio station, taxi and delivery modes, garage customisation, clouds to a 2D layer. Never cut: 60 FPS, arcades, wet stone, signals, saves, remapping, subtitles, credits.

## 13. Coding rules

- Format numbers, limits and names in one place each. No magic value appears in two modules.
- No heap allocation per frame in simulation, scene build, stream or audio after warm-up. Wrap one test per hot path with `@budget(max_heap_allocs: 0)`.
- Parallel results are gathered, then applied in id order.
- Data and shaders load from files, never as Blood constants (limit 1,048,576 elements per constant sequence).
- All pipelines are created behind the loading screen. Creating one later fails the gate.
- Every pass has a scope id, a debug view and a budget row before it merges.
- Invented brands, plates, operators and police livery only.

## 14. Spikes: assumptions still to prove

Do these first. Each has one owner, a pass line and a fallback already chosen.

| # | Assumption | Test | Pass | If it fails | Owner, by |
|---|---|---|---|---|---|
| S1 | The budget table fits this GPU | Three loads at 1706x960: 1 ray per pixel into 3 M shell triangles; 3 M triangles through mesh shaders; one 1440p RGBA16F pass | Within 25 % of 0.5 to 1.0 / 1.2 / 0.15 ms [D] | Rescale section 7.2, lower render size to 1506x847 first | R1, M0 |
| S2 | One schema gives equal layouts in Blood, C and Slang | Generated size and offset assertions, one buffer round trip through a shader | Bytes equal | Restrict records to `u32` and `f32` | I, M0 |
| S3 | Headless Vulkan through SDL without a display | SDL offscreen driver, then `SDL_LoadObject` for the loader | Same image as windowed | Hidden window | P, M0 |
| S4 | A long-lived Blood job can feed audio on time | 10 minutes of tone while all workers are busy | 0 underruns at 3 blocks | Larger ring, then move the final mix loop's scheduling to an SDL thread that only pulls | P + S, M1 |
| S5 | Blood cook tool links `libmeshoptimizer.so` from Nix | Simplify and cluster one car | Valid meshlets | Run `gltfpack` as a separate step and cluster in Blood | K, M0 |
| S6 | UASTC to BC7/BC5 quality, time and RAM | Four 4K sets | <= 60 s each, no visible banding on plaster, <= 1.5 GB | BC1 for flat colour, or a compute encoder | A, M0 |
| S7 | Whole city fits resident | Cook counts, then load | Shells <= 4 M triangles, instances <= 700 k, VRAM <= 7 GB | Fewer LOD0 modules in courtyards, 1K props | W + K, M1 |
| S8 | Ray wheels handle 8-15 cm kerbs | Drive over at 5 to 60 km/h at four angles | No launch over 0.3 m, no tunnelling, energy never rises | Swept sphere per wheel | V, M1 |
| S9 | Pacing reaches p95 65 ms latency | Input id to present time over 5 minutes with `present_wait2` | p50 <= 50, p95 <= 65 ms | Accept two frames, report the number | P, M2 |
| S10 | GEOS roofs and ground survive all 13,778 volumes | Run all tiles, crack test | 0 failed ground tiles, <= 0.5 % failed roofs | Flat roof for the failures | W, M1 |
| S11 | Probe GI does not leak through arcades | Closed-room and arcade scenes | <= 2 % | Radiance cache, probe relocation | R2, M4 |
| S12 | FSR host port is correct | Compare with 64-sample reference | Better than TAAU | Keep TAAU | R3, M5 |
| S13 | Atomic rename replaces a file on Windows through Blood `Fs` | Save test under Wine | Old or new file always present | Write alternating slot files with a sequence number | M, M6 |
| S14 | Parallel worktrees do not fight over the Blood store or RAM | Four builds at once | No lock errors, over 2 GB RAM left | At most two builds at once | I, M0 |
| S15 | Rocketbox clips convert for all 17 avatars | Batch convert, one contact sheet | No broken pose | Fewer avatars | A, M3 |
| S16 | QOA is simple to implement and good enough for music | Encode three tracks, spectrum check | No artefact over -50 dB | `pkg/flac` | S, M3 |
| S17 | Release folder runs on other Linux systems | `patchelf` loader and rpath, run in a plain container or old sysroot | Starts | Ship the Nix-built binary plus instructions | I, M7 |

Unproven and not cheap to test here: real Windows hardware and drivers, NVIDIA and Intel GPUs, gamepads other than what is plugged in, and how the audio sounds to a person.

## 15. Licences and legal

- Credits screen and `LICENSES/` are generated from `data/manifest/*.tsv`. A cooked file without a row fails the cook.
- City of Torino and Regione Piemonte data: CC BY 4.0, sentences in geodata section 8. OpenStreetMap: ODbL, separate file and script published with the game.
- **For the project owner before any public release:** the city's page also asks that a copy of any elaboration be sent to it. Nothing was sent. The Mole's image, light artworks and state cultural property rules in commercial use were not researched.
- MIT notices to ship: FidelityFX, GT7 tone map, meshoptimizer if linked, Rocketbox, and Hillaire or XeGTAO if code is reused. OFL texts beside the fonts. SDL3 zlib, mingw-w64 runtime notice in the Windows folder.
- Excluded: NVIDIA RTX SDK code, FSR 2.x SDK binaries, leaked FSR 4 source, GTT GTFS, 5T live data, Freesound, OpenGameArt and BigSoundBank downloads.
