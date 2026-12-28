# Rides and street life

Trams, taxis, cycles, and everybody and everything that lives in the street beside the player. Owner: RIDE. Code wins over this page.

## The pieces

| File | What |
|---|---|
| `contract/ride.blood` | events with a sound or a word (`EVT_STAMP` 64 to `EVT_MEOW` 74), `CycleView`, lit words |
| `game/rides.blood` | the guest of a tram or taxi: in, walk about, sit, stamp, ask for the stop, out. Part of the tick |
| `game/cycle.blood` | the ride on two wheels: lean makes the bend, kerbs make it hop, rails can throw it. Part of the tick |
| `game/buskers.blood` | tips and greetings. Part of the tick |
| `game/hook_ride.blood` | the hooks that `game/life.blood` calls, words 3000 to 3052, orders of scripts |
| `traffic/cabin.blood`, `traffic/fare.blood`, `traffic/people.blood` | trams with doors and minutes, the taxi's errand, people who meet and greet |
| `game/coaches.blood`, `game/stands.blood`, `game/beasts.blood` | what the eye sees: trams with leaves and lamps, stands and boards, animals, prams, buskers. **Not** in the tick |
| `cook/mesh/tram.blood`, `rides.blood`, `cycle.blood` | the models, cooked into `data/cooked/rides.geo` by `build/cook-mesh rides data/cooked` |
| `actors/beasts.blood` | bones of dog, pigeon, pram and accordion |

The save keeps five numbers in `save.rides`: trams, stops, taxis, metres cycled, coins given. An older save has zeros there.

## For the player

* **Tram.** Stand at a stop; the board shows real minutes. Doors open, the key gets in. Stamp the ticket, take a seat or stand, press the red
  button to ask for the stop, get out at any stop.
* **Taxi.** Stand still at a kerb and call one. In the taxi left and right leaf through the places, the key sets off; the key again leaves
  out the rest of the way, and the clock goes on by what it would have taken. 4 euros and one for every 700 m.
* **Cycle.** Blue signs mark the stands. The same key takes it and parks it, at a kerb or anywhere. Take rails at an angle.
* **Buskers** play under five arcades from 9:30 to 22:00; one euro goes into the case. **Passers-by** answer a greeting.

## Street life

* `company(dice)` decides from the dice of a person who has a dog (4 of 64) or a pram (2 of 64), so the same person always has it.
* Pigeons: at most 6 flocks of 13, in squares of 44 m. They rise from people who come through and from cars, and land again.
* Lists have fixed sizes. Whoever adds a kind of animal gives it a mesh in `take_beasts`, a pose in `actors/beasts.blood`, and a place in `Beasts.step`.
* `actors.put_beast` wants the joints of the last picture. Without them a fast limb leaves a smear.

## Sound

`SoundScene.points` holds up to five loops with a place (busker, cups at a cafe). Church bells strike the hour from 8 to 22. One-shots come as events.
The voice clips 170 to 189, the bell 190 and the cat 191 are in `extras_sound.pak`; `tools/gen/clips.tsv` and `voices.tsv` name them.

## Scripts

`{"do": "ride", "a": N, "b": M}`: 1 calls a taxi, 2 sends it to place M, 3 skips the way, 4 into tram M, 5 on the nearest cycle (`b` 1: a kick scooter),
6 before busker M, 7 into the taxi that waits. `{"do": "camera", "tram": N}` follows tram N; 99 the person, 98 a dog, 97 a flock, 96 a cat, 95 a pram.
Facts: `ride.kind` (1 tram, 2 taxi, 3 cycle), `ride.arrived`, `ride.under_way`, `ride.stops`, `ride.cycled` and others in `game/facts.blood`.

## Tests

`blood test game.<name> --engine native`: a tram from stop to stop, a taxi both ways, a cycle for half a kilometre, traffic at a zebra, a coin and a greeting.
