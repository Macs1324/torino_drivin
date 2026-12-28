# `actors.geo` and `TANM`: vehicles, people, clips

`data/cooked/actors.geo` is a normal `TGEO` file (`docs/formats-geo.md`) with extra sections. `data/cooked/anim.pak` has magic `TANM`, version 1.
Code: `cook/asset/cars.blood`, `people.blood`, `actors.blood`, `anim.blood`. The code wins over this page.
Build: `tools/tex/fbx.sh`, `tools/tex/actors.py`, `tools/gen/people.py`, then `cook-asset textures people actors anim`. Pictures without a GPU: `tools/tex/look.py cars|people out.jpg`.

## Vehicles

Metres, nose to -z, wheels on y = 0, origin on the ground midway between the axles. Meshes `NAME_body`, `NAME_glass`, `NAME_interior`, `NAME_wheel_front`, `NAME_wheel_rear`.

* Wheel meshes are centred on the hub and shaped for the **left** side. For the right side turn them by pi about y. Hubs stand at `(-+track/2, radius, -+wheelbase/2)`.
* Scooter and old tram are one body: wheelbase, track and radius are 0 and the wheel meshes are `0xffffffff`.
* `car_paint` is `CAR_PAINT | TINT`: white times the instance colour. Police, hatch and bus textures carry their own paint.
* Glass is material model 4 (`cook.asset.MODEL_GLASS`): transmission colour in `tint`, no texture.
* Lamps are `GLOW` materials with a class in bits 16..18 of `model`: 1 head, 2 tail and brake, 3 turn, 4 cabin. `params` holds colour and cd/m2 when lit; `tint` and the texture show the unlit lens. Proposed switch: `GpuInstance.flags` bit `7 + class`. A turn lamp serves both sides; tell them apart by the sign of x in the shader.
* `plate_0` .. `plate_127` are number plates, 0.52 x 0.11 m, facing +z. Put one at each plate place; turn the front one by pi. A place of 0 0 0 means no plate.

| Section | Element | Fields |
|---:|---|---|
| 64 `CAR` | 128 B | mesh ids `u32x5` (body, glass, interior, wheel front, wheel rear), then f32: wheelbase, track x2, radius x2, tyre width x2, length, width with mirrors, height, clearance, nose z, tail z, head lamp xyz, tail lamp xyz, front plate xyz, rear plate xyz, 0, 0 |
| 65 | 1 B | car names, a newline after each |
| 66 `PERSON` | 32 B | `mesh, first weight, first vertex, vertices, first joint u32`, `pelvis height, height f32`, 0 |
| 67 | 1 B | person names, a newline after each |
| 68 `JOINT` | 64 B | inverse bind as 4 columns of 3 f32, `offset f32x3` in the parent, `parent i32` (-1 for the pelvis) |
| 69 `WEIGHT` | 8 B | `joint u8x4`, `weight u8x4`, sum 255 |

Lamp places are for the right side; mirror x for the left. `data/cooked/cars.tsv` has the measures as text.

## People

52 joints, same order for everyone (`joint_names()` in `people.blood`), parents first. Feet on y = 0, facing -z, about 1.8 m tall; the child is 1.43 m.
Weight of vertex `v` of the geometry file: `weights[v - first_vertex + first_weight]`, all levels included. Sets with hair or glasses are alpha tested and two-sided.

`v' = sum(weight/255 * skin[joint] * v)` with `skin = world * inverse_bind`, `world = parent.world * (rotation, offset)`. The pelvis takes its place from the clip, times `person.pelvis / clip.pelvis`.

Materials of people: model 8 is a body, 9 a head, 10 cards of dark hair. The alpha of a body's colour map says what a texel is (0 skin, 0.5 trousers and shoes, 1 top), that of a head marks dark hair; `tools/tex/actors.py` makes both. `person()` in `surface.slang` dyes the marked parts from the instance's `seed`; `params[2]` is their mean luminance, 0 keeps the clothes as they are. Skin goes to the G-buffer as model 7.
The last 12 people, `Coat_*`, are made from the paid models in `data/raw/gen/people` by `tools/gen/people.py`: it stands them on the skeleton of a donor avatar, weighs them and writes four levels and three pictures (`people.pak`). They are one piece of model 11, whose alpha says 0 skin, 1/3 hair, 2/3 other clothes, 1 the coat. `tools/gen/people.tsv` lists them; its last column is the hem of a short jacket.

The order of `PEOPLE` plus that list in `cook/asset/actors.blood` is the order of `CROWD_OF` and `is_woman` in `traffic/people.blood`.

Things in hands are the meshes `thing_umbrella`, `thing_bag`, `thing_phone`; `thing_taxi` is the sign on a taxi. `sitter_0` to `sitter_14` are people without bones, hips at the origin, in `*_seated` materials with dimmer skin: 0-3 drive, 4-6 ride a scooter, 7-11 sit, 12-14 stand and hold a rail.

## `TANM`

| Section | Element | Fields |
|---:|---|---|
| 1 `CLIP` | 24 B | `name off, len`, `first frame, frames u32`, `speed m/s f32`, `pelvis height f32` |
| 2 `TEXT` | 1 B | names |
| 3 `ROT` | 8 B | 52 a frame, quaternion x y z w as i16 / 32767 |
| 4 `ROOT` | 16 B | pelvis place xyz over the moving origin, distance travelled |

30 Hz. Every clip loops: the last frame equals the first in place, and nearly in rotation. Walks and runs stay over the origin; move the instance by `speed * person.pelvis / clip.pelvis`, or play at `wanted / that` rate.
Clips: `m_` and `f_` with `walk`, `run`, `idle`, `look`, `sit`, `table`, `talk`, `listen`, `phone`, `text`, `bag`, `umbrella`; variants end in `_1`, `_2`. `Clips.sample` allocates nothing.
