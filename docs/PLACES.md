# Places one can enter

Twenty-three rooms behind doors in the street, four stages behind a fade, four glass-roofed galleries. Everything is cooked by `build/cook-mesh places data/cooked game/rooms.blood`; nothing loads during play.

| File | What it holds |
|---|---|
| `cook/mesh/rooms.blood` | rooms behind shop fronts: list `rooms()`, front, shell, counter, back wall |
| `cook/mesh/stage.blood` | rooms behind a fade: San Lorenzo, the flat, the Mole; list `stages()` |
| `cook/mesh/cafe.blood`, `table.blood` | the plan of each cafe: bar side, ceiling, colours, chairs, lamps; what stands on tables |
| `cook/mesh/goods.blood` | what lies in windows and on counters; cups and plates that appear with an order |
| `cook/mesh/stair.blood`, `home.blood` | the house door and stair in Via Po, the attic flat and its keepsakes |
| `cook/mesh/tower.blood` | foyer and lift of the Mole, the gallery round the lantern |
| `cook/mesh/workshop.blood` | Beppe's workshop in Vanchiglia |
| `cook/mesh/market.blood` | the market hall: its stalls, whole, and what lies on them |
| `cook/mesh/culture.blood` | the Biblioteca Reale and the Cinema Romano |
| `cook/mesh/doors.blood` | the portals of San Lorenzo and of the devil; the check that every door row has a door within 0.5 m |
| `cook/mesh/names.blood` | names of shops, real ones at their addresses; a test keeps equal names 300 m apart |
| `cook/mesh/trade.blood` | trades of the painted shops; neighbours never share one. `shaders/material/window.slang` has the same rule: change both |
| `cook/mesh/hall.blood` | the glass-roofed galleries: Subalpina, San Federico, Umberto I (two wings) |
| `cook/mesh/furnish.blood` | furniture, one mesh for each name in `SETS` |
| `cook/mesh/places.blood` | what stands where, lamps, seats; writes `places.geo` and the table |
| `cook/mesh/room_mat.blood`, `tools/tex/places.py` | materials 240 to 324 and their pictures, 32 sign boards |
| `game/rooms.blood` | the table, written by the cook. Do not edit |
| `game/hook_places.blood` | doors, seats, orders, opening hours, keepers and guests |

## Frame

Metres. x runs along the front from its middle, y up from the floor, z = 0 is the outer face of the front, and the room has negative z. `SKIN` is
the front's thickness, `SIDE` that of the other walls.

## A new room

1. Add a `Room` at the end of `rooms()`. Its number is its place in the list, from 1; do not reorder. `at` is a point within 1 m of a wall with shops;
   the room takes the bays about it. `wide` rounds to whole bays, `deep` must not cross another wall.
2. Its sign is a line of `SIGNS` in `tools/tex/places.py`; after a change run that script and `build/cook-asset places`.
3. Cook `city` (its bays give way), then `places`. The cook prints `ONLY n of m rooms found a wall` when a place is wrong.
4. Rebuild the game and run `blood test game`: it checks doors, standing places and that the crowd has no way through.

Rooms of `stages()` have numbers from 41, a door in the city (`street`) and one inside (`inside`).

## Table

Tab-separated: room, kind, then numbers. World frame; angles are turns about y with 0 along +z.

| Kind | Numbers |
|---|---|
| `name` | the name |
| `room` | number, x, floor, z of the front's middle, angle, width, depth with `SKIN`, ceiling, trade, opening hour |
| `shut` | closing hour |
| `door` | x, y, z, angle, width |
| `away` | the door in the city: x, y, z, angle it looks; where one stands inside: x, y, z, angle one looks. Passing it fades |
| `wall` | ax, az, bx, bz, foot, top. The room is on the left |
| `floor` | four corners x, z, then height and roof |
| `seat` | x, height of the seat, z, angle |
| `counter`, `stand`, `keeper` | x, y, z, angle |
| `clock` | where the hands turn; the game sets them to its hour |
| `thing` | FACT:MESH, x, y, z, angle: shown once the story knows the fact |

Trades: 0 cafe, 1 books, 2 antiques, 3 sweets, 4 barber, 5 bar, 6 market, 7 church, 8 home, 9 house stair, 10 foyer of the Mole, 11 its gallery, 12 workshop, 13 library, 14 cinema. `lists` in `game/hook_places.blood` says which sell from a list;
the list is an `@shop` of `rules/tales/` with a `@spot` within reach of the counter.

## Rules of the renderer for rooms

- A front's instance carries the tint of its house. Inside of a front use materials without `MODEL_TINT` (`R_LIME`, not `R_PLASTER`).
- `Glim.night` is a lamp that burns only in the dark.
- `room/...` meshes are seen by rays with up to 260 meshlets, `set/...` are not (panes, chandeliers, iron).
- `set/hall/NAME/glass` is a pane to rays: it keeps rain out and lets daylight in.
- A lamp with direction (0, -0.1, 0) burns by day as well and has its own range.
- Floors of rooms are private and covered ground: the crowd gets no ways there.
- Arcade ribs near a room's front end on brackets (`X/hung`) so that nothing stands before sign or door.
- Lamps of rooms are 4,700 K, small ones at a bed or on a stand 2,900 to 4,000 K. White paint is nearly neutral (`R_IVORY`, `R_LIME`, `R_CHALK`): the warmth comes from wood and lamps, not from the wall.
- Pictures hang in the middle of a field (`fields_of`): a frame across a pilaster lets it through.
- A gap that light must not find (over books, under a chest) is `R_DARK`, not `R_BLACK`: that is polished marble.
- `Build.soft_box` for whatever has a rounded edge or a cushion; `drape` for hanging cloth.
- `build/cook-mesh view show:set/NAME OUT.png EYE AT` shows one piece of furniture without a GPU.
- In a script put `world` after every `foot` and `camera`: both set the hour back to that of the start. The clock on the wall tells.
- People in one room never share a body, and nobody looks like the player (`Places.new_face`, `Places.views`).
- People and furniture stand in mirrors: `render/light/rays.blood` cuts every body into one rigid piece for each bone and places those within 16 m
  of an eye in a room (14 m in the street, 48 at most), and the furniture within 16 m. Only the rays of mirrors meet them (`MASK_BODY`).
- The street in mirrors and floors is a picture, not a ray: `street` in `shaders/light/mirror.slang` renews `IMG_STREET`, 192 by 144, seen from
  before the front. Traffic is left out. It begins anew with another room and with a leap of the clock. `through_window` in
  `shaders/light/street.slang` sets how bright it is. Rooms from `ROOMS_APART` on have no front in a street and no picture.
- A mirrored look goes through one pane, so glazed doors are clear in mirrors.
- Large curved walls take a dull paint (`R_FRESCO`): varnish up there mirrors windows as squares of light.
- White lamps over 4,400 K burn at 6,600 K by day (`indoor` in `render/light/lamps.blood`); warm ones stay.
- Material group 41 (`R_FILM`) is the screen of the cinema: 16 stills of five seconds each in `shaders/material/surface.slang`.

## What brings one back

- The barber cuts and dyes: sit down, take a line of the list. The fact stays in the save and the shader colours the hair.
- The herbalist has a tea, the library a drawing for each day of the week (`only day 1` is Monday). Seven of them earn a jar or a reader's card.
- A cinema ticket is bought from the seat; the film takes 95 minutes of the day.
- Library and cinema sell to those who sit, as cafes do.
