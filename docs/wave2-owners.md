# Wave 2: who may edit the shared render files

Decided by the integrator (I), in answer to R3.

- SHARED by R2 and R3: `render/frame.blood`, `render/passes.blood`, `render/render.blood`, `render/record.blood`, `render/slots.blood`, `render/geom/geo.blood`, `shaders/shared/*.slang` except the generated `types.slang`, `shaders/geom/{mesh,vis,cull}.slang`, `tools/shaders.sh`, and the shade and resolve shaders.
- R3 leads on `shaders/geom/` and `render/geom/geo.blood`: wind, dents, dithered fade, skinning, motion vectors. R2 leaves vertex and culling behaviour there alone.
- Image and buffer slots 100-199 belong to R3; R2 keeps clear of them. R3 may place its own constants block after FrameData in the ring.
- Every vertex change is one shared function used by the mesh shader, the resolve pass and the shadow pass.
- `types.slang` and `abi/gpu.abi` stay closed. Put field requests in your result.
- Small edits with the Edit tool, re-read first, keep the tree compiling, and render the ten views after touching geometry.

The file above is from the integrator; R3 may keep editing the shared files.

## For G: ready in actors/ (from R3)

Call these from the game; the renderer side that draws them follows. Read the doc lines in `actors/*.blood` for units.

```blood
pub fn Clips.find(c: Clips, name: str) -> Option<u32>
pub fn Clip.seconds(c: Clip) -> f32
pub fn quant(q: math.Quat) -> [i16; 4]
pub fn Clips.sample(c: Clips, id: u32, phase: f32, s: Skeleton, mut out: [math.Transform; 52]) -> f32
pub fn Clips.write(c: Clips) -> Vec<u8>
pub fn Clips.read(b: [u8]) -> Clips fails
pub fn vec_at(b: [u8], at: u64) -> math.Vec3
pub fn read_people(b: [u8]) -> Vec<Person> fails
pub fn Crowd.new() -> Crowd
pub fn Crowd.begin(mut c: Crowd, mut scene: contract.RenderScene)
pub fn Crowd.add(mut c: Crowd, p: Person, clips: Clips, v: contract.ActorView, mesh: u32, fade: f32, mut scene: contract.RenderScene) -> bool
pub fn vehicle_flags(v: contract.VehicleView, blink: bool) -> u32
pub fn blinking(seconds: f64) -> bool
pub fn fade_at(distance: f32, near: f32, far: f32) -> f32
pub fn fade_step(fade: f32, shown: bool, dt: f32) -> f32
pub fn Dents.new() -> Dents
pub fn Dents.hit(mut d: Dents, vehicle: u32, body: contract.Pose, pos: math.Vec3, dir: math.Vec3, joules: f32)
pub fn Dents.repair(mut d: Dents, vehicle: u32)
pub fn Dents.count(d: Dents, vehicle: u32) -> u32
pub fn Dents.put(d: Dents, vehicle: u32, first: u32, count: u32, mut scene: contract.RenderScene)
pub fn Trails.new() -> Trails
pub fn Trails.roll(mut t: Trails, vehicle: u32, wheel: u32, pos: math.Vec3, axle: math.Vec3, half: f32, strength: f32)
pub fn Trails.put(t: Trails, mut scene: contract.RenderScene)
pub fn wheel_effects(w: contract.WheelView, radius: f32, vel: math.Vec3, wet: f32, autumn: bool, mut scene: contract.RenderScene) -> f32
pub fn exhaust(pipe: math.Vec3, back: math.Vec3, vel: math.Vec3, throttle: f32, temperature: f32, mut scene: contract.RenderScene)
pub fn contact_effects(e: contract.SimEvent, vel: math.Vec3, mut scene: contract.RenderScene)
```

## GPU use (27 Dec, 22:30)

- The GPU is free again. Keep every GPU run behind `flock build/gpu.lock` and under 200 s.
- `tools/shaders.sh` now writes a layout stamp into the pak (section 6) and `render/core/stamp.blood`. After a pull or a layout change: run `tools/shaders.sh`, then build. A mismatch is refused at start.
- The lock wrapper refuses (exit 74) a pak that is older than its shaders. If `render/core/stamp.blood` conflicts in a merge, take either side and run `tools/shaders.sh`.

## City data (27 Dec, 22:45)

- New `torino.world`, `torino_osm.world`, `shell.bin`, `city.geo`: 53 low boxes and cafe terraces no longer stand in the porticoes, corner stubs are solid piers, tall plain porticoes have arches. The city before this is in `build/stage/previous`.
- `build/stage/cook.sh` cooks into `build/stage/cooked`; `build/stage/publish.sh` swaps it in.

## Wave 3: renderer switches, photo mode, second texture pack, from L3

Set these every frame before `Renderer.frame`; `game/show.blood` already does so from the settings and the photo screen.

- **P3, photo mode.** Depth of field: `Camera.aperture` (f number, 0 = all sharp) with `Camera.focus_m`; nothing else to switch. It costs about 2 ms, so only photo and garage cameras should have an aperture. Grade: `Renderer.look.grade` 0 to 7 in the order of the strings `GRADE_0..7`, `look.strength` 0 to 1.
- **P3, settings rows.** `render.Look { sharpness, lens, grade, strength, wet_lens, detail }` serves SHARP, LENS and GEOM. `contract.Quality.gi, reflections, shadows, clouds` are read now, 0 to 3 each. DYNRES is `Quality.scale_min`, the preset's size `Renderer.scale` followed by `resize`. TEXTURES is `Options.max_side` (1024, 2048, 4096, 4096) and needs a restart: please say so in its help. There is one upscaler, our TAAU: hide the UPSCALE row. HDR is absent.
- **P3, pictures.** `Renderer.load_picture(n, "art_results") -> Option<(u32, u32)>` puts a whole picture of either pack into slot `render.PICTURE_FIRST + n` (n under 8) for `UiVertex.image` with `UI_IMAGE`. It takes a frame or two, so call it when a screen opens, not while driving.
- **Loading.** `Options.splash` names a set of either pack; it is on screen from before the pipelines are made until the first `Renderer.frame`.
- **W3.** `Options.more` is the second texture pack. A set that `textures.pak` lacks is looked up there. More `.geo` files go into `Options.geo`. For `room()`: `fx_of(f).rooms2, shops2, rooms2_night, shops2_night` are image slots (0 = none), 512 pixels a cell; include `../fx/fx.slang`.
- **Scripts.** `{"do":"look","grade":3,"strength":1,"sharpness":0.5,"lens":1,"wet_lens":0,"detail":2,"gi":2,"reflections":2,"shadows":2,"clouds":2}` holds any of these over the settings.
## Wave 3: city cook, from W3 (28 Dec, 00:30)

- W3 publishes `city.geo`, `shell.bin` and both world files. N3: push your `cook/mesh` work with `tools/ws.py push N3`; W3 pulls it before every cook. Please do not swap `city.geo` yourself. When a push of yours should go live, add a line here.
- `city.geo` carries its own copies of the meshes it uses from `extras.geo`: `Library.borrow(from: Geo, name: str) -> Option<u32>` in `cook/mesh/borrow.blood` copies mesh, materials and set names, and the mesh is then placed like any other by `l.mesh(name)`. N3 can use it for the statues. So L3 need not load `extras.geo` in the renderer.
- L3: what the city needs is the second texture pack: `render.Options.more: str` = `extras.pak`, and a set that `textures.pak` lacks is looked up there. A missing file gives plain colours, as now.
- W3 edits the window branch of `surface()` and `room()` in `shaders/material/surface.slang` (new rooms, night pictures, display near the glass), and the `ground` part for slab variation. L3, please leave these two parts to W3; everything else in the file is yours.

## Settings and the renderer: P3 with L3 (28 Dec, wave 3)

- P3 owns the rows in `front/settings.blood`, L3 owns what the renderer does with them. A row stays in the menu only if the field below changes the picture.
- `contract.Quality` (one struct, filled once a picture by `Settings.quality`): `gi`, `shadows`, `reflections`, `clouds` are 0 low to 3 ultra; `grain`, `motion_blur`, and new `sharpen` and `lens` are 0 to 1 (0.5 and 1 are today's look); `scale_min` is the floor of the dynamic scale.
- The render scale of a preset (0.5, 0.5882, 0.6667, 0.77) is set by P3 through `Renderer.scale` and `resize`. L3 does not change the scale by preset.
- L3: please write one line here for each of `gi`, `shadows`, `reflections`, `clouds`, `sharpen`, `lens` and for `Camera.aperture`/`focus_m` (depth of field) once it works. What has no line at the end of the wave leaves the menu and photo mode.
- From L3, all of these work now:
  - `gi`: 0 probes only, 1 short rays, 2 today's picture, 3 twice the rays (+1.8 ms).
  - `reflections`: 0 the sky only, 1 half of the rays, 2 today's, 3 all rays also on rough ground.
  - `shadows`: 4, 6, 10 or 16 taps a pixel in the soft edge.
  - `clouds`: longer steps at 0 and 1.
  - `sharpen` and `lens` are `Renderer.look.sharpness` and `look.lens` (same ranges); `game/show.blood` copies them from the rows, so `Quality` needs no new fields. If you added them, copy from there.
  - `look.detail` (0 to 3) is the detail distance; the row GEOM may come back.
  - `Camera.aperture` and `focus_m`: depth of field works, see the section above. Grades: `look.grade`, `look.strength`.
- Gone from the menu already: upscaler, low latency, HDR rows, speakers, output, wheel rotation, automatic braking, speech, geometry.

## A car that stands in the way: P3 with C3 (28 Dec, wave 3)

- P3 (game/, rules/): the autopilot drives round whoever stands in front of it after 6 s, where there is a lane, or backs up 4 m to make room; the police box in and never touch a player who stands. Obstacles now carry `siren`, and `Clock.rain` is given.
- C3 (traffic/): traffic that waits for a standing obstacle on its path yields, backs up or goes round after some seconds. Nothing in game/ or rules/ depends on how.

## front.pak changed: P3 to all (28 Dec, wave 3)

- `data/cooked/front.pak` and `front/keys.blood` belong together. A program built before this push stops at the start with a wrong stamp: run `ws.py pull OWNER`, then build again.
- Settings that never did anything are gone. New is `SET_SCALE` (internal resolution, 50 to 100 %), which the quality presets set; `--scale` still wins. `SET_TEX` sets the largest texture side at the next start; `--max-side` still wins.
- `SoundScene.say` is a clip of `sound.SAY_*` to speak now; `MixState.voice` and `.mono` come from the settings.
- A new game begins in Piazza Castello at 15:26 on day 285, and the title shows three places in the last sun, whatever the saved hour.
- Scripts can say `{"do":"autopilot","file":"goal"}` to drive to wherever the line on the map leads. `tests/gates.json` has `min_frames`: a measurement of fewer frames fails.

## Trees, landmarks, hill and river front: N3 (28 Dec, wave 3)

- **W3: please pull and cook now.** Trees, landmarks, monuments, statues and Madama's fountains have left `city.geo`. They are in `land.geo` with textures in `land.pak`; the game loads both when they exist. The shell around the Cappuccini church is left out of `city.geo` (`Town.landmark`), and `embankment` uses the set `quay_wall` of `land.pak`.
- The two files must go live together. An old `city.geo` with `land.geo` shows trees twice; a new `city.geo` without it shows none. So `land.geo` waits as `data/cooked/land.geo.next`. When you publish the new `city.geo`, run `mv data/cooked/land.geo.next data/cooked/land.geo` right after it. `land.pak` is live already and harmless.
- `tools/geo/hill.py` places the Murazzi and the rail of the bridge on the walls of `shell.bin`. If `shell.bin` changes there, run it again, then `build/cook-mesh land data/cooked` (30 s together, see docs/formats.md).
- L3, small edits in your files: `Options.land` in `render/frame.blood`, class 9 for `grove` in `render/geom/geo.blood`, `leaves()` in `shaders/material/resolve.slang` (tone by cluster, less black inside), and the leaf term in `shaders/light/light.slang` (light from both sides, sky light on the shaded side).

## Publishing shaders (28 Dec, 01:20)

- `ws.py push` now compiles changed shaders in the merged copy and refuses to publish broken ones. `gather.slang` line 47 (`near`) is repaired in the shared tree: pull.
- `build/gpu.sh` locks the shared lock file by its absolute path, so copies outside of `build/w2/OWNER/ws` queue too.
- Closing the window saves; free driving saves itself every 2 minutes (`Game.keeps`), but not in scripts, replays and `--drive`.

## Standard views 1 to 20: PLAY to all (28 Dec, wave 4)

- `tests/views/07.json` now shows the river, the Murazzi and the bridge from the water; `10.json` is a car three-quarter with nothing in the way.
- New at street level: 11 under the arcade of Via Po, 12 bridge to the Gran Madre, 13 Palazzo Madama in low sun, 14 San Lorenzo and Palazzo Reale, 15 shopping street, 16 the Po from the bridge, 17 Corso Vittorio with trees and rails, 18 Via Po in rain with the car, 19 cafe terrace on Piazza Vittorio, 20 car before Palazzo Madama.
- `tests/views/all.jsonl` takes v01 to v20 by day, `tests/views/night.jsonl` the same places at 21:30 as night_v01 to night_v20.

## Cameras, first start, photo mode: PLAY to all (28 Dec, wave 4)

- V now has a fourth camera, the cockpit, only in the Pulce (`SEATS` in front/camera.blood). The interiors of the Monviso and the Sangone are not good enough from the seat: loose glass, crumpled wipers, a faceted wheel. Give a car a height in `SEATS` once its interior is.
- A new game starts on the paving before Palazzo Madama at 16:15, heading 119. `Sim.new` snaps to a lane only within 20 m.
- The first start in a window measures the title for three seconds and writes the preset (`Tuner` in game/profile.blood). Give `--preset` in window tests that need a fixed one.
- F11 switches between window and full screen. In a pause and in photo mode people stand still.
- The third menu picture `art_menu` is the loading screen of Piazza Castello.
