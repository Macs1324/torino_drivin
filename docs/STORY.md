# The story: a life in Turin

You arrive on a Saturday in late October with a small old car, the key to two rooms under the roofs of Via Po, and a notebook. All three belonged to **barba Michel** ("barba" is Piedmontese for uncle), a tram driver on line 13 for thirty-four years. The notebook is half legible: rain got at it, and so did his handwriting. It is about the city, and it is addressed to an **M.**

The tone is warm and dry. No crime, no chosen one. The secret of the city is that somebody looks after it: stops the fountain that drips, winds the clock, leaves a coffee paid for whoever comes next. Michel did it at night for years, with friends who never called it anything. By the end you know them all, M. included, and the last page of the notebook is empty because it is yours.

## Main thread: eight chapters

| # | Chapter | Where | What happens |
|---|---|---|---|
| 1 | La chiave | Piazza Castello, Via Po | A notary's clerk hands over car, key and notebook. Adelina, who has kept the stairs for forty years, decides you may stay. |
| 2 | Il posto al finestrino | Piazza Castello, Piazza Vittorio | A coffee where Michel took his. Nives drives the 13 now and knows which seat was kept free, and for whom. |
| 3 | I debiti | Porta Palazzo, Quadrilatero | The market in the morning. A page of debts that are all somebody else's, and three to settle on foot. |
| 4 | Il toro verde | Vanchiglia and the toret | The car stops. Beppe mends it, and tells why Michel oiled fountains at night. Marks under three of them spell a place. |
| 5 | Bianca e nera | Statuto, Solferino, Via XX Settembre, Castello, Gran Madre | The walk of the two triangles, at dusk, with a retired physics teacher who believes none of it. A puzzle whose answer is not magic. |
| 6 | Tre fotografie | San Carlo, Carignano, the Mole | Three pictures of 1961 to take again from the same place. In each there is the same woman. |
| 7 | M. | Piazza Maria Teresa, Valentino, Murazzi | She is eighty-four and not impressed. What you say to her matters. A drive at night, slowly. |
| 8 | Il Monte | Monte dei Cappuccini | The night walk up. Everybody who came. The lights below, one quarter at a time. |

## Beside it

- **Ten side stories**: the cat Cavour; Samira's arcades; the pensioners' roadworks; the letter with no number; Dario and the flowers; the four dead lamps; the tourists and the bull; the seven o'clock coffee; the last tram; the cello.
- **La via del bicerin**: eight historic cafes, each with one thing to taste and one page.
- **Toret**: every green bull that the open map of the city knows. They count by themselves; Beppe has views on the number.
- **Photo tasks**: eight pictures for the window of Tecla's shop, taken with photo mode.
- **Consegne**: Ines sends you with parcels on foot, by bicycle and by car. Pay follows the distance and the way you go.
- **The Pulce**: six parts, each found, bought or earned. The car drives better with every one.
- The driving missions are asked for by people: Nives, Beppe, Zeno, Ermete, the baker.

## Systems

- **People** have places and hours. They are where the city would have them: at the market in the morning, under the arcades at six.
- **The journal** is the notebook. Pages fill in; nothing is counted on screen except what a person would count.
- **Marks on the map** appear when somebody tells you of a place.
- **Money**: a coffee is 1, a bicerin 7. Jobs pay. You cannot starve; you can be poor.
- **Time**: days last 48 minutes. The bed, a bench or a long coffee pass the hours.

## How it is made

`rules/tale.blood` is a small machine: every fact is a named whole number (`met.adelina`, `q.toro`, `taste.bicerin`), everything written is text in `rules/tales/*.blood`, and a story is lines of that text. Saves hold the facts by name, so stories may be added without breaking old games.

```text
@spot fiorio 190 175 r 8                                 a place: x z, and how near counts
@person adelina | Adelina | Adelina                      then its lines: look N, at SPOT 7:30-20:00 [if ...] [turn DEG] [clip N] [lamp lit]
@page bicerin | Il bicerin | The bicerin                 then: sketch NAME, and lines beginning with >
@quest toro 4 | Il toro verde | The green bull           then its steps
- Trova Beppe | Find Beppe                               one step: what the journal says
  to beppe                                               where the mark stands: a spot or a person; several lines `to X if COND`: the nearest open one
  when near garage & hour 8-19                           goes on by itself when this holds
  do page toro & money -20                               what happens then
@talk adelina if q.chiave=2                              the first talk whose condition holds is held
adelina: Buongiorno. | Good morning.
? Buongiorno a lei. | And to you. -> polite              a choice; choices in a row are one question
:polite                                                  a label
! set met.adelina & mood adelina 1                       effects
-> end
@aside musica phone mark barca if q.toro=1 & way toro 200-900   said once on the way; `phone`: a call; `mark`: puts a place on the map
nives: Lines as in a talk, no choices. | ...
@shop bicerin | Al Bicerin | Al Bicerin                  then: at SPOT hours, item KEY PRICE | it | en | it text | en text
```

Conditions, joined by `&`: `name`, `!name`, `name=3`, `name>=3`, `near SPOT`, `hour 17-21`, `money>=20`, `day 1` (Monday), `way QUEST FROM-TO` (that quest is followed and its goal is so many metres away), `night`, `rain`, `foot`, `car`, `bike`, `tram`. Effects: `set n`, `name=3`, `name+1`, `money -7`, `mood PERSON 1`, `page KEY`, `mark SPOT`, `quest KEY`, `next KEY`, `time 18:30`, `sleep`, `job N`, `go SPOT`, `dress`, `car` (the own car waits in a free space near by), `say`.

More for a spot: `gaze X Y Z` (what one looks at there; Y is the height above the sea of the city, not above the ground), `span N` (its height in metres: the camera steps back until it fits), `y N` (its floor, for rooms), `snap 0` (exactly there), `turn DEG`. More for a person: `coat N`, `wave on` (raises a hand from 16 m), `look bed|wardrobe|cat`. A post may ask `near SPOT`: somebody who only stands there while the player is near.

- **Nobody appears in view.** People take a post unseen, or while the player is more than 150 m away. So a post must begin one step before the player is sent there.
- **The first talk in the order of the text wins** whose condition holds. Lines for one night therefore stand before the everyday ones.
- **A talk can be left at any answer.** Whatever a line has set until then must leave a way on; a test walks off in the middle of talks and still ends every story.
- **On the way** something happens on every stretch of more than a few hundred metres (`rules/tales/way.blood`): a call, a remark, a view. At
  least 40 s lie between two, 100 s after a call, none begins in a talk, at a counter or in a pastime.
- **The key knows what one came for.** The person, the door or the counter that the step means goes before whatever is nearer (`Spots.wish`).
- **Inside a room** the goal says `Esci` with a door when it is elsewhere, and the small map is away. `Il 13 è qui: sali` stands for the
  distance when the tram waits with open doors.
- **A taxi** has the goal of the story as the last row of its places.
- **Pastimes** (docs/LIFE.md) give the facts `busked`, `rowed`, `served` (`Tale.lived`): a leaf in the notebook, and a remark of Adelina, Nives, Renzo.
- **The goal** adds the hour when the person is not there yet, leads to a door from outside and to the person inside, and falls back to the open chapter when a side story ends. On the counter a dot marks what the step waits for.

**Tests**: `blood test rules/tale_tests.blood` checks that every name exists, that every text has both languages, and plays every quest to its end with a reader who picks answers by chance.

`blood test game/story_tests.blood` does the same with a real city: every place has ground, everybody can be reached and talked to with the key at every one of his places, the first chapter is walked, a driving job begins at the wheel.

`look none` makes a thing instead of a person (`look stairs` goes up, `look bell` rings). `lamp lit` puts a lantern in the hand after dark; the player gets one for the way up the Monte.

## Where the code is

| File | What |
|---|---|
| `rules/book.blood`, `rules/tale.blood` | reads the text; the machine |
| `game/hook_story.blood` | the machine inside the simulation: who stands where, talking, money, parts of the car. Orders come as `CMD_STORY` |
| `game/tell.blood` | words for the screens, notes, the goal, the camera of a talk |
| `front/notebook.blood` | the screens Talk, Journal and Shop, marks on the map; drawings are one picture, `art_journal`, that `tools/tex/gen.py journal` makes |

## Keys and words on the screen

- What the open step waits for has the key alone. Anything else within reach is an aside (`Sim.aside`, `SPOT_ASIDE`): small, without the bright line, and named with what it is not for ("Tram 15: non va alla Gran Madre"). Where a story goal and a driving job share a spot, a press serves the story and 0.7 s of holding (`HELD`) the job.
- A goal is one short line: a verb, whom or what, where. The hour is added only while the person is not there.
- The door of a house stays open past its hours while the person whom the story leads to is inside (`Sim.goal_room`).
- At a cafe table the prompt also says how to get up, as in a taxi how to get out. Prompts keep off the small map (`Motion.beside`).
- A place where something is to be photographed is one from which it is seen (test in `game/story_tests.blood`).
- From the loading picture the street appears in one slow dissolve (`WAKE_TIME`), without darkness between.

## Scripts

`{"do":"story","quest":"toro","step":2}` puts a story at a step, `{"do":"story","meet":"beppe"}` puts the player before somebody. Facts: `story.quest`, `story.step`, `story.talk`, `story.answers`, `story.talking`, `story.counter`, `story.torets`, `story.parcels`, `story.sights`, `story.here` (the key would use the person the goal means, or who stands at the place it means), `story.goal_m`.

`{"do":"walk","goal":true,"run":true}` walks to the goal, `"car":true` to the own car, `"order":true` to the counter of the room. `{"do":"pace","ticks":8}` lets more time pass per picture. `{"do":"gaze","at":[x,y,z]}` turns the head. `foot` restarts the walker, so `story` comes after it.

`tests/run/story/play/make.py FILE.play > FILE.jsonl` writes a script from short lines (`go`, `talk adelina`, `taxi`, `order platti`); its head lists them.

`tests/run/story/first_hour.jsonl` plays from the title to the first morning with the keys. `people.jsonl` shows people, a counter, notebook and map over the day; `screens.jsonl` the same in English with a pad; `late.jsonl` the last chapters.

`tests/run/story/whole/run.sh OUT [FROM [TO]]` plays the main story in one chain, `N.play` after `N.play`: each leg starts from the menu with the save the one before left (`OUT/save.N`). A leg that must wait for an hour sets the clock with `sky`; everything else is done with keys. The driving is the autopilot's.

`play/changes.play` and `changes2.play` (cafe, car) film the changes between states picture by picture and `play/film.py OUTDIR` measures them: dark and still pictures, jumps of light. `play/screens.play` shows every screen; run it at 3440x1440, 2560x1440 and 3840x2160.

`play/*.jsonl` are the chapters and side stories played with the keys, walking and driving between the places. RES=1280x720 SECS=150 is enough for each; the long ones may be cut by a loaded machine.

| Played | Time | Longest stretch without a talk or a choice |
|---|---|---|
| 1 La chiave | 4 min | 2 min to the house |
| 2 Il posto al finestrino | 9 min | 2 min in the tram, with the skip |
| 3 I debiti | 10 min | 3.5 min, Porta Palazzo to the Consolata |
| 4 Il toro verde | 23 min | 7 min drive to Beppe; the autopilot is slow |
| 5 Bianca e nera | 21 min | 6 min each to the devil and over the river |
| 6 Tre fotografie | 12 min | 4 min to the Mole and back |
| 7 M. | 24 min, before the car waited for the way to Baratti | 5 min drive along the river |
| 8 Il Monte | 6 min from the foot of the hill | 1.5 min between the lanterns at the bends |
| Cat, arcades, diggings | 7, 4, 7 min | 4 min |
| Letter, flowers, lamps, tourists | 5, 1, 5, 2 min | 3 min |
| Parcels on foot | 5 min each | 2.5 min |
| The eight cafés | 15 min for six, on foot; the last two were played one by one | 1.4 km to the seventh: take a tram or a taxi |

While an autopilot is on it takes the keys: `go` switches it off, so a talk after a drive needs a `go` before it.

## Open

- All eight photographs of `vetrina` were never taken in one go (three were).
- With full traffic the autopilot of `job_taxi.play` can wait for ever behind a car that stands in the crossing at (-82, 43); the play drives with 0.3 of the traffic.
- In a talk the player's back hides part of whom he meets (Pepino, Ermete).

## The last night

On the terrace before the church of the Monte the parapet has a corner at 945, 1260 that points at the Mole. Ten people and the cat stand along it (`monte1` to `monte10`); they look at the city and turn only to somebody within 2.2 m. After the last talk `go accanto` starts the closing shot (`closing_camera` in `game/welcome.blood`): 26 s, with the last page line by line. A step of the player ends it; with reduced motion it is left out. They stay while the fact `colle` is set and the player is near, until he sleeps.

