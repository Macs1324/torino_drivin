# `TTEX`: textures, materials, atlases

File `data/cooked/textures.pak`, magic `TTEX`, version 1. Writer and reader: `cook/asset/tex.blood`. The code wins over this page.
Build: `tools/tex/bake.py`, `draw.py`, `derive.py`, `actors.py` (blocks into `data/cooked/tex`), then `cook-asset textures`.

## Container

A normal `contract/pak.blood` container followed by the pixels, so the tables load without the gigabyte behind them:

1. Read 64 bytes. `head = u64 at 16 + 32 * (u32 at 12)`.
2. Read `head` bytes and hand them to `contract.pak.open`; every section is hashed.
3. Image `i` lies at `data_base + i.offset`, 4096-byte aligned, `i.bytes` long: all levels, largest first, no gaps.

| Kind | Element | Fields |
|---:|---|---|
| 1 `IMAGE` | 64 B | `name off, len u32`, `format u32` (`gpuabi.FMT_*`), `width height mips u32`, `offset bytes hash u64`, `mean f32x3`, pad |
| 2 `TEXT` | 1 B | UTF-8 pool that all names point into |
| 3 `SET` | 24 B | `name off, len`, `albedo normal arm height u32` |
| 4 `MATERIAL` | 64 B | `GpuMaterial` |
| 5 `MATERIAL_NAME` | 8 B | `name off, len` |
| 6 `RECT` | 40 B | `name off, len`, `image u32`, pad, `uv f32x4` (x0 y0 x1 y1), `metres f32x2` |
| 7 `INFO` | 8 B | `data_base`, `data_bytes` |

**Image numbers in sets, materials and rectangles count from 1; 0 means none.**
`IMAGE.hash` is `contract.pak.hash` of its bytes. The renderer may skip the largest levels to save memory.

## Channels

| Name | Format | Content |
|---|---|---|
| `x.col` | BC7 sRGB | Colour; alpha is coverage where the set is a decal or card, else 1 |
| `x.nrm` | BC5 | Tangent-space normal x, y, OpenGL sense (green up). `z = sqrt(1 - x*x - y*y)` |
| `x.arm` | BC7 linear | Occlusion, roughness, metal. For leaves blue is translucency. Roughness of the small levels already holds the lost normal detail |
| `x.hgt` | BC4 | Height 0..1, 1 on top |
| `x.msk` | BC4 | Tiling mask, 1 = effect present |
| `x.dep` | BC4 | Room depth, see below |

## Sets and colour

`TGEO` materials name sets; look the name up in `SET`. `tools/tex/aliases.tsv` also gives the source names used by `cook/mesh/mat.blood` (`Plaster001`, ...).

**A material's `tint` is its average linear colour.** Shade with `texture / mean * tint`, so upload `tint.rgb / IMAGE.mean`. Atlases have mean 1.

| Field | With a texture | Without |
|---|---|---|
| `tint.w` | Factor on ARM roughness | Roughness |
| `params.x` | Factor on ARM metal | Metal |
| `params.y` | Normal strength, 0 means 1 | |
| `params.z` | Relief depth in metres for parallax, 0 means none | |

`GLOW` materials keep colour and cd/m2 in `params`. `model` is that of `docs/formats-geo.md` plus **4 = glass**: clear, reflecting, `tint` is what passes through, drawn in the transparent pass.
Flag bits of car lamps are in `docs/formats-actors.md`.

## Named materials

`tools/tex/materials.tsv`, line order = index. `uv_scale` is repeats a metre with `BOX_UV`; atlas, card and decal materials use the mesh uv.
Roads: `road_slab walk_slab arcade_slab porphyry_setts square_setts river_cobbles asphalt ...`. Walls: `plaster_*` in the palette of `torino-look.md` section 4, `brick_*`, `stone_*`, `granite_*`. Joinery: `shutter_* window_frame door_*`. Metal: `iron_green iron_black brass chrome rail_head ...`.
Add a line at the end; never reorder.

## Fallen leaves and damp

`map/fall` covers the same square as `map/street`, 4096 x 4096 with two channels: red is how thick leaves lie (under crowns, from the trees of the world file), green how wet the paving is round a drinking fountain. `tools/tex/faces.py fall` makes it; `litter` and `damp` in `shaders/material/` read it.

## Atlases

Rectangles are named `atlas/name`.

| Atlas | Names |
|---|---|
| `markings` | Arrows, crossing, stop bar, bus and tram words, bay lines |
| `signs` | Italian road signs, 0.6 to 0.9 m |
| `streets` | 60 marble street plates |
| `shopsigns` | 36 invented shop names |
| `plates` | 128 number plates, 0.52 x 0.11 m. Each holds a letter Italy never issues (I, O, Q, U), so none can be real |
| `graffiti` | 16 tags |

Leaf images `leaf_*` hold four twigs, one a quadrant, stem at the bottom middle of its quadrant. A card uses `uv = (corner + quadrant) / 2`.

## Masks

Blend over plaster and paving with world uv: `streaks` (rain under sills), `grime` (pier feet), `damp`, `salt`, `leaks`, `blend` (wide variation, 8 to 30 m a tile), `puddles`, `dust`, `scratches`, `smudges`.

## Rooms behind windows

In `extras.pak`, baked by `tools/tex/rooms.py` from `data/raw/gen/win`, read by `shaders/material/window.slang`. A room is a box in metres with flat pictures on its six sides and cut-outs that stand in it.

| Set | Cells | Alpha |
|---|---|---|
| `win_walls` | 8 x 8 of 1024 x 768: 0 back walls of homes, 16 back and 32 side walls of shops by trade, 48 floors seen from above, 56 ceilings seen from below | share that glows of itself |
| `win_cards` | 8 x 10 of 768 x 576: 0 furniture, 16 counters and 32 displays by trade, 48 people, 56 hanging lamps, 64 curtains, blinds and things on the sill | coverage |
| `win_glow` | `win_cards` at a quarter of the size, BC4 | share that glows |

- Trades: caffe, libreria, pasticceria, farmacia, tabacchi, sartoria, ottica, enoteca, gelateria, antichita, panetteria, cicli, fiori, musica, osteria, moda. `cook/mesh/trade.blood` uses the same order for the boards outside.
- A cell of cards has a fixed size: furniture 2.8 x 2.1 m, counters 3.2 x 2.4, displays 1.6 x 1.2, a person 1.4 x 2.1, a lamp 0.93 x 1.4 from the ceiling down. People and lamps share a cell by two. Curtains fill the cell as they fill the window.
- `win_walls` has 8 levels and `win_cards` 7, so neighbours never mix; the shader keeps the footprint inside the cell.

Which room it is comes from `GpuInstance.seed` (`cook/mesh/room.blood`): wall, storey and bay. Walls that draw their windows carry the wall's name in the 16 bits of the tangent, in the shell for rays too. So the near window, the far wall and reflections agree on the room and its lamp. Windows without such a seed get a room of their own, repeated every 4.2 m. Hour by hour shares of lit homes and the opening times of shops are at the top of `window.slang`.

## Spike S6

| Measured | Result |
|---|---|
| UASTC level 2 of a 4K colour, 6 threads | 10.3 s, 482 MB |
| Transcode to BC7 | 0.42 s |
| BC7 against the source | slab 42.4 dB, plaster 50.8 dB, largest error 9/255, no visible banding |
| BC5 through UASTC | about 30 dB |
| BC5, BC4 encoded in `texlib.py` | 37.6 dB, 37.0 dB, 0.56 s for 4K |
| A whole 4K set / 2K set / 1K set | 35 s / 8 to 10 s / 2 to 3 s; 1.43 GB peak |

Answer: the pinned `ktx` passes for colour and ARM. Normals, heights and masks skip it and are encoded directly.
