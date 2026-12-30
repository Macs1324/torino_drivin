# Progress

Newest first. Every finished step is committed and gets a line here. Older history: HANDOFF.md.

## A life in Turin (waves 6 to 10 done)

The game is no longer only about driving. Read ONFOOT.md, STORY.md, PLACES.md and RIDES.md where they exist.

- **On foot**: walk, run, talk, sit, enter; the car waits where it was left. Umbrella in the rain.
- **Story**: an inheritance, a notebook that fills with pages, conversations with choices, Italian and English, a main thread with an ending.
- **Places**: twelve cafes and shops, three galleries, San Lorenzo, the attic flat with its terrace.
- **Map**: the Quadrilatero with the Porte Palatine, the Valentino with its castle and village, Liberty houses, and Vanchiglia with the Fetta di Polenta (MAP.md); suburbs to the horizon.
- **Rides**: trams, taxis, bicycles, animals: merged and tested in the simulation, not yet looked at by the lead.
- **Picture**: clean outlines of moving people by day, puddles in the hollows, no glowing brass, roads that no longer vanish on large screens.
- **Police**: a car that makes no way to a player who stands is replaced, and more are called: 24 of 24 chases end within 70 s.
- **Speed**: gates pass at 2560 x 1440 and in six Ultra views (slowest 13.1 and 13.5 ms without other programs). Not yet at Piazza Vittorio on Ultra: p99 17.1 ms.

Reviews, of 100:

| | noon | golden hour | wet dusk | night | play |
|---|---|---|---|---|---|
| after wave 6 | 82 | 80 | 85 | 80 | 65 |
| after wave 7 | 82 | 83 | 85 | 84 | 71 |
| after wave 8 | 83 | 84 | 84 | 84 | 72 |
| after wave 9 | 84 | 84 | 87 | 84 | 73 |
| after wave 10 | 84 | 85 | 88 | 85 | 76 |
| after wave 11 | 84 | 85 | 88 | 85 | 76 |

- **After the reviews of wave 7:** the picture no longer stays dark when one walks away from a stop after asking for the tram; the taxi's key calls the taxi beside a stop too; a game that hangs while it exits no longer keeps the GPU lock.
- **Wave 8** brought work behind a bar, the accordion, rowing on the Po, cinema, barber, Vanchiglia, a tram one can enjoy (68, was 42), damage that shows, and the story led by tram and taxi. By the reviews: guidance 65, first minutes 58, services about 60.
- **After the reviews of wave 8:** nobody of the street walks inside the walls of a house any more; nine rooms lay up to 25 cm under the paving at their door, so one looked under its edge into the sky; the wall at the house door reaches below ground; thin water jets have no gaps.
- **Open from those reviews, wave 9 works on them:** the hero is out of the picture for a moment after a door; bodies overlap; the taxi sets one down on the carriageway; the hire cycle of Via Bertola cannot be taken; a crash at 137 km/h does not wreck the car (`tests/run/G/lost`, `arrest`, `tests/run/rides/taxi`, `cycle` fail); rooms are too orange; small cobbles shimmer in San Carlo.
- **Speed, wave 8:** both gates pass without other programs. At 3440 x 1440 Ultra the long drive has p99 14.8 ms alone; with other programs on the card a third of the frames came late.
- **Wave 9 adds no features.** Looks, performance and polish only; goal p99 11.5 ms at 3440 x 1440 Ultra. Shelved for later: a city that remembers, the Balon, photography, the Egyptian Museum, more landmarks, Borgo Dora as far as the river.
- **Wave 10, polish only:** car doors swing open and nobody slides through a roof any more (getting in and out: 82, was 35); dark nights with pools of light; true mirrors in the rooms; cameras of talks stay out of walls and bodies; no black and white rims in motion; a round podium for the Gran Madre.
- **After its first review:** the own headlamps light the road (23 to 27 of 255 levels at 10 to 25 m, was 5); clouds darken with the sky after sunset when the clock runs; no red shapes behind windscreens and palace windows by day; no floodlight boxes on squares.
- **Open, wave 11 works on them:** people and faces away from lamps are black at night; the camera on foot near pillars and in the market; the called taxi arrives out of the picture; prompts on bare walls; cloth, hair and hands close up; torn reflections in car windows; rooms cost up to 15.3 ms (p99, fixed scale 0.66, 3440 x 1440 Ultra).
- **Wave 11, light:** street lamps throw pools on the paving; faces in talks and people near the camera are readable at night; headlamps no longer burn the paving white; white cars stay white under warm lamps and a low sun; clouds at dusk have form and soft rims (`tests/run/sky`); whites in rooms by day are less red; the street behind a cafe window keeps its drawing.
- **Wave 11, people close up:** coats of soft wool without speckle, no holes in cheeks, throats and collars, no black locks (every hair card lay twice in one plane), grey hair grey down to the crown, aprons of cloth and not of tin. What a hand carries is where the hand is: cups go to the mouth and leave the saucer, the accordion has fingers on its keys, umbrellas have ribs. The barber works at the head and the new hair comes with a cut of the camera; Beppe and the player stand at the two wings of a full engine bay; the film keeps its greys; whoever keeps a bar dries cups. Every page of the notebook has a pencil drawing of its own (36, four paid sheets, 0.60 USD).
- **Wave 12, people:** neighbours within 15 m have different faces, coats, trousers and hair, held by a test over six busy places (on Piazza Castello no pair of 37,689 with the same face and coat); nobody walks or stands on tram rails except where he crosses; clocks and pictures differ from room to room. A body gets into its turn and out of it, sets its feet round on the spot, starts within a second, and the head leads. Whoever has a place steps back from a player held against him. Knit collars, the barber's shoulder and the ears of drivers are whole.
- **Wave 12, what people cost:** posing 500 people takes 0.62 ms instead of 1.24 (a joint's turn is normalised once, not four times); the crowd's thinking a quarter to a third less than before the wave at six places. The same script twice ends on the same hash.
- **Long tests:** give the game suite `--timeout=700` when the machine is busy; the walk from the square to the river takes minutes.
- **After the reviews of wave 11 (30 December 2026):** the piers and vaults of all arcades were black by night because the renderer took them for window recesses inside a house (`INST_OPEN` in `cook/mesh/street.blood`); the Po is dark at night; standing up from a bench no longer puts the camera into a potted tree (`lens.bin` knows benches now); walkers make a bow round whoever talks or drinks; faces hold at ten metres; the called taxi comes though somebody stares. The whole story, 12 legs, played by script without a failed step. The scores above are from before these repairs.
- **Speed after wave 11:** p99 at 3440 x 1440 Ultra is 13.6 ms on a long walk and 11.7 ms on the drive; the goal of 11.5 is not met. At 2560 x 1440 High it is 9.6 and 9.7 ms.
- **Open, wave 12 works on them, still without new features:** a hole of 4 m in the paving beside Palazzo Madama; paving wavy at low sun; polygonal arches near by; the same people seen twice; people before the lens in market and cafe; milky low beam; hitches at New Game.
- **Paid files:** 332, all in git with prompts.

## Seen in motion, wave 9 (29 December 2026)

- **Lawns** (`lawn` in shaders/material/resolve.slang): the ground between the blades was nearly black in shade while the tips glowed. It takes light like grass now, and a blade starts in its colour.
- **Streaks behind posts and people when driving** (`close` in shaders/post/taa.slang): the rim that a near thing has just laid bare forgets its past, at more than 0.06 m a frame. The far background hardly moves in the picture, so its own speed says nothing. Single dots remain between the arms of a lamp.
- **What the bridge drive costs** (full size, one group of models hidden at a time, of 22.2 ms): trees 1.65 ms, hill 0.45, turf, props and roof parts nothing that can be measured. Flat cards at the last level of a tree save 0.3 ms; larger clumps save 0.1 more and change the crowns, so they stay out.
- Tried without gain: coarser far levels for lemons, geraniums and the hill's woods. A list of what stands in the direction of view misleads; most of it is hidden. Hide it and measure.

### Later the same evening
- Dusk: pale stepped lines in the clear sky came from the temporal filter, which held old light in blocks of 3 x 3 pixels. A smooth sky keeps no long past now (`post/taa.slang`).
- People within 60 m stand on the ground under them (`Scenery.people`). Before, whoever was pushed off his way kept its height: 27 cm deep in a tram stop, up to 79 cm above the street.
- Nobody near the camera stays half transparent: he fades in or out in 0.12 s instead of by distance.
- Without a coat all twelve people had a jagged jaw over a bare throat, and five had no chin. Heads are cut below the chin now (`face_of` in `tools/gen/people.py`), seated by their chin (`cook_home`), and a rolled collar covers the join (`cook/asset/collar.blood`). Needs `tools/gen/people.py` and `cook-asset actors`.
- Triangles of light on faces indoors: the test for a roof looked 2.4 m along the flat normal of each triangle. For people it looks straight up (`light/light.slang`).
- Open: the head of Coat_Female_03 has a white fleck at the temple; see also what STORY reported (marks in walkers' shadows at Piazza Castello, the camera in the taxi door, Idris' two-tone skin, two people in one place at Toni's).

## Flicker

Four causes, each measured before it was fixed. `bash tests/run/flicker/run.sh captures/flicker` (about 80 s) guards the first two.

- **Backs of things popped in and out.** Whatever changes its detail level passes through the cut-out pipeline, which draws both faces; the culling by cones then took some of them away again. Backs of one-sided things now stay hidden there.
- **Facades fought with the far wall drawn in the same plane** (Palazzo Reale from 150 to 250 m). Which of the two shows is now decided for each pixel, by one pattern for both.
- **People blinked** at the edge of a crowd too big for its room, and moved in coarse steps from 30 m on. Twice the room, a steady edge that fades, finer steps.
- **Lists of moving shadow parts** were up to 89 % full at default quality; a full one drops parts at random. Now twice to three times as large, and 8192 moving things instead of 4096.

- **Stretches of road went missing on large screens** (3440 x 1440 and 4K at Ultra): what was wider than 2048 pixels was tested for being hidden at its corners only. Four views at 4K are now part of the guard.

- **The first picture after a jump drew the whole city**, 16 million triangles, for want of a depth picture to test against. Now it draws what is near (60 m) or large (10 m) and tests the rest against that.
- `tests/run/speed/others.py` takes the lock screen's time out of the gate. The kernel's counter gives a wild number now and then, which is skipped. One gate of six was lost to a stretch in which it saw too little of the other programs; it now counts other copies of the game too.

`burst` in scripts keeps its pictures without waiting for the GPU. Test switches: 64 no cones, 128 no occlusion, 256 fixed picture size, 512 a size that jumps.

## Speed, wave 12 (30 December 2026)

- **Fixed cost at 0.66 of 3440 x 1440, Ultra, p50:** bridge 12.76 to 11.95 ms, street with traffic (u09) 12.4 to 12.05, Piazza Vittorio at dusk 12.3 to 11.6, Piazza Castello in the rain 12.0 to 11.6, Via Po at night 11.5 to 10.5. On a quiet card `run.sh --cost` passes in all sixteen scenes; before it failed in five. With 0.4 ms of desktop a picture the same build is over in some again, by the gaps between the passes and not by any pass. The limits that were won are lower now (`cost.txt`).
- **The goal of 11.5 ms (p99) is not met.** One run each with card and processor free, target 10.9 ms (was 11.2): the long walk has avg 10.9, p99 12.9 (was 13.6), scale 0.68; the hero drive avg 10.6, p99 12.7, scale 0.66. The drive had 10.0 and 11.7 at the start of the wave. Whether the city's new content or the new target costs that was not found out: the old state was not measured again under the same conditions.
- **What is over lies at dusk about Piazza Vittorio.** Before it the walk has p50 10.3 and p99 11.2 to 11.7. There size and detail are at their floors and a picture takes 12 ms: `shade` 2.3 (was 1.2 before the square) and `vis1` 1.9 (0.6) are what to cut next.
- **Taking out the share of other programs flatters.** The same walk seemed to have p99 11.9 with the lock screen on the card. Only runs at 0.0 count.
- **Read `cpu` beside `gpu_ms`:** when other programs take the processor the span of a picture on the card grows with the waits between its parts (up to 18 ms), though `others.py` rightly says that nobody else held the card. `sim` above some 3 ms gives it away.
- **Memory does not leak.** A mute run keeps its sound for `mix.wav`, 192 KB a second up to 115 MB: that is the growth of six minutes. All but 83 KB is given back at the end (heaptrack). `ram_mb` stands in every sample now.
- **Hitches:** the press of New Game takes 25 ms in one picture, a camera that jumps across the city 12 to 18 ms. Both are the streets being filled anew. On Piazza Castello a picture takes twice as long on the processor when it lands on a slow core (3.1 against 6 ms for the scene).
- **`robot` holds the walker's search for his way too**, not only the driver's.
- **Data:** stamps go by content, not by time (`tools/stamps.py`), so a checkout or a copy does not make data look old. `data.sh --check` lists what is older than its sources, `--only STEP` cooks one step, `--stamp STEP` notes a cook done by hand; `just run` says when the city is old, and plays. Cooked anew from source, byte for byte the same as published: all geometry, places, people, sounds, map, horizon, front end, extras, material and land textures. `textures.pak` was not compared; the whole recipe ran through in the main tree the same afternoon.
- **A failed unpacking of the accordion left a score without one** for good, and an empty folder of pictures gave an empty pack without a word. Both stop now.

## Speed, wave 10 (30 December 2026)

No faster picture this time: eight ideas were measured in pairs and none was worth keeping (docs/ARCHITECTURE.md 7.2 has them). The goal, p99 of 11.5 ms at 0.66 of 3440 x 1440 on Ultra, is not met.

- **The slow stretch of the hero drive is the hour, not the place.** It is where the street lamps begin to burn. The sky was never dearer there: it runs beside other work and its time stretches.
- `tests/run/speed/run.sh OUT --cost` measures at a fixed size. The older gates let the picture shrink, so a dearer frame passed them as a softer one.
- The last three scenes of `life.jsonl` had been measuring the river bank, not the cafe and the foyer: a held camera was never let go. Inside the cafe is dearer than its front.
- `cpu_ms` no longer holds what only a test run does: `mix` (the sound, up to 21 ms) and `robot` (the driver's search for his way) stand beside it.
- What a Blood trap says is now in OUT/crash/crash.txt as well as on stderr.
- A new game took 80 ms in one picture and a jump of the camera 35 ms. Since 30 December what stands in the city (signs, stops, boards, workers) is known from the start and not looked for again: `Sim.new` takes 32 ms with 2,000 people and 15 ms with 500, where it was 62 to 79 and 47. A jump takes 10 and 4 ms, since `Traffic.company` stops counting at its limit. Both fall while the last picture is held. Behind the loading screen the streets now fill once, around the player: before, they filled around the camera of the title and again on the first picture of the game, which took 44 ms there and takes 5 now.
- **Peaks of 4 to 5 ms in the front end, some ten on a hero drive,** are the search for a new way when the driver leaves his. It searched up to three times over the whole city, the third time for what the first had found; now twice at most. On the whole hero drive after that (30 December 2026, 14970 frames, 0.58 to 0.66 of the size) no frame of the processor takes over 6 ms; the longest takes 5.5.
- **Open: the graphics part is not yet at 11.5 ms (p99) in all sixteen scenes at 0.66.** Won so far are 0.1 to 0.4 ms a scene; what else was tried is in the table of ARCHITECTURE 7.2.
- **A saved game could be lost on the way to the title:** the city behind the title holds an empty save, and when its rules asked for an autosave it went into the player's slot. `Flow.step` now answers a wish to save only while a world is loaded, and model 9 of the flow proves it for every order of events.
- **Lamps behind walls** are not worked out for a pixel that gets less than 0.2 % of their light: 0.2 ms in rooms and at noon in the rain.
- **Start:** four readers take the geometry and its pictures from the disk while the ray scene is built, and the city relates its lanes in parts (2.1 to 0.6 s of work). The graphics part of the start fell from 1.5 to 1.8 s to 0.8 s with a warm cache.

## Speed, wave 9 (29 December 2026, Intel Arc Pro B60, 3440 x 1440, Ultra)

Full size (`--flags 256`, no scaling), average GPU time in ms, before and after the first half of the work. The last half (sky, near shadows) came later and is not in the table.

| place | before | p99 before | after |
|---|---:|---:|---:|
| Mole view | 15.95 | 16.59 | not measured |
| rainy street | 18.75 | 20.15 | not measured |
| river | 16.78 | 17.53 | not measured |
| Stratta front | 15.93 | 17.27 | 15.03 |
| view 01 | 15.63 | 16.89 | 14.34 |
| view 17 | 18.38 | 19.11 | not measured |
| view 18 | 21.24 | 22.54 | 19.45 |
| Piazza Vittorio | 20.64 | 21.31 | not measured |
| modern tram, rainy night | 23.07 | | 20.62 |

As played (the picture scales itself), no other game on the card:

| | before | now | goal |
|---|---:|---:|---:|
| hero drive, average | 11.4 | 10.9 | |
| hero drive, p99 | 14.8 | 13.5 | 11.5 |
| hero drive, first 11 000 frames, p99 | | 11.4 to 12.3 | 11.5 |
| hero drive, scale of the picture | 0.66 | 0.64 | |
| places on foot, p99 | 14.3 (long walk) | 10.3 to 12.3 | 11.5 |
| 4K, six views, p99 | | 11.5 to 13.9 | 13.5 |

**The goal is not met on the drive:** what is over lies beyond Piazza Vittorio, where the scale is at its floor. These "now" numbers are from before the near shadows came in parts; every later drive ran with an animated lock screen on the card (about 2 ms a picture) and is worth nothing as a whole.

- **Tiles sorted by material** are resolved by a shader each, on the compute queue beside the shadows (`shaders/material/sort.slang`, `kinds.slang`).
- **The sky's light** was summed by one thread, every fourth picture, and all that waits for the sky waited 1 ms with it. Now 64 threads share the same samples.
- **The nearest shadow map** was drawn whole every fourth picture: up to 5 ms under trees. Now in parts, like the far ones, with one plain look at a leaf's texture. In the worst stretch p95 of the shadows went from 4.3 to 2.9 ms, p99 from 5.3 to 3.5; elsewhere no gain.
- **Panes of a tram at night** ask for rays only where they show: glass 2.8 to 1.2 ms.
- **When others take the card** the picture may go 13 % below its floor, by 2 % a step (`yielding_share`).
- **Start:** the city loads beside the renderer and adds 0.1 to 0.2 s, where it took 2.0 to 2.9 s after it. Most of what is left is `traffic.city` (2.1 s of one core) and the pipelines.
- **Memory:** no leak in a window (516.0 to 517.8 MB in 76 s). What grew in long mute runs is the sound they keep.
- **Hitches that are left**, each on a cut: 200 ms behind the loading screen, 73 ms on the first picture of the world, 35 ms when a mission sets the car on its start.
- **Window** (nest, 60 Hz): p99 of the interval 16.5 ms, input to picture 32 ms (two pictures). At 120 Hz about 67 pictures a second: the card is the limit.

## 28 December 2026, second machine (Intel Arc Pro B60)

Look review, of 100 (target 80; views 01, 04, 05: 88): noon 80, golden hour 82, wet dusk 82, night 79 with the floodlights. Before: 61 on nine views.

- **Floodlights live.** `land.geo` cooked again: Palazzo Madama, San Carlo and Santa Cristina, Gran Madre, bridge, Murazzi, Cappuccini.
- **After the second review:** nobody stands half transparent before the lens, weaker low beams, no fog glow on the car's own nose, cooler white at dusk, a bounded loop in `unlike`, 150 s limit for tests.
- **Wave 5:** people with coats, faces and umbrellas; passage in Piazza Vittorio; Via Roma stone; rain splashes, cloud deck; reflections; lamps follow the light; culling lists and shadow refresh; police, delivery and arrest scripts; cameras.
- **Wave 4:** interior mapping (`shaders/material/window.slang`), light and exposure, stone and paint, Palazzo Madama and other landmarks, trees, hill, river, crowds, shops and street furniture, title and first minutes.
- **Running:** `just run` from any shell, `just data`, GPU guard for AMD, Intel and NVIDIA, null descriptors, subgroup sizes clamped to the card.
- **Paid assets:** all 169 files in git with prompts, checked by `just check-paid`. Spent so far: 29.05 USD.

## Open, most visible first

0. The far walls of palaces show shutters and shop fronts that the near ones do not have: the change at 250 m is visible.  Two equal cornice pieces overlap at a corner of Piazza Vittorio.

1. Outlines of moving people and cars still leave a few dots: 251 to 295 of them where there were 819, limit 300 (`tests/golden/L3/walkers.py`, always with `--flags 256`).
2. Ultra keeps 60 fps at 3440 x 1440 and 4K by shrinking the picture to its floor (0.68 and 0.53 of each side on an Arc B60); at full size it takes about 18 ms at 3440 x 1440. In a window of 3440 x 1440 behind the lock screen no present is missed, but the pace is uneven (p50 17.1 ms, p99 22.1 ms). `tests/run/speed/run.sh OUT --ultra` measures both. The gates take out the time of other programs: behind the lock screen, which takes 2 to 4 ms a frame, single frames do pass 16.6 ms.
3. The river lamps cost 0.85 ms where the Po fills the picture; the outlines 0.5 ms everywhere.
4. (Gone: the plaster block near x 135, z 105; looked at from 120, 120.)
5. The driver is hardly visible from behind.
6. Palazzo Reale and Palazzo Carignano's sides still use the generic kit; Murazzi ramps are smooth under their steps; the wooded bank near (1010, 710) stands in the river as an upright block.
7. Cockpit camera only in the Pulce; its dials have no faces.
8. Never tested: `tools/data.sh` from nothing, real Windows, AMD and NVIDIA since these changes, sound by ear.
