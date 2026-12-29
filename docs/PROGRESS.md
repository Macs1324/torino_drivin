# Progress

Newest first. Every finished step is committed and gets a line here. Older history: HANDOFF.md.

## A life in Turin (waves 6 to 8 done, wave 9 running)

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

- **After the reviews of wave 7:** the picture no longer stays dark when one walks away from a stop after asking for the tram; the taxi's key calls the taxi beside a stop too; a game that hangs while it exits no longer keeps the GPU lock.
- **Wave 8** brought work behind a bar, the accordion, rowing on the Po, cinema, barber, Vanchiglia, a tram one can enjoy (68, was 42), damage that shows, and the story led by tram and taxi. By the reviews: guidance 65, first minutes 58, services about 60.
- **After the reviews of wave 8:** nobody of the street walks inside the walls of a house any more; nine rooms lay up to 25 cm under the paving at their door, so one looked under its edge into the sky; the wall at the house door reaches below ground; thin water jets have no gaps.
- **Open from those reviews, wave 9 works on them:** the hero is out of the picture for a moment after a door; bodies overlap; the taxi sets one down on the carriageway; the hire cycle of Via Bertola cannot be taken; a crash at 137 km/h does not wreck the car (`tests/run/G/lost`, `arrest`, `tests/run/rides/taxi`, `cycle` fail); rooms are too orange; small cobbles shimmer in San Carlo.
- **Speed, wave 8:** both gates pass without other programs. At 3440 x 1440 Ultra the long drive has p99 14.8 ms alone; with other programs on the card a third of the frames came late.
- **Wave 9 adds no features.** Looks, performance and polish only; goal p99 11.5 ms at 3440 x 1440 Ultra. Shelved for later: a city that remembers, the Balon, photography, the Egyptian Museum, more landmarks, Borgo Dora as far as the river.
- **Paid files:** 322, all in git with prompts.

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
