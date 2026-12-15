# Levels

The game opens on **Chapters**. Each folder directly inside `Levels/` with a `.chapter` file appears as a chapter and lists the `.level` files in that folder. Use `title: Electromagnetism` in `.chapter` to set its display name. Otherwise, the folder name appears.

Add `order: 1` on its own line in a `.chapter` or `.level` file to set its position. Lower numbers appear first. Entries without a number appear after them, alphabetically by display name. Entries with the same number also sort alphabetically.

**Custom levels** lists the files in the game's custom levels folder. Use **Custom levels folder** to open it in Finder or your desktop file manager. The editor uses your system's Open and Save dialogs where available. You can work on files elsewhere and save a copy in the custom levels folder to see it in the game. Bundled levels are read-only. Use **Save as…** to keep an edited copy.

Coordinates start at the bottom-left and ranges include both ends. Directions are `E`, `SE`, `S`, `SW`, `W`, `NW` and `N`. An optional `title` declaration sets the displayed name.

## Editor and playtest

- Pick a building and click the grid to place it. Right-click (secondary click on a trackpad) to select an existing building. Press **Delete** or **Backspace** to remove the selection. Inspector changes apply automatically to the selected tile unless **Edit all cells in range** is enabled.
- Select **Block area** and drag across the grid to mark a rectangle where players cannot place or move buildings. Use **Unblock area** to clear part or all of it. Click once for a single cell. Orange shading shows the restricted area in the editor and during play. Players cannot add an edge wall along the boundary from either side. You can still place starting buildings there in the editor, and particles travel through the area normally. The source form is `no_build: {x=2..5, y=1..3};`.
- Use **Cmd** on macOS and **Ctrl** on Windows and Linux. **Cmd/Ctrl+C** copies the selection. Hover over the destination and press **Cmd/Ctrl+V**, or click **Paste** and then choose a destination. With a range selected, the paste location is the first tile of the copied range.
- In **Level settings**, choose how players rotate. Eight directions use 45-degree turns and four directions use 90-degree turns. The source form is `rotation: 4;` or `rotation: 8;` on its own line. An emitter or reflector can override the level setting with its own rotation option. Its source form is `rotation=4` or `rotation=8` inside the building declaration. The direction picker can still author diagonal directions.
- `fixed=p` locks position, `fixed=r` locks rotation, and `fixed=rp` locks both. Magnets use `c` to lock polarity. During play and playtests, only buildings added from inventory can be removed.
- **Cmd/Ctrl+Z** and **Cmd/Ctrl+Shift+Z** undo and redo changes. **Cmd/Ctrl+N** starts a new level, **Cmd/Ctrl+O** opens one, **Cmd/Ctrl+S** saves, and **Cmd/Ctrl+Shift+S** opens Save As. **Playtest** uses a separate copy of the board with the authored inventory and locks. The editor shows the last valid board if a source edit has an error.

**Space** plays or pauses, **.** advances one tick, **B** returns to build mode, and **X** resets the level. The Tick button advances one grid tick. A grid tick contains 15 internal simulation updates. Pausing still finishes the current four-tick simulation group. **Esc** clears the current selection and resets the level editor preview if it is running.

## Gravity (source only)

```text
gravity: NE, 0.5;
```

The optional declaration adds a uniform drift to every freely moving particle, including photons, neutrinos and gluon tips. The first argument is one of the eight compass directions; the second is a finite nonnegative distance in tiles per grid tick. Diagonal directions are normalised, so `0.5` always means half a tile, not half a tile along each axis. The drift also moves initially stationary particles. It adds to normal movement without accumulating acceleration or changing intrinsic momentum. Holders, glass waits and gluon restraints still take precedence. Building positions are unaffected. Gravity is not exposed in the visual level settings; edit the level source to change it. The same drift is used in playtests and throughput forecasts. Omit the declaration (or set the strength to zero) for normal movement.

## Continuous physics levels (experimental)

`Levels/Uncompleted/Z Pinball.level` demonstrates source-authored continuous physics. Open it in the level editor and choose **Play** or **Playtest**, or copy it into Custom levels. It uses normal Vertex tile, building and particle scenes and bottom-left coordinates. Existing levels without `physics: true;` keep their normal grid simulation. The current continuous mode is a fixed pinball table, not a replacement for the ordinary reaction solver.

```text
title: Example physics table;
12 x 17;
physics: true;
gravity: S, 1;
pinball: {balls=3};
clear: {points=4000};
throughput_medal: {points=12000};
cost_medal: {points=25000};
star_medal: {points=30000; no_losses=true};

wall: {x=0, y=0..16, fixed=p};
emitter: {x=10, y=0, N, [z_boson], fixed=pr};
reflector: {x=10, y=15, NE, fixed=pr};
flipper: {x=3, y=2, E, control=left, length=1.55, stroke=55};
flipper: {x=7, y=2, W, control=right, length=1.55, stroke=55};
bouncer: {x=3, y=12, points=100, kick=4.5};
detector: {x=5, y=13, [z_boson], id=beta, points=400};
ramp: {id=left, path=[(3,7),(3,11),(7,11),(7,5)], points=900, entry_speed=7};
```

Use ordinary wall, reflector, edge-wall and emitter declarations to build the table; coordinate ranges and compass headings work as in other levels. A single emitter supplies the ball type and initial direction. In continuous mode walls/reflectors rebound balls, detectors rebound and score once per starting ball, pushers act as powered bumpers, and gates allow travel along their facing while reflecting reverse hits. Glass passes compatible particles; holders and magnets act as passive obstacles, and ordinary rails are stationary. There is no particle transmutation or inventory placement in this experimental mode.

A flipper reuses reflector artwork and rotates continuously about the authored tile. Facing specifies the direction from hinge to tip; `length` is in tiles, `stroke` in degrees, and `control` is left or right. A bouncer uses the pusher scene; `kick` is a minimum outgoing speed in tiles per second. Ramps use real rail sprites connected along cardinal waypoints, on an elevated layer. `entry_speed` is the required forward speed in tiles per second. Ramps may cross. In this mode only, the gravity magnitude is scaled as acceleration (one unit equals ten tiles per second squared).

```text
multiball: {targets=3, ramps=2, balls=2, points=800};
```

The optional declaration requires the specified numbers of distinct detectors and ramps to be completed on the same starting ball. It gives bonus particles only once per starting ball. A new starting ball resets qualification; losing any individual particle, including a bonus ball, disqualifies an unearned Star. A life is spent when no active balls remain. Points are awarded with cooldowns for pushers and diminishing repeat ramp rewards. Star is banked at the threshold as in standard Vertex medals.

Hold **Space** to charge the emitter, then release. Use **A / D** or the **left / right arrows** for the flippers; touch controls support both flippers simultaneously. **R** restarts and **Esc** exits. Continuous-mode mechanisms and point objectives are source-only.

## Rails

Rails cost $5 each when placed from inventory. They occupy a separate layer under ordinary buildings, so one rail and one building can share a tile. Orthogonally adjacent rails automatically connect. A completed closed circuit carries its buildings one tile per grid tick, simultaneously, retaining their facing and device state. An unbranched open track shuttles back and forth, reversing all its riders together when the leading rider reaches an end. If both ends are occupied, the riders cannot move without overlapping, so the track stays still. Isolated rails and ambiguous branched tracks remain stationary. A short rectangular circuit follows its outer perimeter. A holder also carries its held particle. Movement is visually interpolated between grid ticks; collisions still use the exact tick positions. Returning to build mode restores the original placement.

Rails use the supplied single, end, bend and straight sprites, automatically oriented to the track. Select an exposed rail, the top-left corner of a shared tile, or an existing rail using the rail tool. Rotate (Q or E) to reverse its connected circuit or initial shuttle direction; small translucent arrows show the next direction of travel. In the level source, rails default to clockwise; an anticlockwise marker reverses its connected circuit. The editor can author the marker using the direction selector. A rotation-locked anticlockwise marker prevents players from reversing that circuit.

```text
rail: {x=1..2, y=1..2};
holder: {x=1, y=1};
inventory: {rail=8};
```

Use `CCW` or `counterclockwise=true` on a rail to make its circuit travel anticlockwise. Existing levels without rails in their inventories are unchanged.

## Inventory presets

In **Level settings → Inventory presets**, add emitters, detectors or free particles. Set the quantity and choose the emitter’s repeating sequence, the detector’s accepted types or the free particle’s starting type. Each preset has its own stock in the player’s inventory. You can give players several presets of the same building type.

Enable **Players can change particles** on a preset or in the inspector for a piece already on the board. Players can select that piece in build mode and open **Configure particles…**. Returning a piece to the inventory restores its authored preset for the next placement.

The source form places the quantity after the building type. `configurable=true` enables the player controls. Emitters also support an authored `period` and initial `delay` in ticks. On a configurable emitter, players can edit its particles and initial delay.

```text
inventory_piece: {emitter, 2, [electron, photon], period=3, delay=1.5};
inventory_piece: {detector, 1, [photon OR positron], configurable=true};
inventory_piece: {stray_particle, 3, [proton]};
```

## Emitters, detectors and medals

Photons, alpha, beta and delta neutrinos travel 1.5 tiles per grid tick. Baryons start at half a tile per grid tick. Other particles start at one tile per grid tick. An elastic collision can redistribute speed between equal-mass particles with nonzero mass. The sprite and its hitbox move together during transit. Emitters repeat their particle list and emit electrons when the list is empty. Emitters use an emission period in grid ticks: `period=1` emits every tick, `period=2` every two ticks, `period=3` every three ticks, and `period=0.5` twice per tick. Positive decimals and fractions are supported. The default is `period=4`, or one particle every four ticks. Use `delay=3` to wait three grid ticks before the first automatic shot of a run (e.g. `emitter: {x=1,y=2,E,[electron],period=4,delay=3};`). Omit it or use `delay=0` for immediate emission. Non-negative decimals and fractions are supported on the same internal simulation cadence as periods; negative or non-finite values are rejected. Later shots follow the period, including when the sequence repeats. Restarting reapplies the delay. The editor exposes Initial delay (ticks) on emitters and inventory presets; manually launched pinball emitters do not use automatic emission timing. Detector output and medal thresholds also use periods: the average number of grid ticks per detected particle, including gaps between bursts. A lower period means better throughput. For example, a threshold of `period=2` means one particle every two ticks on average or faster. The visual editor takes numbers in ticks per particle. In level source use `period=…` for each output requirement to avoid ambiguity with old rates. Quark colours use `_r`, `_g` or `_b` on `up` and `down`. Use `alpha_neutrino`, `beta_neutrino` and `delta_neutrino`. Older `neutrino` and `anti_neutrino` tokens remain accepted as aliases, including in emitters, detectors, inventory presets and output goals.

Detectors absorb and count any of their accepted particle types. For example, `[electron OR positron]` or `[electron, positron]` accepts either type. Use a broad name such as `up` to accept every colour of that quark. Older detector declarations with `AND` still use their original particle filter.

By default, a level clears as soon as a detector accepts any particle. You can keep running to earn medals, and open the results or advance using **Level cleared**. Completion and each medal are saved independently across attempts.

Set all three medals in **Level settings**. Use **Place stars** to toggle a marker on any board cell. Example level source:

```text
throughput_medal: {period=2};
cost_medal: {30};
star_medal: {[electron OR positron]: period=4; cost: 20; no_buildings: reflector, magnet; hit_stars: true};
star: {x=2, y=3};
star: {x=5, y=3};
```

- The Throughput medal requires the average period between detected particles to be at or below the specified maximum. No sustained output never satisfies a positive target.
- The Cost medal requires a build cost at or below the amount. Buildings already on the board cost nothing.
- The Star medal supports total output (`any`), named particles or a detector-style particle expression, a build cost limit, excluded building types, and touching all placed stars during the run. Exclusions apply only to buildings the player adds from inventory. Conditions in one `star_medal` block are required together. Additional `star_medal` blocks offer alternative ways to earn the same medal.

In **Level settings**, choose any detector (the default), all selected detectors, or any selected detector for level completion. For a selected detector, choose any accepted particle or add a **Specific particles** condition. In Throughput and Star medals, add an output condition, choose **Specific particles**, and select the detector to measure. The editor automatically assigns persistent detector IDs when a condition references them. A detector's ID appears on the board.

For source editing, the equivalent is:

```text
detector: {x=8, y=8, [photon], id=a, fixed=p};
detector: {x=8, y=0, [photon], id=b, fixed=p};
clear: {a AND b};
throughput_medal: {photon@a: period=4; photon@b: period=4};
cost_medal: {30};
star_medal: {photon@a: period=2; photon@b: period=2};
```

Use `OR` between clear detectors to make them alternatives. To require both an electron and a photon at detector `a` during the same run, write `clear: {[electron AND photon]@a};`. The detections can happen at different times. In a Throughput or Star medal, `[electron AND photon]@a: period=4` requires each type to average at most four ticks per detection at `a`. An `OR` group such as `[electron OR positron]@a` pools those detections. To combine a pool with another requirement, use `[(electron OR positron) AND photon]@a`. `any@a` counts everything accepted at `a`. Unscoped output conditions count across the board. All output conditions in a Throughput or Star set must be satisfied. IDs must be unique and may contain letters, digits and underscores, starting with a letter.

Deleting a detector in the editor removes its clear and medal conditions. If no named clear detectors remain, any detector can clear the level. A Throughput or Star medal that loses its last condition uses the corresponding new-level threshold.

For finite-particle puzzles, the following source-only objectives are available (they have no visual settings controls):

```text
clear: {any: count=10};
throughput_medal: {time=40};
cost_medal: {30};
star_medal: {time: 25};
```

The clear count is the number of accepted detections, pooled across detectors. A particle name, particle expression, or scoped target such as `any@a` may replace `any`. Destroyed or escaped particles do not count. The time medal displays a countdown in simulation grid ticks, independent of playback speed. The first completed clear fixes the completion time (to simulation-update precision); missing the deadline does not prevent completion or other medals. The Star medal may optionally include a `time:` limit along with its normal conditions. These declarations are preserved when other visual level settings are changed.

Completing a sustained-output clear objective starts a background simulation of the build. Output meters and throughput-based medals use the same forecast. It measures full cycles when the output repeats and averages a later window when the pattern is irregular. The display uses average ticks per detected particle, independent of playback speed. The output bar fills as the measured period approaches or improves on the maximum.

Existing `goal` blocks, `rate_medal` declarations, bare legacy rates, `/step`, historical `/s` and `rate=…/tick` declarations still load at their original cadence. Legacy per-step rates become periods using `period = 4 / rate`; per-tick rates become periods using `period = 1 / rate`. Custom levels in the game folder are migrated on launch, with a `.pre-throughput.bak` backup; earlier migration backups are preserved. Saved Rate medals count as Throughput medals. External levels are upgraded in the editor when opened and written in the new format on save. Invalid levels are left untouched. Legacy level goals supply default medal thresholds and are converted to medal declarations when you apply Level settings. Old hint declarations are ignored. Previous star totals carry forward as completion records.

## Gluons, Z bosons and W bosons

Use `gluon` and `z_boson` in emitter sequences. Gluons have mass zero and travel two tiles per tick. Glass slows them, the shiny side of reflectors bounces them, pushers shift them, and walls and filters absorb them. The trail follows the tip's route. Gluon tips pass through other gluon tips and trails.

An emitter waits for its previous gluon's trail to clear the emitter's front, then waits one firing interval before emitting another gluon.

The first particle to touch a trail stays in place. When a second touches it, the tip stops moving. Both particles align head-on along the nearest grid heading determined by the trail, then pull together at three tiles per tick. They interact on contact and the trail disappears. A trail stays active when its tip reaches the edge of the board. If a building absorbs the tip, the trail disappears and releases its captive.

Z bosons travel one tile per tick. They bounce off other particles, gluon trails, and most buildings, including both faces of a reflector and detectors that reject them. A detector that accepts `z_boson` absorbs and counts it. The narrow sides of a reflector absorb Z bosons. They pass through an open gate.

W bosons use `w_plus` and `w_minus`. Both have a field three tiles across. W⁺ pulls nearby particles inward and W⁻ pushes them outward. The force fades toward the field's edge. W bosons pass through other particles and gluon trails. Alpha flips W+ and W−, and exchanges Z and Higgs. Beta exchanges W+ with Z and W− with Higgs. Delta exchanges W+ with Δ+, W− with Δ−, Z with neutron and Higgs with proton. The converted particle keeps its motion subject to its speed cap.

## Devices

| Declaration | Behavior |
| --- | --- |
| `gate: {x=2, y=1, open=false};` | Starts closed by default. Along its facing axis, a closed gate absorbs the hit and opens, and an open gate passes the hit and closes. Hits from other directions are blocked. |
| `glass: {x=2, y=1};` | Electrons, muons, their antiparticles, alpha, beta and delta neutrinos, photons and gluons pause while passing through. Glass blocks all other particles. |
| `filter: {x=2, y=1, colour=blue};` | Passes photons and quarks of the chosen colour. Bounces rejected quarks and Z bosons. Absorbs other particles that hit it. Choose red, green or blue. |
| `edge_wall: {x=2, y=1, N};` | Blocks the chosen cardinal edge while leaving the cell free for a building. Click near an edge to place or select its wall. |
| `reflector: {x=2, y=1, N};` | The shiny front reflects uncharged particles at the tile centre line, preserving centred lanes. Charged hits and hits on the sides or back are absorbed. Alpha, beta and delta neutrinos pass through without interacting. Existing `mirror` declarations and inventory entries still load. |
| `holder: {x=2, y=1};` | Holds one particle at the cell centre, including alpha, beta or delta neutrinos. A particle interaction releases the holder’s contents or the reaction products. |
| `pusher: {x=2, y=1};` | The facing direction sets the first one-tile push. The next push goes in the opposite direction. A push into another pusher triggers it immediately. Each pusher fires at most once in that chain, and the particle keeps its speed and heading. |
| `magnet: {x=2, y=1, polarity=positive};` | Charged particles enter and exit through the edges along paths that turn them 90 degrees. A matching charge turns clockwise and an opposite charge turns counterclockwise. Neutral particles pass straight through. |
| `stray_particle: {x=2, y=1, E, [electron]};` | Starts the run with one particle travelling in the direction of its arrow. Rotate with **Q** or **E**, or tap it on a touchscreen. The rotation cycle includes `REST`, which gives it zero initial momentum. Choose the type in the editor. It defaults to an electron. |

Neutrinos and antineutrinos respond to Glass and Holders and pass freely through other buildings.

On Android, **Open** and **Save as…** let you choose the private game folder or device files. Choose **Device files…** to use the Android file picker for locations such as Downloads and Documents. Device files can be opened in the editor; save a copy in the private custom levels folder to see it on the level screen.

## Tau, heavy quarks and Higgs bosons

Use `tau`, `anti_tau`, `top_r`, `top_g`, `top_b`, `bottom_r`, `bottom_g`, `bottom_b`, and `higgs` in emitters, detectors and stray-particle presets. Detector and medal selectors `top` and `bottom` accept any colour. These particles are available through the usual particle pickers.

Tau, antitau, top and bottom decay after five grid ticks outside Higgs fields. Tau produces a muon and two alpha neutrinos; antitau produces an antimuon and two beta neutrinos. The neutrinos leave in opposite directions perpendicular to the parent heading. Top produces an up quark and a positron; bottom produces a down quark and an electron. Top/bottom have mass 3 and retain their colour on decay. Same-colour quarks pass through each other; different-colour quarks fuse into a pion or, with three distinct colours, a baryon. A quark may also fuse with a pion of the other two colours. Each top contributes an up quark and emits a positron; each bottom contributes a down quark and emits an electron. Decay occurs in the same contact as fusion, irrespective of the remaining lifetime. Simultaneous three-colour fusion takes precedence over pion fusion. Other contacts follow the usual mass rules. Beta neutrinos cycle charged-lepton generations and swap light and heavy quarks. Photons now cycle quark colours. Delta neutrinos convert between particle families. Same-type neutrinos pass through each other; distinct types produce two photons. See [particle rules](../Particles/README.md) for the complete additions.

Higgs bosons generate a three-tile-wide field that sets moving particles' effective speed to 0.5 tiles per tick, suppresses particle interactions and pauses decay. Buildings still work normally. The continuous pinball mode does not use the ordinary reaction solver.
