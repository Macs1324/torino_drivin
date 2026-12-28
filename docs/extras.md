# Extras: generated models, pictures, music and voices

Files: `data/cooked/extras.geo` (TGEO), `extras.pak` (TTEX), `extras_sound.pak` (TSND). Formats are those of `actors.geo`, `textures.pak` and `sound.pak`. Nothing in the game loads them yet; the hooks are below.
All of it was made with generators on fal.ai from generic prompts. Every name is invented. Licence rows: `data/manifest/gen.tsv`.

## Hooks

- **I, R3:** add `extras.geo` to the geo list in `game/main.blood`, and let `render.Options` take a second texture pack. Set names do not clash with `textures.pak`. An image is loaded only if a material or a named lookup asks for it.
- **R3, R2:** interior windows read sets `rooms` and `shops`. `rooms2` and `shops2` have the same 4 x 4 layout and can take their place. `rooms2_night` and `shops2_night` are the same rooms with the lamps on: when a window is lit, sample the night picture at the same place instead of tinting the day one. A cell of `rooms2` is 512 px, so there `log2(grad * 1024)` picks one level too coarse; use 512.
- **S, G:** `Bank` stops at 41 clips. Read `extras_sound.pak` as a second bank, or grow the table to 170. Ids do not overlap `sound.pak`.

## W2: models in extras.geo

Metres. Statues and props stand on y = 0 and look towards -z. Wall pieces have the wall at z = 0 and come out towards +z. All have four levels.

| Mesh | Size (w x h x d) | Triangles | Where |
|---|---|---|---|
| `statue/rider` | 1.8 x 4.4 x 4.5 | 90 000 | Piazza San Carlo, on the 4.1 m plinth, in place of `horseman`. A free study of an armoured rider, not a copy of the real bronze |
| `statue/faith`, `statue/religion` | 2.4 x 5.4 x 3.1 / 2.8 | 64 000 | The two seated figures on the steps of the Gran Madre |
| `statue/tamer` | 1.8 x 3.6 x 3.8 | 64 000 | Gate of Palazzo Reale; use twice, one turned |
| `statue/cavalry` | 1.2 x 3.9 x 3.0 | 72 000 | Monuments in Piazza Castello |
| `statue/bearer`, `statue/statesman` | 1.1 x 3.2, 1.1 x 3.0 | 56 000, 48 000 | Monuments of standing figures; bring your own plinth |
| `statue/river` | 3.4 x 1.9 x 1.3 | 60 000 | Fountains in Piazza CLN |
| `prop/toret` | 0.38 x 1.1 x 0.46 | 16 000 | In place of `toret` |
| `prop/lemon`, `prop/vase` | 1.1 x 1.7, 0.7 x 1.45 | 26 000, 12 000 | Café terraces; roof and park balustrades |
| `prop/flowers`, `prop/greens` | 2.4 x 2.0 x 1.7, 2.2 x 1.5 x 1.1 | 45 000, 40 000 | Flower and vegetable stalls. Few at a time: coarse levels keep 15 000 and 5 700 |
| `wall/portal` | 3.7 x 5.2 x 0.6 | 36 000 | Palace doors on the noblest facades |
| `wall/mask`, `wall/cartouche` | 0.5 x 0.62, 1.3 x 1.7 | 9 000, 14 000 | Keystones; above portals and balcony doors |
| `wall/capital` | 0.71 x 0.74 x 0.71 | 24 000 | Columns 0.5 to 0.65 m thick. Centred on the axis, foot at y = 0 |
| `front/caffe` `libreria` `pasticceria` `farmacia` | 4.2 x 3.7 to 3.9, 0.3 out, 0.9 in | 4 500 | Whole shopfronts. Leave a hole 4.0 m wide, 3.6 m high and 1 m deep in the wall, or the recessed door is hidden |
| `sign/*` (12) | 3.6 x 0.6 x 0.07 | 10 | Boards above plain shops: `caffe libreria pasticceria farmacia tabaccheria sartoria ottica enoteca gelateria antichita panetteria cicli` |
| `poster/*` (12 small, 6 large) | 0.7 x 1.05, 1.2 x 1.8 (picture) | 58 | Framed. Small: `jazz cioccolato locandiera libri barocco tram amaro caffe circo coppa cinema ballo`, under the arcades and at theatres. Large: `gelato ottica cicli gomme olio musei`, tram stops |
| `wall/ghost_*` (4) | 3.2 x 3.2 | 2 | Faded painted advertising with ragged edges (alpha test) for blind gables: `vermut pneumatici cioccolato sartoria` |

The pane of a `front/*` uses window model 2 with set `shops2`; `GpuInstance.seed` picks the shop. Seeds whose lamp also comes on early at dusk:

| Shop | Seeds | Shop | Seeds |
|---|---|---|---|
| café | 88, 205, 231 | wine | 43, 69, 87 |
| books | 13, 33, 83 | antiques | 56, 82, 91 |
| bakery | 42, 55, 58 | barber | 34, 68, 72 |
| pharmacy | 23, 26, 147 | florist | 117, 154, 155 |
| pastry | 94, 114, 119 | luthier | 38, 113, 176 |
| tailor | 93, 99, 135 | trattoria | 10, 39, 47 |
| fashion | 7, 35, 48 | gelato | 129, 156, 214 |
| hats | 45, 70, 90 | toys | 46, 71, 73 |

## G: key art

Sets `art_menu art_san_carlo art_murazzi art_quadrilatero art_valentino art_tram art_results`: sRGB, 2560 x 1440, 3 levels. `art_menu` is the title, `art_results` the results screen, the rest are loading pictures for their district.
They are illustrations. Never show them as gameplay or in a list of screenshots.
Calm areas for text: `menu` left third; `results` lower right; `san_carlo` sky and lower third; `tram` lower left. `murazzi` and `valentino` have a painted paper border, so do not crop them.

## S and G: sound

48 kHz, QOA. The stored gain brings each clip to -23 LUFS, and each spot sound to a -6 dB peak. Loops are already joined; play them whole.

| Id | Clip | s | Use |
|---|---|---|---|
| 41 to 43 | `valentino_1..3` | 149, 139, 149 | Valentino FM |
| 44 to 46 | `officina_1..3` | 140, 139, 140 | Officina 1899 |
| 47, 48 | `murazzi_1..2` | 147, 148 | Radio Murazzi |
| 49 | `menu_theme`, loop | 94.8 | Title and menus |
| 50 | `chase_theme`, loop | 81.1 | Chase, up to two stars |
| 51 | `pursuit_theme`, loop | 91.5 | Chase, three stars and more |
| 52 | `results_theme`, loop | 71.1 | Results |
| 55 | `tram_bell` | 2.5 | |
| 56 | `tram_doors` | 4.8 | |
| 57 | `shutter` | 4.0 | Shops opening at 8 and closing at 19:30 |
| 58 | `pigeons` | 3.0 | Flock taking off |
| 59 | `toret_water`, loop | 9.0 | Within 6 m of a toret |
| 60 | `scooter_pass` | 5.0 | |
| 61, 64 | `cafe_crash`, `bins_crash` | 2.4, 0.8 | Hitting tables; hitting bins |
| 62 | `squelch` | 0.1 | Radio key; already at the end of each police line |
| 63 | `flash` | 0.2 | Speed camera |
| 65 | `accordion` | 20 | Street player under the arcades |
| 66 | `leaves` | 2.5 | Driving through leaves |
| 67 | `espresso` | 6.9 | Café doors |

Loop points inside the source files, for a remaster: menu 11.240 to 105.996 s, chase 23.200 to 104.327, pursuit 17.940 to 109.392, results 4.160 to 75.254.

Voices: names, ids and exact words are in `tools/gen/voices.tsv`; show those words as the subtitle. The Italian line comes first in each group, then its English twin.

| Lines | Italian | English | Channel |
|---|---|---|---|
| Tram announcements (9) | 80 to 88 | 89 to 97 | Inside and near trams; ceiling speaker filter baked in |
| Valentino FM host (5) | 98 to 102 | 103 to 107 | Between songs |
| Officina 1899 host (5) | 108 to 112 | 113 to 117 | Between songs |
| Radio Murazzi host (5) | 118 to 122 | 123 to 127 | Between songs |
| Police radio (9) | 128 to 136 | 137 to 145 | During a chase; radio filter and squelch baked in |
| Mission openings (12) | 146 to 157 | 158 to 169 | Mission card |

Put voices on the dialogue bus and lower music by 7 dB while one plays (`feel.md`).

## Licences

Terms of each endpoint, as shown on fal.ai when used: commercial use of the output is allowed. The code `fal-commercial` in the manifest means exactly that; the attribution column names the model.
Pictures: google/nano-banana-3 and its edit endpoint. Models: tripo3d/h3.5. Music: google/lyria-3.5. Voices: google/gemini-3.8-flash-tts. Spot sounds: elevenlabs/sound-effects/v3. The voices are synthetic; say so in the credits.

## Rebuild

```sh
python3 tools/gen/prep.py && python3 tools/gen/goods.py && python3 tools/tex/gen.py   # models, boards, pictures -> build/extras
build/cook-asset extras                                                               # extras.geo, extras.pak
python3 tools/gen/sound.py && tests/run/A2/soundpack.sh                               # extras_sound.pak
python3 tests/run/A2/check.py                                                         # licences, levels, loops, ids
tests/run/A2/show.sh OUTDIR tests/run/A2/show.jsonl                                   # all of it in the real renderer (GPU)
```

Paid sources in `data/raw/gen` cannot be made again bit for bit; keep that folder. Costs: `data/raw/gen/spend.tsv`.

## Not done

- Plaster, porphyry and Luserna stone: the generated plaster was worse than the CC0 sets we have, so nothing was replaced.
- `murazzi_3`: the generator refused the prompt. Radio Murazzi has two songs.
- `*.dep` depth pictures for rooms: the shader does not read them.
