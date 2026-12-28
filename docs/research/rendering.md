# Renderer design: 60 FPS at 1440p on RDNA2

Date: 2026-12-27. Target: Radeon RX 6750 XT (RADV NAVI22, Mesa 26.3.1, Vulkan 1.4.363), Linux and Windows.

Evidence tags used throughout:
- **[V]** verified in this session: page or PDF fetched, or command run on this machine.
- **[S]** seen only in a search-result summary, not read at source.
- **[R]** recalled from general knowledge, not checked.
- **[E]** my estimate. Every millisecond in the *budget* tables is [E]. None of it has been measured on this GPU.

## 1. Decisions

| Topic | Decision | Rejected, and why |
|---|---|---|
| Internal resolution | 1706x960 (1.64 MP), upscaled to 2560x1440. Dynamic resolution between 1280x720 and 1706x960 | Native 1440p is 2.25x the pixels; RT and shading would not fit |
| Upscaler | **FSR 3.1.4 upscaler** from FidelityFX SDK v1.1.4, MIT, GLSL source, on both OSes | FSR 4.1.2: Windows DLLs only, binary-only licence, 2.46 ms. No NVIDIA SDKs |
| Geometry | Compute culling, then one indirect mesh-shader draw per pass. No task shader | Task shader: extra latency and payload traffic for something compute already does |
| Meshlets | 64 vertices / 64 triangles, meshoptimizer (MIT) | 128/128 is the alternative; one constant, benchmark it in step 3 |
| Surface storage | **Visibility buffer (R32) resolved in compute to a thin G-buffer** | Direct G-buffer: more PSOs, quad overdraw, and a second material path for ray hits |
| Binding | One bindless set plus buffer device address; 1 push-constant pointer | `VK_EXT_descriptor_heap`/`descriptor_buffer`: no gain worth the Windows driver risk |
| Shader language | **Slang**, compiled offline to SPIR-V | WGSL in Blood's `pkg/shader` is a fragment-only subset with no textures |
| Sun shadows | 4 cascades of 2048², static content cached, plus half-res screen-space contact shadows | Virtual shadow maps: Epic says they are likely not a good fit without Nanite [S] |
| GI | **World irradiance probes + hashed radiance cache + low-res final gather**, ray query (id Tech 8 layout) | Per-pixel RTGI: 7.12 ms on PS5 in AC Shadows. ReSTIR GI: high fixed cost |
| Reflections | Screen-space first, ray query for misses, probes for rough surfaces | Full RT reflections everywhere |
| AO | Half-res GTAO (XeGTAO, MIT) | RT AO: competes for the same rays, needs a denoiser |
| Night lights | World-space cascaded light grid, cached static lamp shadow atlas. Stochastic RT direct lighting as a High option | MegaLights-style as default: 5.51 ms on PS5 |
| Denoising | Own spatio-temporal filters, FidelityFX denoiser v1.1.4 (MIT) as the starting point | NRD: NVIDIA licence that must be accepted by an adult and passed on |
| Sky | Hillaire LUT atmosphere (MIT reference), quarter-res raymarched clouds, froxel fog | Skybox: breaks day/night |
| Tone mapping | **GT7 operator**, MIT source, SDR now and HDR10 later | ACES fit: hue shifts on tail lights and neon |
| Frame pacing | 2 frames in flight, FIFO, `present_wait2` when supported | Frame generation: never counts toward the 60 FPS floor |

The three choices that shape everything else:

1. **The visibility-buffer resolve and the ray-hit shader are the same function.** Both take (instance, primitive, barycentrics) and return a material. Writing it once is the strongest argument for the visibility buffer here, more than raster speed. DOOM: The Dark Ages ships this layout: visibility buffer, compute material dispatch, deferred texturing, deferred lighting [V].
2. **GI happens in world space, not per pixel.** Cost stays nearly constant with resolution and noise is low before denoising. id Software reports about 1.9 to 2.1 ms serial on current consoles [V].
3. **Hardware RT is for GI and reflections only in the default preset.** Call of Duty's 2026 talk says RT shadows and AO carried a major performance penalty and at their ray resolution were not always better than shadow maps [V].

## 2. What this machine offers (vulkaninfo, [V])

| Item | Value | Consequence |
|---|---|---|
| Device-local heap | 11.75 GiB, 10.91 GiB budget at query time | Plan for 6 GB, hard cap 8 GB |
| Host-visible VRAM | 256 MiB heap only | **Resizable BAR is off.** Upload through staging; keep only per-frame constants in BAR |
| Queues | 1 graphics, 4 compute (transfer + sparse), video decode/encode, 1 sparse | One async compute queue; uploads on a second compute queue |
| Mesh shader | 256 verts / 256 prims, preferred workgroup <= 128 invocations | 64/64 is one wave64 |
| `maxMeshWorkGroupCount` | 65,535 per dimension, 4,194,304 total | **A single 1D dispatch cannot exceed 65,535 meshlets.** Use a 2D group count or split |
| Subgroups | 64 default, 32 to 64 | Set `requiredSubgroupSize` where a shader depends on it |
| Ray query, RT pipeline, position fetch | present | Use ray query only |
| Opacity micromap, cooperative matrix | not listed | Alpha-tested foliage in the BVH is costly; no matrix-ML path |
| `shaderInt64`, 64-bit image and buffer atomics | present | Software raster stays possible later |
| 8-bit integer dot product | accelerated | FSR 4 INT8 could run here, but see 6.1 |
| `present_wait2`, `present_id2` | present, supported on the surface | Use for pacing |
| `present_timing` | supported; relative target time yes, absolute time no | Statistics only |
| Timestamp period | 10 ns | GPU timers precise enough for 0.01 ms rows |
| Push constants | 256 bytes | Use 16 to 32 bytes |

Hardware context [R]: 40 compute units, about 13 TFLOPS, 192-bit GDDR6 at about 432 GB/s, 96 MB Infinity Cache. PS5: 36 units, about 10.3 TFLOPS, 448 GB/s. I scale PS5 figures by 1/1.2, below the raw 1.3x ratio, because effective bandwidth is similar.

## 3. Reference measurements

These are other people's numbers. They anchor the estimates in section 4.

| Source | Setup | Result |
|---|---|---|
| FSR 3.1 upscaler, GPUOpen [V] | 1440p Quality | RX 6800 XT 0.9 ms, RX 5700 XT 2.0 ms, RX 7900 XTX 0.5 ms |
| FSR 3.1 memory, RX 6700 XT, SDK docs [V] | 1440p Quality | 106 MB |
| FSR 4.1.2, GPUOpen [V] | 1440p output, 2x mode | **RX 6700 XT 2.460 ms** |
| id Tech 8 GI, SIGGRAPH 2025 [V] | whole GI chain | Series S 2.11, Series X 1.9, PS5 2.05 ms serial; about 1.71 / 1.4 / 1.55 with async |
| AC Shadows probes [V] | 1,024 probes per frame | PS5 1.24 ms serial, 0.91 async; Series X 0.92 / 0.78 |
| AC Shadows per-pixel diffuse GI [V] | 1440p, traced at quarter res | PS5 7.12 ms serial, 4.58 async; Series X 4.98 / 3.75 |
| AC Shadows RT specular [V] | 1440p, half res | PS5 Pro 3.77 ms, of which denoising 1.98 |
| AC Shadows BVH [V] | shipping world | 2k+ BLAS, 30k+ instances, 300 MB BLAS, 20 MB TLAS |
| MegaLights [V] | PS5, 1080p, 1 sample, 941 lights, async off | 5.51 ms total; HW tracing 1.35, denoising 0.96 |
| Lumen target, Epic docs [S] | 1080p, 60 FPS | 4 ms for GI and reflections |
| Nubis Cubed voxel clouds [V] | PS5, 60 Hz mode, 960x540 far and 480x270 near | 2.1 ms |
| Hillaire sky LUTs [V] | GTX 1080, 720p | LUTs 0.01 + 0.05 + 0.04 + 0.07 ms; 0.31 ms total |
| NRD ReBLUR, README [V] | diffuse + specular | 2.55 ms (NVIDIA GPU, listed for scale) |
| Variable-rate compute shading, DOOM [V] | about 85% resolution | saves about 1 to 2 ms of frame time |

Checks from these figures:
- **Rays.** MegaLights' 1.35 ms for one ray per pixel at 1080p is about 1.5 billion shadow rays per second on PS5. Estimate about 1.8 billion here for any-hit rays, and a third of that (0.6 billion) for closest-hit reflections.
- **Ray budget per frame.** Reflections at 853x480: 0.41 M rays, 0.68 ms worst case with no screen-space hits. GI probes: 1,024 probes x 64 rays = 65k rays, under 0.15 ms. Final gather at 853x480: 0.41 M short rays, 0.3 to 0.6 ms.
- **FSR.** The 6700 XT class sits between the 5700 XT and 6800 XT; I use 1.2 ms.

## 4. Frame budget

Render 1706x960, output 2560x1440. `A` = async compute queue.

| # | Pass | Day, wet (ms) | Night, wet (ms) | Queue |
|---|---|---:|---:|---|
| 1 | Uploads, skinning, wheel and body transforms | 0.15 | 0.15 | G |
| 2 | Instance and meshlet cull, phase 1 | 0.15 | 0.15 | G |
| 3 | Visibility raster, phase 1 | 0.80 | 0.80 | G |
| 4 | Depth pyramid, cull and raster phase 2 | 0.40 | 0.40 | G |
| 5 | Sun cascades / lamp and headlight shadow tiles | 1.10 | 0.60 | G |
| 6 | Material resolve: textures, decals, wetness, motion vectors | 1.50 | 1.50 | G |
| 7 | GTAO and contact shadows | 0.50 | 0.50 | A |
| 8 | TLAS build, vehicle BLAS refit | 0.40 | 0.40 | A |
| 9 | GI: probes, radiance cache, gather, denoise, upscale | 1.40 | 1.40 | A |
| 10 | Reflections: SSR, ray query, hit shading, denoise | 1.40 | 1.40 | G |
| 11 | Direct lighting | 1.00 | 1.70 | G |
| 12 | Sky LUTs, clouds, froxel fog | 1.20 | 1.40 | A |
| 13 | Composite, glass, particles, rain | 0.90 | 0.90 | G |
| 14 | FSR 3.1.4 | 1.20 | 1.20 | G |
| 15 | Exposure, depth of field, motion blur, bloom, tone map | 0.90 | 0.90 | G |
| 16 | HUD and menus | 0.20 | 0.20 | G |
| | **Serial sum** | **13.20** | **13.60** | |
| | Async saving: 30% of the `A` rows (3.5 / 3.7 ms) | -1.05 | -1.11 | |
| | **Expected frame** | **12.15** | **12.49** | |

- Both are within 0.5 ms of the 12 ms aim and leave 4.1 to 4.5 ms before the 16.6 ms floor.
- The 30% saving matches published overlap: 27 to 36% on PS5 in AC Shadows, about 25% in id Tech 8 [V, computed from their tables]. Do not count on more.
- CPU: render thread 3 ms, simulation 4 ms, whole CPU frame under 8 ms. GPU-driven submission keeps draws under about 60 per frame.

**Acceptance gates:** scripted drive through Piazza Castello, Via Roma and Via Po, day-dry, day-wet and night-wet. Average GPU time <= 12.5 ms, 99th percentile <= 15.0 ms, no frame over 16.6 ms after a 10 s warm-up. Any pass more than 20% over its row gets fixed before the next build step starts.

**Order of savings when over budget** (cheapest visual loss first):
1. Dynamic resolution down to 1506x847, 0.78x the pixels. Saves about 1.5 to 2 ms.
2. Software variable-rate shading in passes 6 and 11, one sample per 2x2 on low-contrast tiles.
3. Reflection rays to checkerboard; GI probes 1,024 to 512 per frame.
4. Far cascades updated every fourth frame; clouds to 1/16 of pixels per frame.
5. Dynamic resolution floor 1280x720.

The dynamic-resolution controller targets 13.5 ms measured GPU time, drops scale at once and raises it slowly (2% steps after 30 good frames). Allocate targets at maximum size and change only viewports. Never reallocate at runtime.

## 5. Pass graph

```text
CPU: input -> fixed-step sim -> interpolate -> frame constants -> submit

GRAPHICS                                         ASYNC COMPUTE
[1 upload, skin]
   |--------------------------------------------> [8 TLAS + refit]
[2 cull 1] -> [3 vis raster 1]                    [12a sky LUTs, clouds]
   -> [4a depth pyramid] -> [4b cull 2, raster 2]       |
   -> [4c final depth pyramid] -----------------> [7 GTAO, contact shadows]
[5 shadow cascades, lamp tiles] ----------------> [9a probe rays, radiance cache]
[6 material resolve -> thin G-buffer] ----------> [9b final gather, denoise]
   |                                              [12b froxel fog]
   |<---------------- timeline semaphore ----------------|
[10 reflections] -> [11 direct lighting] -> [13 composite, transparents]
   -> [14 FSR] -> [15 post at 1440p] -> [16 UI] -> present
```

Rules:
- One small render graph: passes declare reads and writes, the graph emits `synchronization2` barriers, aliases transient memory and produces timer rows. Batch barriers per pass, as AMD's guide advises [V].
- Two timeline semaphores, one per queue. At most two cross-queue waits per frame.
- Async must be switchable at runtime. The single-queue order must give the same image. It is the first thing to disable when debugging, and the fallback for GPUs with one queue.
- The history set (depth, normals, motion, lit colour, GI, reflections, exposure) is owned by one module with one `reset` flag, for camera cuts, teleports and resolution changes.

### Surfaces at 1706x960

| Name | Format | Size | Contents |
|---|---|---:|---|
| Vis | R32_UINT | 6.5 MB | 26-bit visible-meshlet index, 6-bit triangle |
| Depth | D32_SFLOAT, reversed | 6.5 MB | clear to 0 |
| GB0 | RGBA8 | 6.5 MB | base colour, AO |
| GB1 | RGB10A2 | 6.5 MB | octahedral normal (20 bits), roughness, 2-bit shading model |
| GB2 | RGBA8 | 6.5 MB | metalness, coat or porosity, wetness, material parameter |
| Motion | RG16F | 6.5 MB | render-resolution, unjittered |
| Lit | RGBA16F | 13.1 MB | pre-exposed radiance |

- Use RGBA16F or RGB9E5 for lighting. id Software warns of colour shift and banding with R11G11B10F [V]. RGB9E5 storage writes are not universal, so default to RGBA16F.
- D32 costs the same as D24 on AMD [V].
- 64 triangles need 6 bits. Moving to 128 triangles changes the split to 25/7.
- Post-upscale targets are 1440p RGBA16F, 29.5 MB each. Keep to three, aliased.

## 6. Techniques

### 6.1 Upscaling and anti-aliasing

**Ship FSR 3.1.4.** What I checked:
- Cloned tag `v1.1.4` (sparse). Header reports version 3.1.4. Licence is MIT.
- **All 10 upscaler GLSL passes compiled on this machine** with `glslang --target-env vulkan1.2`, in both 32-bit and 16-bit float variants, and passed `spirv-val`. No Windows tool needed.
- Not checked: running them. The host code is 1,509 lines of C++ (`ffx_fsr3upscaler.cpp`) over a 4,692-line Vulkan backend.
- **Port the dispatch logic to Blood; do not link the C++.** We need one fixed permutation: HDR, reversed depth, render-res motion vectors, Lanczos LUT, sharpening on.

Integration: Halton jitter with FSR's phase count; mip bias `log2(render/display) - 1.0` [V] (-1.58 at Quality; soften to about -1.0 on cobbles and railings if they shimmer); our own exposure as the input; reactive mask from transparent alpha, rain and particles; transparency-and-composition mask on wet mirrors, windows and screens. Every moving thing writes motion vectors: wheels, pedestrians, trams, foliage.

**FSR 4.1.2 (SDK 2.4.0, October 2026) supports Vulkan and RX 6000, but not for us now:**
- The repository tree holds only `.dll` and `.lib` for Vulkan (`amd_fidelityfx_upscaler_vk.dll`). No Linux library [V].
- Licence: "in binary form only" and "No reverse engineering, decompilation, or disassembly" [V].
- 2.46 ms against about 1.2 ms. It would consume a third of our headroom.
- Keep the upscaler behind a small interface so a Windows-only option can be added. **Do not use the leaked INT8 source**; AMD published it by accident [S].

**Fallback:** own TAAU (Catmull-Rom history, variance clip, YCoCg), about 0.5 ms [E]. Build it first; it proves jitter and motion vectors before FSR hides mistakes. No MSAA.

### 6.2 GPU-driven geometry

Flow: instance cull (frustum, distance, size) -> LOD select -> meshlet cull (frustum, normal cone, depth pyramid) -> append visible meshlets -> `vkCmdDrawMeshTasksIndirectCountEXT`. The mesh shader reads `visible[groupIndex]`.

- **Two-phase occlusion.** Phase 1 draws what was visible last frame; build the pyramid; phase 2 tests the rest. No popping, correct on camera cuts.
- **Split into 2D groups** because of the 65,535 limit. Pad with empty groups that output zero.
- Three buckets only: opaque, alpha-tested, double-sided. Three PSOs per view type.
- On RDNA2 each mesh thread exports one vertex and one primitive; extra hidden threads handle the rest [V]. So keep triangles <= group size, and export position only. The visibility buffer needs nothing more, which suits RDNA2.
- Thread `i` writes vertex `i` and primitive `i`; call `SetMeshOutputCounts` early; do not hold whole meshlets in shared memory [V].
- LOD: 4 discrete levels per mesh from `meshopt_simplifyWithAttributes`, switched at 1 pixel of error. Far city blocks merge into baked blocks past 400 m. Continuous cluster LOD (`clusterlod.h`) is a later option, not a dependency.
- Torino density target: 25k to 60k instances resident, 1.5 to 3 M triangles rasterised after culling.
- The arcades (portici) of Via Po and Via Roma are good occluders seen from the road. Give column rows and vaults their own instances so they cull well.

**Fallback without `VK_EXT_mesh_shader`:** same culling output, expanded to an index buffer in compute, drawn with `vkCmdDrawIndexedIndirectCount` and vertex pulling. The visibility ID format is identical, so later passes do not change. Keep it in the nightly image test.

### 6.3 Material resolve and variable rate

- Classify 8x8 tiles by shading model, then indirect dispatch per model. **Models: standard, car paint (clear coat), glass/interior, foliage.** Everything else is parameters, not permutations.
- Analytic barycentrics and gradients from the three vertices. Get these right early; wrong gradients look like blurry or shimmering textures that people blame on the upscaler.
- Decals (lane markings, manholes, cracks, tram-rail grime) come from the light grid (6.8) and are applied here, so ray hits can skip them.
- Variable rate: keep all samples on tiles with an edge, else shade one per 2x2 and copy. Add in step 12, after the budget is known.

### 6.4 Shadows

- 4 cascades of 2048² D16, splits near 12, 40, 130 and 450 m, texel-snapped.
- **Two layers per cascade:** cached static, plus dynamic drawn over a copy. Re-render static content only when the cascade scrolls or the sun moved more than 0.1 degree, at most one full cascade per frame. Each cascade stores its own light matrix, so staggered updates stay consistent.
- 16-tap rotated disc with blocker search on the first two cascades; 4 taps on the rest.
- Screen-space contact shadows, 12 steps at half res, for kerbs, tyres and railings.
- Cloud shadows: one 512² map projected over the city and used by lighting and fog.
- Beyond the last cascade: a 1024² map covering 1.5 km, updated a tile at a time. Ray hits outside the cascades read this. AC Shadows needed the same thing (1k, 4x4 tiles, over 16 frames) to stop light leaks [V].
- **High option:** half-res ray-traced sun shadow, about 0.4 ms tracing and 0.4 ms denoise [E].

### 6.5 Global illumination

Follows id Tech 8, written from the talk. Do not copy RTXGI code; its licence is NVIDIA's.

1. **Probe volumes:** 16x16x16 cells, 6 cascades, as id uses [V]. Our spacing: 2 m in the first cascade (32 m wide), doubling to 64 m. Update 1,024 probes per frame, so near cascades get more turns than far ones and a full refresh takes about 24 frames. id updates one whole cascade per frame [V].
2. **Trace** 64 rays per probe (32 on Low) with ray query. Store hit instance, primitive, barycentrics and distance.
3. **Radiance cache:** spatial hash, 25 cm cells growing with distance. Shade each touched cell once; id shades about 20k per frame [V]. Shading uses the shared material function at a fixed mip, shadow maps for the sun, and last frame's probes for further bounces.
4. **Irradiance:** octahedral 8x8 tiles with visibility moments. id: 64 MB (30 MB on low specs) [V]. Plan 40 MB.
5. **Final gather:** half-res, one short ray per pixel. On a hit read the cache, on a miss read the probes. Store 2-band spherical harmonics so normal maps keep detail.
6. **Denoise:** separable normal/depth blur at gather resolution, bilateral upscale, then temporal accumulation capped at 32 frames.
7. GTAO supplies small-scale occlusion that the BVH lacks.

City-specific leak control: arcades and thin facades leak. Give buildings closed shells in the BVH, move probes out of geometry, and disable probes that see mostly back faces.

**Acceleration structures:**
- BLAS from LOD 1 or 2, built at load, compacted, streamed with tiles. Target 250 to 350 MB, against 300 MB in AC Shadows.
- TLAS rebuilt every frame on async compute (AMD advises the compute queue [V]). Cap 12k instances within 300 m, chosen by solid angle.
- Vehicle bodies are rigid instances. Refit only for visible crash deformation.
- Foliage: opaque proxy cards. No alpha test in GI rays.
- 8x4 thread groups; one live `RayQuery` per shader [V].

**Fallback without ray query:** the same probes from baked data. An offline run of our own tracer writes sky visibility and one bounce per probe; runtime relights by sun angle. Gather becomes GTAO plus probes. This also covers old Windows GPUs.

### 6.6 Reflections, wet roads, puddles

- Trace only where roughness < 0.35. Above that, use prefiltered probes scaled by current irradiance over captured irradiance, as id does [V].
- Half-res, screen-space march through the depth pyramid first (24 steps). On a miss, one ray query up to 150 m; shade from the radiance cache plus emissive. Then stochastic resolve, reproject by virtual hit point, temporal filter.
- The player's car skips the screen-space step, because its body reflects what is off-screen.
- **Wetness is one global system:** `rain` drives `wet_level` and `puddle_level`, with separate wetting and drying rates.
- Lagarde's model [V]: `porosity = saturate(-2.5*gloss + 1.25)`; `factor = lerp(1, 0.2, (1-metal)*porosity)`; `diffuse *= lerp(1, factor, wet)`; `gloss = lerp(1, gloss, lerp(1, factor, 0.5*wet))`.
- Puddles: where height map + road camber + noise < `puddle_level`, blend to a flat normal, F0 0.02 and roughness 0.03, with ripples from an animated normal array and tyre-wake decals.
- Under arcades and porticoes the ground stays dry: use a top-down height map (one per tile, 1 m texels) as rain occlusion. It is a strong realism cue in Torino.
- Granite paving slabs, porphyry cobbles, tram rails and asphalt need separate porosity and puddle masks.

### 6.7 Car paint, glass, interiors

- **Paint:** metallic base lobe, flakes, clear coat. Filament's coat [V]: GGX, F0 0.04, base attenuated by `(1 - Fc)`, base F0 converted with `(1-5*sqrt(F0))^2 / (5-sqrt(F0))^2`, coat roughness >= 0.089.
- Flakes: hashed cells in object space with a per-cell normal, faded to a wider lobe when cells go below a pixel. The Deliot-Belcour glint model is better but dearer, and I did not find its code licence.
- Dirt and wetness masks modulate coat strength and roughness. Droplets on paint and windscreen use an animated normal and flow map; wipers clear a mask.
- **Glass:** forward pass, sorted, two layers at most (outer, inner). Reflection from the reflection buffer for the player's windscreen, probes for the rest. Tint through absorption.
- **Building windows:** opaque in the visibility buffer, glass/interior model. Interior mapping intersects a virtual box in tangent space and samples a room atlas (16 rooms, 2 depths), then adds curtains, a lit/unlit state from a hash, and a warm or cool lamp colour. About 0.1 ms where windows fill the view [E]. No real interior geometry.

### 6.8 Night lighting

- Lights, reflection probes and decals go in a **world-space cascaded grid**, not a camera froxel grid. Ray hits behind the camera need lights too, and one structure then serves surfaces, ray hits, glass, particles and fog. id Tech 8 does this: 16x16x16 cells, 8 cascades, first one 32 m wide, up to 64 items per cell, 30 MB, about 0.2 ms to build on consoles [V]. That build cost sits in row 11.
- Budget 1,024 lights in the grid, 24 per cell.
- **Street lamps are static.** Their static shadows render once into a 4096² D16 atlas: 256 tiles of 256². Assign by screen area, refresh at most 4 tiles per frame. Vehicles touch only the nearest 16 lamps' dynamic layer.
- Headlights: player pair gets a 1024² shadow map and a projected beam texture; the 6 nearest traffic cars get 512². Others are unshadowed cones.
- Lamps, headlights and signs also feed the radiance cache through the same grid, so wet streets glow without extra light passes.
- Give lamps measured units (lumens, kelvin) and one shared table. Warm heritage lanterns in the squares, neutral LED on the avenues. Consistent units matter more here than technique.
- **High option:** stochastic RT direct lighting, one sample per pixel. Scaled from PS5: 5.51 x 0.79 pixels / 1.2 = **3.6 ms**, replacing 2.3 ms (rows 5 and 11 at night), so +1.3 ms. Only after the default meets its gate.

### 6.9 Sky, clouds, fog

- Hillaire LUTs: transmittance 256x64, multi-scattering 32², sky view 200x100, aerial perspective 32³ [V]. The sun and moon use the same path. Stars from a small catalogue texture.
- Clouds: seen only from the ground, so no fly-through volume. A 2D weather map plus 3D noise (128³ shape, 32³ detail). March at 427x240 with 48 steps and 4 light steps, rebuild over 16 frames with reprojection. 0.6 ms [E], against 2.1 ms for Guerrilla's fly-through clouds on PS5.
- Fog: 160x90x64 froxels, temporal jitter, cascade and lamp shadows, probe irradiance for ambient. Winter fog on the Po is a signature look, so budget it as a normal case.

### 6.10 Particles, rain, post

- GPU particles in compute, one indirect draw, soft depth fade, lit from the fog volume. Half-res buffer for exhaust, tyre smoke and spray. Cap 64k.
- Rain: camera-attached streak volume, collided with the rain-occlusion map, plus splash sprites.
- **Exposure:** 256-bin histogram, ignore bottom 60% and top 2%, faster to bright than to dark, clamp by time of day. Pre-expose lighting to keep half floats in range. The photo mode uses manual EV.
- **Order after FSR:** depth of field (cinematics, photo mode and menus only; slight near blur in gameplay) -> motion blur -> bloom -> tone map with a grading LUT -> grain -> UI.
- **Motion blur:** McGuire-style tile max, 12 taps, 180-degree shutter scaled to 60 FPS. Exclude the player's car body in chase view. User slider including off.
- Bloom: 6-level 13-tap down, tent up, about 0.2 ms [E]. Energy-preserving, no threshold.
- **Tone map:** GT7 operator. I downloaded `gt7_tone_mapping.cpp` (19,193 bytes, MIT, Polyphony Digital 2025). It maps in ICtCp, so tail lights keep their hue. Bake it to a 32³ LUT.

### 6.11 Streaming

- City tiles of 128 m. Load radius 600 m, far merged blocks beyond. At 200 km/h (56 m/s) that is over 10 s of warning.
- Files hold GPU-ready data: quantised meshlets, BC7 / BC5 / BC6H textures, zstd-compressed. One read, one decompress into staging, one copy.
- Upload cap: 32 MB per frame, 8 ms of CPU decompression spread over workers.
- Textures: whole images with a permanently resident tail (<= 128²). To add mips, create a new image, copy, swap the bindless slot, and free the old one after two frames. **No sparse textures**; AMD's guide advises against tiled resources [V].
- Mip choice from resolve-pass feedback: 1 of 64 pixels per frame writes wanted mip per texture.
- **System RAM is the tighter limit.** Budget 2.5 GB for the whole process. Never keep CPU copies of textures or meshes after upload.

### 6.12 Async compute, pipelines, pacing

- Async work: long, compute-only, not needed immediately. Rows 7, 8, 9 and 12 qualify. AMD advises pairing with fixed-function-heavy work such as depth and shadows [V].
- **Pipelines:** target under 80. Dynamic rendering and dynamic state, no permutations by keyword. Create all on worker threads behind the loading screen; none during play. Treat any later creation as a test failure.
- Save `VkPipelineCache` beside the user data, keyed by vendor, device, driver and cache UUID plus our own checksum. Discard on mismatch.
- **Pacing:** FIFO, 3 swapchain images, 2 frames in flight on a timeline semaphore. With `present_wait2`, wait for the previous present, then sample input and start the frame, which keeps latency near two refreshes. Fallbacks: `present_wait`, then fence only.
- `presentAtRelativeTime` is supported here and absolute time is not. Use `present_timing` to log missed refreshes, not to schedule.
- Simulation runs at a fixed step and interpolates. Never feed raw frame time to camera or physics.

## 7. Memory

| VRAM | MB |
|---|---:|
| Texture pool (streamed) | 3,000 |
| Meshlets, vertices, instances | 900 |
| BLAS, TLAS (two copies), scratch | 420 |
| Render-resolution targets and histories | 260 |
| 1440p targets, swapchain, UI | 180 |
| FSR 3.1.4 at 1440p Quality | 106 |
| Sun cascades (2 layers) and far map | 70 |
| Lamp atlas and headlight maps | 45 |
| Probes, radiance cache, light grid, froxels | 130 |
| Sky, clouds, noise, LUTs | 40 |
| Staging, readback, frame rings | 200 |
| Reserve for fragmentation | 500 |
| **Total** | **5,851** |

- Query the budget at start and on change, not every frame. AMD suggests staying within about 80% of VRAM [V]. With under 8 GB, shrink the texture pool first (1,500 MB is the floor).
- Allocate 256 MB blocks. Own block allocator in Blood is enough: a few long-lived heaps, a transient heap, a ring. VMA (MIT) is the alternative but is C++.

## 8. Fallbacks

| Missing or slow | Use instead |
|---|---|
| Mesh shader | Compute-expanded index buffer, same visibility IDs |
| Ray query | Baked probes, screen-space reflections, captured probes |
| Second queue | Same graph, one queue |
| 16-bit float in shaders | The 32-bit FSR variant (compiled and validated) |
| `present_wait2` | `present_wait`, then fence |
| Subgroup size control | Shaders written for 32 to 128 lanes; no hard-coded 64 |
| Upscaler broken | Own TAAU |
| 8 GB card or less | Smaller texture pool, 1024² cascades, 4 probe cascades |

Baseline requirement: Vulkan 1.3, descriptor indexing, buffer device address, `synchronization2`, dynamic rendering, BC textures. Presets change counts and resolutions, never the look: same exposure, tone map and material models at every level.

## 9. Build order

Each step ends in a correct image, a golden screenshot and timer rows. Do not start a step while the previous one is wrong.

| Step | Adds | The image is correct when |
|---|---|---|
| 0 | Device, swapchain, validation, timers, headless screenshot, shader hot reload, RenderDoc markers | A cleared frame matches byte-for-byte headless and windowed |
| 1 | Bindless, upload ring, render graph, camera, vertex-pulled meshes into a visibility buffer | Triangle-ID colours are stable |
| 2 | Material resolve, thin G-buffer, one sun, GGX, exposure, GT7 tone map | White furnace test passes; grey card reads mid-grey |
| 3 | Mesh shaders, compute culling, two-phase occlusion, LOD | Pixel-identical to step 1 with culling off |
| 4 | Cascaded shadows with caching | No swimming while driving; cached equals uncached |
| 5 | Sky LUTs, day/night, image-based ambient from the sky | Sunrise to night has no jumps |
| 6 | Motion vectors, TAAU, then FSR 3.1.4, dynamic resolution | A static view converges to a 64-sample reference |
| 7 | GTAO, light grid, lamp atlas, headlights | Night street is readable and lamps do not pop |
| 8 | Car paint, glass, interior windows, decals | Turntable matches a path-traced reference |
| 9 | Acceleration structures, probes, radiance cache, gather | Closed room is black; arcades do not leak |
| 10 | Wetness, puddles, screen-space then ray-traced reflections | Mirrored objects align at contact points |
| 11 | Clouds, froxel fog, particles, rain, post effects | Each effect off equals the earlier golden |
| 12 | Async compute, streaming, variable rate, pipeline cache, tuning to the gate | Async on/off are identical; the scripted drives pass |

**The game is presentable from step 6.** If time runs short, drop from the end: variable rate, the High options, cluster LOD, HDR10.

A **reference path tracer** pays for itself from step 8: one ray-query compute shader reusing the material function, accumulating over frames. It answers "is this lighting right?" without opinion.

## 10. Tooling the renderer must expose

- Debug views by name over the control socket: visibility ID, LOD, overdraw, normals, roughness, motion, cascade, probe, radiance cache, ray hit distance, reactive mask, history age, wanted mip.
- Per-pass GPU time, primitives and invocation counts as JSON per frame, both queues on one timeline.
- Deterministic capture: fixed seed, fixed time step, camera path, N warm-up frames, then a PNG and an EXR.
- Image tests with a tolerance (FLIP or mean-squared error), never exact equality once temporal effects are on.
- NaN and Inf detector after passes 6, 9, 10 and 11. One bad pixel spreads through every history buffer.

## 11. Blood specifics

- `pkg/gpu` (pure Blood) already has `FrameRing`, `LeaseTracker` (fence-exact deferred release), `LruIndex` and a simulator. Use the first three for ring buffers, bindless slots and texture eviction. Its Vulkan backend does not exist; we write ours.
- FFI: `extern service` with `@repr(C)` structs. **Watch buffer lifetime:** a Blood buffer can be freed after its last use even if C still holds the address, so `pNext` chains need the documented `defer keep(v)`. This will be the most likely source of crashes.
- Extension entry points come from `vkGetDeviceProcAddr` as function pointers. A small C shim listed in `c_sources` is the simplest route.
- Good model-checking targets (`pkg/verify`), all small finite state machines:
  1. Texture slot life cycle: a slot is never reused while a frame in flight can read it.
  2. Two-queue frame: no pass reads before its writer signals; no deadlock with async on or off.
  3. Swapchain resize, minimise and device-lost sequence.
  4. Static cascade scheduler: every cascade refreshes within a bound.
- Property tests: render graph barriers against a simple hazard model, and meshlet packing round trips.
- Slang: `shader-slang` from nixpkgs (reported v2026.21) compiled a mesh shader and a ray-query compute shader using bindless textures and pointers; both passed `spirv-val --target-env vulkan1.4` [V].

## 12. Risks

| Risk | Early sign | Response |
|---|---|---|
| The budget is estimated, not measured | Step 3 and step 9 timers | Micro-benchmark in step 0: 1 ray per pixel, 3 M triangles, one 1440p RGBA16F pass. Rescale section 4 |
| Scope: many systems, one builder | Step 6 not reached early | Section 9 cut list |
| FSR port has subtle errors | Ghosting on static scenes | Compare with TAAU and the 64-sample reference |
| GI leaks through thin facades | Step 9 closed-room test | Closed BVH shells, probe relocation |
| Denoiser ghosting at driving speed | Smearing behind cars | Cap history, reject on hit distance, use velocity |
| Resizable BAR is off | Slow uploads | Staging ring. Enabling it in firmware is the user's choice |
| Windows drivers never tested here | None until someone runs it | Validation layers clean, no RADV-only extensions, all fallbacks exercised on Linux |
| Compositor or browser uses the GPU | Noisy 99th percentile | Measure headless and in-window |

## 13. Licences

Only these need text shipped in the game's notices:

| Component | Licence | Attribution line |
|---|---|---|
| FidelityFX SDK v1.1.4 (FSR 3.1.4, SPD, denoiser) | MIT | "Copyright (C) 2024 Advanced Micro Devices, Inc." plus the permission notice |
| GT7 tone mapping | MIT | "Copyright (c) 2025 Polyphony Digital Inc." |
| UnrealEngineSkyAtmosphere, if code is reused | MIT | "Copyright (c) 2020 Epic Games, Inc." |
| meshoptimizer | MIT per GitHub | Copy the notice from its `LICENSE.md` |
| XeGTAO | MIT per GitHub | Copy the notice from its `LICENSE` |

Slang is Apache-2.0 with the LLVM exception and is build-time only. MIT condition, quoted: "The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software."

**Do not use:** NRD, RTXGI, RTXDI, DLSS (NVIDIA RTX SDKs licence), FSR SDK 2.x binaries for now, leaked FSR 4 source. Published techniques may be reimplemented from the papers.

## 14. Sources

Fetched in this session:
- GPUOpen: [RDNA Performance Guide](https://gpuopen.com/learn/rdna-performance-guide/), [mesh shader best practices](https://gpuopen.com/learn/mesh_shaders/mesh_shaders-optimization_and_best_practices/), [FSR 3 timings](https://gpuopen.com/fidelityfx-superresolution-3/), [FSR SDK 2.4](https://gpuopen.com/manuals/fsr_sdk/), [FSR 4.1.2 timings](https://gpuopen.com/manuals/fsr_sdk/techniques/super-resolution-ml/)
- [FidelityFX SDK v1.1.4](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/tree/v1.1.4) source, docs and licence; [v2.4.0](https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/tree/v2.4.0) file tree and licence
- SIGGRAPH Advances 2025: [id Tech 8 GI](https://advances.realtimerendering.com/s2025/content/SOUSA_SIGGRAPH_2025_Final.pdf), [MegaLights](https://advances.realtimerendering.com/s2025/content/MegaLights_Stochastic_Direct_Lighting_2025.pdf), [AC Shadows](https://advances.realtimerendering.com/s2025/content/Advances%202025%20-%20Raytracing%20the%20world%20of%20Assassin's%20Creed%20Shadows.pdf)
- SIGGRAPH Advances 2026: [Variable Rate Ray Tracing in Call of Duty: MW4](https://advances.realtimerendering.com/s2026/index.html)
- SIGGRAPH Advances 2023: [Nubis Cubed](https://advances.realtimerendering.com/s2023/Nubis%20Cubed%20(Advances%202023).pdf)
- [Hillaire 2020 paper](https://diglib7.eg.org/bitstream/handle/10.1111/cgf14050/v39i4pp013-022.pdf) and [code](https://github.com/sebh/UnrealEngineSkyAtmosphere)
- [GT7 tone mapping code](https://blog.selfshadow.com/publications/s2025-shading-course/pdi/supplemental/gt7_tone_mapping.cpp), [Filament](https://google.github.io/filament/Filament.md.html), [Lagarde wet surfaces](https://seblagarde.wordpress.com/2013/04/14/water-drop-3b-physically-based-wet-surfaces/), [variable-rate compute in DOOM](https://developer.microsoft.com/en-us/games/articles/2026/04/variable-rate-compute-shaders-doom-the-dark-ages/)
- Khronos: [VK_EXT_present_timing](https://docs.vulkan.org/features/latest/features/proposals/VK_EXT_present_timing.html). [meshoptimizer](https://github.com/zeux/meshoptimizer). [NRD licence](https://github.com/NVIDIA-RTX/NRD)

Seen only as search summaries: [Epic virtual shadow maps](https://dev.epicgames.com/documentation/en-us/unreal-engine/virtual-shadow-maps-in-unreal-engine), [Lumen performance guide](https://dev.epicgames.com/documentation/en-us/unreal-engine/lumen-performance-guide-for-unreal-engine), [DOOM: The Dark Ages GDC session](https://schedule.gdconf.com/session/rip-tear-breaking-down-the-renderingofdoom-the-dark-ages/915274). Epic's Fortnite Lumen post returned HTTP 403.

From memory, not checked: GTAO, two-phase occlusion, McGuire motion blur, interior mapping, histogram exposure, and the hardware figures marked [R]. My search for interior mapping found nothing relevant.
