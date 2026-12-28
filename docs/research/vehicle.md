# Vehicle dynamics and gameplay simulation

Status tags: **[T]** measured in a throwaway C / Python prototype; **[S]** from a fetched source (section 12);
**[D]** design value, not yet tested. Nothing here has been run in Blood.

Prototype: `/tmp/claude-1000/s/421153787305/scratchpad/veh/{v2b.c,xb.c,mc.py,idm.py}` (scratch, may be cleared; the
equations and parameters below are what it runs). It covers flat and sloped ground only: no kerbs, no
collisions, no banking, no assists.

## 1. Decisions

| # | Decision | Why |
|---|---|---|
| 1 | World tick **120 Hz fixed**. Player car **4 substeps (480 Hz)**, police in pursuit 2 substeps (240 Hz), traffic kinematic at 120 Hz with AI decisions at 10 Hz | Results within ~3 % from 120 to 960 Hz [T], except e-Quadro 0-100 with TCS on (5 %, see section 6); 60 Hz is not usable (AWD car corners at 1.23 g instead of 1.04 g). 480 Hz is margin for kerbs and impacts |
| 2 | Tyre = **peak-normalised Magic Formula over a deflection (relaxation) state**, similarity combined slip | One state per axis gives transient lag, combined slip, low-speed stability and hill hold with no special case [T] |
| 3 | Clutch, diffs, brakes, rolling resistance = **clamped velocity-constraint impulses**, never stiff springs | Unconditionally stable; true stick/lock |
| 4 | Suspension = one ray per wheel (3 on the player), massless strut, bump stops, ARB | Unsprung mass adds a 10-15 Hz stiff mode with little visible gain; animate wheel hop instead |
| 5 | ABS/TCS = **model-based slip regulators**, not threshold bang-bang | Bang-bang version's distance drifted 43 to 48 m with rate; the regulator stays within 2.5 % from 120 to 960 Hz [T] |
| 6 | `f32` state, positions relative to a local origin | f32 matched f64 to about the last printed digit on every metric, 480 Hz, pre-final parameters [T] |
| 7 | Assists act on **driver input**, never as hidden forces (one exception: air/roll-over recovery) | Keeps physics invariants and replays valid |
| 8 | Traffic = lane graph + IDM + MOBIL; becomes a full rigid body only on contact | Hundreds of cars at negligible cost |
| 9 | Every discrete controller is a **pure `step(state, action)` function** used both by the game and by `pkg/verify` | Model checking then covers shipping code, not a copy |
| 10 | Fictional makes, police livery and characters | No trademarks or state insignia |

## 2. Frames and tick order

Vehicle frame: x forward, y left, z up. Positive steer = left. Wheels 0 FL, 1 FR, 2 RL, 3 RR.
Constants: g 9.81, rho 1.225. `h` = substep.

Per substep, in this order (order matters for stability):

1. Suspension rays, compression, normal loads `Fz`.
2. Aero; ESC reference and per-wheel brake requests.
3. Per wheel: contact velocity, **update tyre deflection**, tyre force, ABS.
4. Engine torque, TCS, gearbox phase.
5. Integrate wheel spin from tyre torque, then clutch impulse, diff impulse, brake impulse (brake last).
6. Integrate chassis `v`, `w`, then pose (semi-implicit Euler).
7. Contacts (section 7): once per 120 Hz tick, not per substep.

Render interpolates the last two ticks: `lerp(prev, cur, alpha)`, slerp for rotation. Cost: up to 8.3 ms latency.
Cap catch-up at 6 ticks per frame, then drop time.

## 3. Tyre

Wheel-plane contact velocities `Vx`, `Vy`; loaded radius `R`; spin `w`.

```
Vsx = w*R - Vx          Vsy = -Vy          Vt = max(|Vx|, |w*R|)
n   = Fz / Fz0          Fz0 = m*g/4
Lx,y = Lx0,Ly0 * clamp(0.5 + 0.5*n, 0.5, 1.5)            relaxation lengths
zx  = (zx + h*Vsx) / (1 + h*Vt/Lx)                       implicit, needs no speed floor
zy  = (zy + h*Vsy) / (1 + h*Vt/Ly)
sx  = zx/(Lx*kp)   sy = zy/(Ly*ap)   s = hypot(sx, sy) + 1e-9
P(s;C) = sin(C*atan(B*s - E*(B*s - atan(B*s))))          B solved once so P(1) = 1
mu  = mu_surface * clamp(1 - qs*(n - 1), 0.6, 1.15)
Fx  = mux*mu*Fz*P(s;Cx)*sx/s     Fy = muy*mu*Fz*P(s;Cy)*sy/s
```

- `B`: solve `b - E*(b - atan b) = tan(pi/(2C))` by 12 Newton steps at load time.
- Steady state gives `zx/Lx = (wR-Vx)/Vt`, slip bounded in [-1, 1]: locked = -1, burnout = +1.
- `kp`, `ap` = slip at peak force. Peak and sliding grip can therefore be tuned separately from stiffness.
- Initial cornering stiffness is `mu*Fz*B*C/ap`; do not specify it separately.
- **Below Vt = 3 m/s**: if `s > 1 + 3*Vt`, scale `zx, zy` (and `sx, sy`) back to that limit (stops wind-up); add
  carcass damping `Fd = f*0.3*sqrt(k*m/4)*Vs`, `f = clamp(1 - Vt/3, 0, 1)`, `k` = 300 kN/m long., 150 kN/m lat.;
  then clamp `|F| <= mux*mu*Fz`.
- This is the relaxation form attributed to CarSim (`dk/dt = (V - k|U|)/L`) [S], stepped implicitly.
- Self-aligning torque for rumble/FFB only: `Mz = -Fy * 0.03*max(0, 1 - s)` m [D].

**Why the deflection state is required.** Without it, wheel spin decays at `C_kappa*R^2/(I*V)`, about 2,000 /s at 5 m/s:
explicit integration at 480 Hz would diverge (`h*rate` = 4, limit 2; calculated, not run). With it, the mode is a spring of about 160 rad/s, so `h*w` is 0.34 at
480 Hz and 1.4 at 120 Hz (limit 2).

Surface multipliers [D] (dry asphalt = 1): **porphyry/stone setts 0.85**, tram rail 0.55, painted line 0.9, gravel path 0.6,
grass 0.45, leaves 0.7. Wet multiplies again: asphalt 0.70, setts 0.60, rail 0.40, paint 0.55. Aquaplaning when
water depth > 3 mm and V > 22 m/s: fade to 0.3 over 8 m/s. Setts add ride noise: 3-6 mm, 0.1 m wavelength, rumble and audio only
above 15 Hz, fed to the camera and not to the suspension.

## 4. Suspension, steering, aero

```
k_f = (m*wf/2)*(2*pi*ff)^2            k_r alike with rear share
c   = 2*zeta*(m*wf/2)*(2*pi*ff)       zeta 0.28 bump, 0.48 rebound
Fz  = max(0, static + k*x + c*xdot + Karb*(x - x_other) + 6*k*max(0, x - 0.07))     0 if x < -0.10
```

- Apply `Fx` at the contact patch, `Fy` raised by the roll-centre height: this sets roll without anti-geometry code.
- Weight transfer is an outcome, never an extra term.
- Ackermann: `Rr = wb/tan(d)`, `d_i = atan(wb/(Rr -+ t/2))`.
- Drag `-0.5*rho*CdA*|v|*v`; downforce `0.5*rho*ClA*Vx^2` at each axle.
- Player car: 3 rays across tyre width, use highest hit, and smooth the hit normal over 30 ms. Kerbs of 8-15 cm need the
  sidewall contact in section 7 because a ray teleports onto the step [D, highest-risk untested item].

## 5. Drivetrain and electronics

```
Engine:   we += h*T/Ie ;  T = thr*curve(rpm) - (1-thr)*(12 + 0.004*rpm)*m/1300 ;  idle: + 0.4*(idle - rpm)
Shaft:    ws = G*(sF*(w0+w1) + sR*(w2+w3))/2 ,  G = gear*final ,  sR = 1 - sF
          inv = G^2*(sF^2 + sR^2)/(2*Iw)
Clutch:   J = clamp((we - ws)/(1/Ie + inv), -cap*h, +cap*h) ;  we -= J/Ie ;  w_i += J*G*share_axle/2/Iw
          cap = 0 while shifting; 1.6*Tmax when ws > 1.3*idle; else 1.6*Tmax*clamp((rpm - 1.05*idle)/(1.6*idle), 0, 1)
Axle LSD: Tl = preload + ramp*|axle torque| ;  j = clamp((wL - wR)*Iw/2, -Tl*h, Tl*h) ; wL -= j/Iw ; wR += j/Iw
Brake:    t = (Tb + 0.012*Fz*R)*h/Iw ;  w -= clamp(w, -t, t)
```

- Auto box: up at 0.96 redline **only if road speed also implies > 0.80 redline** (without this, wheelspin upshifts
  through the box and 0-100 took 15 s [T]); down below 0.35 redline. For sporty kick-down, raise the down threshold
  to 0.55 when throttle > 0.9 [D].
- **ABS** (|Vx| > 1.5): `w* = (1 - 0.85*kp)*|Vx|/R`; `Tb = clamp(-Fx*R + Iw*(|w| - w*)/0.025, 0, Tcmd)`. Add the 12 Hz
  pulse to audio and rumble only.
- **TCS**: `w* = (1 + kp)*max(|Vx|, 1.2)/R`; engine torque cap `= sum_driven max(0, Fx*R + (Iw + Ie*G^2*share/2)*(w* - w)/0.04) / G`.
- **ESC** (V > 5): `r_ref = V*d/(L + 0.0025*V^2*L/2.6)`, clamp to `0.95*muy*mu*g/V`. If `|r - r_ref| > 0.06`, brake torque
  `min(14*m*(|e| - 0.06), 0.3*Tb_max)` on the outer front (oversteer) or inner rear (understeer).
- Handbrake: 0.6*Tb_max on the rear axle, disables ESC and opens the clutch [D].
- Reverse = gear -1 with ratio about -3.5; same equations [D].

## 6. Four cars

Names are invented; **no trademark search was done**.

| | Pulce S | Monviso GT | Sangone 8 | Stura e-Quadro |
|---|---|---|---|---|
| Role | FWD city hatch, starter | RWD coupe | mid-engine RWD supercar | AWD electric saloon; also police car |
| Mass kg / front share | 1090 / .62 | 1530 / .52 | 1450 / .42 | 2060 / .49 |
| Wheelbase, tracks F/R, CG h (m) | 2.42, 1.47/1.46, .53 | 2.65, 1.59/1.60, .49 | 2.62, 1.66/1.62, .44 | 2.92, 1.64/1.65, .46 |
| Inertia Ixx/Iyy/Izz | 380/1450/1620 | 560/2250/2550 | 480/1950/2250 | 780/3500/3900 |
| Ride freq F/R Hz | 1.65/1.85 | 1.8/1.95 | 2.3/2.5 | 1.55/1.7 |
| ARB F/R kN/m | 4/9 | 15/8 | 26/19 | 20/16 |
| Roll centre F/R m | .05/.16 | .04/.09 | .03/.06 | .05/.10 |
| Wheel R m, Iw | .302, .95 | .335, 1.35 | .345, 1.4 | .350, 1.6 |
| mux / muy | 1.05/1.02 | 1.18/1.15 | 1.30/1.28 | 1.12/1.10 |
| kp / ap (rad) | .11/.125 | .10/.115 | .09/.10 | .10/.115 |
| Cx / Cy / E / qs | 1.45/1.30/-.4/.12 | 1.45/1.30/-.4/.11 | 1.50/1.32/-.35/.10 | 1.45/1.30/-.4/.10 |
| Lx0 / Ly0 m | .22/.40 | .26/.48 | .28/.52 | .28/.52 |
| Gears | 3.73 2.05 1.36 1.03 .82 .68 | 5.0 3.2 2.14 1.72 1.31 1.0 .82 .64 | 3.9 2.5 1.85 1.42 1.12 .91 .75 | 9.0 single |
| Final, shift s | 3.87, .22 | 3.15, .12 | 3.6, .07 | 1, none |
| Ie, idle, redline | .14, 850, 6500 | .17, 800, 7200 | .11, 950, 8500 | .09, 0, 16500 |
| Front torque share | 1 | 0 | 0 | .42 |
| LSD preload Nm, ramp | 60, .15 | 90, .35 | 110, .45 | 20, .05 |
| Brake Nm total, front bias | 5200, .72 | 8600, .64 | 9800, .58 | 11500, .58 |
| CdA, ClA F/R m2 | .66, .03/.02 | .68, .05/.06 | .72, .30/.45 | .54, .02/.05 |
| Max steer rad | .62 | .60 | .55 | .60 |

Torque curves, rpm:Nm (linear between points):

- Pulce S: 800:95 1500:170 2000:230 3000:240 4500:232 5500:214 6500:170 (about 123 kW)
- Monviso GT: 800:220 1500:380 2200:560 3500:600 5000:590 6200:530 7200:430 (about 344 kW)
- Sangone 8: 950:300 2000:470 3000:650 4500:760 6000:770 7500:710 8500:590 (about 558 kW)
- Stura e-Quadro: 0:640 3000:640 5200:640 7500:485 10000:360 13000:265 16500:190 (about 380 kW)

### Prototype results at 480 Hz, final parameters [T]

| | Pulce S | Monviso GT | Sangone 8 | Stura e-Quadro |
|---|---|---|---|---|
| 0-100 km/h, TCS on / off (s) | 6.79 / 7.06 | 4.74 / 5.29 | 3.63 / 4.26 | 4.55 / 3.86 |
| 0-200 (s) | 25.8 | 11.7 | 7.7 | 12.2 |
| Top speed (km/h) | 231 | 324 | 378 | 241 |
| 100-0, ABS / locked (m) | 41.3 / 47.3 | 36.0 / 41.4 | 32.0 / 39.0 | 39.4 / 43.4 |
| 100-0 at surface mu .7 / .3 (m) | 57.4 / 123.2 | 49.4 / 109.8 | 44.5 / 98.8 | 53.2 / 116.8 |
| Peak lateral g at 22 m/s | .93 | 1.03 | 1.13 | 1.04 |
| Roll (deg at g) | 1.92 at .69 | 1.81 at .85 | .94 at 1.05 | 1.52 at .84 |
| Max sideslip, sine-dwell-like, ESC off / on (deg) | 6 / 3 | 4 / 2 | 3 / 2 | 19 / 3 |

- **Known fault:** TCS is slower than no TCS on the e-Quadro (4.55 vs 3.86 s, and it varies with rate). Its driven sum treats all four
  wheels alike. Fix: per-axle slip targets, or raise its target to 1.3*kp.
- Top speeds are irrelevant in the centre; 150 km/h is already extreme there. Tune gearing for 0-120 fun.
- Roll is realistic but reads flat on screen. Raise visual body roll and pitch by 1.4x on the mesh only [D].

### Rate study [T]

| Test | 60 Hz | 120 | 240 | 480 | 960 |
|---|---|---|---|---|---|
| Monviso 0-100 s | 5.20 | 4.81 | 4.75 | 4.74 | 4.74 |
| Monviso 100-0 ABS m | 35.4 | 35.5 | 35.7 | 36.0 | 36.3 |
| Sangone 0-100 s | 4.15 | 3.66 | 3.63 | 3.63 | 3.63 |
| e-Quadro peak lat. g | 1.23 | 1.04 | 1.04 | 1.04 | 1.04 |

All columns use the final parameters. Also at every rate: held on a 20 % slope for 30 s under braking, creep < 0.1 mm and peak speed <= 0.00002 m/s.
Cost: 0.72-0.76 us per substep in scalar C -O2, excluding rays, so about 0.35 ms of CPU per second at 480 Hz.
Budget: player 0.05 ms/frame; 8 police 0.15 ms; whole simulation **<= 2.0 ms/frame** on one core [D].

## 7. Collision and damage [D throughout]

**World.** Bake from the city data: building footprints as extruded convex/edge walls, kerbs as polylines with height, props as capsules/boxes,
tram and bus stops as boxes. Uniform 8 m grid; each cell stores edge and prop index ranges. Ground height from a separate heightfield/tri grid so wheel rays
never test buildings.

**Shapes.** Car = 1 hull of 8 vertices for walls plus a rounded lower box. Car-car = OBB SAT, then face clipping (max 4 points).

**Solver.** Sequential impulses at 120 Hz, 8 iterations, warm start:
```
lambda_n += (e*max(0, -vn - 1) - vn + 0.2/h*max(0, depth - 0.01)) * Meff ;  clamp >= 0
lambda_t  clamped to mu*lambda_n
```
- Restitution e: .1 wall, .2 car. Friction mu: .35 wall (lets the car slide, not hook), .4 car-car.
- Tunnelling: at 70 m/s a tick is 0.58 m. Sweep the hull when `|v|*h > 0.25 m` and stop at time of impact.
- Cap depth correction at 3 m/s. Never correct position by teleport.
- **Kerb:** wheel side contact. If kerb height exceeds `0.35*R` (about 11 cm) treat as wall for the tyre cylinder; otherwise ramp ray height over
  0.12 m of travel. Impulse above 2,500 Ns damages that wheel.
- **Arcade wall assist:** on Casual/Sport, when incidence < 25 deg, remove 70 % of the yaw impulse. No speed is added.

**Damage.** Impact energy at the contact, `E = 0.5*Meff*vn^2`, ignored below 1.5 kJ.
- Zones: front, rear, left, right, 4 wheels. Zone health falls by `E/60 kJ`.
- Effects: front > .5 reduces power by up to 35 % and adds steam; wheel > .5 gives up to 3 deg toe offset; no fire or explosion; wreck at 1.0 front.
- Visual: 32-entry ring of dents (local position, direction, radius .15-.5 m, depth up to .18 m) applied in the vertex shader; glass and lamps swap at .3. Cheap, no CPU skinning.
- Pedestrians always dodge (short predicted path, leap state) and cannot be hit; keeps tone and rating clean.

## 8. Input and assists [D throughout]

| | Casual | Sport (default) | Simulation |
|---|---|---|---|
| ABS / TCS / ESC | on / on / on | on / slip target 1.3x / threshold .12 | user toggles |
| Gearbox | auto | auto + manual | manual, optional clutch |
| Counter-steer | .6 | .35 | 0 |
| Steer limit from grip | full | 1.25x | none |
| Braking into corners | brake hint line | off | off |

- **Gamepad steer:** deadzone .08, `u = sign(x)*|x|^1.6`.
- **Keyboard steer:** target -1/0/+1, rate-limited: attack 3.5/s at rest to 1.8/s at 40 m/s, release 6/s, reversal 8/s. Throttle ramp 4/s, brake 5/s, release 10/s.
- **Speed-sensitive limit:** `d_max(V) = min(d_mech, atan(L*muy*mu*g/V^2) + 1.15*ap)`. The extra `ap` lets the tyre reach peak slip but not pass it.
- **Counter-steer:** `d += k*clamp(beta, -.5, .5)`, `beta = atan2(vy, |vx|)`, fading in from 5 to 10 m/s. Driver input opposing it scales k by .3.
- **Rumble:** low motor = front slip `max(0, s - .8)`; high motor = setts, rails and ABS pulse.
- Camera: spring arm 5.2 m, FOV 62 to 74 deg over 0-55 m/s, look-ahead `.12 s * yaw rate`, collision-swept. Accelerometer shake < 1.5 cm. Provide a shake slider and reduced-motion option.
- Reset: hold 1 s, only when V < 2 m/s; put on nearest lane centre. If upside-down for 2 s, reset automatically.

## 9. Traffic, signals, trams

**Lane graph.** From OSM ways: offset lanes (3.0-3.25 m), Hermite connectors at junctions (radius >= 5 m), arc-length polyline per lane. Per lane: speed, class, next lanes,
conflict set, stop line, signal group. Validate at bake: every lane has a successor or a despawn flag; every connector pair that intersects is in a conflict set.

**Longitudinal: IDM** [S], ballistic update:
```
s* = s0 + max(0, v*T + v*dv/(2*sqrt(a*b)))      acc = a*(1 - (v/v0)^4 - (s*/s)^2)   clamp >= -8.5
```
City car: v0 = limit * U(.85, 1.15), T 1.2 s, s0 2 m, a 1.6, b 2.2. Bus: T 1.6, a 1.0, b 1.8. Moped: T .9, a 2.2.
A red light or a yield is a virtual stopped car at the stop line. (The reference site lists a .3, b 3.0 for its cars, tuned for jam demonstrations;
the values here are ours.) Ring test, 20 cars on 400 m with a forced full stop: minimum gap 1.97-2.00 m at dt .05-.5 s, no collision [T].

**Lane change: MOBIL** [S]: safe if `acc'(new follower) > -4`; go if own gain `> p*(followers' loss) + .2`, with p = .2 and right-lane bias .2. Path = quintic over
max(2.5 s, 12 m). Forbid within 25 m of a stop line.

**Yield:** gap acceptance 4.0 s, falling to 2.5 s after 12 s of waiting. Deadlock break: after 20 s, the car with the lowest id in the conflict cycle gets a reservation.

**Yellow dilemma:** stop if required braking `v^2/(2d) < 3.0 m/s^2`, else continue.

**LOD:**

| Ring | Model | Count |
|---|---|---|
| < 120 m | kinematic bicycle on path, body roll/pitch spring, lights | 60 |
| 120-400 m | on-rail position, IDM | 150 |
| > 400 m | density per lane only | n/a |
| touched by player | full section 3-5 body at 120 Hz until at rest 3 s, then merge back or stay wrecked | max 6 |

Spawn only out of view or > 200 m; never in the player's stopping distance. Store state in SoA (`@derive(std.SoA)`), update 1/12 of AI decisions each tick.

**Signals.** Yellow: 3 s at 50 km/h, 4 s at 60, 5 s at 70 per the 2007 ministry note, with 4 s advised for heavy vehicles at 50 [S]. Use **4 s** where trams or buses run, 3 s elsewhere.
All-red 2 s, minimum green 8 s, maximum 40 s [D]. Late-night flashing amber on minor junctions [D, not confirmed for Torino].
Torino gives public transport signal priority through a central system (5T) [S], so tram requests may shorten a conflicting green but never below the minimum, and must not run twice in a row without serving a road stage.

**Trams.** Rail-bound on splines, two or three articulated bodies, 28 m [S], top 60 km/h [S, single source], cruise 30-35 in the centre, a = 1.0, service brake 1.2, emergency 2.8 [D].
Dwell 15-25 s. Mass is effectively infinite in player impacts. Bell when the player blocks the track within 4 s; trams never leave rails. Line routing should come from the map/GTFS work, not from this report.

**Torino rules that drive gameplay:**
- **Via Roma is fully pedestrianised**, celebrated 12 September 2026 [S]. Decision: retractable-bollard entries, no traffic spawns, driving there adds heat. It stays physically open as a shortcut and for missions with a closed-road permit.
- ZTL Centrale: Monday-Friday 07:30-10:30, holidays excluded [S]. Entering in those hours with no permit = camera flash + EUR fine, no pursuit.
- Portici (Via Po, Piazza Vittorio, Piazza San Carlo) are pedestrian: bollard columns block most bays.

## 10. Police pursuit and missions [D unless noted]

**Heat 0-5.** Offence points: red light 5 (if seen), > 40 km/h over 8, wrong way 6/5 s, hit car 12, hit police 25, pedestrian zone 10/5 s. Levels at 20/50/90/140/200. Units: 1, 2, 3, 4, 4.

| Phase | Exit |
|---|---|
| Clear | points >= 20 and an officer has line of sight -> Pursuit |
| Pursuit | unseen 3 s -> Search; boxed (V < 2 m/s, unit within 6 m) for 4 s -> Busted |
| Search | seen -> Pursuit; timer 15 + 8*heat s expires -> Clear |
| Busted | fine and respawn -> Clear |

- Police share one last-known position; they never read the true player position while unseen.
- Roles: chaser (aims at `p + v*min(1.5, d/40)`), flanker (A* on the lane graph to a point 6 s ahead), blocker (heat >= 4: roadblock with one 3.5 m gap). PIT only at heat >= 3, lateral overlap .3-.6, V < 25 m/s.
- Fair catch-up: police top speed 1.05x player's at > 150 m, .95x within 30 m; grip is never changed.

**Missions.** All share one flow (section 11, model 6) and are data: list of objectives, each with a trigger volume, timer, fail set, checkpoint.

| Type | Setting |
|---|---|
| *Bicerin Express*: fragile delivery, spill meter from `sqrt(ax^2 + ay^2) > .45 g` | cafes around Piazza Castello, Via Po |
| *Notte Bianca*: night sprint through checkpoints | Via Po, Piazza Vittorio, Murazzi, Corso Cairoli |
| *Valentino Grand Prix*: closed-road laps, nod to the historic park circuit | Parco del Valentino edge, Corso Massimo d'Azeglio |
| *Seguilo*: tail a car at 25-60 m unseen | Quadrilatero, Via Garibaldi edges |
| *Fuga*: reach heat 3, lose it, reach garage | Porta Nuova to Vanchiglia |
| *Il 13 in ritardo*: clear blocked tram track ahead of a tram | tram corridor |
| *Taxi*: fares with comfort and time ratings | whole map |
| *Collaudo*: skidpad, braking, slalom; doubles as physics regression | Piazza Vittorio at dawn, closed |
| *Mole*: final, seven landmark photos then a timed run | whole map |

Ship 12 story missions built from these, plus free-roam Taxi, delivery and time trials. Medal times: gold = author time * 1.04, silver 1.12, bronze 1.25.

## 11. Verification

### 11.1 Continuous invariants (Blood property and deterministic-replay tests)

| Test | Pass condition | Prototype |
|---|---|---|
| Friction bound | per wheel `\|F\| <= max(mux,muy)*mu*Fz*1.001`, `Fz >= 0` | enforced only below 3 m/s; assert everywhere |
| No free energy | throttle 0, flat: kinetic + rotational + mgh never rises (spring energy excluded) | 0 rises in 5,760 steps, all cars [T] |
| Fuzz | random inputs, mu .2-1: all finite, `\|w\| < 6 rad/s`, `\|v\| < 110` | 200 runs x 6 s per car, 0 NaN, max 2.9 rad/s [T] |
| Hill hold | 20 %, 30 s, brake on: creep < 1 mm | [T] |
| Rate convergence | 240 vs 960 Hz: 0-100 and lateral g within 2 %, ABS distance within 3 % | [T] |
| Mirror | steer(-u) gives mirrored path within 1e-3 | to do |
| Static load | sum Fz = m*g within .1 % after 3 s | to do |
| Benchmarks | section 6 figures +-3 % (golden) | [T] |
| Determinism | same seed and inputs: identical state hash after 60 s | to do |
| Contact | restitution <= e, momentum conserved within 1e-3 for car-car | to do |
| Traffic | no overlaps in 10 min headless; no car stationary > 90 s | to do |

Blood helps: its math functions are written in Blood and documented to give bit-identical finite results on VM and LLVM [S, `std/math.blood`]. So hash state **bits** every 120 ticks and
store input-only replays. Same-binary determinism is the safe promise; test Linux vs Windows before claiming it. Keep AI thread results order-independent: gather, then apply by entity id.

### 11.2 Models for `pkg/verify`

API confirmed from source: `verify.Model<S, A>` with `init`, `actions`, `step -> Option<S>`, `check`; `verify.spec<M,S,A>(model)`, then `.explore`, `.try_explore`, `.liveness`, `.conform`, `.refine`;
mutants via `verify.breaks` / `verify.assert_all_break`. `Bounded` is **not** a proof: assert `Proved`. Set `deadlock: true` where no terminal state exists. State needs `Eq` and `Hash`; use `u8` fields and `@derive(Copy, Eq, Ord, Hash)`.

Prototype BFS results [T] ("can reach goal" = the goal is reachable from every state; it is weaker than liveness under fairness, so use `spec.liveness` in Blood):

| # | Machine | States / edges / depth | Safety | Progress | Mutants |
|---|---|---|---|---|---|
| 1 | Signal: 2 road stages + tram, monitors | 517 / 1,034 / 56 | 2 s clearance between stages; yellow never skipped; minimum green | each road stage served within 45 ticks under constant tram requests | 4 of 4 caught |
| 2 | Gearbox (R,N,1-6 x phase x speed band) | 303 / 660 / 40 | no engaged over-rev; no reverse while moving | can always return to neutral at rest | 2 of 3 caught |
| 3 | Frame/fence, 2 frames, 3 images | 3,468 / 10,152 / 22 | no reset of pending command buffer; no free while GPU uses; no swapchain recreate in flight | idle and resource freed is reachable | 3 of 3 caught |
| 3b | as 3, 3 frames, 4 images | 144,990 / 507,903 / 40 | same | same | - |
| 4 | Streaming, 3 tiles, budget 2 | 1,526 / 7,977 / 21 | memory budget never exceeded | settles to resident = wanted | 2 of 2 caught |
| 4b | as 4, 5 tiles, budget 3 | 193,232 / 1,653,680 / 33 | same | same | - |
| 5 | Pursuit | 380 / 1,545 / 26 | heat > 0 iff wanted; never busted unseen; unit cap | Clear is reachable | 2 of 2 caught |
| 6 | Mission flow with pause, checkpoint | 17 / 42 / 7 | paid exactly once iff won; no failure while paused; retry restores checkpoint | free roam is reachable | 2 of 2 caught |

Findings to carry over:

- **Gearbox:** the mutant that drops the over-rev guard on request **survived**, because the synchronise step re-checks and picks a higher gear. The request guard is thus redundant for safety; keep it for feel, and mutate the *synchronise* guard in the gate.
  The prototype only changes speed while engaged; the Blood model must also allow speed changes in every phase (downhill, impacts), and will then need a "coast in neutral" escape.
- **Signal:** always giving the tram the next stage starves one road. Rule that passes: after a tram stage, serve a road stage before any new tram stage.
- **Signal timings in the model were shortened** (min 4, max 7, yellow 3, all-red 2) to keep it small. Check shipping values with timers as parameters; add a pedestrian stage.
- **Fence:** freeing requires both "no in-flight frame used it" and "not currently recording". Per-slot use mask is enough. The model omits semaphores and present; add them for swapchain semaphore reuse.
- **Streaming:** cancelling a load in progress must go through the I/O completion; the leaking mutant passes safety and fails only progress. This is why liveness is needed.
- **Mission:** a timer that ticks while paused is caught in 4 steps.

Further candidates: menu/pause/device-lost stack; audio voice allocator (steal, fade, free); ABS mode logic is continuous, so property-test it instead. The input-to-command SPSC queue suits the concurrency tests.

Then use `conform` so the shipped controller, wrapped as `Sut`, replays every edge of its model. Suggested CI cap: 250,000 states per model.

## 12. Build order and sources

1. Fixed tick, replay log, headless runner. 2. Tyre + chassis on a plane; golden tests. 3. Drivetrain, electronics. 4. Ray ground, kerbs, walls. 5. Assists, camera, rumble.
6. Lane graph, IDM, signals, trams. 7. Police, missions, damage. Models 1-6 are written with their controllers, not later.

Headless telemetry per tick for tuning: `t, v, a_long, a_lat, yaw, beta, steer, thr, brk, rpm, gear, Fz[4], s[4], zx[4], zy[4], abs[4]`.

Fetched pages:
- MOBIL criteria and typical values, https://traffic-simulation.de/info/info_MOBIL.html
- IDM parameter table (equations there are images; written here from knowledge), https://traffic-simulation.de/info/info_IDM.html
- Relaxation/hysteresis slip form and low-speed problem, https://arxiv.org/pdf/2411.17334
- Magic Formula general form, https://en.wikipedia.org/wiki/Hans_B._Pacejka

From search summaries only; pages not opened:
- Via Roma, https://www.mentelocale.it/torino/136472-via-roma-inizia-una-nuova-storia-il-programma-della-festa-a-torino-per-la-nuova-pedonalizzazione.htm
- ZTL hours, https://www.autovia.it/ztl-torino-guida-completa/
- Yellow durations (ministry note 67906, 16 July 2007), https://www.studiocataldi.it/articoli/35387-semaforo-giallo-3-secondi-per-legge.asp
- Tram length, gauge 1,445 mm, https://www.railwaygazette.com/urban/2023/09/12/torino-trams-begin-entering-service/ ; top speed, https://www.ferrovie.it/portale/articoli/12318/pdf (page attribution within the results is uncertain)
- 5T signal priority, https://servizi.comune.torino.it/consiglio/prg/documenti1/atti/allegati/201600932_A.pdf

Read locally: Blood `skills/blood/SKILL.md`, `pkg/verify/README.md`, `pkg/verify/model.blood`, `std/math.blood`, `docs/guide/testing.md`.

Assets: none downloaded or needed. All equations are general knowledge and the parameters are our own; nothing here carries a licence or attribution duty.
