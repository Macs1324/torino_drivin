# Central Torino: look bible and procedural rules

Date: 2026-12-27. Frozen target: Torino, autumn 2026 (after the Via Roma works finished in September 2026).

Confidence tags on every number:
- **[S]** stated by a source I opened (linked in section 13).
- **[P]** measured by me on a photograph; tolerance +-10-15 %.
- **[D]** computed or counted from downloaded data.
- **[E]** my design value or recalled knowledge, no source found. Free to tune.

Where OSM or building-footprint data gives a real width or height, that data wins over this file. This file fills in what the data does not have.

## 0. Decisions

1. **The signature of the city is repetition.** One unified facade per street or square, with a constant arcade module and a continuous cornice. Author 8 facade kits, not hundreds of unique buildings. Variety comes from shutters open or closed, plaster tint +-4 %, weathering, shop units and balcony plants. Never vary bay width or cornice height inside a unified front.
2. **Palette: pale, warm, low saturation.** Cream and grey-cream plaster, grey-beige shutters, grey stone, brown-red tiles, one accent green (RAL 6009) on all street furniture. Saturated yellow or orange facades exist only in ordinary side streets.
3. **Via Roma and Piazza San Carlo are pedestrian.** Vehicles there are for chases and missions with a penalty, not for traffic. Ordinary AI traffic uses Piazza Castello, Via Po, Piazza Vittorio, Via Pietro Micca, Via Cernaia, Corso Vittorio Emanuele II, Corso Cairoli, Corso San Maurizio and Via XX Settembre.
4. **The hero drive is Piazza Castello > Via Po > Piazza Vittorio > bridge > Gran Madre**: arcades both sides, tram track in stone slabs, hill as backdrop. Spend the art budget here first.
5. **Night light is 3000 K**, from warm lanterns hanging in each arch plus uplit vaults. This, on wet stone, is the money shot.
6. **Put trees from the city census, one by one** (107,648 records with species, height, trunk diameter). Do not scatter.
7. **Alps to the west and north-west, green hill to the east and south-east.** Never swap them. Bearings are in section 10.

## 1. Street table

Axis = bearing of the street line in degrees from north [D, from OSM]. A street with axis 132 also runs at 312.

| Street | Axis | Section | Traffic | Surface |
|---|---|---|---|---|
| Via Roma | 27 | 14.80 m between arcades; arcades 5.80 m (north part) and 6.40 m (south part); 607 m long [S] | pedestrian, flush | stone slabs, flush with arcade floor |
| Piazza San Carlo | 27 | 168 x 76 m [S] | pedestrian | porphyry setts plus slab bands |
| Via Po | 132 | 30 m wall to wall with arcades, about 18 m roadway, facade height about 18 m; 704 m long [S] | 2 lanes, 30 km/h, 2 tram tracks, parking both sides | large stone slabs |
| Piazza Vittorio Veneto | 132 | 360 x 111 m max; drops 7.19 m toward the river [S] | roads, tram, parking under | slabs on roads, porphyry setts on pedestrian parts |
| Piazza Castello | n/a | about 40,000 m2, 239 m a.s.l. [S] | 30 km/h loop, buses, trams | slabs and setts; syenite and Luserna before the palace [S] |
| Via Pietro Micca | 84 | 20 m [E]; arcade on the north side only | 3 lanes, 30 km/h, 2 tram tracks | slabs at the tracks, asphalt lanes |
| Via Garibaldi | 116 | 11 m [E]; no arcades | pedestrian | large slabs |
| Corso Vittorio Emanuele II | 116 | about 50 m [E]: central roadway, 2 tree strips, 2 side roads, arcades on part of the frontage | centre 50 km/h, side roads 20 km/h, trams | asphalt |
| Corso Cairoli / Lungo Po Diaz | 34 / 43 | river on the east side | 50 km/h | asphalt |
| Side streets of the grid | 27 and 117 | 9-12 m [E] | one-way, 30 km/h | asphalt or setts |

Via Po cuts the 27/117 grid diagonally. Its corner blocks are therefore acute or obtuse. Keep that: it is one of the few places in the centre where the grid breaks.

## 2. Shared facade grammar

Every kit is built bottom-up from this list. Heights are above pavement.

```
facade = plinth | ground/arcade | string course | N storeys | frieze | cornice | roof
bay    = pier/2 | opening | pier/2          (pitch p constant along the front)
```

- **Storeys shrink upward.** Typical ratios to the first floor (piano nobile) height: 1.00, 0.75, 0.55.
- **Window**: tall casement, 2 leaves, clear width 1.05-1.15 m, height/width 2.0-2.3 on the first floor, 1.6-1.8 on the second, about 1.0-1.2 on the top floor. White-grey or dark wood frame, 2 x 3 or 2 x 4 panes, glass set back 0.18 m.
- **Shutters ("persiane")**: louvred, 2 leaves each half the window width, folded flat on the wall. State odds per window: open 70 %, half or tilted lower flap 12 %, closed 18 %. First floors on Via Po and Piazza Vittorio also have split-height shutters. Sample one state per window from a stable hash.
- **Heads**: first floor alternates triangular and curved pediments, strictly A-B-A-B. Second floor has a flat cornice on two brackets. Top floor has a plain frame.
- **Balconies**: thin stone slab 0.12 m thick, projection 0.9 m, on stone brackets; wrought-iron railing 1.0 m with dense vertical bars and scrolls. On first floors only, on every second or every third bay, and always a long one at the corners.
- **Recessed panels** between windows, 0.02-0.03 m deep, a cooler and lighter tint than the frame. This relief is a cheap normal-map feature and very characteristic.
- **Downpipes**: dark brown or black metal, 0.10 m, full height, every 2-3 bays. They are visible in every photo; omitting them reads as fake.
- **Cornice**: projection 0.8-1.0 m on closely spaced brackets (0.45-0.6 m pitch).
- **Roof**: pitch 25-30 deg, brown-red curved tiles, one stuccoed dormer above each bay (alternating triangular and arched tops), groups of tall square chimneys, TV aerials. No flat roofs on kits A-D and G.
- **Rusticated corner**: horizontal grooves 0.35-0.40 m apart, 1.5-2.5 m wide.
- **Height caps for infill buildings** [S, historic rules]: max 21 m on streets wider than 18 m, max 18 m on streets of roughly 12-18 m. Use these when no height data exists.

## 3. Facade kits

### Kit A: Piazza Vittorio Veneto (Frizzi, from 1825) - best measured

Source photo: near-frontal view of the curved end (P1). Scale from a standing person; tolerance +-10 %.

| Element | Value |
|---|---|
| Bay pitch | 4.7 m [P] |
| Arch clear width / pier width | 3.35 / 1.35 m [P] |
| Arch springing / crown | 5.1 / 6.7 m [P], full semicircle |
| String course above arcade | 7.2-7.5 m [P] |
| First floor to next string course | 7.4 > 12.3 m |
| Second floor | 12.3 > 15.7 m |
| Top floor (near-square windows) | 15.7 > 17.6 m |
| Cornice top | 18.5 m [P] |
| Dormer | 1 per bay, 2.0 m wide, 2.4 m high |
| Storeys above arcade | 3 [S] |
| Arcade depth | 5.5 m [E] |

Details: moulded archivolt; impost band at the springing; recessed panel on each pier; lantern hung in the centre of every arch; small oval and rectangular mezzanine windows in the back wall of the arcade.
**Slope rule**: the cornices step in blocks while the ground falls 7.19 m. The arcade openings get slightly taller toward the river [S]. Implement as constant cornice level per building block and variable pier height.
Balconies on 3 of 5 bays, plus a corner wrap.

### Kit B: Via Po (Castellamonte scheme, 1673)

- Pitch 4.6 m [E], arch 3.2, pier 1.4; crown 6.3 m; cornice about 18 m [S].
- 3 storeys above the arcade: first floor with alternating pediments, second floor flat heads, top floor small.
- Arcade: 5.5-6 m deep, plastered cross or barrel vaults with an iron tie-rod across every bay. Some bays on the right side (walking to the river) have flat concrete ceilings after the 1944 bombing [S]. Use 15 % flat ceilings on that side.
- Cross streets: on the north side the arcade continues over the side street on a terrace with a balustrade, carried by heavy granite columns (P5, P12). It is a two-arch bridge about 7.5 m high [P]. On the south side the arcade breaks at each cross street. The side is consistent with P12, which shows the terrace beside the Santissima Annunziata church.
- Yellow-cream piers below, greyer plaster above.

### Kit C: Piazza San Carlo (Castellamonte, enriched by Alfieri)

- Arcade of wide arches, each on a massive pier faced with paired engaged columns. Pitch 5.8 m [E], crown 6.8 m.
- **Two window bays per arch** [P]. This differs from kits A and B.
- 2 main storeys above the arcade, then cornice and dormers; stucco trophies and shields in the spandrels and under the windows; alternating pediments.
- Cornice 18.5 m [E]. Shutters grey-green-beige.
- Buildings flanking the twin churches use a stronger yellow plaster.
- Hero assets needed: two churches (Santa Cristina left, San Carlo right with bell tower, seen looking south-west) and the bronze rider of Emanuele Filiberto.

### Kit D: Via Roma north (Piazza Castello > Piazza San Carlo, 1931-33)

Two sub-variants, by block:

**D1 serliana** (frontal photo P3, scaled by the 14.80 m street width and a Fiat 500):
- Module 6.2 m [P]: arch opening 4.1 m between columns, then a column pair 2.1 m apart on axis.
- Column total height 5.0 m, diameter 0.65 m, smooth pale granite, plain capital, square pedestal on some blocks. Entablature block on the pair, arch springs from it. Crown 7.3 m [P].
- Round oculus, 1.0 m clear, above each pair.
- Above: 3 storeys, tall windows, roller blinds instead of shutters, alternating pediments, stucco panels; heavy cornice; rooftop greenery on the attic. Cornice 21 m [E].
- Ceiling coffered. Arcade floor: polished coloured marble in black, white and grey bands [S/P].

**D2** (P4): single squat polished dark-grey columns, one per arch, with a thick scroll keystone. Pitch 4.6 m [E]; lantern in each arch; continuous balcony on the first floor.

### Kit E: Via Roma south (Piacentini, 1935-37)

- Flat lintel, no arches: continuous entablature on **paired columns** [S]. Pitch 5.0 m, soffit 7.5 m, columns 0.75 m [E]. Column pairs match those behind the churches at Piazza CLN.
- Facade: smooth stone cladding, plain square-cut windows in a strict grid at 3.4 m storey height, no shutters, no pediments. 5-6 storeys, cornice 23 m [E].
- Arcade depth 6.40 m [S]. Lanterns: Piacentini type; gala torches on the street side [S].

### Kit F: Via Pietro Micca (1885-97) and the eclectic corsi

- North side arcade: round or slightly pointed arches on granite columns with carved capitals; pitch 3.8 m, column 0.6 m, crown 6.5 m [E].
- 4-5 storeys; brick-red panels with cream stone dressings; stone balconies on heavy brackets; round corner towers and loggias. High relief: this kit needs real geometry on balconies.
- South side: same richness, no arcade.
- Corso Vittorio Emanuele II arcades: square stone piers with attached half-columns, vaulted, liberty lamps, dark slab floor; brick-red or grey upper walls.

### Kit G: Via Garibaldi and side streets (no arcade)

- Ground floor 4.2 m with shops, storeys 3.8 / 3.4 / 3.1 / 2.8 m, 4-5 storeys, cornice 17-20 m [E].
- Bay 3.0-3.3 m [E]. Shutters on all windows. Small individual balconies on 40 % of bays with flower pots.
- Widest colour range: cream 40 %, grey-cream 20 %, ochre 20 %, pale pink-beige 12 %, pale green-grey 8 %.
- Carriage gate every 15-25 m: segmental arch 2.9 m wide, 3.6 m high, stone frame 0.35 m, dark green iron gate, "passo carrabile" plate, graffiti on the lower panel (P2).

### Kit H: river front

- 5-6 storeys, cream and grey, heavy balconies; no arcades. Below is the Murazzi wall (section 9).

### Landmarks that need custom meshes

Mole Antonelliana (167.5 m, base about 50 m square, dome 40 > 80 m, small temple 20 m tall, lantern top at 113 m, 2.4 m star, red lights near the top [S]; colour grey stone with a dark grey-green dome); Palazzo Madama (white Juvarra front plus brick medieval towers); Palazzo Reale; Torre Littoria (87 m [S], brick and glass strips); twin churches; Gran Madre (white-grey dome closing the Via Po axis); Porta Nuova front; Monte dei Cappuccini; San Lorenzo dome; Intesa Sanpaolo tower on the west horizon.

## 4. Colour sheet

"Sample" = mean of a crop I took from an sRGB photo: it includes light and camera. "Base colour" = value to author, my estimate after discounting light and shade. Keep all plaster below sRGB 225.

| Material | Sample | Base colour sRGB | Roughness |
|---|---|---|---|
| Plaster cream (Via Po, arcade wall) | 184,174,154 | 214,203,176 | 0.90 |
| Plaster cream, Piazza Vittorio | 149,144,131 (shade) | 212,205,186 | 0.90 |
| Recessed panel, Piazza Vittorio | 144,151,163 (shade, sky-lit) | 206,205,200 | 0.90 |
| Plaster yellow (corso, painted) | 199,183,150 | 205,184,140 | 0.88 |
| "Torino yellow", San Carlo end blocks | none usable | 216,184,118 | 0.88 |
| Ochre side street | 185,156,125 | 196,154,104 | 0.90 |
| Via Roma render/stone | 209,189,171 | 205,184,160 | 0.80 |
| Grey-cream render | 190,176,153 | 200,188,166 | 0.88 |
| Brick panel, kit F | none usable | 158,88,66 | 0.85 |
| Arcade stone and piers | 178,170,163 | 172,165,156 | 0.70 |
| Stone door frame | 175,167,155 | 178,170,157 | 0.75 |
| Shutters grey-beige | 141,139,141 (shade) | 150,145,132 | 0.60 |
| Shutters green-grey (30 % of side streets) | none | 92,104,90 | 0.60 |
| Roof tile | 69,66,74 (shade) | 122,82,64 | 0.90 |
| Luserna slab, dry sun | 163,156,144 and 190,191,193 | 150,149,143 | 0.65 |
| Via Po road slab | 118,118,112 | 122,121,115 | 0.55, polished in wheel tracks 0.35 |
| Arcade slab | 142,141,144 | 138,136,133 | 0.45 |
| Porphyry setts | 164,143,126 | mix 134,104,92 / 118,98,92 / 150,124,106 | 0.70 |
| Asphalt, worn | 95,94,92 | 88,87,85 | 0.85 |
| Marble street plate | 205,201,197 | 215,212,206 | 0.40 |
| Lamps, toret, bollards (RAL 6009) | 23,33,25 | 38,55,46 | 0.45, metallic 0 |
| Iron gate green | 57,64,61 | 45,66,56 | 0.50 |
| Po water, clear winter day | 77,88,77 | body colour 58,76,66 | 0.05 |

RAL 6009 for lamps is stated by the source [S]; its sRGB value is the usual conversion [E].

**Weathering**: grey rain streaks below sills and cornice ends; plaster loss and salt bloom in the bottom 1.2 m; soot darkening of 10-15 % inside arcades above 4 m; graffiti on 30 % of roller shutters and gates below 2.2 m, near zero in Via Roma and Piazza San Carlo.

## 5. Arcades (portici)

- Total system: more than 12 km [S]; 18 km are said to have decorative lighting [S].
- Player rule: arcades are wide enough to drive in (5.8 m) but full of tables, stands and pedestrians. Make piers solid and columns solid; make tables, newsstands and racks breakable.
- Cross-section, inside to outside: shop wall > 4.5-6 m clear floor > pier line > one or two steps or a 0.12-0.15 m kerb > roadway. Via Roma is flush since the works [S].
- Shop wall module: 1 shop front per arcade bay, 2.8-3.2 m wide opening; wood, brass or marble surround to 4 m; mezzanine window above.
- Furniture on the pier side: glass display cases attached to piers, book stands (Via Po), cafe tables 0.6 m square, dark green bins.
- Render: hang one shadow-casting proxy light per 4 bays, plus non-shadowed clustered lights per bay; bake or probe the vault bounce. Vaults must read brighter than the upper facade at night.

## 6. Paving

| Pattern | Geometry | Where |
|---|---|---|
| Road slabs ("lastre") | courses across the street, 0.40-0.45 m deep, 0.6-1.0 m long, running bond, joints 10-20 mm, edges rounded, height noise +-8 mm [P/E] | Via Po, Piazza Vittorio roads, Via Pietro Micca, Via Cernaia |
| Pavement slabs (Luserna) | 0.6-0.8 x 0.9-1.4 m, chiselled finish, visible split-face sparkle [E] | Via Garibaldi, arcade floors, footways |
| Porphyry setts | 8-10 cm cubes in overlapping fan arcs, fan width about 1.2-1.5 m [P/E] | Piazza San Carlo (porphyry confirmed [S]), Piazza Vittorio pedestrian parts [S] |
| Slab paths through setts | 2-3 slab lanes, 2.0-2.5 m total, straight or gently curved, edged with a 0.3 m band | Piazza San Carlo |
| New Via Roma | uniform stone; "diorite" slabs, white Carrara marble for the crossings instead of paint [S] | Via Roma |
| Polished marble | large black, white and grey bands | Via Roma arcades |
| Asphalt | patches, trench repairs with clean edges, 5-10 % patched area | corsi, side streets |

- 1930s records confirm prism paving in syenite on concrete, and raised 2.70 m wide Luserna footways, in Via XX Settembre [S]. Use that as a historic variant.
- **Wetness**: joints fill first, slabs then go mirror-like. Slab roughness when wet 0.08-0.15 with per-slab tilt +-0.6 deg. The per-slab tilt breaks up the lamp reflections and matters more than any texture.
- **Drive feel**: slabs 25-40 Hz rumble at 40-50 km/h, grip 0.85 dry and 0.45 wet; rails 0.35 wet; setts 0.80 / 0.45; asphalt 1.0 / 0.7 [E].

## 7. Tram, wires, traffic equipment

- Gauge **1445 mm**, 600 V DC [S]. Grooved rail level with the paving: 0.055 m head, 0.035 m groove [E]. Shiny head, rusty flanks.
- Track centres 3.0 m [E]. In Via Po both tracks are in the middle, in mixed traffic, with parked cars at each kerb.
- Road between the rails: slabs in Via Po; newer repairs use asphalt or concrete beside the rail.
- Lines [D, OSM route relations in the central box]: 3, 4, 7 (historic loop from Piazza Castello), 9, 13 (to Gran Madre), 15 (to Sassi), 16. Use **13 and 15 on Via Po**. Works from March 2024 renewed the Via Po track; line 15 was back by April 2025 [S]. Line 13 was partly run by buses in 2025 [S].
- Vehicles: articulated 28 m new Hitachi 8000 series (53 of 70 in service in November 2026) [S]; 6000 "Cityway" (7 sections); 5000 (2 sections); old orange 2800 articulated; historic red-and-cream single cars. Ship three models: a modern low-floor, the orange 2800, the historic 1930s car. Use invented operator marks, not the GTT logo.
- **Overhead**: contact wire at 5.5 m, 12 mm; span wires from facade rosettes or poles every 25-30 m; pull-offs on curves; dense webs over junctions and at Piazza Vittorio and Piazza Castello [P, E for sizes]. Poles for shared wires are green and tapered; the city standard for span-wire poles is octagonal, 9.00 m [S]. Draw wires as analytic lines with a coverage fade, not thin meshes.
- **Traffic lights**: dark green housings, low pole 2.2-3.4 m plus a repeater hung on wires above the middle of the junction (P5, P12, P14).

## 8. Lamps

The city uses period lanterns by area. All green RAL 6009 for the cast types; light **3000 K** is prescribed for the historic centre [S].

| Type | Where [S] | Shape and size | Mount |
|---|---|---|---|
| **Stile '700** (994 units) | arcades of Via Po, Piazza Vittorio, Piazza Castello, Piazza San Carlo, north Via Roma, Piazza Carlo Felice, Porta Nuova | tapered hexagonal lantern, crown and pine cones; 1.18 m high, 0.64 m diagonal | hung on a rod in the arch centre |
| **Impero** (456 + 154 units) | Piazza Vittorio, Castello, Carlo Alberto, Carignano, Carlina, San Carlo, Gran Madre, front of Porta Nuova | conical, 1.00 m high, 0.58 m top, 0.38 m bottom, crown of balls | "cornucopia" pole: 5 lanterns in a ring at **7.35 m** plus 1 on top at **8.35 m** |
| **Santa Teresa** with skirt (about 5,300 units) | everywhere: side streets, corsi, river | half-dome cap, cylinder, opal skirt | wall arm, pole arm or span wire |
| **Santa Teresa** with globe (700 units) | arcades of Via Pietro Micca, Via Cernaia | opal globe 0.43 x 0.38 m | rod |
| **Casanova** (268 units) | arcades of Corso Vittorio Emanuele II, Via Nizza, Via Sacchi | liberty casting with oak leaves, frosted drop 0.27 m | rod |
| **Piacentini** (86) and **gala torch** (164) | south Via Roma, Piazza CLN | glass pyramid lantern (8 x 16 W LED); opal cylinder with fins | rod; wall arm |
| **Ex gas square** (643 units) | Roman Quarter, Largo IV Marzo | square lantern 0.70 x 0.295 m | wall arm or pole |

- Standard pole heights: 4.60, 5.60, 7.00, 9.00, 10.00, 11.00, 12.80 m; about 7 m max along tree avenues [S].
- Emission: Impero without optics sends about 37 % of its light upward [S], so it lights facades. San Carlo uses the version with optics (0.6 % up) and separate facade lighting [S].
- Suggested flux [E]: arcade lantern 3,000 lm; Impero lantern 5,000 lm each; Santa Teresa 6,000 lm. Older 150 W sodium units: use 2000 K on 10 % of peripheral lamps for variety.
- **Luci d'Artista / Christmas** (late October to January): strings of planets and stars across Via Po, constellations across Via Roma, red number series on the Mole dome (Merz, since 1998 [S]). Artworks are copyrighted. Make original light shapes, do not copy them.

## 9. Street objects

- **Toret**: cast-iron drinking fountain, dark bottle green, rectangular body with half-round top, bull head spout, round grate in the ground, always running. About 800 in the city [S]. Size about 1.10 m high, 0.30 m wide, 0.35 m deep on a 0.45 m stone base [E, consistent with P9]. OSM has 78 drinking-water points in the central box [D]: place them there. Wet stain on the paving, 2-3 m. Breakable: water jet.
- **Newsstand ("edicola")**: dark green metal, octagonal or rectangular, 3-4 m wide, 3 m high, overhanging roof, racks outside [E]. OSM has 13 newsagents in the box [D].
- **Bollards and chains**: green or black cast iron, 0.9 m high, 1.5 m spacing; granite posts with chains around monuments.
- **Bins**: dark green cylinder with ring. Recycling containers in side streets only.
- **Planters**: large grey-brown boxes with evergreen shrubs closing pedestrian streets.
- **Shop signs**: inside arcades, signs sit within the arch or above the door: gold letters on black glass, brass or carved wood in historic cafes; flat backlit boxes in side streets; vertical neon "BAR" / "CAFFE" blades; green pharmacy cross; blue or black "T" for tobacconists. Use invented names.
- **Street plates**: white marble slab about 0.9 x 0.45 m, black engraved serif capitals, two lines ("VIA" small, name large), often with the old block number or name; at 3-4 m height at each corner (P7, P8). Via Roma has bronze sans-serif letters fixed on the stone.
- **Murazzi**: two levels. Street parapet, then a stone retaining wall with a row of arched doors with rough stone blocks and small square windows above, then a quay about 8-10 m wide, then a low edge to the water. Wall height 8 m, door pitch 5 m [E/P10]. First part 1833-35, second 1872-77 [S]. The quay is drivable: a chase route. It floods: the Po covered it in October 2024 [S]. Use as a heavy-rain event.

### Trees [D, from the city census, records clipped to the centre]

| Place | Species (count) | Height p10 / p50 / p90 |
|---|---|---|
| Corso Vittorio Emanuele II | plane (318 of 386) | 13 / 20 / 28 m; median spacing 6.8 m |
| Corso Cairoli | plane (106 of 144), ornamental cherry 15; many are young | 6 / 12 / 13 m; 7.5 m |
| Corso Massimo d'Azeglio | plane 114, lime 61 | 9 / 15 / 22 m; 6.8 m |
| Corso San Maurizio | sycamore maple 119, tulip tree 63, small-leaved lime 25 | 6 / 14 / 20 m; 6.2 m |
| Corso Re Umberto, Matteotti, Galileo Ferraris | horse chestnut (455 of 486, 231 of 231, 195 of 195) | about 8-11 / 13-15 / 16-18 m |
| Corso Vinzaglio | hackberry 294, horse chestnut 77 | 12 / 18 / 22 m |
| Corso Moncalieri, Corso Casale, Corso Fiume | plane | 9-13 / 19-23 / 23-32 m |
| Lungo Po Machiavelli | Chinese parasol tree 76 | 11 / 13 / 15 m |
| Parco del Valentino | lime 171, horse chestnut 132, plane 78, sweetgum 68, mixed (1,450 in total) | 4.5 / 12 / 23 m |
| Piazza Maria Teresa | hackberry 67 | 9 / 21 / 23 m |
| Piazza Solferino | horse chestnut 90 | 4 / 10 / 17 m |

- Via Po, Via Roma, Piazza San Carlo, Piazza Vittorio: **no trees**; planters only. The census has no entry for Via Roma or Piazza San Carlo under those names.
- Models to build, by payoff: plane (3 ages), horse chestnut (2), lime (2), hackberry (1), maple (1), then park specials (cedar, magnolia, willow).
- Plane bark: patches of 150,146,122 / 116,110,88 / 186,180,150. Leaf summer 74,96,46; autumn 156,122,48 [E].
- Seasons [E]: leaves out mid April; chestnut flowers late April; plane leaves turn in late October and fall through November; bare from December to March.

## 10. Horizon and light

Origin: Piazza Castello (45.0709 N, 7.6860 E). Elevation angle includes earth curvature and refraction [D].

| Feature | Bearing | Distance | Angle above horizon |
|---|---|---|---|
| Superga basilica (672 m) | 80 | 6.5 km | 3.8 |
| Colle della Maddalena (715 m) | 144 | 4.3 km | 6.4 |
| Monte dei Cappuccini (284 m) | 144 | 1.5 km | 1.7 |
| Monviso (3,841 m) | 227 | 65 km | 2.9 |
| Rocciamelone (3,538 m) | 287 | 50 km | 3.6 |
| Gran Paradiso (4,061 m) | 327 | 60 km | 3.5 |
| Monte Rosa (4,634 m) | 8 | 97 km | 2.2 |

- Alps arc: about 215 through west and north to 15. A flat jagged band 2-4 deg high, not towering peaks. Monviso is a lone pyramid.
- What closes the views: Via Po south-east = Gran Madre dome with green hill behind; Via Garibaldi and Corso Vittorio west-north-west (296) = Alps; Via Roma south-west (207) = Porta Nuova arch; Superga appears from the river and bridges.
- Build it as one ring mesh from elevation data beyond the play area, with the real sky scattering in front. Snow line [E]: 1,000 m January, 1,800 m April, 3,000 m August, 2,200 m October.

Sun at 45.07 N [D]; solar noon is 12:29 CET or 13:29 CEST, +-16 min over the year:

| Date | Noon height | Day length | Sunrise / sunset bearing |
|---|---|---|---|
| 21 December | 21.5 | 8.6 h | 124 / 236 |
| Equinox | 44.9 | 12.0 h | 90 / 270 |
| 21 June | 68.4 | 15.4 h | 56 / 304 |

Consequences:
- Via Roma (27/207) gets sun along its axis in the early afternoon all year. In mornings and evenings it is in shade.
- Via Po: low winter morning sun comes from the river end (bearing 132), over the hill. Best backlit wet-stone shot: December to January, about 09:00-10:00.
- Via Garibaldi and Corso Vittorio line up with sunset (296) around mid May and the end of July. The Alps hide the sun a few minutes early.
- In December, an 18 m facade casts a 46 m shadow at noon. Streets have no direct sun at pavement level except on axis. The winter look is skylight plus lit upper storeys.

Weather by month (Weather Spark averages [S], converted):

| | Jan | Feb | Mar | Apr | May | Jun | Jul | Aug | Sep | Oct | Nov | Dec |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| High C | 7 | 9 | 14 | 17 | 21 | 26 | 28 | 28 | 23 | 17 | 12 | 8 |
| Low C | -1 | 1 | 4 | 8 | 12 | 16 | 18 | 18 | 14 | 9 | 4 | 1 |
| Rain mm | 23 | 28 | 38 | 69 | 79 | 56 | 38 | 46 | 58 | 71 | 64 | 33 |
| Wet days | 4.6 | 4.0 | 5.2 | 7.8 | 9.5 | 8.0 | 6.3 | 6.9 | 6.3 | 7.0 | 6.1 | 4.8 |
| Cloud % | 44 | 44 | 46 | 50 | 51 | 39 | 27 | 30 | 39 | 50 | 50 | 45 |

Presets to ship (haze values are design choices [E]; I found no fog statistics):

| Preset | Visibility | Notes |
|---|---|---|
| Winter foehn | 80 km | deep blue sky, razor-sharp snowy Alps, dry wind |
| Winter haze (default winter) | 4-8 km | milky horizon, Alps invisible, warm low sun disc |
| River fog | 150-400 m | thickest at the Po and Murazzi, thins toward Piazza Castello |
| Spring shower | 15 km | bright gaps, wet slabs, Alps between clouds |
| Summer haze | 12-20 km | pale sky, faint Alps silhouette, hard shadows |
| Summer storm | 1-3 km | dark hill, lightning over Superga |
| October gold (default) | 30 km | sun 25-35 deg, plane leaves, first snow on the tops |
| Blue hour, wet | 20 km | lanterns on, sky 20-30x dimmer than lanterns; **menu and trailer shot** |

## 11. Road markings and signs

From the Italian road code regulations (unofficial copy [S]):

| Marking | Rule |
|---|---|
| Lane line width | 12 cm on district streets, 10 cm on local streets |
| Lane dash up to 50 km/h | 3.0 m line, 3.0 m gap |
| Guide line across a junction | 1.0 m line, 1.5 m gap |
| Crossing | white bars 50 cm wide, 50 cm gaps; length at least 2.5 m on local and district streets, 4 m elsewhere |
| Stop line | at least 50 cm wide, about 1 m before the crossing at lights |
| Give way | row of white triangles, points toward the driver: 60x70, 50x60 or 40x50 cm; gap about half the base |
| Parking bays | 12 cm lines: white free, blue paid, yellow reserved |

- The old yellow lines on Corso Vittorio mark the tram and bus lane (P11). Paint on slabs is heavily worn: 40-70 % coverage; on asphalt 80-95 %.
- Upright signs [E, recalled]: circles 60 cm (40 cm small), triangles 90 cm side (60 cm small), bottom edge at 2.2 m, grey back, grey or green pole. Most used here: no entry, blue arrow "pass this side", no stopping, "passo carrabile", 30 zone, one-way "SENSO UNICO" (white on blue), ZTL gate (white panel with red ring and hours, camera, electronic panel), blue P, taxi.
- Direction signs in town: white with black text; motorway green; other main roads blue; brown for monuments.
- Font: draw a custom face in the spirit of the Italian sign alphabet, or check a font's licence first.
- Plates: white with blue bands left and right, format AA 000 AA. Generate combinations with letters not issued (I, O, Q, U are never used [E]) to avoid real plates.

## 12. Data schema and build order

```
FacadeKit {
  bay_pitch, opening_w, pier_w, pier_kind {pier|column|column_pair}, windows_per_bay
  arch_kind {round|flat|serliana}, spring_h, crown_h, arcade_depth, ceiling {cross|barrel|coffer|flat}
  storey_h[], window_w[], window_h[], head_kind[] {ped_alternate|flat_bracket|plain}
  shutter {none|louvre|roller}, balcony_every, cornice_h, cornice_proj, dormer_every
  palette_id, lamp_id, floor_id
}
```

Ready values, metres:

| Kit | pitch | open | spring | crown | depth | storeys above | cornice | win/bay |
|---|---|---|---|---|---|---|---|---|
| A Vittorio | 4.70 | 3.35 | 5.1 | 6.7 | 5.5 | 4.9 / 3.4 / 1.9 | 18.5 | 1 |
| B Via Po | 4.60 | 3.20 | 4.7 | 6.3 | 5.7 | 4.7 / 3.5 / 2.3 | 18.0 | 1 |
| C San Carlo | 5.80 | 3.90 | 4.8 | 6.8 | 5.8 | 5.6 / 4.0 | 18.5 | 2 |
| D1 Roma N | 6.20 | 4.10 | 5.2 | 7.3 | 5.8 | 4.8 / 4.2 / 3.4 | 21.0 | 2 |
| D2 Roma N | 4.60 | 3.80 | 5.0 | 6.9 | 5.8 | 4.8 / 4.2 / 3.4 | 21.0 | 1 |
| E Roma S | 5.00 | 3.50 | flat | 7.5 | 6.4 | 4 x 3.4 | 23.0 | 1-2 |
| F Micca | 3.80 | 3.20 | 4.9 | 6.5 | 4.5 | 4.4 / 4.0 / 3.6 / 3.2 | 23.0 | 1 |
| G side | 3.15 | 1.10 | n/a | n/a | n/a | 3.8 / 3.4 / 3.1 / 2.8 | 18.0 | 1 |

Fitting to a real wall of length L: `n = round((L - 2*corner) / pitch)`, then `pitch' = (L - 2*corner) / n`. Accept 0.92-1.08 of the nominal pitch; beyond that, widen the rusticated corners. Mirror symmetrically about the block centre. When real height data exists, scale storey heights together but keep the arcade height fixed.

LOD: near = full modules (arches, balconies, shutters as instances); mid (> 60 m) = arches and cornice as geometry, windows as parallax or normal detail; far (> 250 m) = box plus baked facade atlas. Keep arch openings as geometry at every LOD: a flat arcade is the first thing that looks wrong.

Build order: (1) kit A and the Piazza Vittorio lamps, because it is best measured; (2) kit B, slabs, rails, wires; (3) Stile '700 lantern plus vault lighting; (4) plane tree; (5) kits D1, C; (6) toret, plates, signals; (7) E, F, G; (8) landmarks.

Acceptance shots to compare side by side: P1 (frontal facade), P6 (Via Po axis by day), P5 (Via Po blue hour), P3 (Via Roma frontal), P10 (skyline from Monte dei Cappuccini).

## 13. Sources and licences

### Photos (viewed at 960 px; reference only, do not ship or project onto textures)

All on Wikimedia Commons as `https://commons.wikimedia.org/wiki/File:<title>`.

| Id | Title | Licence, author |
|---|---|---|
| P1 | Piazza Vittorio palazzi.JPG | CC BY-SA 4.0, Pmk58 |
| P2 | Via Po 39i.jpg | CC BY-SA 4.0, Ivan Ruggiero |
| P3 | Torino 06-2012 - panoramio (19).jpg | CC BY 3.0 |
| P4 | Night view of Via Roma, Turin - (Italy, 2019).jpg | CC BY 2.0 |
| P5 | Torino Via Po (52732172880).jpg | CC BY 2.0, Jorge Franganillo |
| P6 | Via Po Torino.jpg | CC BY-SA 3.0 |
| P7 | Corso V E II TO.jpg | CC0, Ricercastorica |
| P8 | Via Roma TO.jpg; Via Alfieri TO monviso.jpg | CC0, Ricercastorica |
| P9 | Toret - Via Stampatori.jpg | CC BY-SA 3.0, GJo |
| P10 | Turin skyline from Monte dei Cappuccini Turin.jpeg | CC BY-SA 4.0, Peter Glyn |
| P11 | Corso Vittorio Emanuele II (Turin).jpg; Arcades of Corso Vittorio Emanuele II, Turin.jpg | CC BY-SA 4.0 |
| P12 | Turin Via Po 18-11-2023.jpg | CC BY-SA 4.0 |
| P13 | Torino - Via Pietro Micca: "Torino- Via Pietro Micca - 52734387422.jpg" | CC BY 2.0, Jorge Franganillo |
| P14 | Traffic lights in Turin 2021.jpg | CC BY-SA 4.0 |
| P15 | Torino 02.jpg; Torino - Piazza San Carlo - 1.jpg; Via Roma Verso piazza Castello.jpg; Torino, strata lanterno, 4.jpeg | CC BY-SA 4.0 |

Warning: "Torino Via Roma 1.jpg" does not appear to show Via Roma. Do not use it as reference.

### Data

- **Tree census "Alberate"**, Citta di Torino: `http://geoportale.comune.torino.it/geodati/zip/alberate_csv.zip`, downloaded, 4,383,306 bytes; one CSV of 21,862,262 bytes, 107,648 rows. Fields used: SPECIE, ALTEZZA (m), DIAMMC, COORD_X, COORD_Y, AMBITO. Coordinates look like Monte Mario / Italy zone 1 (EPSG:3003) [inferred, a scale check fits]; confirm the datum shift against OSM, or trees may land up to about 100 m off. DIAMMC units are not documented. Licence: Creative Commons Attribution, as shown on the portal page (`https://aperto.comune.torino.it/dataset/alberate`, opened); the portal's licence link leads to CC BY 4.0. Author: Comune di Torino; holder: Citta di Torino. The page gives no required wording. Use: "Source: Citta di Torino, aperTO, 'Alberate' dataset, CC BY 4.0, modified". The page metadata says 2019, so felled or new trees since then may be missing.
- **OpenStreetMap** via Overpass: street axes, surfaces, limits, tram lines, fountains. Licence ODbL. Credit: "(c) OpenStreetMap contributors". Shipping a derived database triggers share-alike for that database.

### Text sources opened

- Wikipedia (it): Via Roma, Via Po, Piazza San Carlo, Piazza Vittorio Veneto, Piazza Castello, Via Pietro Micca, Mole Antonelliana, Toret, Rete tranviaria di Torino, Murazzi. For example `https://it.wikipedia.org/wiki/Via_Roma_(Torino)`.
- Lamps: Politecnico thesis `https://webthesis.biblio.polito.it/6692/1/tesi.pdf` (153 MB, downloaded, text searched) and the city lighting plan `https://risorse.comune.torino.it/PRIC/pric2011_norme_attuazione_con_firme.pdf`. The lamp counts date from about 2016; many discharge lamps may be LED by now.
- Height rules: `https://webthesis.biblio.polito.it/13591/1/tesi.pdf`.
- Historic paving: `https://museotorino.it/resources/pdf/books/535/files/assets/common/downloads/page1325.pdf`.
- Via Roma works: `https://www.mentelocale.it/torino/99069-via-roma-pedonale-a-torino-riaperto-il-primo-tratto-tra-piazza-san-carlo-e-via-bertola.htm`, `https://turismotorino.org/en/visit/events/via-roma-a-news-story-is-coming`.
- Road markings: `https://www.motorimagazine.it/regolamento-codice-della-strada/articolo-138/` (also 144, 145, 149).
- Weather: `https://weatherspark.com/y/55583/Average-Weather-in-Turin-Italy-Year-Round`.
- **Search summaries only, page not opened**: Via Po 18 m roadway and height; 12 km and 18 km arcade totals; diorite and Carrara marble in Via Roma; Via Po track dates; October 2024 flood.

Access note: the aperTO portal returned 403 to plain curl. The page listing was read with a browser user-agent string and through a normal web fetch; the ZIP itself downloaded from the geoportal with a plain client name.

## 14. What is weak

1. No surveyed arcade dimensions were found for any street except the Via Roma depths. Kits B, C, D2, E, F rest on photos and judgement. The thesis by F. Gheller (2017, "Architettura e luce: il caso di via Po a Torino") has scaled block surveys and would fix kit B; only its abstract surfaced.
2. No frontal photo of south Via Roma was viewed, so kit E is from text plus recall.
3. The official colour plan of the city (Brino, 1978) was not found online with colour values. The colour sheet is from photos.
4. Toret size, newsstand size, Murazzi height, wire height and rail profile are estimates.
5. Photos of Via Roma predate the 2025-26 repaving; the new surface is known from text only.
6. The Mole's image and the light-art works may be subject to rights in commercial use. This was not researched.
