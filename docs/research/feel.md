# Premium feel specification: camera, input, audio, UI, identity, review rubric

Status: decision document. Every number is a starting value for a tunable, not a law.
Provenance tags: **[V]** verified today from the source or the machine, **[S]** seen only in a search summary, **[C]** calculated here, **[D]** design choice or recalled practice, to be confirmed by playtest.
Untagged values in the spec tables are **[D]**.

## 0. The decisions

1. **Spend feel effort in this order**: frame pacing, input-to-photon latency, camera, tyre/engine audio, lighting exposure, HUD restraint. A stutter ruins all the others.
2. **Speed comes from FOV, road proximity, audio and particles; not from blur or shake.** A third-person racing study found wider FOV raises perceived speed and *strong* motion blur lowers it [S: Holm et al. 2017]. Another found blur detectable but with no effect on enjoyment, perceived speed or performance [V: Sharan et al. 2013 abstract; tested at 29.97 fps]. Ship short-shutter blur, slider to 0.
3. **Three gameplay cameras plus photo, replay and look-back**: Chase, Bonnet, Cockpit. Drop Cockpit if the car interiors are not at exterior quality; a bad cockpit is worse than none.
4. **Latency target 45 ms median input-to-scanout at 60 Hz**, using late input sampling, one frame in flight, and `VK_KHR_present_wait2` + `VK_AMD_anti_lag`. This machine's RADV (Mesa 26.3.1) exposes both, plus `VK_EXT_present_timing` [V].
5. **Engine sound is synthesised**, pulse-train into resonators, not looped samples. No licence problem, no loop seams, load-sensitive by construction.
6. **Arcade acoustics is the signature sound**: a geometry-driven portico reverb that opens and shuts column by column. It is what makes this city audible.
7. **Tone mapping: AgX, ported from Google Filament (Apache-2.0)**. The original AgX repositories (sobotka/AgX, EaryChow/AgX) show no licence in GitHub metadata [V], so do not copy from them.
8. **Identity: "Sotto i portici"** (under the arcades). Name on screen **TORINO / Sotto i portici**. Ink, limestone, one yellow accent. Type: Saira for everything, Michroma for the wordmark only. Both OFL, both downloaded and glyph-checked [V].
9. **HUD is two small clusters and a minimap**, nothing in the centre, fades when idle. Diegetic world first.
10. **No frame is accepted without section 12's rubric**: gates first, then 100 points; ship at 80 with no category under 60%.

## 1. Frame pacing and latency

### 1.1 Pacing gates (this comes first)

| Metric | Gate | How |
|---|---|---|
| GPU frame, p95 / p99 | 13.5 / 15.0 ms | timestamp queries, 5 min drive route |
| CPU critical path p99 | 8 ms | sim + cull + record |
| Presents missed at 60 Hz | under 1 per 1,000 | `present_wait2` or `present_timing` deltas |
| Worst frame after warm-up | 25 ms | includes streaming, pipeline creation, autosave |
| Pipeline compiles during play | 0 | build all pipelines at boot/load, assert at runtime |
| Camera delta-time source | predicted display interval, smoothed | never raw CPU dt |

- Physics runs at a fixed step (240 Hz minimum; the vehicle report owns this). Render interpolates between two states; the camera reads the *same* interpolated transform as the car mesh. A camera on tick time and a car on frame time is the most common cause of "juddering car".
- Camera math uses exact exponential decay: `k = 1 - exp(-dt * ln2 / half_life)`. Never `lerp(a, b, 0.1)`.
- Cap modes: VSync (default), VRR cap at refresh minus 3 fps, 60 / 90 / 120 / uncapped. Offer 30 only for power saving, not as a default anywhere.
- Unfocused: throttle to 20 fps, mute per setting, auto-pause on by default.

### 1.2 Latency budget at 60 Hz [C]

| Stage | Budget |
|---|---|
| Device report + OS | 1-4 ms (USB pad) |
| Wait to next sample point | 0-16.7, mean 8 ms |
| Sim + camera + record, from input sample | 5 ms |
| GPU | 13 ms |
| Queue to flip | 2-6 ms |
| Scanout to mid-screen | 8 ms |
| **Median, excluding panel response** | **about 40-45 ms; reject above 60 p95** |

Context: older console tests put the usual floor for 60 fps games near 67 ms and 30 fps games near 100 ms [S: 2009 Digital Foundry figures via forum repost]. No published figure was found for current Forza or GT titles, so no comparative claim should be made.

Rules: poll input twice, once before simulation and once again immediately before the camera matrices are written (steering visual and free-look only; never feed the late poll into physics, or replays diverge). One frame in flight in "Low latency: On" (default), two when off. Do not use mailbox to hide a missed budget. If frame generation is ever added it is off by default and never counts towards the 60 FPS floor.

**Instrument**: each input event gets a monotonically increasing id and timestamp; log the id consumed per simulation frame and the present-complete time for that frame. Expose `latency_ms_p50/p95` in the profiler JSON so an agent can assert it. Injected input must enter at the same point as real device input.

## 2. Input curves

### 2.1 Steering pipeline (pad)

Order matters: calibrate, radial deadzone, response curve, speed limit, rate limit, optional assist.

| Parameter | Default | Setting range |
|---|---|---|
| Inner deadzone, radial, rescaled from its edge | 0.08 | 0-0.30 |
| Outer deadzone | 0.97 | 0.80-1.0 |
| Curve `y = (1-m)x + m x^3` | m = 0.55 | 0-1 "Linearity" |
| Max road-wheel angle, standstill | 34 deg | per car |
| Speed limit of max angle | `a(v) = a0 / (1 + (v/v0)^1.6)`, v0 = 16 m/s, floor 4.5 deg | "Speed sensitivity" 0-100% |
| Rate, away from centre | 220 deg/s road wheel at 0, 90 at 40 m/s | |
| Rate, return to centre | 1.6 x outgoing | |
| Counter-steer rate when slip sign opposes input | 2.0 x, and speed limit relaxed by 60% | |

The speed limit should reference tyre slip as well: allow up to the angle that gives 1.15 x peak-slip-angle at the front axle, whichever is larger. This stops the "steering went dead at speed" complaint while preventing instant plough-on understeer.

Keyboard: ramp to full in 0.28 s at low speed and 0.55 s at 40 m/s, return in 0.18 s; throttle 0 to 1 in 0.15 s, brake in 0.12 s. Tapping must yield roughly 15% steer pulses. Never treat a key as an instant 1.0.

### 2.2 Pedals and assists

- Triggers: deadzone 0.04, saturate at 0.98. Throttle curve gamma 1.0; brake gamma 1.35 for fine control near lock.
- Default profile "Sportivo": ABS on, traction control low, stability low, auto gearbox, steering assist off. Presets: *Turista* (all on, auto-brake for traffic optional), *Sportivo*, *Pilota* (all off, manual, realistic damage). Presets expand to individual toggles.
- Shift feel: up-shift torque cut 90 ms (sport) / 180 ms (road), camera nod 0.25 deg, exhaust crackle above 70% rpm on lift. Shift request buffers for 120 ms.
- Handbrake: digital button ramps in 60 ms, releases in 100 ms.
- Reset vehicle: hold 0.8 s, fades 150 ms, places on nearest road segment facing traffic.

### 2.3 Default bindings

| Action | Pad | Keyboard |
|---|---|---|
| Throttle / brake-reverse | RT / LT | W / S |
| Steer | LS | A / D |
| Handbrake | A | Space |
| Look / look back | RS / RS click | mouse / C |
| Shift down / up | X / B | Q / E |
| Horn / headlights | LS click / D-pad up | H / L |
| Camera cycle | RB | V |
| Interact, start mission | Y | F |
| Map | View | M |
| Pause | Menu | Esc |
| Radio prev / next | D-pad left / right | , / . |
| Photo mode | D-pad down | P |
| Reset | hold LB | hold R |

All rebindable, including held/toggle choice. Glyphs swap within one frame of the last-used device changing, with a 250 ms hysteresis so stick drift cannot flicker them.

## 3. Haptics

SDL3 facts: `SDL_RumbleGamepadTriggers` is documented for Xbox One controllers only [S]. SDL's PS5 HIDAPI driver implements `SendJoystickEffect`, and its effect struct has two 11-byte trigger blocks (`rgucRightTriggerEffect`, `rgucLeftTriggerEffect`) [V: source], so **`SDL_SendGamepadEffect` is the DualSense adaptive-trigger route on both OSes**. Mode bytes: Off 0x05, Feedback 0x21, Weapon 0x25, Vibration 0x26 [V: Nielk1 gist, MIT licence; keep its notice if code is ported]. Not tested on hardware. Set only the trigger enable bits so SDL's rumble state survives.

Mix haptics as buses, with sum soft-clipped at 0.85. Update at 60 Hz, resend only on change over 0.02.

| Source | Low motor | High motor | Triggers |
|---|---|---|---|
| Engine idle | 0.03 pulse | - | - |
| Rough stone setts | 0.10-0.22 by speed | 0.05 | - |
| Tram rail crossing | 0.35, 45 ms per axle | 0.15 | - |
| Kerb | 0.55, 60 ms per axle | 0.2 | - |
| Front grip loss | - | 0.0-0.30, from 90% to 130% of peak slip | brake trigger softens |
| ABS active | - | 0.10 | LT vibration at 12-16 Hz |
| Wheelspin | - | 0.15 | RT vibration at 25 Hz |
| Gear shift | 0.20, 35 ms | - | RT tick |
| Collision | `clamp(dv/12, .15, 1)`, 80-280 ms decay | same x 0.6 | - |

Nothing continuous above 0.25. Continuous strong rumble numbs the hand and hides grip information. Slider 0-100% per group (road, engine, impacts, triggers). Wheel support: constant-force from front-axle self-aligning moment, 8 ms low-pass, 540-degree default rotation; treat as experimental until tested on a real wheel.

## 4. Cameras

### 4.1 FOV

Store **vertical** FOV; show the horizontal equivalent for the current aspect. 16:9 conversions [C]: v32 = h54, v40 = h66, v44 = h71, v50 = h79, v60 = h91.

| Camera | vFOV at rest | vFOV at 180 km/h | Position |
|---|---|---|---|
| Chase near (default) | 40 | 49 | 6.9 m behind car centre, 2.05 m up |
| Chase far | 40 | 48 | 8.6 m, 2.6 m up |
| Bonnet | 46 | 53 | windscreen base, 1.15 m up |
| Cockpit | 44 | 49 | driver eye |
| Look-back | 48 | 48 | mirrored, cut not swing |

FOV offset: `9 * smoothstep(20, 180, km/h)`; half-life 0.35 s rising, 0.6 s falling. Launch above 0.4 g adds up to 1.5 deg, half-life 0.2 s. The city is driven at 50-130 km/h, so the curve saturates at 180, not at top speed. While FOV opens, shorten the arm 6.9 to 6.4 m: a 1.8 m wide car goes from about 29% to 26% of frame width [C, assuming bumper 2.1 m aft of centre], so the world rushes and the car stays present. Player slider: +/-12 deg; "Speed FOV" 0-100%.

### 4.2 Chase rig

| Element | Value |
|---|---|
| Heading target | 70% velocity direction, 30% body yaw above 8 m/s; 100% body below 3 m/s; blend between |
| Yaw spring | critically damped, half-life 0.12 s at speed, 0.22 s at parking speed; clamp lag to 14 deg |
| Longitudinal lag | up to +0.45 m under 1 g acceleration, -0.35 m under braking, half-life 0.18 s |
| Vertical | follow low-passed ground height, half-life 0.20 s; never inherit body pitch above 25% |
| Roll | 12% of body roll, clamp 1.5 deg |
| Look target | 1.0 m above car centre, plus `0.28 s * velocity` forward, max 8 m, plus steer look-in up to 5 deg |
| Horizon | 38-44% from top of frame; base pitch near -4 deg |
| Drift | heading lag clamp opens to 24 deg so the car shows its flank |
| Auto-recentre after free look | 1.2 s delay, 0.5 s ease, only above 5 m/s |
| Collision | sphere sweep r = 0.30 m, pull in with 0.04 s half-life, push out with 0.45 s; min distance 3.2 m, then fade car to dithered 40% |
| Teleport / reset | hard snap all springs, clear TAA and blur history |

Arcades: columns narrower than 1.2 m must **not** pull the camera in; fade them by dither when within 1.5 m of the car-to-camera segment. Otherwise driving beside a portico pumps the camera at 2-5 Hz. Under a vault, cap height at vault springing minus 0.4 m and blend to a 1.6 m high rig over 0.5 s.

Traffic between camera and car: ignore for collision, dither-fade.

### 4.3 Shake

Rotational Perlin noise, never white noise, never large translation. Trauma model: `shake = trauma^2`, trauma decays 1.4 per s.

| Layer | Frequency | Peak amplitude |
|---|---|---|
| Speed, from 110 km/h | 7-11 Hz | 0.10 deg |
| Rough stone | driven by actual wheel displacement, filtered 3-14 Hz | 0.12 deg |
| Kerb / tram rail | impulse | 0.25 deg |
| Collision | 9 Hz, trauma = dv / 15 m/s | 1.6 deg yaw/pitch, 0.8 roll |

Chase uses 50% of these; bonnet and cockpit 100%. Total steady shake must stay under 0.2 deg: at vFOV 45, 0.2 deg is about 5 px at 1080p [C]. Slider 0-100%, and "Reduce motion" sets shake 0, blur 0, roll 0, speed FOV 25%, menu parallax off.

### 4.4 Speed cues, in order of value

1. Wheel, road and near-parapet parallax: keep lamp posts, bollards, columns and lane paint within 3-6 m of the car.
2. Wind and tyre noise slope (section 5).
3. FOV and arm change.
4. Spray, leaves, dust, heat haze and light streak reflections on wet stone.
5. Object motion blur: shutter 0.25 of the frame interval (90 deg at 60 fps), clamp 2.0% of screen height, 100% on wheel spin, car body near zero in chase. No radial screen blur, no anime speed lines, no chromatic aberration growth.

### 4.5 Moment cameras

Allowed: mission intro (one 4-6 s move, skippable at once), finish (time scale 0.35 for 0.9 s then card), garage orbit. Never take control during ordinary driving, near misses or traffic collisions.

## 5. Audio

### 5.1 Technical base

48 kHz float, 256-frame block, target 2-3 blocks device buffer (about 11-16 ms [C]). HRTF off by default; stereo and 5.1/7.1 panning by speaker layout. Budget: 1.5 ms per block on the audio thread, 48 real voices, unlimited virtual. No allocation or locks on that thread. Doppler factor 1.0, smooth relative velocity with 30 ms half-life; for the player's own car, 0.

### 5.2 Loudness

Target **-24 LUFS integrated, +/-2 LU, true peak at most -1 dBTP**, measured by BS.1770 over a representative capture [V: GANG IESD v03.02, which gives those console values; it is a recommendation, and a small-room monitor level of 76 dB SPL]. Measure at least 30 min across play states [D]. Dynamic range presets: *Cinema* (LRA about 16), *Casa* (default, about 11), *Notte* (about 7, compressor plus -4 dB low shelf below 120 Hz).

Because PC players come from louder software, add a "Master" that opens at 100%, and never ship louder than -20.

### 5.3 Mix layers

Levels are short-term loudness relative to the full mix during a brisk city drive.

| Bus | Level | Behaviour |
|---|---|---|
| Player engine + intake + exhaust | -4 LU | load-dependent; cockpit low-pass 1.8 kHz with resonance at 90-140 Hz |
| Tyres and surface | -7 | per wheel, 4 emitters |
| Wind | -30 at 40 km/h to -9 at 160 | amplitude in dB roughly 50-60 log10(v) |
| Impacts, scrapes, glass | -2 peak | short; triggers ducking |
| Traffic, trams | -12 | 12 nearest full, rest are a city bed |
| City ambience | -20 | four zone beds: piazza, street, river, park |
| Weather | -14 heavy rain | separate roof, windscreen, street, portico-shelter layers |
| Radio / score | -13 | see below |
| Mission dialogue | -6 | ducks music -7 dB, engine -3 dB, attack 80 ms, release 500 ms |
| UI | -16 | never spatialised |

Priority: dialogue, warning cues, own tyres, impacts, own engine, music, traffic, ambience. Pausing low-passes the world to 700 Hz over 250 ms and drops it 12 dB; it does not cut it.

**Tyres carry the grip information.** Rolling: noise shaped by surface. Tyre noise rises about 9-13 dB(A) per speed doubling [S: TRL paper]. Setts: add impact tone at `f = v / pitch`; 0.10 m cubes at 50 km/h give 139 Hz, 0.5 m slabs give 28 Hz [C]. Tram rail: per-axle double knock spaced by wheelbase / v. Squeal: begins at 85% of peak slip as a low growl (250-400 Hz band), becomes tonal 700-1,100 Hz at 100-130% with 3-6% random pitch jitter, noise-dominated when locked. Wet: squeal -14 dB, replace with 2-8 kHz hiss. Gravel: no squeal.

### 5.4 Engine synthesis

Recipe, simplified from the published Pulse-Train-Resonator work (arXiv 2603.09391 [V, paper read through a fetch summary]). Its result, about 21% better harmonic loss than a harmonic-plus-noise baseline, supports pulses over additive synthesis. The authors' repository reports no standard licence identifier in GitHub metadata [V]; **write our own from the equations and do not take code or weights**.

```
phase += rpm / 120 / sample_rate            // one 4-stroke cycle = two revs
for each cylinder c:
  p = frac(phase - fire_angle[c]/720 - jitter[c])
  pulse  = (1 - exp(-A*p)) * exp(-B*p) * sum_k a_k * sin(2*pi*k * p^nu)
  gain   = pow(max(torque, .02), .7) * (1 + 0.04*rand_per_cycle)
  bank[c.bank] += gain * pulse + turbulence_noise(p) * throttle
exhaust = comb(bank0, L0) + comb(bank1, L1) -> shared pipe comb -> muffler
intake  = same pulses, 180-360 deg earlier, bandpass 200-900 Hz, open-throttle only
mech    = noise ticks at cam rate (rpm/120 * n) + whine at gear orders
```

- Comb: `y[n] = x[n] + g*(a*y[n-L] + b*y[n-L-1])`, fractional delay, |g(a+b)| < 0.97. Primary pipe 0.5-1.0 m, full exhaust 3-4.5 m; use hot-gas sound speed about 500 m/s [D].
- Firing frequency for an even-fire 4-stroke is `rpm/60 * cyl/2`: 4-cyl at 3,000 rpm = 100 Hz; V8 at 6,000 = 400 Hz [C].
- Oversample 2x, DC-block at 20 Hz, per-car saturation. Smooth rpm and torque with 8 ms half-life, not more, or shifts sound soft.
- Overrun: on lift, torque term negative, use noise-heavy pulses; random pops at 2-6 per s above 4,000 rpm, for sport cars only. Idle: rpm wander +/-15, 1.5 Hz.
- Four presets minimum: small twin (875 cc feel), turbo inline-4 with 0.6-1.2 s spool whistle, V6, flat-plane V8. Electric: motor orders 8, 24, 48 plus inverter band 6-9 kHz at -30 dB, plus tyre level +3.
- Traffic uses a two-cylinder-group version at 24 kHz or a baked crossfade generated from the same synth. The player's car always gets the full model.

Acceptance: a 1,000-to-redline sweep spectrogram shows continuous order lines, no stepped loops, no energy above 12 kHz at idle louder than -50 dB, no click over 6 dB in 2 ms at shift points.

### 5.5 Portico and street acoustics

Do not depend on third-party impulse responses. OpenAIR pages are reported as CC BY 4.0 per item [S], but the site's TLS certificate is expired today [V], so nothing was downloaded or licence-checked. Build it procedurally:

1. **Probe**: 16 rays per audio frame group at 15 Hz from listener against coarse building collision, plus a vault flag from the arcade mesh. Output: width, height, openness, wall distances left/right.
2. **Early reflections**: 6 taps, image source for left/right wall, vault, floor. Delay `2d/343`. HF loss: one-pole at 5 kHz per bounce.
3. **Late field**: one 8-line FDN with parameters interpolated over 120 ms. No preset switching.

| Space | RT60 mid | Pre-delay | Wet | Character |
|---|---|---|---|---|
| Open embankment | 0.3 s | - | -26 dB | dry, wind and water |
| Street canyon, 15 m wide | 0.9 s | 25 ms | -17 dB | flutter about 87 ms round trip [C] |
| Piazza San Carlo, about 168 x 76 m [S] | 1.4 s | 90 ms | -20 dB | discrete slapback near 440 ms across [C] |
| Portico, 5.5 x 6.5 m section | 1.1 s | 8 ms | -10 dB | strong boxy build 60-250 Hz |
| Under bridge / underpass | 2.2 s | 12 ms | -8 dB | |

The portico figure is Sabine on an assumed section with 60% of one side open and absorption 0.05: `0.161*36/4.9 = 1.2 s` [C]. Piazza San Carlo's arcade clear span is reported as about 7.5 m [S: MuseoTorino], so scale from real geometry.

**The signature moment**: driving parallel to an arcade, gate early-reflection gain by column occlusion. At 50 km/h with 4 m bays that is 3.5 Hz [C]: an audible *whup-whup-whup*. Smooth each gate edge over 25 ms, depth 5 dB. Rain stops and becomes a distant curtain within 150 ms of going under cover.

### 5.6 Music and UI sound

- Radio stations as original or procedural music: *Radio Murazzi* (electronic, night), *Valentino FM* (lounge, 1960s Italian film flavour), *Officina 1899* (instrumental rock), *Off*. No real station names. Band-limit and add cabin reverb in cockpit view; full range in chase.
- Missions use a stem system: base, pulse, tension, lead; changes on bar lines, crossfade one beat. Music fades to -10 dB while stationary over 20 s.
- UI sounds: felted mechanical clicks and struck metal, tuned to one scale (D minor pentatonic). Move 25 ms, confirm 90 ms, back 70 ms, error 120 ms. Pitch-vary move by +/-20 cents. No whooshes, no sci-fi beeps.

## 6. Visual identity: Sotto i portici

**Idea.** Torino is orderly, reserved and mechanical: Baroque grid, arcades, coach-building, type foundry, mist and the Alps at the end of a street. The interface behaves like a well-engraved instrument in that city. Reserve is the premium signal.

**Motif.** The bay: a round-headed arch between two uprights, proportion 1 : 1.75. Used as (a) the loading progress, bays lighting one by one, (b) mission-card mask, (c) minimap frame top edge, (d) wordmark ligature. Used nowhere else. Secondary motif: a double vertical rule, from the paired columns of Piazza San Carlo and southern Via Roma.

**Rejected**: neon racing chevrons, carbon-fibre textures, italic speed type, glassmorphism, Italian tricolour trim, the city coat of arms, real car, tram-operator, cafe and shop marks.

### 6.1 Colour (sRGB)

| Token | Hex | Use | Contrast on Notte [C] |
|---|---|---|---|
| Notte | `#0E1318` | plates, menu ground | - |
| Ghisa | `#1C242B` | raised panel | 1.2 |
| Calce | `#F3EFE6` | primary text | 16.3 |
| Pietra | `#C9C3B6` | secondary text | 10.6 |
| Molassa | `#E3A93C` | **the** accent: focus, route, player | 8.9 |
| Toret | `#1F6B4F` | brand green fill, only with Calce text (5.6) | 2.9, not for text |
| Toret chiaro | `#5DBB93` | success | 8.0 |
| Mattone chiaro | `#EE8A70` | danger, damage, redline | 7.6 |
| Po | `#7FB2C9` | water, information, rivals | 8.1 |

Molassa is tuned by eye toward the city's ochre-yellow facades; it is not a measured municipal colour. Toret references the bottle-green cast-iron bull fountains [S for the colour]. Focus text on a Molassa fill uses Notte (8.9). Accent covers at most 5% of any screen. Never encode state by colour alone: rivals are diamonds, police squares, objectives arches.

HUD plates: Notte at 72% minimum. At 55% over a white sky, Calce text falls to 3.6:1 and fails; at 65% it is 5.0, at 72% 6.6 [C]. Accent text needs 80% (4.8). Blend UI **after** tone mapping in display space, with 0% bloom, and do not let exposure touch it.

### 6.2 Type

- **Saira** (variable, wght 100-900, wdth 50-125) for all text. Squared curves echo Torino's Nebiolo lineage (Eurostile, Nebiolo foundry, 1962 [S]) and it has `tnum`, `zero`, `case` features [V].
- **Digits default to proportional** (advances vary 365-682 units [V]). Enable `tnum` or hard-map tabular glyphs in the atlas; otherwise the speedometer jitters. This is the easiest amateur tell to miss.
- **Michroma** for the wordmark and nothing else. It lacks arrows [V].
- Both cover accented Italian, German, French capitals, euro and typographic quotes [V].

| Style | 1080p px (em) | Weight / width |
|---|---|---|
| Speed numerals | 84 | 500 / 100, tnum |
| Screen title | 56 | 600 / 112 |
| Card title | 34 | 600 / 100 |
| Body, menu item | 26 | 450 / 100 |
| Secondary, HUD label | 22 minimum | 500 / 88 |
| Subtitle | 32 | 500 / 100 |

Line height 1.5 for blocks, width up to 70 characters, sentence case. Rasterise as MSDF or from the vector outline at final scale; snap baselines to whole pixels. Render UI at native resolution even when 3D is upscaled.

### 6.3 Layout and motion

Base canvas 1920 x 1080, 8 px grid, 64 px outer margin (adjustable safe area 0-10%). Ultrawide: HUD clusters clamp to a centred 21:9 region by default, option to clamp to 16:9. Corners 2 px radius. Rules 1 px Pietra at 30%. No drop shadows; one 6 px black halo at 35% under free-standing HUD text.

Motion: 160 ms focus moves, 220 ms panels, 320 ms screens, cubic-bezier (0.2, 0, 0, 1). Exits take 60% of entry time. Stagger at most 4 items at 30 ms. Input is accepted during every animation. Nothing bounces.

## 7. HUD

Reference 1080p. All visible elements together stay under 7% of the frame.

| Element | Position and size | Behaviour |
|---|---|---|
| Speed, gear, rev arc | bottom right, 300 x 150 | rev arc is a thin 6 px bay curve; last 8% Mattone; shift light flashes at most 3 per s |
| Minimap | bottom left, 280 x 200 | tilted 35 deg, heading-up, zoom from 180 m ahead at rest to 450 m at 130 km/h |
| Next turn | above minimap, one line | street name + distance, shown 300-20 m before |
| Objective | top left, two lines max | appears 5 s, then collapses to one line |
| Timer / position / delta | top centre, 220 x 64 | missions only |
| Damage | small car silhouette by the speed | only when damaged, or for 4 s on change |
| Radio | above speed | 4 s on change |
| Toasts | right, below top quarter | queue of 1, 4 s, dedupe |
| Subtitles | bottom centre, above 12% line | 2 lines x 40 characters, speaker name, plate 80% |
| Compass, indicators | thin strip | off by default |

- Idle fade: after 6 s of steady free-roam, objective/radio/damage to 0% and map/speed to 70%. Any input change of plan restores in 120 ms.
- World-space guidance: route painted as a dashed Molassa line of light on the road only near junctions, 60 m ahead, depth-tested, fogged and lit-exposed like a projector. Option: full line, junction only (default), off.
- Speed shown is display-smoothed to 10 Hz updates; the arc runs at frame rate.
- HUD levels: *Completo*, *Essenziale* (default), *Nullo*. Each element also has its own toggle.

## 8. Screen flow

```
Boot -> Disclaimer/access (first run only) -> Title -> Main menu -> Load -> Drive
Drive <-> Pause -> {Map, Missions, Garage, Settings, Photo, Quit to title}
Drive -> Mission brief -> Countdown -> Mission -> Results -> {Retry, Continue}
Any -> Device lost / Focus lost / Save error modal -> return to exact origin
```

| # | Screen | Contents | Rules |
|---|---|---|---|
| 1 | Boot, up to 1.5 s | wordmark on Notte, engine note rises | real work runs behind; no fake logos |
| 2 | First run | language, text size, subtitles **on**, brightness, motion comfort, input device, assist preset | 1 page each, skippable, live preview; narrated if possible |
| 3 | Title | live scene: dawn, Piazza San Carlo under the portico, car parked, slow 20 s dolly; "Premi un tasto" | music from first second; reads as a photograph |
| 4 | Main menu | Continua (focused), Nuova partita, Missioni, Garage, Impostazioni, Crediti, Esci | left column, 7 items max; the same live scene |
| 5 | Slot / new game | 3 slots with thumbnail, district, play time | confirm overwrite; default No |
| 6 | Load | full-bleed shot of the destination, 9 bays light with **real** progress, one local fact | fade 250 ms; target under 12 s cold, 4 s warm; never show a frozen spinner |
| 7 | Drive | HUD per section 7 | first drive teaches by doing: 5 prompts, one at a time |
| 8 | Pause | world frozen, exposure -1.2 EV, 12 px blur at half resolution; Riprendi, Mappa, Missioni, Garage, Foto, Impostazioni, Esci | opens within 1 frame; button again closes |
| 9 | Map | north-up relief of the real street graph; filters, route set, fast travel to discovered piazze | pan at constant screen speed; same symbols as minimap |
| 10 | Mission brief | arch-masked image, goal, conditions (time, weather), medals, best | Start focused; retry later skips this |
| 11 | Countdown | 3-2-1 by engine and light, small top-centre digit | controls live: player can rev |
| 12 | Results | time, medal, 3 stats, reward, delta to best | whole reveal 2.5 s, any press completes it; Retry reloads in under 1.5 s |
| 13 | Garage | arcaded workshop, soft top light; car, colour, wheels, tyres, stats | spec changes within 100 ms; orbit with inertia; no blocking load |
| 14 | Settings | section 9 | |
| 15 | Photo | section 9.3 | |
| 16 | Credits | team, tools, **data and licence attributions** (OSM and others) | required by licences; reachable from the main menu |
| 17 | Quit | "Salva ed esci" | states when last saved |

Navigation: Back always goes exactly one level up; focus is remembered per screen; hold-to-repeat 350 ms then 90 ms; wrap in vertical lists; mouse hover moves focus but never steals it while a pad is active. Every action shows its glyph in the bottom bar. Default language follows OS: Italian and English complete, other languages only if fully translated.

**Model-check the flow.** Make UI a pure `step(state, event) -> state` and let Blood's test explorer (`--seeds`, `--fuzz`, `--replay`) search it. Invariants: no state without an exit; Back from depth n reaches n-1; simulation time never advances in Pause, Photo or modal; one save writer at a time; results granted exactly once under retry, disconnect or quit; settings Apply/Revert always terminates; focus always refers to a visible, enabled item.

## 9. Settings, accessibility, photo mode

### 9.1 Settings tabs

Every row has a one-sentence effect description; graphics rows also state cost (GPU low/medium/high) and show a live preview behind a 40%-width panel. Changes apply live unless marked restart. Resolution changes auto-revert after 15 s. Reset per tab.

- **Gioco**: assist preset and each toggle, units, traffic density, damage, language, HUD level.
- **Comandi**: bindings, deadzones, linearity (with live curve and stick dot), speed sensitivity, inversion, haptics by group, wheel rotation.
- **Camera**: FOV, speed FOV, distance, shake, look-ahead, blur, recentre delay, reduce motion.
- **Grafica**: preset (*Bassa, Media, Alta, Ultra*, auto-detected), display mode, resolution, VSync/cap, low latency, upscaler and sharpness, dynamic resolution target, then ray tracing/GI, shadows, reflections, volumetrics, textures (with VRAM bar), crowds, geometry distance. Film grain (default 0.15), lens effects, HDR peak and paper white (203 nits default). Default preset on the reference GPU must hold section 1.1.
- **Audio**: master, engine, tyres/world, music, dialogue, UI; range preset; output device; mono; mute unfocused.
- **Accessibilita**: below. Also reachable from the title in one press.

### 9.2 Accessibility floor

| Item | Requirement |
|---|---|
| Text size | Xbox guideline 101 minimum is 26 px (console) and 18 px (PC) at 1080p, body height from ascender to descender, scalable to 200% without loss [V]. We default to the console figure for menus and allow 85-200% |
| Contrast | 4.5:1 normal text, 3:1 large text [S]; high contrast mode 7:1 with solid plates |
| Subtitles | on by default, max 2 lines of about 40 characters, background 0-100% opacity, speaker names, direction arrow for off-screen captions [V: guideline 104] |
| Flashes | no more than 3 per s; treat 20% of screen area and 10% luminance change as the danger zone; saturated red is stricter [V: guideline 118] |
| Emergency lights, lightning, tunnel lights | cap at 2 Hz effective; lightning in one ramp up to 8% area at high contrast; "Reduce flashes" swaps for slow pulses |
| Colour vision | shapes first; three palette swaps for HUD and route; separate from any scene filter |
| Motor | full remap, one-stick play, auto-accelerate, auto-brake, hold-to-toggle, no quick-time or mash |
| Pace | game speed 50-100% in all solo play; medals still count, times are flagged |
| Notifications | duration 1x, 2x, until dismissed |
| Hearing | mono, caption classes, visual horn/siren direction cue |
| Reading | optional speech through the OS voice; label every control in data even if the first release lacks it |

Forza Horizon 5 publicly offers offline slow-down, high contrast, separate UI/scene colour-blind modes, notification duration, menu/gameplay font sizes and moving-background toggle [V: Xbox Wire]; this list matches that standard.

Portico hazard: low sun through columns at speed flickers at 3.5 Hz and up, over large areas. Soften via sky fill and exposure clamp, and test a Via Po drive at golden hour for flash count.

### 9.3 Photo mode

Freeze within 1 frame from any driving state. Free camera within 25 m, collision on, roll +/-45; focal length 14-200 mm full-frame equivalent; aperture f/1.4-f/16 with physical circle of confusion, focus pick by click; shutter 1/8-1/1000 re-integrating stored motion; exposure +/-3 EV; time of day and weather scrub; steer angle, lights, driver visible; 8 grades at 0-100%; frame lines 3:2, 16:9, 2.39, 4:5, 9:16; hide UI. Accumulate 64 jittered samples when still for 0.3 s, then export at 1x or 2x PNG, plus a JSON sidecar with camera, time, weather, seed and build. **The sidecar is also the agent's reproducible-viewpoint format**; build it first and reuse it for regression captures.

## 10. Image: exposure, grade, lens

### 10.1 Exposure

Work in photometric units. Sanity values, EV100 [D]: noon sun 15, overcast 12.5, open portico by day 10-11, sunset 11-12, wet street at blue hour 7, lit piazza at night 4-5, dark riverside 1-2.

- Histogram metering, ignore the darkest 60% weight and brightest 3%, centre-low weighted, mask the player's car at 30% weight. Clamp EV 2 to 15.5.
- Adapt: 0.5 s half-life to brighter, 1.3 s to darker; under a portico limit the change to +1.2 EV so it stays a shaded place and the street beyond stays bright but not white.
- Night must be night: compensation curve -1.5 EV at EV 4. Day at EV 15: 0.
- Emissives: headlights, lamp globes, signals and signs in real cd/m2 ratios; a lamp globe should clip, a shop window should not.

### 10.2 Tone map and grade

AgX base with Rec.2020 insets; Filament's constants for minimum and maximum EV are -12.47393 and +4.026069 [V]. AgX is deliberately less saturated than ACES, so add the look: slope 1.0, power 1.12, saturation 1.12 in AgX log space, then one LUT per time-weather key, blended.

| Key | White balance | Shadow / highlight | Extra |
|---|---|---|---|
| Clear morning | 5,600 K, slightly cool shadow | blue-grey / pale straw | Alps crisp at street ends |
| Golden hour | 5,000 K setting under 3,500 K sun | violet-grey / amber, highlight saturation -10% | long porch shadows |
| Overcast | 6,300 K | neutral / neutral | contrast +6%, saturation -8%; stone carries it |
| Winter mist | 6,700 K | lifted blacks to 3% / soft | river fog layer |
| Blue hour, rain | 4,600 K | deep blue / sodium-LED mix | wet stone mirrors arcades |
| Night | 4,000 K | near-neutral dark / warm | no teal wash |

Grade limits: no channel shift over 4% in neutrals, whole-frame saturation mean 0.18-0.38 by day. No orange-teal everywhere, no crushed blacks, no permanent golden hour. Dither 8-bit output with triangular noise.

Lens: bloom energy-conserving, 3-4% scatter, no threshold; flare only for sun and direct headlights, under 5% area; vignette 8% maximum; chromatic aberration 0 in play, at most 0.1% in photo mode; grain 0.15 luminance-only; windscreen dirt only in cockpit. No depth of field during driving apart from 0.5 px at the far horizon.

### 10.3 Place authenticity: what must read as Torino

- Via Roma south of Piazza San Carlo: rationalist, paired columns and flat entablature. North section, San Carlo to Castello: eclectic, Serliana arches [V: English Wikipedia, Turin]. Do not reuse one arcade kit.
- Real stone from the petrographic survey by Berra, Borghi and Gallo (2013) [V, text extracted]: columns of **Serizzo Antigorio** (grey gneiss) and **pink Baveno**, **white Montorfano** granite; travertine and Vicenza stone trim; arcade paving in large rectangles of **white Alzo and Roccapietra granite** with dark sienite/diorite and red Mottarone bands. Use this survey as the material schedule, not generic marble.
- Glossy polished arcade floors versus matt rough street stone: that roughness contrast sells the shot.
- Tram wires, rails, green cast-iron fountains, shutter boxes, numbered shop bays, drain pipes, stained plinths, cigarette-grey grime to 1.2 m height.
- Mole Antonelliana and Alps visible along correct bearings. Fog on the plain is common in autumn/winter but rare inside the city [V: same article]; keep dense city fog a special event, river mist routine.

## 11. Amateur tells, with the fix

| Tell | Fix |
|---|---|
| Car floats, contact shadow missing | contact shadows, tyre deformation 8-12 mm, AO decal under body |
| Wheels spin but body never moves | visible squat, dive, roll 2-4 deg, 30 mm ride variation |
| Camera rigidly glued or rubber-banding | sections 1.1 and 4.2 |
| Everything equally clean and equally shiny | roughness range 0.05-0.95, grime masks, wear at edges |
| Uniform tiling asphalt or stone | 3-scale breakup, patches, manholes, repairs, tyre darkening |
| Same facade or car in one view | no duplicate within 60 m; tint, blinds, dirt, plates vary |
| Dead windows, black or mirror | interior mapping, 20-35% lit at night in clusters, varied colour temperature |
| Ambient flat grey, no bounce | GI; shaded walls take colour from sunlit ochre facades opposite |
| Bloom fog, crushed black, teal and orange | section 10 limits |
| Shimmer on railings, wires, cobbles | specular AA, minimum pixel width with coverage fade, mip bias matched to upscaler |
| TAA ghosts behind cars | velocity for every mover including wheels, wires, foliage, wipers |
| Pop-in | dithered LOD over 0.25 s, no swap above 2 px error |
| Empty streets | pedestrians, parked cars, pigeons, scooters, tables under arcades |
| Traffic moves on rails | lane offset noise +/-0.25 m, speed noise 6%, brake lights before stopping |
| Engine loop audible, dry audio everywhere | sections 5.4 and 5.5 |
| Jumping digits, mixed fonts, misaligned HUD | tnum, one family, 8 px grid |
| Default widget look, debug text, `WASD` shown to pad users | own UI kit, no debug layer in release, last-device glyphs |
| Unskippable intros, slow retry, "are you sure" loops | section 8 times |
| Placeholder or English-Italian mixing | string table lint: every key in both languages |
| First seconds stutter | prewarm, hold loading screen until 60 consecutive good frames |

## 12. Screenshot review rubric

### 12.1 Capture protocol

Fixed seed and sidecar JSON; 1920 x 1080 output, PNG, no compression; 64 warm-up frames; capture HUD-on, HUD-off, plus depth, velocity, albedo, normal and roughness. For motion claims, take **8 consecutive frames** and a frame-time log; one still cannot prove stability. Compare against the previous accepted capture of the same viewpoint.

Canonical viewpoints (each at noon, golden hour, overcast, rain blue hour, night):

1. Piazza San Carlo from a portico, equestrian statue mid-ground
2. Via Roma looking to Porta Nuova, chase, 60 km/h
3. Piazza Castello with trams and wires
4. Via Po downhill to the river, 90 km/h
5. Piazza Vittorio to the Gran Madre and hill
6. Mole from street level, steep view
7. Murazzi / Po embankment, water
8. Valentino edge, foliage
9. Bonnet view on wet stone
10. Car close three-quarter; plus every UI screen

### 12.2 Gate: any "yes" rejects the frame

- G1 Missing texture, NaN/black/fireflies over 4 px, z-fighting, holes, or untextured mesh
- G2 Car or any prop floating or sunk over 2 cm at contact
- G3 Text clipped, overlapping, below 18 px body height, or contrast under 4.5:1
- G4 Debug or placeholder content, wrong-language string, real-world brand
- G5 GPU time for the viewpoint above 16.6 ms, or a missed present in the 8 frames
- G6 Clipped white over 3% of the frame outside sun, lamps and specular; or black (all channels at most 2/255) over 5% by day, 25% by night
- G7 Visible LOD edge, shadow cascade seam or streaming hole in the nearest 80 m
- G8 Unrecognisable: a person who knows the place could not name it

### 12.3 Score, 100 points

Score each line 0, 0.5 or 1 times its weight. 1 = would pass in a shipped top-tier game at this viewpoint; 0.5 = visible flaw after five seconds; 0 = visible at once. **Name the pixel region (x, y, w, h) for every deduction**; a deduction without a region is void, and so is a 1 without a stated reason.

| Category | Lines and weight |
|---|---|
| Light, 22 | plausible key direction and hardness 5; indirect colour bounce visible 5; contact and AO grounding 5; exposure reads the time of day 4; sky and haze match sun 3 |
| Materials, 18 | at least 4 distinct roughness responses 5; no visible tiling 4; correct texel scale (nearest stone sharp, setts real size) 4; wear and dirt logic 3; correct glass and car paint 2 |
| Geometry and density, 14 | silhouettes have depth (cornice, reveal, column) 5; street furniture and life 5; vista quality at distance 4 |
| Place, 12 | right arcade order and stone 4; proportions against photo or map 4; signature landmark or Alps placed correctly 4 |
| Car and camera, 12 | car 22-32% of width in chase 2; horizon 38-44% 2; paint reflects actual scene 4; suspension/steer pose fits motion 2; no lens abuse 2 |
| Image stability, 10 | edges and thin wires clean 4; no ghosts 3; no noise, banding or denoiser blotches 3 |
| Grade, 6 | neutral stays neutral 3; restrained palette with a focal contrast 3 |
| UI, 6 | hierarchy in one glance 2; alignment to grid and type rules 2; area under 7% and centre free 2 |

HUD-off frames: UI points redistribute by scaling the rest by 100/94. Accept at **80 or more, with every category at 60% or more**. Hero shots (title, garage, viewpoints 1, 4, 5) need 88.

### 12.4 Measured helpers

Automate before looking; they are prompts for attention, not proof of quality.

| Measure | Healthy range |
|---|---|
| Luma mean (display) | noon 0.38-0.52; golden 0.30-0.45; rain dusk 0.18-0.30; night 0.08-0.20 |
| Luma p1 / p99 | day p1 0.01-0.06, p99 0.85-0.98 |
| HSV saturation mean, day | 0.18-0.38 |
| Neutral stone patch, max channel difference | under 6% in overcast |
| Roughness buffer standard deviation | over 0.15 in street scenes |
| Static camera, frame-to-frame luma change | mean under 0.4/255; p99.9 under 12/255 |
| Autocorrelation peak of ground patch, non-zero lag | under 0.35 (tiling) except real paving module |
| Unique mesh instances in view | record and compare; a drop signals streaming failure |

### 12.5 Review procedure for the agent

1. Run measures and gates. Stop at the first failed gate and fix it.
2. View at full size, then **crop four 480 x 270 regions at 200%**: car contact, mid-ground facade, far vista, thin geometry. Whole-frame viewing hides most faults.
3. Write the three strongest reasons this looks like a game made by one person in a hurry. This step is compulsory; it counters self-congratulation.
4. Score with regions. Compare with the real place using a legally viewable photo or map, not memory.
5. Choose **one** fix: largest weight lost per hour of work. Re-capture the same sidecar, and keep before/after.
6. Every fifth iteration, check all viewpoints for regressions; do not tune for one shot.

Output record: `{view, time, weather, build, gates[], scores{}, regions[], top3_tells[], next_fix, gpu_ms}`.

For feel, use an equivalent drive test: scripted input on a fixed Via Roma to Piazza Vittorio route; assert camera angular jerk without spikes above 3 x median, FOV monotonic with speed, no arm change over 0.3 m in 100 ms unless a collision sweep hit, and latency from section 1.2.

## 13. Build order

1. Fixed-step/interpolation contract, latency instrument, sidecar capture (needed by everyone)
2. Chase camera, input curves, basic pulse engine and tyre slip sound: prove the car is fun on a grey plane
3. AgX and exposure, before any material tuning; retuning later wastes that work
4. UI kit (type, tokens, focus system), then HUD, pause, settings
5. Portico acoustics and occlusion fades, once arcades exist
6. Haptics, mission flow, results, photo UI, garage, accessibility options
7. Title scene, loading, credits, sound polish

If time runs short, cut in this order: wheel support, cockpit, garage customisation, DualSense triggers, extra languages, third radio station. Do not cut: pacing, remap, subtitles, text scaling, reduced motion, credits.

## 14. Assets, licences and legal notes

| Asset | Licence and notice | State |
|---|---|---|
| Saira variable, `Saira[wdth,wght].ttf`, 483,700 bytes | SIL OFL 1.1. "Copyright 2020 The Saira Project Authors (https://github.com/Omnibus-Type/Saira)" | downloaded, glyphs inspected |
| Michroma Regular, 64,344 bytes | SIL OFL 1.1. "Copyright 2011 The Michroma Project Authors (https://github.com/googlefonts/Michroma-font)" | downloaded, glyphs inspected |
| Filament `ToneMapper.cpp` (AgX) | Apache-2.0, repo metadata; keep licence and state changes. File says its curve is adapted from an iolite-engine article and its matrices from Blender's AgX, so record that chain | source read; not compiled |
| Kenney Input Prompts | CC0 1.0, link present on page; no attribution required | page fetched; **zip not downloaded** (URL is script-generated). Fallback: draw letter-in-circle glyphs in our own kit, which also fits the identity better |
| Nielk1 trigger effects | MIT, "Copyright (c) 2021-2022 John "Nielk1" Klein" | source read |

Files are under `/tmp/claude-1000/s/421153787305/scratchpad/feel-research/fonts/`, which is temporary. Ship each `OFL.txt` beside its font and do not sell fonts alone.

Font sources: `https://raw.githubusercontent.com/google/fonts/main/ofl/saira/Saira%5Bwdth,wght%5D.ttf`, `https://raw.githubusercontent.com/google/fonts/main/ofl/michroma/Michroma-Regular.ttf`.

Legal cautions, recalled and not checked: Italy regulates commercial reproduction of state cultural property (Cultural Heritage Code, art. 107-108), so get advice before *selling* the game; some landmark night lighting and modern artworks may carry separate rights. Use invented names for cars, shops, cafes, radio, transit and police livery. CC0 on glyphs does not license console trademarks.

## 15. What was and was not verified

- Read directly: Xbox guidelines 101, 104, 118 (now archived; the live versions moved to docs.xbox.com); GANG IESD PDF; Sharan et al. PDF, in part; Turin article; Via Roma petrography paper, by text search; SDL PS5 driver; Filament tone mapper; font files; local Vulkan extension list.
- Through summaries only: Holm et al. FOV study (publisher returned 503), Digital Foundry legacy latency, contrast ratios, TRL tyre slope, piazza and arcade dimensions.
- Failed: Unreal camera article (403), Forza support page (403), OpenAIR (expired certificate, not bypassed), full Baldan engine-sound paper.
- Not found: any developer-published steering curve or camera tuning from Forza, GT or NFS. Sections 2 and 4 are therefore engineering defaults to be tuned by playing. Luma and saturation ranges in 12.4 are heuristics; recalibrate them once ten frames have been accepted.
- Nothing here has been run in the game yet.

## Sources

[Holm et al. 2017](https://link.springer.com/chapter/10.1007/978-3-319-55834-9_14) · [Sharan et al. 2013](https://people.csail.mit.edu/lavanya/PDF/sharanetal13_MIG.pdf) · [Pulse-Train-Resonator](https://arxiv.org/html/2603.09391) · [IESD levels](https://www.audiogang.org/wp-content/uploads/2015/04/IESD-Mix-Ref-Levels-v03.02.pdf) · [XAG 101](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/101) · [XAG 102](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/102) · [XAG 104](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/104) · [XAG 118](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118) · [FH5 accessibility](https://news.xbox.com/en-us/2021/11/04/gaming-for-everyone-the-accessibility-features-of-forza-horizon-5/) · [SDL trigger rumble](https://wiki.libsdl.org/SDL3/SDL_RumbleGamepadTriggers) · [SDL PS5 driver](https://github.com/libsdl-org/SDL/blob/main/src/joystick/hidapi/SDL_hidapi_ps5.c) · [Nielk1 gist](https://gist.github.com/Nielk1/6d54cc2c00d2201ccb8c2720ad7538db) · [Filament tone mapper](https://github.com/google/filament/blob/main/filament/src/ToneMapper.cpp) · [present_wait2](https://docs.vulkan.org/features/latest/features/proposals/VK_KHR_present_wait2.html) · [Legacy latency table](https://www.neogaf.com/threads/eurogamer-digital-foundry-controller-lag-tests.373331/) · [Via Roma arcades survey](https://storianaturale.org/anp/PDF%20ANP/34_2013_Berra%20Borghi%20Gallo_I%20portici%20di%20Via%20Roma%20a%20Torino%20Rilievo%20architettonico%20e%20caratterizzazione%20petrografica_3-80.pdf) · [MuseoTorino arcades](https://museotorino.it/view/s/c32ae422d6e240ef86875669b4d7ab31) · [Turin](https://en.wikipedia.org/wiki/Turin) · [Kenney prompts](https://kenney.nl/assets/input-prompts) · [Eurostile / Nebiolo](https://productiontype.com/article/the-nebiolo-foundry-turin-1880-1978)
