# Assets: what to ship, where it comes from, what to generate

Date: 2026-12-27. Exact URLs, byte sizes, SHA-256, licence and attribution for every file are in
`docs/research/assets-manifest.tsv` (columns: dest, url, bytes, sha256, licence, attribution). That file is the input of the fetch script in section 9.

"Verified" below means: the URL was fetched without login, the whole file was downloaded, and its size was checked (plus MD5 where the source publishes one). "Previewed" means I also looked at a render or thumbnail. Anything not verified is labelled.

Verification result: 735 of 735 files downloaded, 4.73 GB total (budget 6 GB), 0 failures in the final pass. ZIPs passed a CRC test, GLB headers match file length.

| Group | Files | MB | Licence |
|---|---|---|---|
| tex (Poly Haven) | 108 | 571 | CC0 |
| acg (ambientCG) | 49 | 1328 | CC0 |
| model (Poly Haven) | 253 | 432 | CC0 |
| hdri (Poly Haven) | 13 | 256 | CC0 |
| obj (Objaverse, Khronos) | 45 | 175 | CC-BY 4.0 |
| rocketbox | 139 | 1154 | MIT |
| m2m (Mesh2Motion) | 31 | 2 | CC0 |
| sfx | 65 | 692 | PDM, CC-BY 4.0, Designer's Choice |
| music (FreePD) | 18 | 115 | CC0 |
| font | 14 | 1 | OFL 1.1 |

A complete downloaded copy is at `/tmp/claude-1000/s/421153787305/scratchpad/assets/pack/` (same relative paths as `dest`). Copy it instead of downloading again; it is in session scratch and will not survive a reboot.

## 1. Decisions

| Need | Decision | Why |
|---|---|---|
| Surfaces | ambientCG + Poly Haven, both CC0 | Scanned PBR, stable direct URLs, has near-exact matches for Torino stone |
| Hero cars | `Asti Stradale '89` and `Saba V12 '95` (D. Zhabotinsky), Khronos `CarConcept`, `Gourami` saloon. All CC-BY 4.0 | Interiors; the first two also have separate wheels and doors. Italian character without real badges |
| Traffic | 11 more cars/vans/bus from Objaverse, CC-BY 4.0, 10k-24k triangles (bus 55k, scooter 116k) | One coherent style; paint in its own material on most |
| Modern Torino tram | Procedural. No permissive low-floor tram exists in the sources searched | Section 8 |
| Pedestrians | Microsoft Rocketbox, MIT, 17 avatars and their own mocap clips | Realistic clothing and faces, 8.7k triangles, 80 bones, no retargeting |
| Trees | Procedural generator with scanned leaves and bark | Library trees are 1-2 million triangles each and the wrong species |
| Facades, portici, windows, shutters, railings | Procedural geometry with CC0 tiling materials | No kit matches Torino baroque |
| Sky | Procedural atmosphere + clouds in the renderer; HDRIs only for showroom, fallback and look reference | A static HDRI cannot do day/night or weather |
| Player engine | Real-time synthesis, calibrated against recordings | No permissive on/off-load RPM set found |
| Ambience | Real Torino field recordings (radio aporee, public domain mark) | San Salvario, Galleria San Federico, noon bells: authentic |
| Music | FreePD archive, CC0 | 18 picks, fits menu/cruise/chase/tension |
| Fonts | Barlow, Barlow Condensed, Saira Condensed (OFL 1.1) | Barlow reads as road signage; Saira for speed and numbers |

## 2. Textures (CC0)

Licences:
- ambientCG: "Creative Commons CC0 1.0 Universal License". No attribution required.
- Poly Haven: "Our assets are all licensed as CC0, which is effectively Public Domain". Its API (not the files) asks live-API apps for a "Powered by Poly Haven" credit; we fetch pinned file URLs. Credit both anyway.

URL patterns: `https://ambientcg.com/get?file=<Id>_<1K|2K|4K>-JPG.zip` and `https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/<slug>/<slug>_{diff,nor_gl,arm}_2k.jpg`. Poly Haven `arm` = AO, roughness, metal in R, G, B. Use the GL normal map, not DX.

| Torino surface | Primary | Notes |
|---|---|---|
| "Lose" slabs (Via Roma, portici, pavements) | `PavingStones128` 4K, `PavingStones126B` 4K cracked | Long grey running-bond slabs, 3.5 m tile per site metadata. Best match for Luserna gneiss. Mix the two by world-space mask |
| Smooth dark slabs (arcade floors) | `granite_tile`, `floor_tiles_02` | |
| Porphyry cubes in fans (piazze) | `PavingStones051` 4K | Purple-grey fan. `patterned_cobblestone`, `PavingStones151` as dark and worn variants |
| Square setts, tram corridors | `PavingStones070` | Rails are geometry |
| River cobbles with stone strips | `patterned_cobblestone_02` 4K | Looks like Piedmontese acciottolato courtyards |
| Large setts, embankment (Murazzi) | `cobblestone_large_01` | |
| Kerb | `PavingEdge002` | Has opacity; use as trim |
| Asphalt | `Asphalt025C` 4K, `clean_asphalt` 4K, `Asphalt026C` cracked, `asphalt_02` 4K longitudinal cracks | Blend by lane and wear |
| Stucco, all colours | `Plaster001`, `Plaster003`, `plastered_wall`, `plastered_wall_02`, `plastered_wall_03`, `grey_plaster` | Near-neutral: divide by mean albedo and multiply by a palette colour |
| Damaged stucco | `damaged_plaster` | Lower 2 m and north walls only, through a mask |
| Brick (Palazzo Carignano, Porta Palatina) | `medieval_red_brick`, `church_bricks_03`, `Bricks090`, `Bricks097` | |
| Stone and marble | `large_sandstone_blocks_01`, `marble_01`, `Marble012`, `Marble016`, `Granite001A`, `Granite005A`, `Travertine009` | Granite for portici columns |
| Coppi (terracotta) | `clay_roof_tiles_02`, darker `clay_roof_tiles` | |
| Slate and stone roofs, Mole dome | `roof_slates_03`, `RoofingTiles003` | |
| Shop and cafe interiors | `Tiles074`, `Terrazzo003` | For interior-mapped windows |
| Shutters | `PaintedWood009C` | Tint to dark green (0.05, 0.10, 0.07 linear) or grey-brown |
| Wrought iron, metal | `PaintedMetal004` tinted near-black, `Rust004`, `Metal032`, `metal_plate`, `metal_grate_rusty` | |
| Bark | `bark_platanus` (plane), `bark_willow`, `Bark012` (lime) | |
| Leaves | `LeafSet010` (lobed: plane), `LeafSet023` (heart-shaped: lime), `LeafSet014` (serrated: hornbeam, elm), `LeafSet028` (autumn litter) | Include opacity and scattering maps |
| Park | `leafy_grass`, `Grass001`, `park_dirt`, `forest_leaves_02`, `Gravel040` | |
| Car interior | `Leather037`, `Fabric061`, `Plastic006` | |
| Decals | `AsphaltDamageSet001`, `ManholeCover003`, `ManholeCover008`, `RoadLines010`, `Leaking003`, `GraffitiSet001`, `ChewingGum001`, `Grate001`, `TireTracks001`, `TactilePaving001` | |
| Lens and paint imperfections | `SurfaceImperfections012`, `SurfaceImperfections013`, `Fingerprints009` | Windscreen dust, clearcoat roughness |

Starting palette for stucco (my artistic choice, linear albedo; tune against photos): Torino yellow (0.62, 0.42, 0.16), pale ochre (0.68, 0.53, 0.30), warm grey (0.46, 0.44, 0.40), rose (0.58, 0.36, 0.27), stone trim (0.52, 0.49, 0.43).

Road markings: ambientCG crossings are yellow (US style). Italian markings are white, so draw them as signed-distance decals and use `RoadLines010` only as a wear mask.

Import: BC7 for albedo (sRGB) and ARM, BC5 for normals, BC4 for height, full mips. A 2K material of BC7+BC5+BC7+BC4 is about 19 MB with mips; 65 materials is about 1.2 GB VRAM if all resident, so stream mips and keep only the four 4K ground sets permanently at full resolution. Drop displacement beyond ground materials.

## 3. HDRI (CC0, Poly Haven)

All `https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/4k/<slug>_4k.hdr`, 256 MB together.
- Sky reference: `kloofendal_43d_clear_puresky`, `kloofendal_48d_partly_cloudy_puresky`, `kloofendal_overcast_puresky`, `kloofendal_misty_morning_puresky`, `belfast_sunset_puresky`, `qwantani_dawn_puresky`, `qwantani_dusk_2_puresky`, `qwantani_night_puresky`.
- Garage and menu: `autoshop_01`, `brown_photostudio_02` (2k); outdoor Italian showroom `piazza_martin_lutero`, `piazza_bologni`; night `cobblestone_street_night`.

Do not ship the eight puresky files. Use them to check exposure and sun/sky ratio of the procedural sky.

## 4. Vehicles

Source: Objaverse 1.0 on Hugging Face (not gated, no login), which mirrors Sketchfab models. The dataset index is ODC-By; each object has its own licence. Each GLB embeds author, licence and source in `asset.extras`; the fetch tool should assert `CC-BY-4.0` there. Every GLB I downloaded says CC-BY-4.0 internally. The live Sketchfab API also still says "CC Attribution, downloadable" for all of them except the tram `543c7d26` and parasol `280a65bc`, where I got no answer.

**Limitation: Objaverse copies have textures reduced to 1024 px at most (512 on `2866efdf`, `7fd6e157`, `91b031e0`).** The Sketchfab originals go up to 4096 px but need a login. Fine for traffic; for heroes see fix-up 4.

Current names are fictional marques the author adopted; use them in game.

| Role | File id (prefix of the GLB name) | In-game name | Tris | Structure |
|---|---|---|---|---|
| Hero 1 (start car) | `97b15b06` | Asti Stradale '89 | 22k | 4 wheels, doors with inner cards and glass, engine, interior, clearcoat |
| Hero 2 (unlock) | `3ab97705` | Saba V12 '95 | 25k | 4 wheels, doors, interior, engine |
| Hero 3 (best close-up quality: use for menu, garage and marketing shots) | Khronos `CarConcept` | invent one | 213k | glTF clearcoat, iridescence, transmission, paint variants, named interior parts, steering wheel, pedals, doors |
| Hero 4 (luxury) | `bf29aca0` | Gourami | 108k | No named wheel nodes: split by material and connected component |
| City hatch | `122a22d2` | Milano '95 | 18k | wheels, doors, interior |
| Hatch | `055ff8a2` | Ace '11 | 10k | wheels, doors |
| Coupe | `22abe528` | Sigil '07 | 15k | wheels |
| Saloon | `7fd6e157` | Kiri '10 | 13k | wheels merged: split |
| SUV | `2866efdf` | Urban '10 | 18k | wheels merged: split |
| Old saloons | `5c17c582`, `e2678da9` | Kiri '86, Fairheaven LT '80 | 22k | wheels, doors, interior |
| Rally hatch | `d78bdfc3` | Placeholder MV6 '83 | 13k | wheels |
| Police | `61766c1e` | Fairheaven Cop Cruiser | 24k | wheels, doors; repaint livery |
| Box van | `3be03b6a` | LCT 3000 '07 | 13k | wheels |
| City bus | `14fe03d7` | "Linea" bus | 56k | repaint |
| Scooter | `91b031e0` | generic | 116k | decimate to 15k |
| Heritage tram | `543c7d26` | historic line | 24k | Turin runs historic trams, so an old tram fits |

Traffic mix: weight to Milano, Ace, Kiri '10, Urban, van; American '80s saloon under 2 percent. Vary with paint colour, dirt, plates and wheel swap.

Fix-ups the importer must do:
1. Replace the `Numberplates` atlas with generated Italian-format plates (AA 000 AA, blue side bands). Its current entries are joke and US texts.
2. Remove the `Khronos_C` logo and number plate from CarConcept: its licence says "This license excludes logos and associated trademarks."
3. Repaint police cars as a fictional "Polizia Urbana" (white with a blue band). Do not use Carabinieri or Polizia di Stato marks.
4. The body textures are 1024 px and game-grade. For close-ups drop them where possible: use ambientCG tiling leather, fabric, rubber and plastic by material name, keep only the AO, redraw badges and lamps as vector or SDF decals, and replace paint with a layered clearcoat BRDF (flakes, orange peel), and headlights and tail-lights with parallax or refracted geometry. This is the largest visual gain per hour on cars.
5. Hero 1 and 2 at 22k triangles need crease-aware subdivision once (about 90k) for LOD0. Check silhouettes afterwards.

Risk: hero 1 is described by its author as "based on different versions of first generation Lancia Delta" and hero 2 on the Italdesign Cala. The copyright licence is fine, but the shape resembles real designs. Acceptable for a non-commercial release with fictional badges; before a commercial one, reshape grille and lamps or lead with CarConcept.

Rejected: Khronos ToyCar (toy), Kenney and Quaternius cars (stylised), Lexyc16, 3Duae and karolmiklas cars (real brands), the unityfan777 concept cars (title says CC0, index says CC-BY, one live page now says "Free Standard": inconsistent).

Also rejected for audio: archive.org `car-engines` claims CC0 for 38 named supercar clips with no recordist: provenance not credible.

## 5. Pedestrians (MIT)

Microsoft Rocketbox: `https://raw.githubusercontent.com/microsoft/Microsoft-Rocketbox/master/Assets/...`. The repository is archived (read-only), plain Git, no LFS.
Licence: "MIT License. Copyright (c) 2020 Microsoft" - the full notice must ship in the licences file.

- 17 avatars: 6 women, 6 men, 3 business, 1 police, 1 child. 2048x2048 TGA colour and normal for body and head, plus an opacity texture for hair. Previewed four: realistic, slightly dated; good at street distance.
- Clips in `Animations/`: walk, run, idle, talk, phone, text, sit, umbrella, male and female. Files under `_xy` carry forward motion; `_static` are in place.
- Tested: `assimp export X.fbx X.glb` (nixpkgs assimp 6.0.5) gives `Female_Adult_01`: 8,732 triangles, one skin of 80 joints, 3 materials. `f_walk_neutral`: 1.23 s, full skeleton, same `Bip01` names. Bind clips by node name.
- assimp inserts `$AssimpFbx$` helper nodes; bake them out, or convert with Blender (5.2.3 in nixpkgs, not tested here).
- LODs: 8.7k, 3k, 800, then an impostor. Skin in compute; share poses among distant pedestrians.
- Tint clothing by mask for variety. The repository also has military, fire, medical and construction avatars, not fetched.

Fallback and driver/action clips: Mesh2Motion human animations (31 GLBs, CC0: "The art assets (3d models, rigs, animations) are all licensed under CC0"), including `driving`, `open-door`, `sitting-enter`, `hit-knockback`, `dodge-*`. Different skeleton: retarget offline.

## 6. Street furniture and vegetation

CC0, Poly Haven, glTF 2k (previewed): `street_lamp_01`, `street_lamp_02` (wall), `modular_street_seating`, `outdoor_table_chair_set_01` (cafe dehors), `planter_box_01..03`, `utility_box_01/02`, `water_manhole_cover`, `metal_trash_can`, `trashbag`, `concrete_road_barrier(_02)`, `rollershutter_door`, `rollershutter_window_01/02`, `exterior_aircon_unit`, `modular_electric_cables`, `modular_metal_gutter`, `security_camera_01`, `industrial_wall_lamp`, `large_iron_gate`, `covered_car` (parked-car filler), `shrub_01..04`, `grass_medium_01/02`, `periwinkle_plant`, `dandelion_01`, `potted_plant_01`, small props.

CC-BY 4.0 from Objaverse (credit lines in the manifest): twin-globe lamp `71853da4`, ornate wall lantern `d4006d27`, traffic lights `30f36147` and `9076ce8b` (the second is US yellow: use only as a lens reference), fixed-gear bicycle rack `38c8c08e`, cargo-style tricycle `25aa85ee`, cones and barriers `e03b1d2d`, bench `2ee2bc87`, bollard `1ccd0c76`, awning `e8720eef`, parasol `280a65bc`, equestrian statues `ad3fe053` (Napoleon) and `18ff0691` (Vercingetorix).

Neither statue is Emanuele Filiberto (Piazza San Carlo). Use `ad3fe053` with a new plinth and dark bronze as a stand-in, on the correct footprint; keep it above eye level.

Generate LODs for everything: `street_lamp_01` is 31k triangles, `concrete_road_barrier` 61k, `potted_plant_01` 176k, `shrub_01` 156k. meshoptimizer is in nixpkgs.

`tree_small_02` is 2.06 million triangles; it is in the manifest only as a source for baking branch cards.

## 7. Audio

### Sources and licences
| Source | Licence and credit | Use |
|---|---|---|
| radio aporee on archive.org | Public Domain Mark 1.0; credit recordist and item URL | Torino ambience beds, tram squeal, rain on car |
| Work With Sounds, via Wikimedia Commons | CC BY 4.0: "Work With Sounds project, CC BY 4.0" | NSU Prinz 1200 C, VW Beetle, 2CV and moped engines and horns; MAN city bus; tram interior and doors; police siren; horseshoes on stone |
| The Designer's Choice, Nicholas A. Judy (archive.org) | Item page: CC0 1.0. Bundled License.txt: royalty-free, "games" explicitly allowed, no re-sale of the sounds, no use by "any national government, law enforcement" | Doors, wipers, seat belt, turn signal, window, rain, traffic, SUV starts and passes |
| FreePD (archive.org `freepd`) | CC0; original site closed. The archive item itself has no licence field; a second archive item documents FreePD as "public domain, CC0" | Music |

Treat Designer's Choice under the stricter of its two texts: ship only inside packed banks, never as loose WAV. I preferred files that name the recorder used and excluded its cartoon and "car crash" files, whose origin is unclear.

### Mapping
- City beds: `san_salvario_night_walk`, `galleria_san_federico` (portici and arcades), `open_market`, `noon_bells_sunday`, `salesiani_courtyard`, `rain_one_oclock`. They were recorded in 2020-21, so traffic is light. Listen first and cut 60-90 s loops without intelligible speech; I checked format and duration, not content.
- Traffic layer: Designer's Choice traffic files, low in the mix.
- Trams: `tram_loop_squeal_poznan` for curve squeal, `102Ntram*` for interior and doors.
- Weather: `RAIN*` outside, `RAINGlas_CU_On_Car_Roof` and `rain_on_car_roof` inside, crossfaded by camera.

### Must be synthesised
1. **Player engine.** Sum of firing-order harmonics from a per-cylinder pulse train (exhaust pulse, 4 or 12 pipes as short delay lines with reflection), intake noise gated by throttle, mechanical noise at crank order, then a cabin or exterior filter. Drive by RPM, load and throttle derivative. Overrun: lower pulse gain, random pops above 4,000 RPM after lift. Turbo: noise band around a 6-14 kHz tone following boost, plus a blow-off burst. Fit harmonic levels from the NSU, Beetle and Highlander recordings. 48 kHz, one voice costs well under 1 percent of a core.
2. **Traffic engines.** Same model baked offline to 6 RPM loops per vehicle class; 24 voices.
3. **Tyres.** Rolling: filtered noise whose spectrum depends on surface (asphalt low-pass 1.2 kHz; slabs add a joint impulse train at speed divided by slab length; porphyry a denser one near 10 cm; wet adds high-passed hiss). Skid: two detuned sawtooth-like stick-slip oscillators at 600-1100 Hz, amplitude from combined slip beyond peak grip. This surface-linked sound sells Torino paving more than any sample.
4. **Impacts.** Modal synthesis: 20-40 damped modes per material (panel, bumper, glass, stone, iron), excited by contact impulse; add `METLImpt` and `GLASBrk` for grit.
5. **Italian siren.** Two-tone horn alternating near 392 and 660 Hz with bright odd harmonics. Frequencies recalled, not checked. `WWS_Policecarsiren` is a reference only.
6. **UI.** Short filtered clicks and tuned plucks in one key. **Reverb:** algorithmic, with presets for portici, narrow street, piazza, underpass, driven by ray-cast openness.

### Music
Menu `Epic Character Selection Screen Loop`; cruise and radio `Chill Urban`, `Chill Cool NIght`, `Urban Funk A`, `Urban Soft Groove`, `Electronic Q 80s Incarnate`, `Electronic L Discoed`, `Nightshift`; chase `Chase Pulse Faster`, `Run!`, `Drum n Bass B Drive`, `Action Strike`, `Neon and Kickboxing`; tension `Patron Saint of Heists`, `Tension`, `Thinking Tension A`; colour `Village Tarantella`, `Night in Venice`. Chosen by title and length: I could not listen. Audition before locking. Duck and low-pass by game state, crossfade on bars.

### Sources deliberately not used
- **Freesound**: robots.txt disallows `/search/` for all agents and the whole site for ClaudeBot. It has CC0 recordings titled "Torino, Piazza Castello" (id 276970) and "Torino, Riva del Po 2" (280224, 280225). A person can fetch them by hand. I ran some searches there before reading robots.txt, then stopped; no Freesound file is in the manifest.
- **OpenGameArt**: robots.txt gives a listed set of agents, including Claude-Code, `Disallow: /`. I had already viewed listing pages and probed one file before reading it; nothing from it is in the manifest. It lists CC0 racing-engine loops and synthwave tracks a person may want to fetch.
- **BigSoundBank**: CC0-like licence, but its llms.txt asks agents not to fetch audio files. A person can use its "Download all results" button.

## 8. Procedural specifications for the gaps

**Buildings.** Input: OSM footprint, height, levels. Split each facade into bays of 2.8-3.6 m, floors of 3.4-4.5 m, with a taller ground floor and mezzanine. Parts, each an instanced mesh with 3 LODs: window surround (plain, triangular or segmental pediment), French window with balcony, stone corbels, string course, cornice with modillions, rusticated base, portone. Portici: 4-5 m bay, granite or rendered pillars, round arch or flat lintel (Via Roma is flat and monumental), cross vaults, hanging lanterns, slab floor. Windows: interior-mapped rooms (4 depth layers, random lights at night).

**Shutters.** Persiane: 0.5 x 2.0 m leaf, frame 60 mm, louvres 45 mm pitch at 35 degrees. LOD0 geometry (about 600 triangles), LOD1 normal and AO baked, LOD2 facade texture. Random state per window: 45 percent open flat, 25 ajar, 30 closed.

**Wrought iron.** Balcony panels from curves: vertical bars at 110 mm, C-scrolls from two clothoids, collars, swept with a 12 mm profile. LOD1 as an alpha-tested card with a distance-field mask, so thin bars survive TAA.

**Trees.** Offline tool, results cached. Port the recursive-branch approach of ez-tree (MIT, (c) 2024 Daniel Greenheck, https://github.com/dgreenheck/ez-tree); do not use its textures (separate licence file, not reviewed). Presets: London plane (18-25 m, broad crown, mottled bark), lime (12-18 m, dense ovoid), horse chestnut (large palmate cards), plus small ornamentals. Bake twig cards from the leaf scans at 2K. LOD0 30-50k triangles, LOD1 10k, LOD2 2k, then octahedral impostor. Leaf shading: two-sided with the scattering map. Seasonal tint per instance.

**Low-floor tram.** Three or five articulated modules, 2.4 m wide, 34 m long, about 3.4 m high. Lofted cross-section with rounded shoulders, ribbon windows, plug doors, LED line display, pantograph, bogie skirts. Fictional livery: ivory and blue. 30k triangles, instanced modules. Add catenary wires between poles or facade rosettes: they define the look of Via Po.

**Landmarks.** Mole Antonelliana, Palazzo Madama, Gran Madre, San Carlo and Santa Cristina, Porta Nuova: hand-authored parametric scripts, not downloads.

**Dirt and wetness.** Runtime masks from curvature, height above ground, sky occlusion and exposure to rain. Puddles from the height map plus low-frequency noise.

**Small Torino props to model.** "Toret" green drinking fountain with a bull's head (about 1.1 m), yellow-blue tram stop sign, blue parking signs with a fictional operator, octagonal news kiosk, cylindrical litter bin, dissuasori (bollards with chain). Each is under a few hundred lines of generator code.

**Shop signs.** Invented names only, set in OFL fonts. No real brands.

## 9. Fetch script

Run in the dev shell. Resumable, checks SHA-256, serial per host where the host rate-limits.

```sh
#!/usr/bin/env bash
# usage: fetch-assets.sh docs/research/assets-manifest.tsv assets/raw
set -euo pipefail
manifest=$1 root=$2 fail=0
while IFS=$'\t' read -r dest url bytes sha licence attribution; do
  out="$root/$dest"
  if [ -f "$out" ] && [ "$(sha256sum "$out" | cut -d' ' -f1)" = "$sha" ]; then continue; fi
  mkdir -p "$(dirname "$out")"
  curl -gfsSL --retry 5 --retry-delay 10 --retry-all-errors -A "asset-fetch/1.0" -o "$out.part" "$url" \
    && [ "$(sha256sum "$out.part" | cut -d' ' -f1)" = "$sha" ] \
    && mv "$out.part" "$out" || { echo "FAIL $dest" >&2; fail=1; }
  case $url in *wikimedia*) sleep 3 ;; esac
done < <(tail -n +2 "$manifest")
exit $fail
```

Observed: wikimedia answered HTTP 429 at 6 parallel connections; archive.org is slow (minutes for a 40 MB file). Everything else was fast. Keep `assets/raw` out of Git and commit the manifest. Generate `CREDITS` and the in-game credits screen from the last two columns.

## 10. Attribution text to ship

- CC-BY 4.0 models: `"<title>" by <author> (<url>), licensed under CC BY 4.0 (https://creativecommons.org/licenses/by/4.0/). Modified.` One line each, titles and authors in the manifest.
- `Car Concept (c) 2024 Darmstadt Graphics Group GmbH, model and textures by Eric Chadwick, CC BY 4.0. Logos removed. Modified.`
- `Pedestrians: Microsoft Rocketbox, MIT License, Copyright (c) 2020 Microsoft` plus the full MIT text.
- `Recordings: Work With Sounds project, CC BY 4.0, via Wikimedia Commons.`
- `Field recordings: radio aporee contributors (public domain mark)`, with names from the manifest.
- `Sound effects: The Designer's Choice, Nicholas A. Judy.`
- Fonts: ship each `OFL.txt`. Fonts may be bundled but not sold alone.
- Courtesy (not required): ambientCG, Poly Haven, Mesh2Motion, FreePD.
- If the tree generator is ported: ez-tree MIT notice.

## 11. Limits of this check

- Licences are as declared by uploaders. Objaverse and archive.org uploads can be wrong; I rejected the ones that looked it.
- I did not listen to any audio. I previewed car, furniture and texture thumbnails, not every file in the engine.
- The Rocketbox test covered one avatar and one clip.
- Nothing was loaded in the game renderer.
