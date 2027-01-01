# WAYFARER RV Model Prototype

Cream white window frames/roof, deep green body, orange maintenance markings. Native Godot meshes and authored GLBs share the vehicle palette.

## Scene and responsibilities

- `rv/new_rv.tscn`: Fully equipped vehicle of the main game and most playgrounds; the cheat world uses `rv/starter_rv.tscn`. Uses 4 × 12 m chassis and original wheel groove physics.
- `rv/legacy/new_rv.tscn`: Pre-modified body/seating correspondence, uses current system and equipment.
- `cockpit.tscn`: Driver's seat, dash with pedals and side console, steering wheel, gear lever and parking lever, all attached under DriverSeat. `SeatedPelvis`, `PedalBrake` and `PedalThrottle` are markers the driving pose reads. [Cockpit meshes and rebuild](../../art_source/rv_cockpit/README.md)
- `rv/cockpit_visual.gd`: Read-only connected chassis status, updates steering, gear and handbrake; `rv/instrument_cluster.gd` manages physical speedometer/tachometer, fuel and battery gauge, gear window, charging light and eight vehicle status lights, no separate engine or power status system.
- `wheel.tscn` wraps the shared all-terrain tire and vented steel wheel. The chassis mounts the lug face outboard on both sides. The loose wheel, held item and placement preview use the same mesh. `TireDynamics.visual_scale` sets the inflated and flat dimensions. Four separate rolled wheel housings mount to the chassis. [Wheel and housing source](../../art_source/rv_wheels/README.md)
- The front panel carries the four-lamp grille, wipers and windshield trim. The replaceable side panels carry the window seals. Lower inspection covers are fixed to the chassis skirts. [Coachwork meshes and rebuild](../../art_source/rv_coachwork/README.md)
- `roof.tscn`/`roof_hatch.tscn`: 4 × 4 m standard/left-side opening roof panel visuals, respectively held by `equipment/rv_ceiling.tscn`/`rv_ceiling_hatch.tscn` for collision. Fixed floor grid and collision, frame, seams and bumper are all in `rv/chassis.tscn`.
- `scrapper.tscn`/`scrapper_roller.tscn`: Recycler's hollow shell, metal lining and two sets of intersecting seven-tooth cutting discs. GLB is located in `assets/models/scrapper/`, can rebuild source and dimensions/materials/verification records see [scrapper author source](../../art_source/scrapper/README.md). Retains five collisions, feeding areas and original CSG rotation axis, active appearance follows original recycling power animation.
- The winch housing, hook and tree strap are GLBs placed by `equipment/recovery_winch.tscn`. [Winch meshes and rebuild](../../art_source/recovery_winch/README.md)
- Other same-named scenes: existing equipment's appearance details, does not replace equipment scripts.

## Model Rules

Units are in meters, vehicle head faces -Z. Equipment retains their own origins and mounting faces.
Collision shapes are under Equipment or RVStructurePanel root nodes, visuals can be arbitrarily layered. General equipment placement range is calculated by merging root layer collisions, vehicle body posture is determined by fixed slots.
Three sets of collisions for driver seat's seat, front console and side console, moved and saved once.
Side wall windows have collision. Side doors and rear doors have rotatable door panels, can only pass through when opened.
Six side walls/doors, rear door set, front window and three roof panels are independent RVStructurePanel, none inherit Item, total eleven chassis permanent slots. Vehicle head faces -Z, +X is right side (wall/door/wall), -X is left side (wall/wall/wall). Each slot has independent durability, weight and collision, after destruction, only leaves empty slots for flatbed reconstruction. Floor grid and collision are fixed to chassis, weight is counted to chassis, no independent destruction, repair or replacement.
`equipment/rv_side_panel.tscn`, `rv_side_door.tscn`, `rv_rear_door.tscn` can be directly edited. Door visuals are under Leaf0/Leaf1, CollisionShape3D remains in structure root node, synchronized rotation by rv_door.gd. Door thickness is aligned with door frame, avoiding climbing collision with protruding top edge.
Rear door set is 3.6 m wide, net opening about 3.12 m. Single side door net opening about 1.2 m. Door panels open outward to 100°, each operated separately. No equipment can be installed on movable blades.

2026-10-11 Door Appearance: Door frames and door panels use separate color blocks, removed original door skin/top strip coplanar and color strip overlapping side. Window frames have real visual openings, single thin glass and rubber strips. Existing full blade collision is retained. Added double-sided handle, lock hole, toe kick plate, three hinges and rear door inner lock rod, all activity details follow Leaf0/Leaf1. Side door/rear door set are 1,428/2,496 triangles, 81/126 MeshInstance, budget 1,500/2,600 triangles. Retain BoxMesh floor destruction support and shared materials. Door panels, fixed rubber strips and hardware leave depth or planar gaps to avoid new coplanar exposed surfaces.

This round Godot 4.7.2 runner passed `test_rv_structure_modules`, `test_rv_structure_snapshot`, `test_rv_boarding`, `test_rv_ladders`, `test_rv_panel_damage`, `test_art_presentation`. Native Forward+ close-up also checked side door operation opening, rear door closing/100° opening posture and two ladders' actual installation appearance, no original coplanar flashing, logs no script/shader errors. Door closing geometry check has no same direction coplanar BoxMesh area overlap. No full suite or multi-vehicle load. This round no collision, climbing or driving behavior changes.
Appearance child nodes cannot add their own independent equipment registration or save status.

## View

Run `tests/playgrounds/rv_design_workshop.tscn`:
F2 Appearance, F3 Interior, F4 Enter, F5 Wheel Drive Display, F6 Old Body, F7 Console Overview.
F5 is the playground authorized chassis input. Official game still uses B/Space/Z X C/R T/W A S D.

A replacement cockpit model must keep the origin, shape size, colliders, Camera3D, the pivots `cockpit_visual.gd` turns, and the markers read by [the driving pose](../../player/player_driving_visual.gd).

## New chassis, engine and lighting indicators

- Official rv/chassis.tscn has been recreated using MeshInstance3D. Rail, Cross, Arch, Bumper and each simple Collider retain the original 4 × 12 m and wheel groove coordinates. Deck grid and floor Collider are fixed as part of the chassis, shared with the frame and wheel assembly. Old CSG only retains legacy comparison.
- The [front service bay](../engine_bay.tscn) displays the same powerplant as the corresponding loose item. The hatch and tray belong to the vehicle. Rebuild the standard model with the [Blender source](../../art_source/standard_engine/README.md).
- rv/rear_ramp.tscn's Stowed is a folded two-panel storage, Deck is an unfolded two-panel section. A single continuous sloped Collider for walking, slope and length calculated based on the ground. Expansion and retraction have step-by-step animations, panel surfaces have no collision during animation, collision is enabled after completion. E can reverse midway. Control box is located on the lower side of the left rear wall inside the vehicle (beside the rear door, facing inside), native model includes metal base, panel, guard frame, arm button, screws and status lights. ComfyUI is not used. Model is rv/visuals/ramp_control.tscn, composed of shared low-poly base grids, status text and light color are synchronized by ramp_control.gd. Budget for a single RV control box is 1,500 triangles, measured 816 triangles/18 MeshInstance, plus 6 fixed panel Label3D.
- SVG in assets/rv_status is original vehicle symbols for this project. Rv/vehicle_status.gd determines color and reason, shared by physical Sprite3D/HUD. VehicleLights use native light covers and SpotLight3D. Original decorative light.tres is rarely lit.
- EngineAppearance displays engine low durability/failure. PanelWear is updated independently by vehicle panel durability events, using continuous proportion to increase paint chipping, expose metal and glass cracks, retaining original paint texture. Full durability restores original material. Cracks do not affect collision, no independent glass HP added.
- Vehicle panel real impact is generated by `panel_damage_effect.gd` to produce small debris, dust and original synthesized impact sound. Zeroing is done by `panel_fracture.gd` splitting actual BoxMesh blocks, retaining original paint texture, thin glass, panel thickness, bending, and exposed cross-section. Not crossing roof openings, nor importing unsupported mesh bounding boxes as vehicle panels. Roof mainly collapses downward, side walls peel outward, both inherit vehicle contact point velocity. Fragments only bounce, decelerate, stay and follow support via raycast query of physical surface, support disappears then continue falling. No physics collision bodies, vehicle weight, supplies or saved state added. This is for visual similarity, central ray does not guarantee capture of wide panel edge impacts.
- Maximum of six effect groups per vehicle. Single destruction maximum of 48 pieces, 768 panel triangle and ten dust patches, fade out in last 1.2 seconds, clean up within 7 seconds. General impact seven small debris pieces, clean up within 2.4 seconds, throttled at 100 ms. Destruction not throttled. Sounds include segmented tearing and up to three landing sounds per group. Load, repair, and replacement do not play impact effects.
- `tests/playgrounds/rv_structure_playground.tscn`: F6 right rear wall 25% damage, F7 repair right rear wall and rear roof, F8 rear roof 30% damage, F9 vehicle wall close-up, F10 roof view. F11/F12 directly remove right rear wall/rear roof, F1 switch to 0.25x slow motion. Sequential impacts can compare full, light, heavy, and torn damage.
- `new_rv` pre-installs the workbench in middle-left, tablet on the right front wall, disassembler on right front, bunk on left rear, tool box on right rear with a charging dock on the wall beside it, and winch on the left front bumper. Central passage at least 1 m, clear space in front of rear door.

Engine/ramp/night/wheel drive display: tests/playgrounds/rv_rebuild_playground.tscn. F8 engine compartment, F9 rear door ramp, F10 warning lights, F11 night, F12 wheel drive replay.

2026-10-10 vehicle shell effect verification: Godot 4.7.2 unified runner's `test_rv_panel_damage`, `test_rv_structure_modules`, `test_rv_structure_snapshot`, `test_structure_construction`, `test_art_presentation`, `test_outdoor_style_sample` passed. Native Forward+ rendering also confirmed right rear wall and rear roof 100/75/50/25/0% durability, wall repair restoration, torn and fragment cleanup, no script/shader errors in log. This round no retest on wheel drive climbing, rollover, monster group or full suite. Fragments are short-term collisionless effects, not recyclable resources.

Same day destruction realism follow-up: This round re-passed `test_rv_panel_damage`, `test_rv_structure_modules`, `test_rv_structure_snapshot`. Added realistic hole-cutting panel division, preserved texture/UV/thickness, 35 m/s falling landing not penetrating, stable stay, movement support following and support removal test. Native view with slow motion check vehicle wall fragmentation and glass scattering, normal speed check roof falling and cleaning, log no script errors. The above six initial results are historical records, not representing this round re-running the full set. No measurement of multi-vehicle simultaneous destruction / monster group load.

## Old industrial material (2026-09-17)

Shared paint material reference `assets/materials/industrial/worn_paint.png`, using 512px import limit and neighboring mipmap. Status light, glass separately preserved. Wear state through additional detail layer overlay, not wiping out the base paint texture. Independent light strip CabinLighting follows its own Equipment support, control panel request and power status operation, cannot continue lighting after removal. Added instrument fixed part only for visual, not changing control part movement, collision or mounting surface.

## Movable ladder and three roof panels

Side door ladder and interior access ladder GLB located at `assets/models/rv_ladders/`, author source `scripts/build_rv_ladders.py`, containing original 128px embedded wear texture. Deep green ladder pole, cream white end cap, orange identification band, metal non-slip tread and rubber foot pads follow WAYFARER color scheme. Model does not include collision or behavior. Equipment scene holds independent collision, durability and movability.

Three roof slots center at z=-4/0/4 m, each 50 kg, 120 HP, total roof weight 150 kg. Front and rear pre-installed normal panels, middle pre-installed left-side hole panel. All three slots can be swapped between two types from flatbed. Normal panel preserves complete mesh/collision, hole panel composed of four parts, retains 1.45 × 1.6 m real gap in local x=-1.8～-0.35, z=-0.8～0.8 m, orange thin frame does not cross the hole, no movable hood. Destruction of one panel only removes its appearance, collision and sunshade.

Short ladder stops below side door threshold, avoiding outward opening door. Long ladder parallel to left inner wall and passes through middle panel opening, support is LeftMiddle, position (-1.638, 0.5, 0), rotated Y +90°. Both use back fixed panel contact wall, placement without anchor point / adhesion.

## 2026-11-12 physical instrument

Instrument group built by `rv/instrument_cluster.gd` with native mesh: rolled edge light shield and downward converging side guard, panel with car interior wear paint, chrome dial stand (spread to driver side, printed dial face recessed at base, lens at top), conical pointer with shaft cap, washer screw and dimmer knob. Only dial scale, gear character and light symbol are textures, no floating labels. Whole set top edge about 1.35 m, preserved original seat camera and collision.

The interior has almost only ambient light, so the sense of depth is baked in: machined parts use vertex lighting to create highlights and dark bases, the dashboard, sun visor, guard, and panel junctions have a layered gradient shadow, and the lenses have a faint reflection. When adjusting the shape, these lights and shadows should be adjusted together, otherwise it will revert to a flat look. At night, there is another small light without shadows that casts backlight onto the sun visor and steering wheel.

- Left speed, right RPM. Red zone start read `Chassis.ENGINE_REDLINE_RPM`.
- Central upper 4 × 2 vehicle condition light blocks: each block is dark lens with thick solid symbol. Symbol is dark gray when off, symbol itself lights up according to `VehicleStatus` level when on, lens remains dark: information yellow, attention amber, failure red (`lamp_color()`). Symbol intentionally thick and simple, still recognizable in 540p driver view.
- Gear window prints R N 1 2 3 4: all slightly lit when powered, current gear high lit. Same row right side is charging light, information light, lit yellow.
- Fuel, electricity each one E–F pointer dial, low range is red zone. Pointer has damping. Charging light only lights up according to `generated_rate` actual power generation.

When low on power, back light, gear window, charging light and vehicle condition light turn off, electricity meter resets to zero. Speed and fuel readings still preserved. `Chassis.engine_rpm()` estimated by existing gear speed, longitudinal vehicle speed and throttle, zero when engine off, low fuel or engine failure. Neutral / handbrake can idle, only affecting pointer and tone, no new driving force or fuel consumption model. Driver HUD has no driving text line, manual still provides button reference.

Dial face and light symbol original drafts generated by `scripts/build_rv_instrument_art.gd` to `assets/rv_status/` (`dial_*.svg`, `gear_strip.svg` and nine symbols), scale angle read instrument script's `DIAL_SWEEP` / `LEVEL_SWEEP`. After changing sweep angle, range, font or symbol, re-run generator and import again. These SVG's `.import` must preserve `mipmaps/generate=true`, otherwise 540p rendering will flicker.

```console
uv run scripts/agent/launch-godot.py -- --headless -s scripts/build_rv_instrument_art.gd
uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/rv_design_workshop.tscn -- --capture
```

Second line with formal RV output four states: daytime driving, nighttime low fuel low electricity, power off, all light symbol test, each with seat view, close-up and side oblique view three images, saved to `.godot/rv-workshop-captures/`. This is fixed state image, cannot replace road driving feel verification. Automatic test in `tests/test_rv_engine.gd`.
