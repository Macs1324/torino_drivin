# The map: what is new, and where

Metres. `x` to the east, `z` to the south; `x = E - 396500` of UTM 32, `z = 4991700 - N`. Heights: metres above
sea less 238. The code wins over this page.

## Vanchiglia

The quarter between Corso San Maurizio, the Po and Corso Regina Margherita, x 840 to 1420, z -80 to 460, has the level of the centre: streets with
kerbs and lanes, trams, houses with courts, lamps, trees, shops, people. Good points for a story, all on the pavement:

| What | x, z | Look at |
|---|---|---|
| La Fetta di Polenta (Casa Scaccabarozzi), corner of Corso San Maurizio and Via Giulia di Barolo | 910, 410 | the narrow yellow house at 922, 390: very tall, and only some 70 cm deep at one end |
| Piazza Santa Giulia, open half | 1172, 128 | market in the morning, benches along both sides |
| Santa Giulia, the church | 1160, 145 | its front of brick and stone; bell tower at 1145, 176, spire at 1124, 188 |
| Beppe's workshop | 1115, 156 | |
| Bridge Regina Margherita | 1828, 420 | its dam is raised by `raise_ends` in `cook/city/terrain.blood`: the survey sees the bank there |

Traffic, trams and the way finding of people work there as in the centre: the lanes are part of the main network.

## Doors, digs and other things a story uses

- `TOLD` in `cook/mesh/trade.blood` puts a door exactly where a story says one is: San Lorenzo at -9.6, -90.6; the devil's door at -453.2, 380.5;
  the house doors of the parcels. A new `@door` of a story goes there too, or it may meet a barred window. No test compares the two lists.
- Digs (`PROP_DIG`), with boards, sign and lamps: -125, 38 (Via Pietro Micca), 61, 682 (Via Giolitti), 473, 891 (Via della Rocca). `by_hand` in
  `cook/city/items.blood` looks for the nearest free paving round the place it is given.
- Fontana Angelica stands at -593, 157.2 and looks to the north-east; its best side is seen from -581, 140.
- Benches: Piazza Maria Teresa round 468, 936; Piazza Santa Giulia round 1180, 118.
- Names over shops (`cook/mesh/names.blood`) are put together from a trade and one of 48 words; none comes twice within 300 m. Painted boards and
  whole fronts carry a name in the picture, and hang at most once in 300 m.

## Landmarks that were built anew

Piazza Carlo Alberto with the front of Palazzo Carignano (`risorgimento.blood`), the brick front of Piazza Castello with the opera house and its red
banners (`facade.blood` kit X, `theatre.blood`), Torre Littoria with its round balconies (`landmark2.blood`), Fontana Angelica (`land.blood`).

## Far away

`tools/geo/suburbs.py` takes every larger building of the Comune beyond the belt of `hill.py` as walls and roofs, `Placer.suburbs` in
`cook/mesh/hill.blood` draws them. The horizon shader paints streets, roofs and lights on the plain behind them.

## Checks

`build/cook-city` prints lanes, steps and what is out of reach. `cook.mesh` tests: `blood test cook.mesh --engine native`.
`build/cook-mesh shoot data/cooked/city.geo OUT.png X,1001.6,Z X,1003,Z [night]` draws the city without a graphics card; heights from 1000 count from
the ground. It leaves out landmarks, hill, people and pictures of paid models.
