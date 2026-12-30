# Rides and street life

Trams, taxis, cycles, and everybody and everything that lives in the street beside the player. Owner: RIDE. Code wins over this page.

## The pieces

| File | What |
|---|---|
| `contract/ride.blood` | events with a sound or a word (`EVT_STAMP` 64 to `EVT_MEOW` 74), `CycleView`, lit words |
| `game/rides.blood` | the guest of a tram or taxi: in, walk about, sit, stamp, ask for the stop, out. Part of the tick |
| `game/cycle.blood` | the ride on two wheels: lean makes the bend, kerbs make it hop, rails can throw it. Part of the tick |
| `game/buskers.blood` | tips and greetings. Part of the tick |
| `game/hook_ride.blood` | the hooks that `game/life.blood` calls, words 3000 to 3054, orders of scripts |
| `traffic/cabin.blood`, `traffic/fare.blood`, `traffic/people.blood` | trams with doors and minutes, the taxi's errand, people who meet and greet |
| `game/coaches.blood`, `game/stands.blood`, `game/beasts.blood` | what the eye sees: trams with leaves and lamps, stands and boards, animals, prams, buskers. **Not** in the tick |
| `game/river.blood` | anglers, market sellers and buyers, sweepers (`workers`: their places are in the tick, walkers go round them); scullers and ducks, for the eye only |
| `traffic/wait.blood`, `game/calls.blood` | a tram is brought to whoever waits; the wait can be skipped |
| `rules/officer.blood` | police on foot |
| `cook/mesh/tram.blood`, `rides.blood`, `cycle.blood`, `taxi.blood`, `river.blood` | the models, cooked into `data/cooked/rides.geo` by `build/cook-mesh rides data/cooked` |
| `actors/beasts.blood` | bones of dog, pigeon, pram and accordion |

The save keeps five numbers in `save.rides`: trams, stops, taxis, metres cycled, coins given. An older save has zeros there.

## For the player

* **Tram.** Stand at a stop; the board shows real minutes. Doors open, the key gets in. Stamp the ticket, take a seat or stand, press the red
  button to ask for the stop, get out at any stop. A tram comes within about a minute; the key skips the wait, and the ride to the next stop.
  The free seat is by the window (`window_seat` in `traffic/cabin.blood`); it, its neighbour and the two seats before it stay empty, so that
  a lens sees the guest in profile with the street behind him. The camera key goes on: window, front of the tram, outside, his own eyes
  (`front/ride_view.blood`). Whoever moves the mouse looks about as ever. Out of the door one looks along the street.
  The tram with the guest has a clear run (`call_early`, `held_green`, `open_way`, `tram_comes`): Castello to Via Po takes 70 to 80 s.
  Where the map leaves more than 480 m without a stop, `more_stops` in `traffic/city.blood` adds one.
* **Taxi.** Stand still at a kerb and call one. In the taxi left and right leaf through the places, the key sets off; the key again leaves
  out the rest of the way, and the clock goes on by what it would have taken. 4 euros and one for every 700 m.
  The guest sits in a cabin of its own (`ride/taxi`): the meter shows the fare and the way left. While the taxi stands one can get out.
* **Police** get out of the car and walk up to whoever stands; running away on foot works only as long as nobody keeps up.
* **The Po.** Two flights of stairs lead from Lungo Po down to the quay, and a key takes them: they are too steep in the survey to be climbed.
* **Cycle.** Blue signs mark the stands. The same key takes it and parks it, at a kerb or anywhere. Take rails at an angle.
* **Buskers** play under five arcades from 9:30 to 22:00; one euro goes into the case. **Passers-by** answer a greeting.

## Street life

* `company(dice)` decides from the dice of a person who has a dog (4 of 64) or a pram (2 of 64), so the same person always has it.
* Pigeons: at most 6 flocks of 13, in squares of 44 m. They rise from people who come through and from cars, and land again.
* Lists have fixed sizes. Whoever adds a kind of animal gives it a mesh in `take_beasts`, a pose in `actors/beasts.blood`, and a place in `Beasts.step`.
* `actors.put_beast` wants the joints of the last picture. Without them a fast limb leaves a smear.

* The river: four shells row laps between the bridge and the bend from 7:15 to 19:00 (`lap_at`, `stroke_at`), 30 ducks in five rafts, six anglers.
  Sellers stand behind every market and flower stand from 6:00 to 19:30, sweepers work in the squares from 5:00 to 11:30.
* Vans are about 2 of 100 cars and have eight colours. Pavements keep 0.86 m off walls and parapets where there is room (`off_the_walls`).

## Sound

`SoundScene.points` holds up to five loops with a place (busker, cups at a cafe). Church bells strike the hour from 8 to 22. One-shots come as events.
The voice clips 170 to 189, the bell 190 and the cat 191 are in `extras_sound.pak`; `tools/gen/clips.tsv` and `voices.tsv` name them.

## Scripts

`{"do": "ride", "a": N, "b": M}`: 1 calls a taxi, 2 sends it to place M, 3 skips the way, 4 into tram M, 5 on the nearest cycle (`b` 1: a kick scooter),
6 before busker M, 7 into the taxi that waits. `{"do": "camera", "tram": N}` follows tram N; 99 the person, 98 a dog, 97 a flock, 96 a cat, 95 a pram, 94 ducks, 93 a sweeper, 91 and 92 a shell, 70 to 80 the nearest car of traffic model 0 to 10, parked or not.
Facts: `ride.kind` (1 tram, 2 taxi, 3 cycle), `ride.arrived`, `ride.under_way`, `ride.stops`, `ride.cycled` and others in `game/facts.blood`.

## Tests

`blood test game.<name> --engine native`: a tram from stop to stop, a taxi both ways, a cycle for half a kilometre, traffic at a zebra, a coin and a greeting.
With the keys of a player: `tests/run/rides/chapter2`, `taxi`, `police`, `cycle`, `river` and `doors.jsonl`.

## Damage, and Beppe

One blow counts by its speed: 50 km/h into a wall is about 0.17 of a car, 90 km/h 0.6, 120 km/h all of it: from 0.9 on the engine is gone (`take_blow` in `vehicle/damage.blood`). What is seen follows the same numbers: dents, a dark lamp on the side that was hit, a bumper that hangs from one end, steam and later smoke from the bonnet, misfires in the engine note, less power.

Beppe's garage mends it for money: drive there, get out, press the key at the bonnet or the boot. The key says the price. The damage of the four cars is in words 8 to 15 of `save.rides`; an old save has zeros there. `tests/run/rides/beppe.jsonl` plays it.

## Taxi

It can be called from a kerb, not from the middle of a square (`KERB`). It stops at the nearest kerb with a pavement beside it (`pavement_by`), and that pavement is where the guest is set down, also when the ride was left out; an arch stands over it while it waits, and when the wait was left out the picture comes back with the camera turned to it. `tests/run/rides/taxi.jsonl` hails one with the key alone.

## Stands

Stands are laid outward from the middle of the city, up to 240 cycles. Every cycle of a row must have a clear way out onto the road (`clear_run`), and a test rides each. Parked rows are solid (`cycle_solids`). The racks of the street furniture get three posts each in `stands.tsv`; that file belongs to one `city.geo` and is cooked with it.

## Into the own car and out of it

`game/boarding.blood` holds the way of the body between pavement and seat, in the axes of the car: hips, feet, hands, bow and turn against how far he has got (0 beside the car, 1 in the seat), and the door's swing against time. The tick takes from it where he is (`step_door` in `game/life.blood`), the picture how he holds himself (`Figure.board`). The inner foot goes in first, then the hips go down under the edge of the roof, and only then sideways. In takes 1.65 s, out 1.3 s until he walks, while the door falls shut behind him; the stick makes it half as quick again, and the key ends it at once.
He takes the driver's door where it can swing by 0.62 rad at least (`door_room`: walls, posts, parked and moving cars), else the other one, else he is put down beside the car with a cut. Traffic sees the car as wide as its open door.
The doors are meshes of their own, `<car>_door_left`, `_right` and `_door_glass_…`, cut out of the source by `cook/asset/cardoors.blood` and drawn in the axes of the car; `Cast.put` turns them on the hinge that `seat_in` names. The Stura came without an inside, so that file builds the part of one that an open door shows.
`game/carshot.blood` is the camera: one place beside and behind the door, chosen once by what is free, by whether a car is about to drive through it and by how well he is seen. It moves there and on to the driver's camera only where that way keeps 0.7 m from his head and clear of cars and walls, else the picture is cut.
Into a tram or a taxi and out of it the picture is always cut (`front/stroll.blood`).
Facts: `door.gap` (least distance of a lens from his head since the script began), `door.sticks_out` (pictures with his head through the roof), `door.cuts`, `door.open`, `door.side`, `door.into`. `tests/run/rides/doors.jsonl` plays all four cars, at a wall, on a slope, by night, in rain and in a hurry; run it with `--drive`.

## The Pulce from close by

`game/fittings.blood` draws what moves on the player's car: wipers that run while it rains and end their sweep when it stops, the rim that turns with the wheels, two dials with pointers and the inner mirror. The meshes are `ride/wiper`, `needle`, `dials`, `inner_mirror` (`cook/mesh/dash.blood`) and `pulce_steering`. The tint of the car's glass carries the place of the sweep, so `wiped` in `shaders/material/car.slang` keeps the swept part clear; its numbers are those of `fittings.blood`. The two wipers of the source model are dropped in `carfix.tsv`.
`cook/asset/round.blood` splits the edges of tyres, rims, arches and the steering rim along their circles.
At the kerb no car stands beside one of its own shape (`like_a_neighbour` in `traffic/cars.blood`).

## What makes a car look real

- Lacquer is almost flat: the skin of an orange has slopes of a few thousandths. With ten times that every reflection had torn edges (`shaders/material/car.slang`).
- Dirt dulls the coat but never under 0.4, where `mirror.slang` stops to look sharply: that border would be a hard edge in the reflection.
- Panes add what they cover to the alpha of the lit picture (`BLEND_GLASS`); `final` finds the share of a pane as what is over 1. Its colour rules go by what a pixel is made of, and behind a pane that is not what sends the light: a driver became an orange patch on the windscreen. The temporal filter reads the alpha clamped.
- `cook/asset/cars.blood` mends the sources: tyres are always rubber, a wheel is never lacquered, white corners of a picture become silver or lacquer (`in_white`), the Pulce's door mirrors are mirrors, and the Stura has linings in its arches.
- The taxi's ceiling has no weave: so fine and so near it stands as rings. Letters on displays are real type.
- On the move the chase camera swings up to 0.38 rad round a pier that would hide the car (`SWING`, `front/camera.blood`).
- A street that runs under a house has one arch at each end, however many pieces a kerb or an island cuts the wall into (`gate_run`, `cook/mesh/town.blood`). One arch for each piece put pillars into the lanes, and cars drove through them.

## Cars at crossings

A driver waits for whoever is in his own lane or will be within 3.4 s (`Traffic.walked`), not until the whole crossing is empty, and does not roll onto a crossing that a standing queue would keep him on. Where the stripes lie before a light, the stop line moves back behind them (`fill_holds`). Before stepping out, people look for a car that cannot stop even while others are still crossing. Parked cars are turned from traffic's models into shapes of the cast in `Scenery.compose`; without that the taxis of a rank are drawn as something else.
