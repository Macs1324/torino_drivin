# `TFNT` and `TMAP`: type, strings and the map

Both use the `contract/pak.blood` container. Readers: `front/pack.blood` (`front.load`) and `front/citymap.blood` (`front.load_map`). The code wins over this page.

    python3 front/tools/pack.py [out]   # fonts, front/data/strings.txt -> data/cooked/front.pak and front/keys.blood
    python3 front/tools/map.py [out]    # city open data -> data/cooked/map.pak

`pack.py` needs numpy, pillow and fonttools. Run it after every change to `strings.txt`: the pack holds a stamp of the string list, and `load` refuses a pack that does not match `front/keys.blood`.

## `front.pak`, magic `TFNT`, version 1

| Kind | Element | Fields |
|---:|---|---|
| 1 `FONT` | 48 B | `em_px range_px ascent descent cap x_height f32`, `first_glyph glyph_count first_kern kern_count u32`, 8 B pad |
| 2 `GLYPH` | 40 B | `code page u32`, `advance f32`, `x0 y0 x1 y1 f32` (em, y down from the baseline), `u0 v0 u1 v1 u16` (texels), pad |
| 3 `KERN` | 8 B | `left right u16` (glyph within the font), `adjust f32` (em), sorted |
| 4 `PAGE` | 16 B | `width height u32`, `offset u64` into `TEXEL` |
| 5 `TEXEL` | 1 B | R8 distance field, 128 = edge, `range_px` texels from 0 to 255 |
| 6 `STRING` | 16 B | `it_off it_len en_off en_len u32` |
| 7 `TEXT` | 1 B | UTF-8 pool |
| 8 `STAMP` | 4 B | hash of the string list |
| 9 `CREDITS` | 1 B | UTF-8 lines; `#` starts a heading |

Fonts: 0 numeral, 1 title, 2 card, 3 body, 4 label, 5 subtitle (all Saira), 6 wordmark (Michroma). Digits of equal width are at U+E030 to U+E039.
String ids are the `S_*` constants. Mission `n` (from 1) owns 16 ids from `1000 + 16 * (n - 1)`: title, summary, then objectives.

## `map.pak`, magic `TMAP`, version 1

Metres, x east and z south, the same origin as the world.

| Kind | Element | Fields |
|---:|---|---|
| 1 `POINT` | 8 B | `x z f32` |
| 2 `ROAD` | 12 B | `first count u32`, `class name u16` |
| 3 `TRI` | 28 B | `kind u32` (0 block, 1 water, 2 park), three `x z f32` |
| 4 `LABEL` | 24 B | `x z angle length f32`, `name class u32` |
| 5 `NAME` | 8 B | `off len u32` |
| 6 `TEXT` | 1 B | UTF-8 pool |
| 7 `PLACE` | 8 B | `x z f32`, ten places to discover |
| 8 `EDGE` | 20 B | `kind u32`, `ax az bx bz f32`; the area lies right of a to b |

## How the renderer draws a `UiList`

Triangles in order, after tone mapping, in display space, straight alpha: `out = lerp(out, rgb, a * coverage)`. `rgba` has red in the low byte. Clip rectangles are pixels.

| Mode | Coverage and colour |
|---|---|
| `UI_IMAGE` | Image 0 is solid white and ignores `u v`. Otherwise `texel * rgba`. |
| `UI_SDF` | `coverage = clamp((d - 0.502) * range + 0.5, 0, 1)`, `d` the bilinear R8 sample, `range = 8 * (screen pixels per texel)`, at least 1, from the derivatives of `u v`. |
| `UI_BLUR` | `rgb = lerp(blurred scene, rgba.rgb, rgba.a)` at `coverage = u`. The blur is about 24 px at 1440 lines. |

Image numbers come from `Front.pen.slots`: the renderer registers the pages of `front.pak` (and any thumbnails) and writes its own numbers there.
`tests/run/F/shots/raster.blood` implements exactly this on the CPU and is the reference picture for a shader.
