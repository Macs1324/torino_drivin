# City files

Written by `cook-city` (package `cook.city`), read by package `world` and by `cook.mesh`. Container: `contract/pak.blood`.
Little-endian. The code wins over this page: `world/map.blood` (meaning), `world/codec.blood` (bytes), `cook/city/shell.blood`.

Metres everywhere. x = E - 396500, y = H - 238, z = -(N - 4991700), EPSG:32632 and heights above sea level. +y is up, -z is north.

| File | Magic | Data from | Licence |
|---|---|---|---|
| `data/cooked/torino.world` | `TOWR` 1 | Città di Torino, Regione Piemonte | CC BY 4.0 |
| `data/cooked/torino_osm.world` | `TOWR` 1 | OpenStreetMap | ODbL. Never copy its rows into the first file |
| `data/cooked/shell.bin` | `TSHL` 1 | as `torino.world` | CC BY 4.0 |
| `data/cooked/work/city2d.bin` | `TC2D` 1 | both | Input of cook-city only; layout at the end of `tools/geo/cook2d.py`, reader `cook/city/raw.blood` |

Rebuild: `python3 -I tools/geo/cook2d.py` (3 minutes, 0.4 GB), then `build/cook-city` (12 s, 0.8 GB). cook-city ends with checks and fails if one does.

## `shell.bin`

The whole city as one plain mesh in 25 x 21 tiles of 128 m; tile `row * 25 + column` has its north-west corner at (-1664 + 128 column, -768 + 128 row). A triangle belongs to exactly one tile; walls and roofs may hang over its edge by some metres.

| Kind | Element | Content |
|---:|---|---|
| 1 | Tile 32 B | `centre f32x3, first_vertex u32, vertices u32, first_triangle u32, triangles u32, pad u32` |
| 2 | Vertex 20 B | `x y z i16, pad u16, normal_oct i16x2, u v f32` |
| 3 | Triangle 16 B | `a b c u32` from the tile's `first_vertex`; `tag u32` |

- Position = `centre + (x, y, z) / 128`. Neighbouring tiles give shared corners identical positions.
- Normal: octahedral, y is the pole. `n = (u, 1 - |u| - |v|, v)`; if `n.y < 0`: `(n.x, n.z) = ((1 - |v|) sign u, (1 - |u|) sign v)`; normalise.
- Front faces are counter-clockwise.
- `u v`: metres. Ground, ceilings and roofs: world x, z. Walls: distance along the facade from its left end seen from outside, height above the lower foot of the wall. **Not repeated or scaled.** Plain kerbs start `u` at 0 on every piece.
- `tag >> 24` is a `world.MAT_*`, `tag & 0xffffff` an index: a facade for materials 32 to 36, a volume for 37 to 40, else `0xffffff`. Party gables under roofs (34 on a slanted top) carry the volume.
- Windows, doors, cornices and rails are not in it. Tram rails come from `torino_osm.world`.

| Id | Material | Id | Material | Id | Material |
|---:|---|---:|---|---:|---|
| 0 | asphalt | 10 | paved track bed | 34 | party wall |
| 1 | stone slabs (roads) | 11 | top of a low wall | 35 | arcade piers and arches |
| 2 | setts, cubes | 12 | stairs | 36 | shop wall behind an arcade |
| 3 | stone footway | 13 | kerb | 37 | ceiling of an arcade or passage |
| 4 | asphalt footway | 14 | sand | 38 | tiled roof |
| 5 | marble, arcade floor | 15 | sports ground | 39 | flat roof |
| 6 | grass | 16 | bridge deck | 40 | underside and edge of the eaves |
| 7 | earth, gravel, ballast | 32 | street wall | 41 | embankment |
| 8 | courtyard | 33 | courtyard wall | 42 | bridge |
| 9 | water | | | 43 | canopy |

## `torino.world`

| Kind | Record | Bytes | Fields in order |
|---:|---|---:|---|
| 1 | Vertex | 12 | x y z |
| 2 | Tri | 20 | a b c u32, roof f32 (ceiling height, 1e9 = sky), surface u8 (`contract.SURF_*`), flags u8, mat u8, pad |
| 3 | Cell | 16 | tri tris wall walls u32: ranges in 2 and 4. 8 m grid, 400 x 336 from (-1664, -768), row by row |
| 4 | Wall | 32 | ax az bx bz y0 y1 f32, kind u16, pad u16, id u32. Never leaves its cell |
| 5 | Volume | 48 | ring rings u32, base soffit eaves area f32, building src u32, landmark flags u16, floors epoch usage kit u8, seed u32, pad u32 |
| 6 | Ring | 8 | first count u32 in 7 |
| 7 | Ring point | 8 | x z |
| 8 | Facade | 56 | ax az bx bz ya yb low high soffit f32, volume other seed u32, kind kit floors epoch u8, bays street u16 |
| 9 | Tree | 32 | x y z height crown stem f32, species flags u16, seed u32 |
| 10 | Prop | 28 | x y z yaw size f32, kind variant u16, link u32 |
| 11 | Junction | 24 | x y z radius f32, ring count u32 in 12 |
| 12 | Junction point | 8 | x z |
| 13 | Lane | 48 | first count u32 in 14, len width speed f32, next nexts u32 in 15, left right junction u32, name flags u16, turn class u8, group u16 |
| 14 | Lane point | 16 | x y z, distance along the lane |
| 15 | Next | 4 | lane |
| 16 | Place | 20 | x y z radius f32, name u32 |
| 17 | Names | 1 | UTF-8, each ended by a zero; name 0 is empty |
| 18 | Grid | 4 | columns, rows |

`Prop.kind` in the second file: 64 bench, 65 bin, 66 toret, 67 bikes, 68 stop pole, 69 subway, 70 wire pole from OpenStreetMap. 71 shelter, 72 table, 73 parasol, 74 planter, 75 kiosk, 76 container row, 77 post box, 78 meter, 79 bollard, 80 traffic sign, 81 street plate, 82 book stall, 83 lemon tree, 84 flowers, 85 greens, 86 tram stop pole and 87 parked scooter or motorcycle follow from the rules in `cook/city/items.blood`. For 80 `variant` is the sign, for 81 the plate; plates give the height of their middle in `y`. Other variants: 72 with 1 is a laid table, 79 with 1 has a chain to the next bollard, 84 with 1 a chestnut cart, 85 with 1 a market stand, 87 below 6 a scooter, below 13 a commuter, else a motorcycle. Nothing with a foot stands within 1.3 m of the middle of a track: `cook-city` stops if it does (`on_the_rails`).

A lane inside the map that no open lane feeds, or that feeds none, is closed by the cook, so every open lane has a way in and out.

- `Facade`: outside on the left walking from a to b, seen from above. FACE_BACK is the shop wall behind an arcade; the same line usually has a second facade of kind FACE_PARTY for what rises above the arcade.
- `Wall.id`: facade for kinds 0 and 1. For posts the top two bits choose the table: 0 tree, 1 prop, 2 street prop, 3 signal head; the rest is the row.
- `Volume.landmark`: 0 Mole, 1 Palazzo Madama, 2 Palazzo Reale, 3 Gran Madre, 4 San Carlo, 5 Santa Cristina, 6 Porta Nuova, 7 San Lorenzo, 8 Cappella della Sindone, 9 Torre Littoria, 10 Duomo; 0xffff none. To swap in a hand-made mesh leave out walls whose facade has such a volume, and roofs with its number.
- Volumes with flag 32 have a guessed height.
- Lamp props: `variant` 0 = on a wall, 1 = pole; for arcade lamps 0 '700, 1 Casanova or globe, 2 Piacentini, `y` is the ceiling they hang from.

## `torino_osm.world`

| Kind | Record | Bytes | Fields in order |
|---:|---|---:|---|
| 32 | Track | 24 | first count u32 in 33, len f32, next nexts u32 in 34, flags u32 (1 siding) |
| 33 | Track point | 16 | x y z, distance. Centre between the rails, at road level |
| 34 | Track next | 4 | track |
| 35 | Signals | 12 | junction first groups u32 |
| 36 | Head | 24 | x y z yaw f32, group kind u32 (0 post beside the stop line, 1 hung over the lanes) |
| 37 | Stop | 24 | x y z f32, track u32, s f32, name u32 |
| 38 | Crossing | 12 | lane u32, s f32, signalled u32 |
| 39 | Lane tag | 12 | lane u32, speed f32 (0 = keep), group turns u16 |
| 40 | Street prop | 28 | as Prop, kinds from 64 |
| 41 | Wire | 32 | a b f32x3, sag f32, kind u32 (0 contact wire, 1 span) |

`World.load` applies the tags to the lanes and adds posts for street props and heads to the walls in memory.

# The land: trees, landmarks, monuments, the hill and the river front

`data/cooked/land.geo` (`TGEO`, loaded beside `city.geo`) and `data/cooked/land.pak` (its texture sets; `render.Options.land`). `city.geo` holds none of these things, so the two files belong together: an older `city.geo` with `land.geo` shows trees twice.

| Step | Command | Time |
|---|---|---|
| Hill, woods, villas, places of the river front | `python3 -I tools/geo/hill.py` writes `build/land/hill.bin` (needs `data/raw/geo/dtm10_hill.tif`, the topographic database and `data/cooked/shell.bin`) | 25 s |
| Leaves and masonry | `python3 -I tools/tex/foliage.py`, `tools/tex/masonry.py` write `build/land/tex` | minutes |
| Textures | `build/cook-asset land` writes `land.pak` | 20 s |
| Meshes | `build/cook-mesh land data/cooked` writes `land.geo` | 3 s |
| Far hills and Alps | `render/atmos/horizon.py DEM_DIR` writes `horizon.pak`, sunk under the city and the hill | 20 s |

`hill.bin` is a container with magic `THIL`, version 1: 1 tiles (8 u32: first vertex, vertices, first index, indices, material 0 grass, 1 wood floor, 2 water, 3 canopy, 4 road; three spare), 2 vertices (6 f32: place, normal), 3 indices (u32), 4 things (12 f32: x, y, z, yaw, scale or size in x, y, z, slope along x and z, kind, seed, spare). Kinds: 0 grove of 20 m, 1 loose trees, 2 house, 3 flats, 4 single tree, 5 arch of the Murazzi with glass, 6 with shutter, 7 blind bay, 8 coping, 9 rowing boat, 10 barge, 11 rail of the bridge, 12 lamp. Tests: `python3 -I tools/geo/hill_test.py`, `blood test cook.mesh`.
