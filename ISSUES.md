# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **Link the GitHub issue.** When a GitHub issue tracks the same bug, link it in the section's symptom.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message. If a GitHub issue tracks the bug, write `Fixes #N` in that message so the push to `main` closes it. A fix that lands through a PR closes it when the PR merges.

## Bunker lamps load an unsupported fog shader in Compatibility

- **Symptom.** Godot 4.7.2 logs `shader type fog not supported in OpenGL renderer` while building a bunker. The room still renders.
- **Reproduction.** On Windows at `87aa6dd7` with the water changes, run `uv run scripts/agent/launch-godot.py -- --rendering-method gl_compatibility res://tests/playgrounds/bunker_playground.tscn -- '--scenario=Flooded rooms'` (seed 201).
- **Attempts.** Compared the same room in Forward+ and Compatibility. Only OpenGL reported the error. The trace points to [BunkerLighting._clear_air](world/instances/bunker_lighting.gd) attaching a fog volume to a lamp during the build.
- **Unknown.** Whether skipping these volumes in Compatibility would remove all fog errors in the main world.

## Buttress tips on uneven ground

- **Symptom.** A root tip reaching over the next terrain triangle can float by 2–15 cm.
- **Reproduction.** At 3934aec8 run `uv run scripts/test.py --test-filter test_open_biomes.gd`. The root probes in `_trees` count floating tips in four seed-42 tiles.
- **Attempts.** The root sinks according to the slope of its own triangle. The test bounds the remaining cases to fewer than 5% of trees and at most 15 cm.
- **Unknown.** How noticeable those remaining gaps are when walking around a tree.

## Dead Pine Branches Look Stick-Like Up Close

- **Symptom.** Within a few metres, the branches of dead and snapped pines are thin and read as sticks. The user saw this in sand deadwood and accepted it for PR #117.
- **Reproduction.** Seed 42, a snapped pine (kind 160) stands at (-802.1, -45.6). Run `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/grid_streaming_playground.tscn -- --at=-802,-40` and walk up to it.
- **Attempts.** The close mesh in [forest_meshes.gd](world/terrain/forest_meshes.gd) has crooked limbs, blunt ends and twig stubs. Thicker pine limbs were not tried.

## Intermittent Vulkan startup crash during Movie Maker capture

- **Symptom.** One Godot 4.7.2 process exited with signal 11 before printing its Vulkan device or loading the scene. The stack included nvoglv64.dll and vulkan-1.dll.
- **Reproduction.** Windows 11, RTX 4060 Laptop GPU, base b1fa9630 with the Open ground changes. Run Godot with `--fixed-fps 30 --windowed --resolution 1280x720 --write-movie .godot/mud.avi` on the Open grid streaming playground, seed 42, while headless terrain tests are running. The original run used a temporary scripted driver at (134, 396).
- **Tried.** Two subsequent recordings using the same renderer reached the end of the drive. The final recording released the preview before shutdown and exited cleanly.
- **Unknown.** The crash has not repeated. The stack has no debug symbols and the role of concurrent processes is unknown.

## RV Equipment Flickers When the Camera Moves

- **Symptom.** Two surfaces share a plane and swap from frame to frame: the lower outer face of the battery bay, the side guards and lower screen edge of the wall terminal, and a small patch on the item box latch. Painted surfaces of the crafting station, item box and bunk also sparkle, because their GLBs import textures without mipmaps.
- **Reproduction.** At 67c4341e open `rv/new_rv.tscn` in a playground, look at the lower outer edge of the battery bay from about 2 m and strafe slowly. For the sparkle, `git grep -l "embedded_image_handling=3" -- '*.glb.import'` lists the 10 affected files.
- **Tried.** Scanned the parked RV for coplanar faces, then rendered 960 × 540 pans without anti-aliasing. Disabling mesh LOD, or moving the RV from 1.7 km out to the origin, changed nothing. The scrapper had both faults and is fixed: its lips were moved off the wall plane, and `embedded_image_handling=2` in its import files gave the textures mipmaps, which halved the noise on its side panel. The other equipment has not been changed.
- **Unknown.** Thin bevels on the cutters, the terminal bezel and the crafting bed grid still alias with anti-aliasing off, which is the default. Night lighting and the driving RV were not checked.

## RV Motion Quantization at Distant World Coordinates

- **Symptom.** On a six-second first-gear launch the RV can report longitudinal speed above 0.1 m/s while its Z coordinate stays unchanged for a tick. At X/Z (−60075, 60075) and (−180075, −180075) the run recorded 1 and 14 such ticks, respectively. P95 absolute step errors were 1.86 and 7.48 mm, compared with 0.048 mm and no stalls near the shelter.
- **Reproduction.** Windows, Godot 4.7.2, `033d7161`, seed 42. Run `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 -s res://tests/test_open_world.gd -- --motion`. Compare the three `OPEN_DRIVE` lines.
- **Tried.** Matched the square mesh and terrain sampler to the physical height-map diagonal. At X/Z (180075, −180075) all 720 ground probes were within 0.05 mm. The motion discrepancy persists.
- **Distance sweep.** At `f8606fa7` a temporary loop in the same test called `_drive` near (d, −d) on tile centres. P95 step error was 0.09 mm at the shelter, 0.16 mm at 2 km, 0.24 mm at 8 km, 0.94 mm at 20 km, 1.92 mm at 40 km (2 stalled ticks), 1.93 mm at 60 km (1), 3.69 mm at 100 km (9) and 7.62 mm at 180 km (15). The error roughly tracks the float32 spacing of the coordinate. Several sweep starts sat on slopes or obstacles and moved less than 5 m, so they also fail the apron check.
- **Scope of a fix.** Godot 4.7.2 official builds use single-precision transforms. A floating origin would have to shift every scene node and convert each world-coordinate consumer (chunk keys, field queries, sites, tree IDs, checkpoints, monsters, items); `world/`, `rv/`, `player/`, `enemies/`, `props/`, `equipment/` and `core/` contain about 850 `global_position` or `global_transform` uses in 130 files. Chunk meshes and collision also store world-space vertices, so they would need tile-local vertices.
- **Decision (2026-12-19).** Stage 5 switches to the open world first and treats this as a known limit. Build a floating origin (or evaluate a double-precision engine build) once playtests show runs regularly travel beyond 20 km from the origin.
- **Unknown.** The first distance where players notice jitter, and how far a normal run travels.

## Intermittent Jolt Job Limit Warning During Item Persistence

- **Symptom.** Godot reports that Jolt has reached its job limit and waits for a job slot after the first terrain build. The test still passes.
- **Reproduction.** On Windows with Godot 4.7.2 at `1ab909ba`, run `uv run scripts/test.py --keep-going` and inspect the log for [test_item_persistence.gd](tests/test_item_persistence.gd). Its cross-seam salvage fixture streams a roadside shed or cargo site and its neighbouring tile with seed 42. The warning is intermittent.
- **Tried.** The next item persistence test passed without the warning. Earlier selected-run logs at `31579729` and `1ae6e5c8` contain the same warning at the same point.
- **Open terrain.** Also seen intermittently at `033d7161` with seed 42 during `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 res://tests/playgrounds/grid_streaming_playground.tscn -- --scenario=Open --headless-check`. The driver and all 25 tiles were ready. An earlier headless far-load diagnostic showed the same warning. A seed-42 bridge run on the Stage 4 preview also reached the job limit during initial load. The subsequent selected runner passes of [test_open_crossings.gd](tests/test_open_crossings.gd) completed without the warning. With generation 23 the warning recurred on three selected runs of `test_open_crossings` and intermittently in `test_open_world`, `test_open_offroad` and `test_open_winch`. All four checks passed. The source of the job burst is still unknown.
- **Winch start.** The same warning appeared on the seed-42 riverbank at the end of the initial 25-tile load during development of stage 4.5E on top of `f8f4c974`. Run `uv run scripts/test.py --test-filter test_open_winch.gd`. The warning also appeared with the detachable winch on top of `7344578a`. Recovery and relocation passed. The winch check also passed with this warning during both Open survey previews on top of `277f40e1` and `7835780d`. A separate rendered run at the same bookmark showed no job warning.
- **Unknown.** Which physics work exhausts the job pool, whether the wait affects frame time and whether it occurs during ordinary gameplay.

## F9 Preparation Can Block a Frame for Several Seconds

- **Symptom.** A successful F9 replacement in the production world can block a frame for several seconds before the destination becomes playable.
- **Reproduction.** Run `uv run scripts/benchmark-worldgen.py --mode f9 --runs 3` on Godot 4.7.2 with the [benchmark harness](docs/guides/worldgen-baselines.md#measure-streaming-and-cold-f9). It uses seed 42 and loads the open world's tile window at the `near`, `seam` and `far` targets.
- **Tried.** Fresh processes reproduced the stall at all three distances. The worst median was 7.53 seconds on an RTX 4060 Laptop GPU at the original Windows baseline and 3.81 seconds on an Apple M6 after merging `30761eae`. Timing includes disk read, synchronous candidate creation, navigation readiness and the final actor commit. The candidate's initial terrain bands use the synchronous generation path. The Stage 4 preview branch still reproduced this on the production highway at 180,075 m with a 7.94 second median stall and a 9.07 second maximum over three runs. After the stage 5 switch to the open world, on a Ryzen 7 7800X3D with an RTX 5070 Ti, the median longest frame was 2.31 s (near), 2.52 s (seam) and 2.21 s (far) within 2.5–2.85 s total loads; the highway took 6.9–7.3 s on the same machine.
- **Unknown.** How the largest interval divides among per-tile construction, scene instantiation and other staging work.

## macOS Compatibility Renderer Logs Texture Leaks at Exit

- **Symptom.** Godot 4.7.2 logs four `Texture with GL ID ... leaked 349524 bytes` errors at shutdown after a native seed-42 caption capture. Both screenshots finish and the process exits with code 0.
- **Reproduction.** Launch the seed-42 main world on macOS with `--rendering-method gl_compatibility --audio-driver Dummy`. The audit probe placed a production service entrance, captured the carried radio caption outdoors and in the bunker, then freed the world. The probe and logs under `.godot/audit-e/` were not kept; commit `eb5fcad0` recorded the finding.
- **Tried.** Waiting for navigation, retiring the interior viewport, and freeing the world before quitting still produced the errors. The same capture and cleanup with the default Metal Forward+ renderer exited cleanly.
- **Unknown.** Which textures remain allocated and whether a regular game exit on Compatibility reproduces the errors.

## Godot GPU Profiler Overflows the Driver Viewport With Mirrors

- **Symptom.** In Godot 4.7.2 Forward+, the per-viewport GPU timer reported about 18 trillion ms for the root viewport when the driver's three mirrors exhausted the default 256-entry timestamp buffer.
- **Reproduction.** At `8c059349` plus the benchmark, run `godot --windowed --gpu-profile --script scripts/benchmark_night_rendering.gd` on the RTX 4060 Laptop GPU. The `seat_2` and `seat_3` trials reproduce it.
- **Tried.** An audit-only `override.cfg` with `debug/settings/profiler/max_timestamp_query_elements = 1024` yielded complete GPU frames and valid viewport timers. The benchmark discards saturated timestamp sets and overflowed viewport samples.
- **Unknown.** Whether Godot can flag the truncated viewport timer at the default limit.

## Runner Unit Tests Errored Once

- **Symptom.** `uv run scripts/test-runner.tests.py` reported `Ran 6 tests ... FAILED (errors=1)` once. The traceback was not kept because the output was cut to its last lines.
- **Reproduction.** Not reproduced. On Windows 11 at `bc9e5712` with uncommitted Blender discovery changes in `scripts/agent/tooling.py`, it ran directly after `uv run scripts/agent/hooks.tests.py`. Five later runs, including the same sequence, passed.
- **Tried.** Reran it alone four times and after the hook tests once.
- **Unknown.** Which test errored and whether the change was involved. The suite's only discovery test covers Godot.

## Intermittent Blender Startup Failure on Windows

- **Symptom.** Blender 5.2.2 exited unsuccessfully during a background add-on check. Windows Code Integrity recorded event 3077 for unsigned `blender.shared/avfilter-11.dll` and `blender.shared/IlmThread.dll` during the launch.
- **Reproduction.** On Windows 11 with Smart App Control on at `bab6d009` and MCP for Blender 2.5.2 installed, run `blender --background --factory-startup --python-exit-code 1 --python-expr "import addon_utils; assert addon_utils.enable('blender_mcp', default_set=False).ADDON_PROTOCOL_VERSION == 19"`. No project scene or seed is needed.
- **Tried.** Repeating the check with output captured registered and unregistered the add-on successfully without new block events.
- **Unknown.** Whether either DLL caused the first failure and whether it recurs after a restart.

## Slender Speaker replays 2, 4 and 5 report an invalid run

- **Symptom.** The straight chase, one-panel smash and moving one-panel smash replays end with `"valid":false` and `"broken_panels":0` in `SLENDER_RUNTIME_CHECK`, exit code 1. Modes 3 and 6 pass.
- **Reproduction.** At 32492839 run `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 --quit-after 2400 res://tests/playgrounds/slender_speaker_playground.tscn -- --mode=5 --headless-check --quit-after-review`, and the same with `--mode=2` or `--mode=4`.
- **Attempts.** None. The results were the same before and after the December 2026 motion rework.
- **Unknown.** Whether the replay expectations are out of date or the smash misses the shell.

## Training Manual Fingerprints Fail on main

- **Symptom.** `test_terminal_ui` reports different fingerprints for `training/field_manual` and `training/manual_search`, so the full suite and CI on `main` fail.
- **Reproduction.** At 1fe9d4e9 run `uv run scripts/test.py --test-filter test_terminal_ui.gd`. CI on 9b79917c reports the same two hashes.
- **Attempts.** None. The last green CI run on `main` was 20fcbc19. bf4b2ccf, a few commits later, edits the training manual.
- **Unknown.** Whether the new manual pages were reviewed and only the baseline is stale.

## Tile Borders Still Part Beside One-Sided Obstacles

- **Symptom.** Where an obstacle stands on one side of a tile border only, the two tiles divide it differently and one shared edge does not join. The Slender Speaker's map is affected most, because its shared edges reach 17.6 m; other monsters' edges reach 4 m.
- **Reproduction.** Sampling every border at 2 m around 13 places (seeds 42, 1234 and 7; 25 loaded tiles each) and asking for a path between points 0.7 m to either side: 538 of 33811 giant crossings detour by over 5 m, the longest by about 38 m, for example 97 of 2495 around (1045, 1163) with seed 1234. On the ordinary map 14 of 34553 do, the longest route being 18.4 m at (300, -196) with seed 1234. Eleven of those are openings of 2 to 4 m between staggered obstacles; the other three are hillsides where the polygon surface lies far from the terrain.
- **Attempts.** Limiting giant edges to 4.4 m (`NavigationSeams.GIANT_LARGEST` = 4) left 2 of 10350 at the four seed 42 places first measured, but made its oblique routes about 2% longer on average. It was not adopted, to keep the giant's pursuit unchanged.
- **Unknown.** Whether this ever holds up a giant's chase.

## Bunker Hazard Bypasses Are Sometimes Blocked

- **Symptom.** About 3% of bunker steam pipes, live wires and puddles have something inside the walking strip that should let the player avoid them. Steam pipes and one puddle overlap a wall fixture or a second hazard in the same room by up to 1.2 m. Wires overlap low pieces a few centimetres high.
- **Reproduction.** Build bunker seeds 77, 124, 268 or 465 and intersect `hazard.bypass_box(hazard.transform)` with `PoiFurniturePlacementRules.room_geometry(room).obstacles`. Setting `HAZARD_SEED` in [bunker_playground.gd](tests/playgrounds/bunker_playground.gd) to 268 or 465 makes `uv run scripts/test.py --test-filter test_bunker_hazards.gd` fail with "Clear body-width path around the hazard".
- **Attempts.** Seeds 1–180 and 250–290 gave 43 blocked bypasses out of 1246 hazards, all in ordinary rooms. The playground uses seed 512, which has none.
- **Unknown.** Whether the player still has room to pass in each case. [Placement](world/instances/bunker_hazard_placement.gd) tests a candidate's bypass against what is already in the room; whether later pieces respect it was not traced.

## Flood Pits Can Touch the Straight Line Between Two Doors

[GDD](GDD.md) promises that the straight line from door to door in a flooded room is always shallow. The [placement](world/instances/bunker_flood_placement.gd) only keeps pits off `walking_lanes`, which run square from each door and turn to the room centre. Where two doors are offset, the diagonal between them is not covered.

- Reproduce: seed 2, bunker of `region:2,3:slot:relay`, room `r004` (12 × 9 m, doors to `r003` and `r009` offset by 5.4 m). `flood_room` with RNG seeds 1–19 put every pit within 0.7 m of the line between those doors, most within 0.1 m (measured 2026-12-25 at 819484ab).
- Worked around in the [dispatch demo](tests/playgrounds/dispatch_demo_playground.gd) only, which sets its pit by hand.
- Unknown: how often ordinary bunkers have such a room, and whether a pit still fits once the diagonals are kept clear.

## Relay station navigation bake drops overlapping edges

- **Symptom.** Godot logs a navmesh edge merge warning from `_build_step_find_edge_connection_pairs` while building one furnished ground floor. The station builds and its stairs door stays reachable from the entrance.
- **Reproduction.** At 266905ce build a `PoiInterior` with profile `megashelter`, seed 23 and an `exterior_area` of 1600 or 2600.
- **Attempts.** Building 24 seeds at 800, 1392, 1600 and 2600 m2 gave the warning only for seed 23 at the two larger areas. The same 96 builds before the furniture was added gave none.
- **Unknown.** Which pieces cause it, and whether a path elsewhere on that floor takes a detour.

## A relay station failed to build once

- **Symptom.** `PoiInterior.build()` returned false at once, without an error message, for profile `megashelter`, seed 0 and an `exterior_area` of 1392. A player would not have been able to enter that station.
- **Reproduction.** Not reproduced. It happened in one headless run of 96 builds on 2026-12-24, before the ground floor was furnished.
- **Attempts.** The same case built in two later runs of the same 96 cases. `MegashelterInteriorLayout.generate()` returned a layout for seeds 0 to 399 at 800, 1392, 1600 and 2600 m2.
- **Unknown.** The cause. Other sessions were editing files in the same checkout at the time.

## The bunker round trip replay finds no bunker

- **Symptom.** `poi_instance_playground` logs `FAIL: no starting POI` and its F6, `--replay` and F7 actions do nothing. With `--replay` the scene then stays open.
- **Reproduction.** At `01bf9a41` with the seeded bunker entrances, run `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/poi_instance_playground.tscn -- --replay`.
- **Attempts.** [The playground](tests/playgrounds/poi_instance_playground.gd) only accepts an entrance within 1 m of world z -45, and no loaded entrance is there. `production_minor_poi_playground` with `--site=bunker` starts at a real bunker instead, but does not replay the round trip.
- **Unknown.** Since when it has failed; it was not run on a commit without the new entrances.

## Ramming a Disguised Barrel Man Head-On Breaks No Panel

Symptom: driving the RV's front into a disguised Barrel Man costs the engine 60 HP but destroys no body panel, although the blast is meant to break one.

Reproduce on 2026-12-25: `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 --log-file .godot/barrel.log res://tests/playgrounds/barrel_man_playground.tscn -- --vehicle-replay --headless-check` exits 1 with `broken_panels=0`. The rear pursuit replay (`--chase-replay`) breaks a panel and passes.

Known: with the barrel placed against the parked RV's front hatch, the nearest visible point of `WallFront` is 1.97 m from the blast origin, just inside the 2 m full-damage radius. The nearest point overall is 1.5 m away but hidden behind the chassis. Any extra gap at impact would drop the damage below the full 120. The replay turns the monster's AI off, so the pursuit code is not involved.

Unknown: the exact distance at impact in the replay, and when it began failing.
