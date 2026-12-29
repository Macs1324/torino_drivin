# Things to do in Turin

Beside driving and the stories one can play for a while: music under the arcades, a boat on the Po, a shift behind a bar. Owner: LIFE.
Code wins over this page.

| What | Where | Way in | Lasts | Rules |
|---|---|---|---|---|
| Accordion | any of the five musicians, 9:30 to 22 | leave him a coin, then he offers: "Suona tu" | 1.5 to 2.5 min a tune | `rules/busk.blood` |
| Rowing | quay of the Murazzi, z = 1040, 7:15 to 19, not in rain | the coach Piero: "Voga con" | 2.5 to 5 min | `rules/row.blood` |
| Behind the bar | Mulassano, Piazza Castello, while it is open | at the counter by the glass: "Dai una mano" | 2 to 3 min | `rules/bar.blood` |

All three take five keys, on a pad the left stick and the use button: up, down, left, right and use. Holding is part of each.

* **Accordion.** A note comes along one of four lines; press its arrow in the ring and hold long ones. Good playing makes people stop
  (`rules.Busking.draws`), and people who listen give (`given`). Three tunes, each opened by the one before. Two stars: he greets you from
  then on. Two stars in the third tune: his old accordion is yours.
* **Rowing.** Hold up to pull, let go to come forward. Long strokes run, hurried ones stop the boat, a blade left in too long catches.
  Left and right steer. Nine buoys down the river and back, a missed one costs 8 s. Three rivals, each faster; the prize grows, and the
  third win brings the club's pennant.
* **Bar.** Hold up until the cup is at the mark of the drink, down adds milk (hold it to pour the cup away), left and right choose the
  guest, use serves. Four regulars come twice: the second time they only say "Il solito". A wrong cup comes back. Wage and tips; from two
  stars on, coffee at Mulassano is free.

## Pieces

| File | What |
|---|---|
| `contract/pastime.blood` | ids, events 80 to 84, `PastimeView`, the four ways in `buttons` bits 24 to 27 |
| `game/hook_life.blood` | one play at a time: begin, stages ready, on, over, leave; facts; the robot of the scripts |
| `game/busk.blood`, `game/row.blood`, `game/bar.blood` | each play: spots, tick, camera, card, picture |
| `game/day.blood` | hours and weekdays: people out, chairs taken, buyers, cries, market calls, ducks |
| `front/pastime.blood` | card, stave, stroke, orders and cup |
| `sound/pastime.blood` | reeds under the fingers, coffee that runs |

A new play needs a `PLAY_*` number, a spot in `play_spots`, its `*_in`, `*_out`, `*_tick`, `*_view`, `*_look`, `*_show`, and words of the save.
Everything in `Sim.life.play` belongs to the tick.

Saved words (`rules.Save.life`): 0 bits (1 played, 2 friend of the musicians, 4 accordion, 8 rowed, 16 pennant, 32 barman), 1 to 3 best share of each tune in
thousandths, 4 euros from music, 5 tunes played, 8 races won, 9 best time in tenths, 10 races, 16 best shift, 17 shifts, 18 tips. 19 on are free.

Sounds: clips 330 to 349, 900 to 967 and 970 to 985 (`tools/gen/life.tsv`; the reeds are cooked by `tools/gen/life.py`). Spoken lines must end below 900.

## The day

Few are out before seven and after eleven (`footfall`), Monday morning is quiet, Saturday afternoon full. Chairs of the cafes fill for the
first coffee, lunch and the aperitivo from six; a cafe changes only while the player is 75 m away. Buyers stay at the market until two, on
Saturday until seven, on Sunday there are none. Musicians draw most at dusk.

## Scripts

`tests/run/life/*_good.jsonl` walk up to each place by the player's keys and play it well, `*_bad.jsonl` badly. `{"do":"perform","skill":0.95}`
gives the keys to a robot that is right that often; `{"do":"life","a":1,"b":K}` puts the person before musician K, 2 by the coach, 3 at the
door of the bar; 4 sets the saved bits to K.

    BIN=build/torino bash build/gpu.sh tests/run/life/bar_good.jsonl OUT

## Sounds of the street

* Whoever jumps aside for the player's car cries out, a man or a woman by the look, one in 0.6 s (`Sim.cries`).
* Sellers of a market call within 38 m while people buy; ducks within 45 m quack by day (`Scenery.voices`).
* People who stand and talk are heard by day too, more in the evening (`sound/life.blood`, bed 11).
* `tests/run/S/scenes.sh OUT walk_reeds walk_bar walk_cries walk_oars` renders them without the game.
