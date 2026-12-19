# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **Link the GitHub issue.** When a GitHub issue tracks the same bug, link it in the section's symptom.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message. If a GitHub issue tracks the bug, write `Fixes #N` in that message so the push to `main` closes it. A fix that lands through a PR closes it when the PR merges.

## Long streaming slices near the relay on the sand route

- **Symptom.** The seed 42 river approach streams relay `region:4,-6:slot:relay`. The owning tile (32, −47) took a 39.12 ms slice and neighbours (32, −48), (31, −48) and (31, −47) took 31–33 ms each. A separate scripted RV run measured 33.7 ms on the owner.
- **Reproduction.** On `dbf5f375` run `uv run scripts/agent/launch-godot.py -- --log-file .godot/relay.log res://tests/playgrounds/weather_playground.tscn -- '--scenario=Deadwood fog'` in PowerShell. Wait for the giant to preload its tiles. Check `TERRAIN` lines for `tile=32,-47` and `tile=32,-48` after the initial load. Alternatively, stream from (5216, 6260) toward (5066, 6969) at 20 m/s for 713 m with the [route benchmark](scripts/benchmark_streaming.gd) camera and seed 42.
- **Attempts.** In an isolated headless run the owner's slice before the facade worker wait took 31 ms. Timing [ChunkGenerator](world/chunk_generator.gd) in neighbours (32, −48) and (31, −47) measured 35 and 34 ms inside `_append_neighbour_obstacles` alone. The opening-road benchmark does not reach this relay.
- **Unknown.** How much of this cost comes from regenerating the relay plan versus instantiating and collecting collision, and whether other relay layouts show the same stalls.

## Buttress tips on uneven ground

- **Symptom.** A root tip reaching over the next terrain triangle can float by 2–15 cm.
- **Reproduction.** At 3934aec8 run `uv run scripts/test.py --test-filter test_open_biomes.gd`. The root probes in `_trees` count floating tips in four seed-42 tiles.
- **Attempts.** The root sinks according to the slope of its own triangle. The test bounds the remaining cases to fewer than 5% of trees and at most 15 cm.
- **Unknown.** How noticeable those remaining gaps are when walking around a tree.

## Snapped Trees Show a Crown of Tall Spikes Up Close

- **Symptom.** Within a few metres, a snapped tree's break point (snapped oak, kind 32, clearest) shows a cluster of tall, thin triangular spikes that reads as crude low-poly geometry, not splintered wood. Dead pine branches also stay thin and stick-like. The user saw it in sand deadwood and accepted it for PR #117.
- **Reproduction.** Seed 42, `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/grid_streaming_playground.tscn -- --capture --at=-773.3,-101.8`; the right foreground tree is a snapped oak. Commit 879428d8.
- **Attempts.** Commit 879428d8 gave leafless trees a close mesh in [forest_meshes.gd](world/terrain/forest_meshes.gd) with crooked limbs, blunt broken ends and twig stubs. The break-point splinters were left as they were. Not tried: short, ragged splinters at the break and thicker pine limbs.

## Intermittent Vulkan startup crash during Movie Maker capture

- **Symptom.** One Godot 4.7.2 process exited with signal 11 before printing its Vulkan device or loading the scene. The stack included nvoglv64.dll and vulkan-1.dll.
- **Reproduction.** Windows 11, RTX 4060 Laptop GPU, base b1fa9630 with the Open ground changes. Run Godot with `--fixed-fps 30 --windowed --resolution 1280x720 --write-movie .godot/mud.avi` on the Open grid streaming playground, seed 42, while headless terrain tests are running. The original run used a temporary scripted driver at (134, 396).
- **Tried.** Two subsequent recordings using the same renderer reached the end of the drive. The final recording released the preview before shutdown and exited cleanly.
- **Unknown.** The crash has not repeated. The stack has no debug symbols and the role of concurrent processes is unknown.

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
- **Open terrain.** Also seen intermittently at `033d7161` with seed 42 during `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 res://tests/playgrounds/grid_streaming_playground.tscn -- --scenario=Open --headless-check`. The driver and all 25 tiles were ready. An earlier headless far-load diagnostic showed the same warning. A seed-42 bridge run on the Stage 4 preview also reached the job limit during initial load. The subsequent selected runner passes of [test_open_crossings.gd](tests/test_open_crossings.gd) completed without the warning.
- **Winch start.** The same warning appeared on the seed-42 riverbank at the end of the initial 25-tile load during development of stage 4.5E on top of `f8f4c974`. Run `uv run scripts/test.py --test-filter test_open_winch.gd`. The warning also appeared with the detachable winch on top of `7344578a`. Recovery and relocation passed. The winch check also passed with this warning during both Open survey previews on top of `277f40e1` and `7835780d`. A separate rendered run at the same bookmark showed no job warning.
- **Unknown.** Which physics work exhausts the job pool, whether the wait affects frame time and whether it occurs during ordinary gameplay.

## F9 Preparation Can Block a Frame for Several Seconds

- **Symptom.** A successful F9 replacement in the production world can block a frame for several seconds before the destination becomes playable.
- **Reproduction.** Run `uv run scripts/benchmark-worldgen.py --mode f9 --runs 3` on Godot 4.7.2 with the [benchmark harness](docs/guides/worldgen-baselines.md#measure-streaming-and-cold-f9). It uses seed 42 and loads the open world's tile window at the `near`, `seam` and `far` targets.
- **Tried.** Fresh processes reproduced the stall at all three distances. The worst median was 7.53 seconds on an RTX 4060 Laptop GPU at the original Windows baseline and 3.81 seconds on an Apple M6 after merging `30761eae`. Timing includes disk read, synchronous candidate creation, navigation readiness and the final actor commit. The candidate's initial terrain bands use the synchronous generation path. The Stage 4 preview branch still reproduced this on the production highway at 180,075 m with a 7.94 second median stall and a 9.07 second maximum over three runs. After the stage 5 switch to the open world, on a Ryzen 7 7800X3D with an RTX 5070 Ti, the median longest frame was 2.31 s (near), 2.52 s (seam) and 2.21 s (far) within 2.5–2.85 s total loads; the highway took 6.9–7.3 s on the same machine.
- **Unknown.** How the largest interval divides among per-tile construction, scene instantiation and other staging work.

## Streaming Benchmark Leaks Objects at Shutdown

- **Symptom.** The headless streaming benchmark exits successfully but reports 10 leaked ObjectDB instances.
- **Reproduction.** On Windows with Godot 4.7.2, run `uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/benchmark_streaming.gd -- --fingerprint` with the seed-42 benchmark from the performance experiment. The warning appeared with the benchmark harness on `36a53ef1` before any generation changes and again after them.
- **Tried.** Waited for both navigation layers and freed each chunk and its host before exit. A verbose run with a log file still reproduced the warning. At `95dc2775` (not reachable from `origin/main`), the seed-42 bands 0 and 3 fixture with dynamic spawns disabled also reproduced it with the `LocalLights` autoload enabled and disabled, inside and outside the sandbox. Both bands published navigation and the process exited with code 0.
- **Unknown.** Which objects are retained at shutdown and whether ordinary gameplay exits retain the same objects.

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

## Electronic Compass LCD Briefly Blanks After a Camera Snap

- **Symptom.** The held Electronic Compass briefly shows a black LCD in a rendered O7 frame while its case and indicator remain visible.
- **Reproduction.** Seen in the promo capture rig (deleted later; restore `scripts/promo-capture.py --shot O7` from `29d736bc`) on Godot 4.7.2 Forward+. In seed 42 the player walked toward a building until the compass read 44 m. A scripted snap of the player camera toward a point 11 m above the building root reproduced the blank LCD in a capture two drawn frames later.
- **Tried.** A follow-up capture of the same pose after 30 additional process frames showed the normal reading.
- **Unknown.** The exact duration and whether ordinary mouse input reproduces it.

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
