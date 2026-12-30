# On foot

The player is a person. Driving is one of the things that person does. Owner: FOOT. Code wins over this page.

## The pieces

| File | What |
|---|---|
| `contract/foot.blood` | types everybody may use: `WalkerView`, `Spot`, `Room`, `Stride`, stances, kinds, id ranges |
| `walk/` | pure: the body (`walk.blood`), what the key would use (`reach.blood`). Knows ground, walls, cars and people, no game |
| `game/life.blood` | the person inside the simulation: `Sim.life`, using a spot, the car door |
| `game/words.blood` | words of prompts, Italian and English, as bytes of the program |
| `game/hook_places.blood`, `hook_story.blood`, `hook_ride.blood` | **yours**: empty functions that life.blood calls. Fill them, call your own package from them |

`SimView.walker` is the person, `SimView.player` stays the own car, wherever it stands. `Sim.drives()` says who gets the input.
Everything in `Sim.life` belongs to the tick: replays, saves and the hash hold it. Never change it from the picture side; send a
`TickInput` with `CMD_STORY`, `CMD_PLACES` or `CMD_RIDE` (`g.town.order(...)`), and your `Sim.*_command` gets it.

`WalkerView.stance`: `ON_FOOT`, `IN_SEAT`, `IN_CAR`, `IN_RIDE`, `AT_DOOR`, `FALLEN`. `gait`: stand, walk, jog, run. `doing`: talk, listen, fountain,
cup, phone, read, telescope, pick up, door, wait. `room`: 0 outside. `gone`: metres walked; legs follow it. `mind`: what eyes and camera turn to.

## Spots: everything that can be used

A `Spot` is one plain row: `id, kind, flags, verb, name, room, at, reach, stand, face, poised, arg, arg2`.

* The best one within `reach` metres of the feet, in the same `room` and roughly ahead, shows a mark at `at` and a prompt with the key.
* `poised: true`: the person first walks to `stand` and turns to `face` (radians, clockwise from north), then the use begins.
* Fixed spots go into `spots` in `*_rooms(w, rooms, spots)`. Spots that move go into `s.life.spots.moving` in `*_spots`, anew each tick.
* `verb` 0 is the usual word of the kind. Other words: a number in your range, answered by your `*_word`.
* `SPOT_OFF` hides it, `SPOT_ANY_SIDE` works from behind, `SPOT_SEATED` is offered to somebody who sits (order at the table), `SPOT_LAST` gives way to anything else within reach.

| Kind | Who does it | `arg` |
|---|---|---|
| `USE_SIT` | FOOT | height of the seat in mm; `stand` is the hips' place on the floor |
| `USE_DOOR` | FOOT | id of the spot on the other side; `arg2` 1 for a short fade |
| `USE_CAR`, `USE_FOUNTAIN`, `USE_SCOPE`, `USE_MISSION` | FOOT | |
| `USE_TALK`, `USE_READ`, `USE_PICK` | whoever offers it, mostly STORY | free |
| `USE_ORDER`, `USE_SHOP` | PLACES | free |
| `USE_BOARD`, `USE_BIKE` | RIDE | free |

The id decides who is told: `SPOT_PLACES + n`, `SPOT_STORY + n`, `SPOT_RIDE + n`. Street benches, cafe chairs and every toret are there already.

When a spot of yours is used, `Sim.*_used(w, net, q)` runs once. Return, and the hands are free again. To hold the person, call
`s.life.walker.begin(contract.DOING_TALK)`; then `s.life.using` is your spot until you call `s.finish()`. The player ends it too, by
walking off or with the key: look at `s.life.using.id` in `*_step`. Anybody may read it as `walker.using`.

## Add a place (PLACES, MAP)

1. Ground and walls: in `furnish(mut m)` of `game/life.blood` your function gets the map before the game starts. `m.add_floor(outline, world.Tri { mat, surface, roof })`
   for floors, stairs and platforms at any height; `m.add_wall(world.Wall { ax, az, bx, bz, y0, y1, kind: world.WALL_BUILDING })` for walls; `m.add_post` for round
   furniture. Set `roof` to the ceiling's height, or the camera goes through it. Everybody then collides with it.
   People need 0.52 m of width, 1.75 m of height; steps up to 0.36 m.
2. The room: `rooms.push(contract.Room { id, floor, half, yaw, name })` in `places_rooms`. Ids: PLACES 1 to 199, STORY 200 to 299, RIDE 300 to 399, MAP 400 on.
3. The door is two spots that name each other in `arg`. Outside: `room: 0`, `stand` on the pavement, `face` towards the door. Inside: `room: id`, `stand` on the
   floor, `face` towards the door. The person walks from one `stand` to the other in a straight line; walls between them do not count.
   Verb of the inner one: 2, "Go out".
4. Chairs: `USE_SIT` with `room: id`. What can be ordered there: a spot with `SPOT_SEATED` at the table.

## Add a talker (STORY)

Push a `USE_TALK` spot at the person's chest each tick in `story_spots`, `reach` 2.0. In `story_used` call `s.life.walker.begin(contract.DOING_TALK)`, set
`s.life.walker.mind` to the other's head, and turn the pages by the key in `story_step` or by a `CMD_STORY` of your panel. `s.life.near` has the passers-by within 7 m
(`ActorView`, the id is that of the picture).

## Add a ride (RIDE)

In `ride_used`: `s.life.walker.stance = contract.IN_RIDE`, `vehicle` to its id. Each tick in `ride_step` set `pos`, `heading`, `vel` and `seat` (0 stands).
The camera follows `pos`. To get off, `s.set_down(w, x, z, y, heading)`. `contract.stride_of(i)` is what the player pushes, for a bicycle.

## Input

On foot a tick's input is a `Stride` (`contract.with_stride`): a heading in the world, how hard, where the eyes look; `BTN_RUN`, `BTN_INTERACT`.
Keys: the driving keys walk, Shift runs, the use key (F, pad Y) does everything; V changes the view. In the car the use key gets out when nothing else is offered.

## Light in rooms

The picture has no list of rooms; it learns all it needs from the geometry, so a new room needs three things:

- A closed ceiling and closed walls in the shell (`MASK_SHELL`). The roof map (`open_sky`) keeps out rain, fog and wet floors, and the eye adapts to the light around it when it stands under a roof (`ROOM_STOPS` in shaders/post/exposure.slang).
- Coffers and vaults may reach above the plain ceiling the rays know, up to 1.5 m: `escaped` in shaders/light/gather.slang then takes the light of the room below. The ceiling must face down.
- Lamps marked as lamps of a room (`dir.y` of -0.1 in the geo file): they burn at any hour, within 90 m of the eye. Daylight comes in by itself through window openings without a wall behind them.

## Saves

`rules.Save` has words for each owner: `story[64]`, `shops[32]`, `rides[32]`. Read them in `*_start`, write them in `*_save`. 0 must mean a new game.

## The cars of the garage

`game/garage.blood`: `Sim.fleet` holds the cars that stand somewhere in the city. On foot, choosing another car in the garage has it brought to a free parking space near by; the one from before stays where it is, solid and saved (`Save.left`). The key at any of them takes it. A driver changes on the spot, as before.

## The key while something rolls

F in a car that rolls is remembered (`Life.leave`): it brakes, and the door opens at 1.5 m/s. The throttle, let go and pressed again, takes it back. A bicycle does the same.
At a stand a cycle goes back with S and turns on the spot with A and D, so a wall is no trap. Who falls leaves it lying there. A car of the garage keeps its dents: they are kept
by model in `Sim.worn`, and only the paid repair takes them away.

## People and cars give way

- Whoever stands about (`make_way` in `traffic/people.blood`) takes a step aside for a player within 2.4 m who walks towards him, and a step back afterwards. Walkers go round by `keep_apart`. The listeners of a busker make room too.
- A car whose nose touches the player for 2.5 s rolls back about a metre, if nobody stands behind it (`touches`, `Cars.back`).
- `EVT_NEAR_MISS` with `other` 1: somebody leapt from the player's car (2: from another one). Three leaps within a few seconds, by people in the path of the car (1.5 m to each side of its middle) and from more than 5 m/s, are a crowd: `rules` takes `CROWD_FINE`, adds `OFFENCE_CROWD` and says `.Crowd`. **SOUND: a short cry belongs to this event; it has none yet.**
- Test: `blood test ./game --release -k 'busy hour'` walks from Piazza Castello to the bridge at 12:30 and 18:00; nobody may hold the walker for 2 s.

- A car that drives wildly (`Traffic.wildness`: skidding, hooting, over 49 km/h, or off the lanes) frightens people (`take_fright`): within 20 m they turn their heads (`CLIP_HEED`), within 8.5 m walkers hurry and those who stand step back, within 5 m they run. Nobody is hurt; `dodge` still clears the path of the car.
- New people take the look that is seen least within 32 m (`stand_out`), and never the face of somebody of the stories who is near, nor the player's (`People.cast`, filled by `Story.cast`).
- Boards and pots before the shops are in `data/cooked/stands.tsv` (`cook-mesh stands DIR`, also written by `cook-mesh city DIR`); `furnish` puts a post at each. Pots of the city's map have theirs already.

## What the key would use

`walk/reach.blood` ranks by distance and angle. Doors and people get up to `FACED` more the straighter they are looked at, so the prompt names the thing in the middle of the view. People of the story do not wait in doorways (`Sim.standing`).

- `SPOT_SHUT`: the spot is named but cannot be used, and anything usable beside it goes first. Shut doors say when they open ("Chiuso, apre alle 9").
- `SPOT_LAST`: only when there is nothing else: a taxi, a tram to wait for, a greeting. A greeting needs a player who stands and somebody who stands or comes and looks at him for `EYED` seconds. A taxi needs a pavement beside a lane (`Traffic.beside_lane`).
- The words stand beside the thing: `Motion.beside` in `front/hud.blood` tries nine places and takes the one that covers neither the player nor a face (`Within.hero`, `Within.heads`).

## Camera, body and prompt

- Indoors the lens stays inside the box of the room and goes round walls, counters, furniture and people (`CityProbe.here`, `bodies`, filled by `Game.around_lens`). A new room needs nothing but its `Room` row and its walls.
- Seated, `front/seat.blood` looks for the one good place: 336 candidates, 8 a picture, weighed by what is free between lens, face and room. The mouse still turns it; 7 s without a hand and it goes back.
- While he sits down and gets up the lens stands still and only looks after him (`Stroll.stay`). Then it goes, or cuts, to the good place beside the seat, and once he is on his feet to one behind him. A test in `game/lens_tests.blood` sits down on seats of every kind and allows six pictures without his head.
- At a drinking fountain, a coin glass or a thing on the ground the side is chosen when he begins (`beside_use`), by the walls, by who stands about and by where walkers will be in one and two seconds (`CityProbe.passing`).
- The camera behind the car (`front/camera.blood`) goes round to the side with room when the car is slow and the place behind is taken, and looks down over the roof if there is none.
- `front/stroll.blood` is the camera on foot: over a shoulder (it changes sides at a wall), or through the eyes with the camera key. Left alone it comes round behind a walker; seated it looks out; in a talk (`WalkerView.minded`) it stands aside of the two. A change of rig is a glide, or a cut where the rule below asks for one.
- Before a pier or a wall shortens the way back, the lens goes round him to the free side: `Stroll.freest` weighs nine places (up to 0.84 rad) by the room behind him, by the share of the picture that stone nearer than he would take (`Probe.blocked`), and by how far they are from behind his back. `slide` eases there. Nearer than `NEAREST` his head takes more than a third of the picture. The test "under the arcades neither his head nor a pier fills the picture" counts 6,900 pictures.
- `Stroll.heed` turns the camera to something that has come, from the place where most of it is free: the taxi (`Sim.taxi_parts`). A walk or a hand on the camera ends it. The fact `ride.framed` is the share of the taxi in the middle half of the picture. A taxi stops where the player can see it, if there is such a kerb (`Sim.kerb_seen`).
- People keep out of the line between him and the lens: `Obstacle.sight` comes from the eyes in the input of the tick, so replays agree. Whoever stands there steps aside, who only crosses goes on, and who stays longer than `CROSSES` fades (`Scenery.hides`).
- Within 6.5 m of somebody of the story the lens goes over the shoulder that leaves him in view (`stroll.meet`, `lean_for`). When it starts anew it looks for the side with room (`seek`).
- Talks are two-shots (`front/pair.blood`): `pair_shot` weighs places by both heads in the picture, nobody and nothing between, and goes low for a cat. The bed has a place of its own.
- Waking up (`game/wake.blood`): `Game.rest` counts seconds of the picture, not of the simulation; a script needs `"pace","ticks":2` while it runs. At home (`HOME_ROOM`) the player wears the body `Home_...`: his head from the coat's mesh on a body in a jumper (`cook_home` in `cook/asset/people.blood`, heads from `tools/gen/people.py`).
- Leaves less than about 2.5 m before the lens are not drawn (`TREE_BIT` in `shaders/geom/vis.slang`).
- `game/figure.blood` makes the body: gaits by speed with one step cycle, feet put on the ground, an umbrella in the rain. A new `DOING_*` gets its clip in the `match now.doing` of `figure_step`.
- The prompt comes from `walker.reach` and the words of `game/words.blood`; nobody draws one by hand. `EVT_STEP`, `EVT_DOOR` and `EVT_FALL` have sounds in `sound/mixer.blood`.
- How to walk is told at the foot of the picture, and only to somebody who walks about in the street: `idle` in `Game.foot_help`. Goal and map wait until he has chosen his clothes (`View.dressing`).
- The clock runs at an eighth of its speed while he plays and at a quarter in a talk (`Sim.pass_time`).
- A prompt needs a clear line from the eyes to the thing (`in_sight`). If only the lens does not see it, the words stand at the foot of the picture. They keep off the map, the goal, faces and the player. Somebody who has just said all he had to say is not offered again until one has gone away from him (`Game.told_off`).
- Clips from Mesh2Motion (CC0) come in through `cook/asset/moves.blood`: add a row to `MOVES`, run `build/cook-asset anim`.
- Clothes: `Game.dress(true)` opens the choice; `CMD_LOOKS` a model, b seed of the coat's colour. Left and Right go through all of them, everybody in two coats; goal and map are away meanwhile. New games open it; so does Right in the pause screen on foot.

## Scripts and facts

    {"do":"foot","pose":[x, z, heading], "height":y}   stand there on foot; without height on the highest ground
    {"do":"foot","near":KIND}                          stand before the nearest free thing of a USE_* kind out of doors, or your car's door
    {"do":"walk","to":[x, z], "run":true}              or "along":[[x, z], ...]; finds its way round walls (walk/path.blood)
    {"do":"use"}                                       press the key once
    {"do":"dress","model":41,"tint":7}
    {"do":"wait","until":"foot.busy == false"}

Facts: `foot.stance x y z heading speed gait metres room reach kind using doing over_ground model stuck missed left car_m rooms spots drives busy there done dressing`. `missed` counts goals with no way to them, `over_ground` is metres above the floor below.

## Greeting, boards and arrivals

- "Saluta" is offered once somebody ahead has stood or looked at the player for `EYED` seconds, counted from 4.6 m, and stays until he has passed (`game/buskers.blood`). Nobody who walks past is offered.
- A person who is looked at outranks the door on the way (`walk/reach.blood`). When the goal lies behind the door, the door goes first.
- Boards and pots have posts of one id, `STAND`. When the stories look for a place for somebody, a board counts only if he would stand on it (`walk.fits_but`, `walk.gap_but`).
- `ENTER_SHOT` in `game/wake.blood` shows the whole attic on entering, until the player walks.
- `hall_shot` in the same file shows him from the back of the stairs while he comes in from the street: a lens behind him would pass through the door, and through him.
- Whoever dodges a car moves by the step aside and by his way on; `Traffic.flight` adds both, for legs, face and speed.

## One rule for every shot that is not the plain one

Talks, counters, seats, uses and activities end in a camera of their own. For all of them (`front/shot.blood`):

- `faults(w, c, aspect, heads)` is 0 for a good shot: the lens in the open, every head of `heads` whole with its hair and in sight, and nothing nearer than `CLOSE` (0.5 m) over more than `CROWDED` (a tenth) of the picture. It is counted with rays; a picture is not needed.
- `cuts(w, from, to, heads)`: the way is blocked, passes a head, or turns by more than 90 degrees. Then the picture cuts. `Stroll.part` leaves a shot under this rule, `Stroll.reach` goes to the next one, `Stroll.stands` says when it is there. Words and answers wait for that (`Tell.stood`).
- A new shot calls `Game.reach(c, heads, dt)` and gets a place in a sweep of `game/lens_tests.blood`. That file tries every talk at every post and every seat of the game in the real city.
- `data/cooked/lens.bin` holds what the map does not know: furniture, stalls, boards, posts, in cubes of 12.5 cm, for each room and 8 m round each door and place of the stories (`cook/mesh/lens.blood`, step `lens` of `tools/data.sh`; `front/solid.blood` reads it). Cook it again after `places.geo`, `land.geo` or `city.geo` changed. Without the file only the walls of the map count.
- In a doorway the picture cuts as soon as the wall would push the lens nearer than `CLOSE_IN_DOOR` to his head (`game/frame.blood`).
- A new game keeps 4.2 m round the player free for 11 s (`Sim.introduce`, `Traffic.clear_paths`). Until chapter 1 is over (`Sim.begins`) nobody offers a taxi or a mission.

## Feet and hair

- A foot that has come down stays where it is until it lifts (`Pin` in `actors/figure.blood`), at most `GIVES` metres from where the clip would have it. `calm.py` prints how fast the standing foot slides.
- Hair is material model 8: one wide highlight in the hair's own colour (`shaders/light/light.slang`). What is hair and what is skin comes from `kinds` in `tools/gen/people.py`.

## The player stays in the picture

`front/frame.blood` says whether his head is seen from the lens: inside the picture, and nothing of the city or of a body between. `game/frame.blood` asks it for every picture on foot
and in a talk; after `LOST_AFTER` pictures without him it takes the nearest free place round him (`frame_shot`), in a doorway (`DOORWAY`) after `LOST_IN_DOOR`. While the picture is dark he counts as seen.
Facts: `foot.lost` now, `foot.lost_worst` the longest run within 2.5 s of a door, seat, vehicle, use or talk, `foot.lost_longest` at any other time, `foot.hunts`. In a `.play` the word `seen` asserts at most 10 and 41.

## Faces

- Eyes, lids and lips move by the joints of the fingers' unused ends (`FACE_LIDS`, `FACE_EYES`, `FACE_JAW`, `FACE_LIPS` in `actors/anim.blood`): in the cooked data their parent is the head. `actors.alive` blinks, looks about and speaks.
- For the generated people `tools/gen/people.py` splits the triangles about eyes and mouth and parts the lips; where eyes and mouth are, is written in `tools/gen/faces.tsv` (millimetres from the crown). A new person needs a row there.
- Faces are set for whoever is within 14 m (`game/scene.blood`). `Scenery.speaker` and `says` tell whose lips move; people who talk to each other take turns.
- The mirror rays know no people, so people mirror only the mean light around them (`shaders/light/shade.slang`).

## Clothes, umbrellas, hands

- Persons 0 to 34 are avatars, 35 to 46 have a coat, 47 to 58 are the same without it, 59 to 70 with an apron. `CLIP_APRON` on an actor asks for the last, for keepers and sellers; the player wears it behind the bar and has no coat in the boat.
- In the rain everybody out of doors has an umbrella and shuts it under a roof (`Gait.wet`). The arm that holds it, and the hand raised to greet, are made in `cook/asset/moves.blood` (`shelter`, `wave`): the library's own do neither.
- Services last some seconds that one sees (`game/moment.blood`): the barber at work, Beppe at the open bonnet, the row before the screen. The key ends them.
- What a drawn body holds goes to `pinch` of the hands that `Scenery.labour` returns, never to a guessed place. `Bearing.aim` and `.thumb` turn a hand (a cup, scissors, keys); without them it lies on a bar. `CLIP_DRIES` on somebody who stands: he dries cups while nobody comes near.

## Scripts that play it

`tests/run/story/play/make.py FILE.play > FILE.jsonl`, then `build/gpu.sh`. In `tests/run/foot`: `doors`, `uses`, `talk`, `rain`, `bed`, `calm` (then `calm.py OUTDIR`: the camera's jerks, fails at a jump), and as they are `moments.jsonl` (barber, cinema, repair), `behind.jsonl`, `market.jsonl`, `cycle.jsonl`, `tram.jsonl`. `seen` or its two asserts fail when the player was out of the picture for more than ten frames after a change, or 41 at any time.

Two things the map does not know are told to the feet and the lens: the table before a chair of a café in the street (`beside_chair`: one sits down and gets up at its side) and the awnings of the market hall (`CityProbe.lid`: the lens stays below them).
