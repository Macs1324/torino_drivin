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
  to beppe                                               where the mark stands: a spot or a person
  when near garage & hour 8-19                           goes on by itself when this holds
  do page toro & money -20                               what happens then
@talk adelina if q.chiave=2                              the first talk whose condition holds is held
adelina: Buongiorno. | Good morning.
? Buongiorno a lei. | And to you. -> polite              a choice; choices in a row are one question
:polite                                                  a label
! set met.adelina & mood adelina 1                       effects
-> end
@shop bicerin | Al Bicerin | Al Bicerin                  then: at SPOT hours, item KEY PRICE | it | en | it text | en text
```

Conditions, joined by `&`: `name`, `!name`, `name=3`, `name>=3`, `near SPOT`, `hour 17-21`, `money>=20`, `night`, `rain`, `foot`, `car`, `bike`, `tram`. Effects: `set n`, `name=3`, `name+1`, `money -7`, `mood PERSON 1`, `page KEY`, `mark SPOT`, `quest KEY`, `next KEY`, `time 18:30`, `sleep`, `job N`, `go SPOT`, `say`.

**Tests**: `blood test rules/tale_tests.blood` checks that every name exists, that every text has both languages, and plays every quest to its end with a reader who picks answers by chance.

`blood test game/story_tests.blood` does the same with a real city: every place has ground, everybody can be reached and talked to with the key at every one of his places, the first chapter is walked, a driving job begins at the wheel.

`look none` makes a thing instead of a person (`look stairs` goes up, `look bell` rings). `lamp lit` puts a lantern in the hand after dark; the player gets one for the way up the Monte.

## Where the code is

| File | What |
|---|---|
| `rules/book.blood`, `rules/tale.blood` | reads the text; the machine |
| `game/hook_story.blood` | the machine inside the simulation: who stands where, talking, money, parts of the car. Orders come as `CMD_STORY` |
| `game/tell.blood` | words for the screens, notes, the goal, the camera of a talk |
| `front/notebook.blood` | the screens Talk, Journal and Shop, marks on the map; drawings come from `front/tools/sketches.py` |

## Scripts

`{"do":"story","quest":"toro","step":2}` puts a story at a step, `{"do":"story","meet":"beppe"}` puts the player before somebody. Facts: `story.quest`, `story.step`, `story.talk`, `story.answers`, `story.talking`, `story.counter`, `story.torets`, `story.parcels`, `story.sights`.

`tests/run/story/first_hour.jsonl` plays from the title to the first morning with the keys. `people.jsonl` shows people, a counter, notebook and map over the day; `screens.jsonl` the same in English with a pad; `late.jsonl` the last chapters.

## Open

- **The last night stands on the cobbled yard before the church of the Monte** (x 925 to 955, z 1262 to 1290, 42 to 43 m up), not on the slope. Eight people stand along its north-west rim, from 941, 1275 to 952, 1276 (43.4 m up, where the plateau breaks off; below it the cobbles fall by half a metre a metre); the player comes from the church and looks past them at the city.
  - MAP: the woods close the view. Seen from 946, 1277 at 45 m the way must be free between the headings 305 and 355 degrees: Via Po lies at 324, Piazza Vittorio at 339, the Mole at 344. Trees in that wedge down to the river should stay under the line from the eye to the roofs of Piazza Vittorio (about 38 m up at 60 m, 25 m up at 200 m). A low wall or rail along the rim, a bench, and no lamp post or monument between the group and the Mole.
  - LIGHT: the lit city from there at 19:00 to 22:00, clear sky, day 290. The group carries hand lanterns (`CLIP_LAMP`); at present their light burns the ground yellow-green within one metre and leaves faces dark from behind. One warm lamp at the church door behind the group would show the faces.
- The cat Cavour is told and spoken to, but not seen: he needs the sitting cat of `data/raw/gen/glb/cat.glb` as a mesh of actors.geo. The knocker, the lamps, the bench and the works are named and can be used, but have no mesh of their own.
- No spoken lines.
