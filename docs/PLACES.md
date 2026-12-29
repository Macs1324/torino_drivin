# Places one can enter

Twenty rooms behind doors in the street, four stages behind a fade, four glass-roofed galleries. Everything is cooked by `build/cook-mesh places data/cooked game/rooms.blood`; nothing loads during play.

| File | What it holds |
|---|---|
| `cook/mesh/rooms.blood` | rooms behind shop fronts: list `rooms()`, front, shell, counter, back wall |
| `cook/mesh/stage.blood` | rooms behind a fade: San Lorenzo, the flat, the Mole; list `stages()` |
| `cook/mesh/cafe.blood`, `table.blood` | the plan of each cafe: bar side, ceiling, colours, chairs, lamps; what stands on tables |
| `cook/mesh/goods.blood` | what lies in windows and on counters; cups and plates that appear with an order |
| `cook/mesh/stair.blood`, `home.blood` | the house door and stair in Via Po, the attic flat and its keepsakes |
| `cook/mesh/tower.blood` | foyer and lift of the Mole, the gallery round the lantern |
| `cook/mesh/workshop.blood` | Beppe's workshop in Vanchiglia |
| `cook/mesh/trade.blood` | trades of the painted shops; neighbours never share one. `shaders/material/window.slang` has the same rule: change both |
| `cook/mesh/hall.blood` | the glass-roofed galleries: Subalpina, San Federico, Umberto I (two wings) |
| `cook/mesh/furnish.blood` | furniture, one mesh for each name in `SETS` |
| `cook/mesh/places.blood` | what stands where, lamps, seats; writes `places.geo` and the table |
| `cook/mesh/room_mat.blood`, `tools/tex/places.py` | materials 240 to 303 and their pictures, 32 sign boards |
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

Trades: 0 cafe, 1 books, 2 antiques, 3 sweets, 4 barber, 5 bar, 6 market, 7 church, 8 home, 9 house stair, 10 foyer of the Mole, 11 its gallery, 12 workshop. `lists` in `game/hook_places.blood` says which sell from a list;
the list is an `@shop` of `rules/tales/` with a `@spot` within reach of the counter.

## Rules of the renderer for rooms

- A front's instance carries the tint of its house. Inside of a front use materials without `MODEL_TINT` (`R_LIME`, not `R_PLASTER`).
- `Glim.night` is a lamp that burns only in the dark.
- `room/...` meshes are seen by rays with up to 260 meshlets, `set/...` are not (panes, chandeliers, iron).
- `set/hall/NAME/glass` is a pane to rays: it keeps rain out and lets daylight in.
- A lamp with direction (0, -0.1, 0) burns by day as well and has its own range.
- Floors of rooms are private and covered ground: the crowd gets no ways there.
- Arcade ribs near a room's front end on brackets (`X/hung`) so that nothing stands before sign or door.
