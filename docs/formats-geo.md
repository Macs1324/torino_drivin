# `TGEO`: meshes, meshlets, instances

Files `city.geo` and `actors.geo`. Container: `contract/pak.blood`, magic `TGEO`, version 1. Records: `abi/gpu.abi`.
Writer, reader and packer: `cook/mesh/geo.blood`, `cook/mesh/pack.blood`. The code wins over this page.

## Sections

| Kind | Name | Element | Content |
|---:|---|---|---|
| 1 | `VERTEX` | `GpuVertex` 16 B | Vertices, stored per meshlet, so a meshlet's vertices are consecutive |
| 2 | `TRIANGLE` | u32 | Three local vertex numbers: `a \| b << 8 \| c << 16` |
| 3 | `MESHLET` | `GpuMeshlet` 32 B | At most 64 vertices and 64 triangles |
| 4 | `MESH` | `GpuMesh` 48 B | |
| 5 | `INSTANCE` | `GpuInstance` 64 B | Static instances, sorted by cell |
| 6 | `CELL` | `GpuCell` 32 B | At most 64 instances each |
| 7 | `MATERIAL` | `GpuMaterial` 64 B | |
| 8, 9, 10 | names | u8 | Mesh, material and texture-set names. UTF-8, one a line, in index order |
| 11 | `LIGHT` | 32 B | Lamps that never move: `pos f32x3, lumens f32, dir f32x3, kelvin f32`. `dir` 0,0,0 = shines all round |
| 12, 13, 14, 15 | shell | | Vertices 16 B, indices u32, one info u32 a triangle, `ShellTile` 32 B |
| 64 and up | extra | any | Owned by other writers, for example bone weights |

A reader may skip any kind it does not know. Empty sections are present with count 0.

## Vertex

| Word | Low half | High half |
|---|---|---|
| `pos_xy` | x i16 | y i16 |
| `pos_z_tangent` | z i16 | tangent: bits 0-14 angle, bit 15 set when the bitangent is flipped |
| `normal` | octahedral x snorm16 | octahedral y snorm16 |
| `uv` | u f16 | v f16 |

```text
position  = mesh.origin + scale * (x, y, z)
normal    = oct_decode(normal)                      // z = 1-|x|-|y|; t = max(-z,0); xy -= t*sign(xy); normalise
s = n.z < 0 ? -1 : 1;  a = -1/(s + n.z);  b = n.x*n.y*a
b1 = (1 + s*n.x*n.x*a, s*b, -s*n.x);  b2 = (b, s + n.y*n.y*a, -n.y)
tangent   = b1*cos(w) + b2*sin(w),  w = angle * 2*pi / 32768
bitangent = cross(normal, tangent) * (bit15 ? -1 : 1)
```

The basis uses the decoded normal. Front faces are counter-clockwise. Texture v grows downwards in the image and upwards on walls, so walls have negative v above the ground.

## Mesh and meshlet

- `origin` is the centre of the bounds. **`scale * 32767` is the radius of a sphere around `origin` that holds every vertex.** Use it for instance culling.
- `first_meshlet[l]` and `meshlet_count[l/2]` (low half for even `l`) give level `l`. Levels never share meshlets.
- `lod_error` holds the error of LOD 1 and LOD 2 in metres before the instance's own scale. LOD 3 is at most `4 * lod_error[1]`.
- `counts` = vertices | triangles << 8 | material << 16. A mesh can use many materials; a meshlet has one.
- `centre_xy`, `centre_z_radius`: i16 position in mesh units, then radius u16 in the same units.
- `cone`: axis xyz and cutoff as snorm8. Cull when `dot(centre - eye, axis) >= cutoff * |centre - eye| + radius`. Do not cull two-sided or foliage materials this way.

## Instance

`transform` is three rows of a 3x4 matrix: `p' = (row0.xyz . p + row0.w, ...)`. Scales may be non-uniform; use the inverse transpose for normals.
Mirrored instances (negative determinant) do not occur.
`tint` is linear RGB in 8 bits with alpha 255, red in the low byte; it multiplies materials that have `MODEL_TINT`. `seed` feeds every random choice of the shader (lit windows, dirt).
`flags`:

| Bit | Name | Meaning |
|---:|---|---|
| 1 | `INST_NO_SHADOW` | Casts no shadow (wires) |
| 2 | `INST_MODULE` | Part of a facade. Not drawn beyond 250 m |
| 4 | `INST_SWAY` | Sways in the wind (trees) |
| 8 | `INST_FAR` | Far walls of one shell tile. Drawn only beyond 250 m |
| 16 | `INST_SIGNAL` | `seed` is the signal group of `torino_osm.world`. Materials `light_red`, `light_amber`, `light_green` glow by its state |

All instances of a cell share their flags, and `GpuCell.flags` repeats them, so whole cells can be dropped. Tiles are 128 m wide: compare the distance for each instance, not each cell, when choosing between bits 2 and 8.

## Material

`albedo normal arm height` are line numbers in the texture-set name section; line 0 is a dummy and means "none". All four usually name the same set, for example
`plaster`: the loader maps set name and channel to a sampled-image index and patches the numbers before upload.
`tint` is linear base colour. With a texture it multiplies `texture / mean(texture)`, so `tint` alone is the average colour. `tint.w` is roughness when `arm` is 0, otherwise a factor on it.
`params.x` is metalness for untextured materials. For `GLOW` materials `params` is linear colour and cd/m2.

`model`: low byte 0 standard, 1 car paint, 2 window (interior mapping, uv spans the pane group 0..1), 3 foliage (two-sided, light passes through). Flags:

| Bit | Name | Meaning |
|---:|---|---|
| 256 | `TINT` | Multiply by the instance tint |
| 512 | `TWO_SIDED` | Do not cull back faces |
| 1024 | `ALPHA_TEST` | Discard where the albedo alpha is under 0.5 |
| 2048 | `GLOW` | Emits light at night |
| 4096 | `BOX_UV` | Mesh uvs are metres along the surface; repeat with `uv_scale` |
| 8192 | `WORLD_UV` | Ground: take world x and z in metres times `uv_scale` instead of the vertex uv. The stored uv is relative to the tile, and 16 bits leave it steps of 3 cm |
| 16384 | `FACADE` | Far wall that draws its own windows, below |

`FACADE` with type 2: `uv.x` counts bays and `uv.y` storeys; below 0 is the ground floor, -1 at the pavement. With `c = (fract(u) - 0.5, fract(v) - params.z)`,
the opening is `0 < c.y < params.y` and `|c.x| < params.x`: glass in the inner half, shutters beside it. Shops fill `|c.x| < 0.33`, `-0.8 < uv.y < 0`.

A far wall of the city must look like the parts it stands in for: from 244 to 256 m they fade over into each other. What the parts roll (shutters,
blinds, lit rooms, shops, balconies, paint) the shader rolls again from the same numbers, so change both or none:

- The tangent's 16 bits are `wall_bits` in `cook/mesh/room.blood`: key 12, bays a room, two windows a bay, few shops.
- The low 4 bits of both halves of the coded normal are eight more, `told_normal`: on the ground floor paint 3, a door, the bay of the gate or door 4;
  above it paint 3, over an arcade, storeys 4. The triangles of a wall are split at the first storey.
- `params.w` = type + 8 x the first of the kit's four rows of storeys. The rows are materials that nothing is made of, written by `storey_row`: size and height of
  the opening, colour of the shutters and how they shut, head, balcony, slot.
- Materials 146 to 173 are the far walls of the kits that had none (T, U, Y, Z in six colours; K, V, W, S). Shell materials must stay below 256.

## City

`cook-mesh city data/cooked` reads `shell.bin`, `torino.world` and `torino_osm.world`, and writes `city.geo`. Coordinates are those of the world file.

- `tile/N` holds ground, roofs, courtyards and every wall without modules. It is always drawn. `tile/N/far` holds the walls that modules cover. One level each, `scale` 1/128 m, so neighbouring tiles meet without cracks.
- Facade parts are named after their kit: `A/arcade`, `A/vault`, `A/s0/triangle/open` (storey, window head, shutters), `A/cornice`, `A/shop0.1`. Kits: A Piazza Vittorio, B Via Po, C San Carlo, D1 and E Via Roma north and south, F eclectic, G side street, H river, N modern, M monument, P plain portico. R Palazzo Reale, L Torre Littoria (brick), S churches, K Palazzo Carignano (brick, also the Museo Egizio). V and W are medieval brick, W with forked battlements (Borgo Medievale); Y is Liberty, with curved iron and floral reliefs; Z is the court with iron galleries, given to court walls that face an open carriage gate. R, L and S are chosen by `own_kit` in `cook/mesh/town.blood`, not by the world file. Shops come in four series, `A/shop0.0` to `A/shop0.3`.
- Landmarks: `landmark/mole` and so on, nineteen in all, the last three the roofs of the Castello del Valentino, the Porte Palatine and the front of the Teatro Carignano, which stands before a wall that stays; `Town.landmark` says which volumes each replaces. `duomo`, `reale_gates` and `littoria_mast` replace none, they stand before or on what the survey has.
- `eaves/far` is the cornice of a wall from 250 m on, one instance a wall with flags 8 and 1, so that a palace keeps its edge when its parts go.
- `plate/0` to `plate/59` are the street plates of the `streets` atlas, in its order.
- `Facade.low` lies 0.3 m under the lowest ground anywhere along the wall, not only at its corners; the stone `foot` of a near front reaches down to it.
- The glazed galleries (`HALLS` in `cook/mesh/hall.blood`) are found by their position: volume numbers change whenever the map does.
- A party or court wall gets modules when it is seen from a street: over a portico, over a lower part of its own house, on a landmark, or when it shares a corner with a street front.
- `sight.blood` asks the world file what a walker sees of each wall and how high the ground before it lies. A low wall in sight gets `yard/*` parts (gates, garages, ivy, posters, a tiled coping), and the cook stops when one is left bare. A door goes down or up to the pavement of its bay; ground deeper than 0.3 of the ground floor gets a window instead.
- `Q/courses0` to `9` are the stone courses around each kind of front of the rustic ground floor Q. They stand level along the whole wall, while the front itself goes up and down with the pavement.
- `shop9` is the door of a house of flats (`entry.blood`): bells with names, plates, a number. Parts with flag 2 never fade before the lens, so all of it can be read at half a metre.
- The ground knows two made levels: the terrace of the Cappuccini (`TERRACES` in `cook2d.py`, zone 4: level but for a blend at its gate) and the platform of the Duomo with its steps (`PODIUM` there and in `cook/city/ground.blood`, both must say the same).
- `cook/city/lamps.blood` adds lamps along park paths (every 23 m), on the quays (27 m), on the terrace and in courts one can enter.
- In a facade part x runs along the wall, y up from the ground (or from the foot of the storey), and +z out of the wall. Props, trees and the tram face -z.
- `tram/whole` and `tram/end`, `tram/middle`, `tram/joint` have no instances: the game moves them. So do bare trees `tree/<species>/bare`.
- Shell sections 12 to 15 are the same surface for ray queries: every wall, also where modules stand, without the walls that landmarks replace. Vertices are in 1/128 m around `ShellTile.origin`; indices count from the first vertex of the file. Info word = material | owner << 8, where the owner is the facade (walls) or volume (roofs) number in `torino.world`.

## `THIL`: hill and suburbs

`build/land/hill.bin`, written by `tools/geo/hill.py`, read by `cook/mesh/hill.blood`. Container `contract/pak.blood`, version 1.

| Kind | Element | Content |
|---:|---|---|
| 1 | 32 B | Tiles of the hill: first vertex, vertices, first index, indices, material, three spare |
| 2 | 24 B | Position and normal, six f32 |
| 3 | u32 | Indices |
| 4 | 48 B | Things: x, y, z, yaw, width, height, depth, slope along x, slope along z, kind, seed, spare |
| 5 | 16 B | Tiles of the suburbs: first wall, walls, first corner, corners |
| 6 | 32 B | Walls: ax, az, bx, bz, low, high, kind, seed. Kinds: house, flats, works |
| 7 | 16 B | Corners of roofs, three a triangle: x, y, z, kind |
