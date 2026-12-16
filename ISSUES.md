# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **Link the GitHub issue.** When a GitHub issue tracks the same bug, link it in the section's symptom.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message. If a GitHub issue tracks the bug, write `Fixes #N` in that message so the push to `main` closes it. A fix that lands through a PR closes it when the PR merges.

## Intermittent Vulkan startup crash during Movie Maker capture

- **Symptom.** One Godot 4.7.2 process exited with signal 11 before printing its Vulkan device or loading the scene. The stack included nvoglv64.dll and vulkan-1.dll.
- **Reproduction.** Windows 11, RTX 4060 Laptop GPU, base b1fa9630 with the Open ground changes. Run Godot with `--fixed-fps 30 --windowed --resolution 1280x720 --write-movie .godot/mud.avi` on the Open grid streaming playground, seed 42, while headless terrain tests are running. The original run used a temporary scripted driver at (134, 396).
- **Tried.** Two subsequent recordings using the same renderer reached the end of the drive. The final recording released the preview before shutdown and exited cleanly.
- **Unknown.** The crash has not repeated. The stack has no debug symbols and the role of concurrent processes is unknown.

## RV Motion Quantization at Distant World Coordinates

- **Symptom.** On a six-second first-gear launch the RV can report longitudinal speed above 0.1 m/s while its Z coordinate stays unchanged for a tick. At X/Z (−60075, 60075) and (−180075, −180075) the run recorded 1 and 14 such ticks, respectively. P95 absolute step errors were 1.86 and 7.48 mm, compared with 0.048 mm and no stalls near the shelter.
- **Reproduction.** Windows, Godot 4.7.2, `033d7161`, seed 42. Run `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 -s res://tests/test_open_world.gd -- --motion`. Compare the three `OPEN_DRIVE` lines.
- **Tried.** Matched the square mesh and terrain sampler to the physical height-map diagonal. At X/Z (180075, −180075) all 720 ground probes were within 0.05 mm. The motion discrepancy persists.
- **Unknown.** The first distance where players notice jitter, and the effect of rebasing local physics coordinates while preserving global tile IDs. Reassess before switching production to open terrain.

## Intermittent Jolt Job Limit Warning During Item Persistence

- **Symptom.** Godot reports that Jolt has reached its job limit and waits for a job slot after the first terrain build. The test still passes.
- **Reproduction.** On Windows with Godot 4.7.2 at `1ab909ba`, run `uv run scripts/test.py --keep-going` and inspect the log for [test_item_persistence.gd](tests/test_item_persistence.gd). Its walk-in fixture streams band 3 with seed 42. The warning is intermittent.
- **Tried.** The next item persistence test passed without the warning. Earlier selected-run logs at `31579729` and `1ae6e5c8` contain the same warning at the same point.
- **Open terrain.** Also seen intermittently at `033d7161` with seed 42 during `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 res://tests/playgrounds/grid_streaming_playground.tscn -- --scenario=Open --headless-check`. The driver and all 25 tiles were ready. An earlier headless far-load diagnostic showed the same warning. A seed-42 bridge run on the Stage 4 preview also reached the job limit during initial load. The subsequent selected runner passes of [test_open_crossings.gd](tests/test_open_crossings.gd) completed without the warning.
- **Winch start.** The same warning appeared on the seed-42 riverbank at the end of the initial 25-tile load during development of stage 4.5E on top of `f8f4c974`. Run `uv run scripts/test.py --test-filter test_open_winch.gd`. The warning also appeared with the detachable winch on top of `7344578a`. Recovery and relocation passed. The same warning recurred during the Open survey preview on top of `277f40e1` in the winch check, which passed. A separate rendered run at the same bookmark showed no job warning.
- **Unknown.** Which physics work exhausts the job pool, whether the wait affects frame time and whether it occurs during ordinary gameplay.

## F9 Preparation Can Block a Frame for Several Seconds

- **Symptom.** A successful F9 replacement in the production world can block a frame for several seconds before the destination becomes playable.
- **Reproduction.** Run `uv run scripts/benchmark-worldgen.py --mode f9 --runs 3` on Godot 4.7.2 with the [stage 0 harness](docs/guides/worldgen-baselines.md). It uses seed 42 with five destination bands at 675, 60,075 and 180,075 m.
- **Tried.** Fresh processes reproduced the stall at all three distances. The worst median was 7.53 seconds on an RTX 4060 Laptop GPU at the original Windows baseline and 3.81 seconds on an Apple M6 after merging `30761eae`. Timing includes disk read, synchronous candidate creation, navigation readiness and the final actor commit. The candidate's initial terrain bands use the synchronous generation path. The Stage 4 preview branch still reproduced this on the production highway at 180,075 m with a 7.94 second median stall and a 9.07 second maximum over three runs.
- **Unknown.** How the largest interval divides among per-band construction, scene instantiation and other staging work. V20 has no chapter-planning allocator to measure separately.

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

## Action Prompt Overlaps the Selected Item Name

- **Symptom.** The action prompt background can darken part of the selected hotbar item name at 1920×1080.
- **Reproduction.** At 1920×1080, equip the shortwave radio in slot 1 and aim at a loose Recovery Jack until its pickup and lift prompt appears. A production Player and Recovery Jack fixture reproduced the overlap on Godot 4.7.2 on macOS, based on `c8039dc7`.
- **Tried.** Confirmed the live prompt and item name rectangles intersect with Broadcast Captions disabled.
- **Unknown.** Which other action prompts, slots, and window sizes show the overlap.

## Electronic Compass LCD Briefly Blanks After a Camera Snap

- **Symptom.** The held Electronic Compass briefly shows a black LCD in a rendered O7 frame while its case and indicator remain visible.
- **Reproduction.** Launch `uv run scripts/promo-capture.py --shot O7` on Godot 4.7.2 Forward+ at `29d736bc`. In seed 42, teleport to Meadow and walk toward the building until the compass reads 44 m. A scripted snap of the player camera toward a point 11 m above the building root reproduced the blank LCD in a capture two drawn frames later.
- **Tried.** A follow-up capture of the same pose after 30 additional process frames showed the normal reading.
- **Unknown.** The exact duration and whether ordinary mouse input reproduces it.

## Mile End Dispenser Hose Lacks Collision

- **Symptom.** The hose sticks out beyond the dispenser's collision box on the positive X side.
- **Reproduction.** Run `uv run scripts/agent/review-scene.py --scene res://world/roadside_pois/mile_end/station.tscn --call 'configure,2,true'` on Godot 4.7.2. The probe marks the dispenser around (0.73, 1.25, 6.97) at base commit `c8039dc7`.
- **Tried.** Compared the probe with the dispenser's existing body box in `station.gd`. Both the store and workshop probes show the same mismatch.
- **Unknown.** How noticeable the missing hose collision is when walking past the island.

## Standing Campsite Tent Roof Slopes Inward

- **Symptom.** ([#93](https://github.com/Kelsier64/ApocalypseRV/issues/93)) The two canvas panels meet at ground level in a V, leaving the center support post above the fabric and the outer edges raised.
- **Reproduction.** On Godot 4.7.2 at `00529cc0`, run `uv run scripts/agent/review-scene.py --scene res://world/roadside_pois/camp_0.tscn --eye '-2.7,1.65,-0.5:-5,1.05,-5' --no-probe` and open `eye_1_textured.png`. The baked scene requires no seed.
- **Tried.** Confirmed the shape in the eye-level render and checked that the [tent builder](scripts/build_minor_pois.gd#L99) applies the same panel rotations to the meshes and their collision shapes.
- **Unknown.** How the current panel collision affects movement through the tent during play.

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

## Scene Review Drops Loose Rigid Props During Capture

- **Symptom.** Reviewing a loose prop directly can produce empty frames and red or blue collision markers for a correctly fitted collider. The neutral ground is visual geometry, so a loose body keeps falling while the script renders and probes.
- **Reproduction.** On Godot 4.7.2 at `1c2d6414`, run `uv run scripts/agent/review-scene.py --scene res://props/engine_repair_kit.tscn --eye '0.56,0.40,-0.64:0,0,0' --clay`. In `review.json`, the eight visual-only and eight collision-only hits were roughly eight metres below the scene origin.
- **Tried.** Repeated the direct review with `--call 'set_freeze_enabled,true'`. The prop stayed in frame and both mismatch counts dropped to zero. The same flag applies before the first physics frame without changing the game scene.
- **Unknown.** Which other scene roots rely on live physics during capture and would need to opt out of an automatic freeze.
