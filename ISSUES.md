# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **Link the GitHub issue.** When a GitHub issue tracks the same bug, link it in the section's symptom.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message. If a GitHub issue tracks the bug, write `Fixes #N` in that message so the push to `main` closes it. A fix that lands through a PR closes it when the PR merges.

## Most Megashelter Roofs Have No Equipment

- **Symptom.** The roofs of silos, flak towers, top-heavy blocks and twin towers never carry air handlers or filters. Only the stepped family does.
- **Reproduction.** Call `MegashelterPlan.generate` for 30 seeds of each of those families and count the `roof_plant` modules: none.
- **Tried.** `MegashelterPlan._roof_plants` was called for them, but every candidate overlapped the collider of its own roof. The test is fixed and the call now belongs to the stepped family alone, so the other buildings look as before.
- **Unknown.** Whether equipment on those roofs would block the way from the stair house to the mast.

## A streamed Barrel Man has no co-op replica state

- **Symptom.** When an outdoor Barrel Man spawns during co-op, `CoopState._publish` calls the missing `BarrelMan.net_state()` and the guest receives no spawn.
- **Reproduction.** At `7b8d6045` with the outdoor replication changes, start a two-player run at seed 4242, start the RV and move the streaming anchor north from the parking area toward tile `(-9, 91)`. The initial version of `test_coop_world.gd` reproduced this when it moved both players to a bed fixture near the relay building.
- **Attempts.** Confirmed the host reaches `CoopState._publish` when the tile publishes a Barrel Man. The outdoor regression keeps the bed fixture above the RV parking site.
- **Unknown.** Which other monster types lack replica support and how the Barrel Man's explosion state should be represented.

## The outdoor co-op test can miss the last round

- **Symptom.** The host reports `every guest reports back` as a failure. The guest reads `rounds` and `_last_round` from a freed strike controller while waiting for the exterior shot.
- **Reproduction.** Run `uv run scripts/test.py --keep-going` at `0f7d08a0` with the bronze encounter changes, seed 4242. See `tests/test_coop_world.gd` in `strike()` and the guest log under `.godot/`.
- **Attempts.** A selected run while other checks were active finished the final shot but measured a 0.362 s difference for the earlier impact against the test's 0.3 s limit. After the suite and capture finished, the isolated default-cadence run passed without changing the timing limit.
- **Unknown.** Whether the world is retired before the guest sees the shot, and how much concurrent rendering or testing affects impact timing.

## Co-op loading can time out on the real-time runner

- **Symptom.** Both peers join, but neither reports the world playable. The host builds the opening tiles and the guest log contains only the Godot banner.
- **Reproduction.** On `7b8d6045` with the outdoor replication changes, an initial `uv run scripts/test.py --test-filter test_coop_world.gd --real-time --timeout-seconds 480` reproduces this at seed 4242, port 24850.
- **Attempts.** Both the default cadence and a later real-time retry passed the outdoor regression.
- **Unknown.** Whether the timeout occurs outside the real-time runner or whether the guest received the dispatch before the loading barrier stalled.

## The co-op death test can miss the host's run ending

- **Symptom.** The host returns to the title. The guest either does not write its result before the host's deadline or writes `ended: false` with an empty run account.
- **Reproduction.** Run `uv run scripts/test.py --test-filter test_coop_death.gd` at seed 4242. The missing result occurred at `132d271c` with outdoor replication. A selected run at `649edada` reported `ended: false`. This recurred during bronze statue jump testing on top of `5f44a82b` with `--test-filter 'test_bronze_statue.gd,test_sanity.gd,test_bunker_encounters.gd,test_coop_death.gd' --skip-import --keep-going`.
- **Attempts.** Isolated retries passed after both failures. With the host's result-file wait extended to 40 seconds, the host read a result at `649edada`, but the guest still timed out waiting for the ending in the selected suite.
- **Timing check.** During the bronze statue change the isolated fixed-FPS retry also returned `ended: false`. An isolated `uv run scripts/test.py --test-filter test_coop_death.gd --skip-import --real-time` passed in 80.18 seconds with unchanged deadlines.
- **Unknown.** Whether the guest receives the end notification and whether this occurs outside the test.

## Held movement sometimes stalls when entering a bunker in the transition test

- **Symptom.** `test_poi_transition_persistence.gd` reports `Entering keeps a held movement key working (0.00 m)` after entering the bunker. The held-movement check on exit passes in the same run.
- **Reproduction.** The Windows Godot CI run at `3d2f1867` failed in part 2. Run `uv run scripts/test.py --test-filter test_poi_transition_persistence.gd` to select the same check. The held-key fixture enters a two-room bunker with seed 913.
- **Attempts.** The preceding Godot CI run at `caa9a0c9`, the failed job's retry at `3d2f1867`, and the local check at `649edada` all passed.
- **Unknown.** Whether the held input, the player's first movement steps, or another part of the transition causes the stall, and whether it happens in play.

## The belted driver sometimes takes full crash damage in the injury test

- **Symptom.** `test_rv_crash_injury.gd` fails at times with "The crash hurts both, the belted driver less": driver and teammate both lose 39.5 health, where the belted driver should lose 19.8.
- **Reproduction.** `uv run scripts/test.py --test-filter test_rv_crash_injury.gd`, repeated. It failed 2 of 8 runs at 85fcd962, which does not change the crash code of `main`.
- **Attempts.** None beyond repeating it.
- **Unknown.** Whether the driver has lost the seat after the wall impact that comes first, and whether it happens in play.

## A guest's station rooms stay dark after the host repairs it

- **Symptom.** In co-op the stairs and the dispatch room come on for a guest, but the other rooms of a station that stood loaded keep their lamps and fans off.
- **Reproduction.** Found by reading the code, not run: `RelayStation._process` on a replica only calls `DispatchRoom.abandon` and `charge`, while the lamps and ducts are restored by `_spread_light`, which follows `_woke` on the host.
- **Attempts.** None.
- **Unknown.** Whether the announcement inside the rooms is missing for the same reason.

## Open Sites Test Sometimes Exceeds the Default Timeout

- **Symptom.** The runner stopped `test_open_sites` at 240 s after logging `SITES regions=121 placed=232 reads=6 ring=1`. There was no assertion failure.
- **Reproduction.** On Windows at 132d271c with the field cookware change, run `uv run scripts/test.py --skip-import --keep-going --test-filter 'test_item_catalog.gd,test_item_player.gd,test_open_sites.gd'` after import. The test uses its own fixed seeds.
- **Attempts.** Running just `test_open_sites.gd` with `--timeout-seconds 600` passed in 235.53 s. A previous local run passed in 267.81 s.
- **Unknown.** Which phase dominates the runtime and how much concurrent load contributes.

## Raker Lets Go of a Player Grabbed From Behind

- **Symptom.** A Raker that grabs a standing player who faces away drops the hold after about 0.8 s, before the bite. The player loses nothing even without breaking free.
- **Reproduction.** Flat ground at ccdffc91, player standing still with their back to the Raker, 70% of the presses in the first hold. The hold ends with `contact_lost` and `contact_failure` is `arm_reach`. In the next hold the player faces the Raker, because the first one turned them, and the bite lands. Seen on branch `claude/coop-prototype` with `uv run prototype/coop/run.py monster_solo --set partial=1`.
- **Attempts.** None. The eye sits 0.2 m in front of the body's centre, so facing away adds 0.4 m to the reach that `RakerGrab.reach_clear_from` measures, and the hold clip draws the shoulders back.
- **Unknown.** Whether letting go was ever intended for a grab from behind.

## Crouched Legs Shuffle Too Fast

- **Symptom.** Crouch walking takes about seven tiny steps a second at `CROUCH_SPEED`. The boots hold the ground, but the legs look hurried and only every third plant is given a sound.
- **Reproduction.** Run `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/player_animation_playground.tscn -- --crouch` and press F3.
- **Attempts.** Standing and wading gaits were rebuilt with longer strides. [crouch_bent.res](assets/animations/player/README.md) has no build script in the repository, so its 34 cm stance travel was left alone.
- **Unknown.** Whether the bent pose has enough leg reach for a stride at half that cadence.

## Some Playgrounds Fill Only a Corner of the Screen

- **Symptom.** The game starts in fullscreen, but the playground then sets `get_window().size` to a fixed size. The picture stays in the top left corner, about a third of a 4K screen's width.
- **Reproduction.** Seen in `megashelter_world_playground` at 16f08e82 on a 3840×2160 screen, and fixed there by setting the size only with `--capture`. These set it at start the same way and were not run: `corpse`, `megashelter`, `minor_poi`, `pistol`, `player_animation`, `player_climb_animation`, `player_death`, `player_model`, `production_gas_station` and `world_detail` playgrounds, plus the `player_import_v020` and `player_ragdoll_v020` ones.
- **Tried.** Nothing on the others yet. The same condition should do where the size only serves captures.
- **Unknown.** Whether any of their overlays rely on the fixed size.

## Intermittent Vulkan startup crash during Movie Maker capture

- **Symptom.** One Godot 4.7.2 process exited with signal 11 before printing its Vulkan device or loading the scene. The stack included nvoglv64.dll and vulkan-1.dll.
- **Reproduction.** Windows 11, RTX 4060 Laptop GPU, base b1fa9630 with the Open ground changes. Run Godot with `--fixed-fps 30 --windowed --resolution 1280x720 --write-movie .godot/mud.avi` on the Open grid streaming playground, seed 42, while headless terrain tests are running. The original run used a temporary scripted driver at (134, 396).
- **Tried.** Two subsequent recordings using the same renderer reached the end of the drive. The final recording released the preview before shutdown and exited cleanly.
- **Unknown.** The crash has not repeated. The stack has no debug symbols and the role of concurrent processes is unknown.

## Game Froze Waiting for the GPU While Driving

- **Symptom.** The window stopped responding for good and the process used almost no CPU. The log ended without an error. The main thread was inside `vkWaitForFences` in nvoglv64.dll, called with no time limit, and every WorkerThreadPool thread was idle.
- **Reproduction.** Seen once, at d6d4f318 on Windows 11 with an RTX 5070 Ti and driver 621.14, in `res://tests/playgrounds/dispatch_demo_playground.tscn` (seed 2). It came about seven minutes in, during the DRIVE step, after tile 18,17 had loaded. Not reproduced since.
- **Tried.** Saved a minidump, all native stacks and the log while it was frozen, in `.godot/hang-20270101/` on that machine. Windows logged no display driver reset, and other Godot processes kept rendering on the same GPU. The main thread's engine frames are godot.exe+0x15c89f4, +0x36dd22, +0x36c690, +0xe9cf97 and +0x175828 in build 4.7.2-double-1, which has no debug symbols.
- **Unknown.** Why the fence was never signalled. An agent's hidden Godot run had started on the same GPU about 20 seconds before the last log line, and the OBS and AMD capture hooks were loaded in the game. Neither is shown to matter.

## Forward+ Shaders Get a Negated Camera Position

- **Symptom.** In the double-precision engine build, `CAMERA_POSITION_WORLD` and `INV_VIEW_MATRIX[3]` hold the camera position with its sign flipped. Effects that depend on the distance or direction to the camera go wrong. The lighthouse giant's beam vanished from most angles and was fixed in its own shaders.
- **Reproduction.** On Windows with the engine build in use since 67b0242b, draw `CAMERA_POSITION_WORLD` as a colour from a spatial shader with the camera at (45, 6, -35). Forward+ shows about (-45, -6, 35), Compatibility the right value.
- **Tried.** `inverse(MODELVIEW_MATRIX) * vec4(0, 0, 0, 1)` gives the right eye in model space in both renderers. These still read the wrong value and were not checked on screen: [crater](assets/models/dispatch_network/crater.gdshader), [strike_streak](assets/models/dispatch_network/strike_streak.gdshader), [tall_grass](world/scatter/tall_grass.gdshader), [dust_motes](world/instances/dust_motes.gdshader) and [dust_field](world/dust_field.gdshader). The [flood](world/poi_kit/materials/bunker/flood_water.gdshader) and [leak](world/poi_kit/materials/bunker/leak_water.gdshader) water pass the whole matrix to their reflections.
- **Unknown.** Whether an engine patch can correct it for every shader at once, and how visible the error is in each effect.

## RV Body Panels Share Planes

- **Symptom.** Faces in the RV shell lie in the same plane, so they can swap from frame to frame when the camera moves. The battery bay, wall terminal and item box had the same fault and are fixed. Nobody has reported the shell joints in play.
- **Reproduction.** On top of 32e78680, compare all visible triangles of `rv/new_rv.tscn` for overlaps closer than 0.08 mm. The largest are the deck against the ladder frame and engine well, the front roof skin against `WallFront/TopFrame`, side panel headers and sills against their pillars, the ends of the `WallFront` stripe against its lower panel, and window glass against its seals.
- **Tried.** Moving one face by 0.5 to 1 mm stopped the flicker on the equipment.
- **Unknown.** Which joints a player notices: many share one paint. Thin bevels on the cutters, the terminal bezel and the crafting bed grid still alias with anti-aliasing off, which is the default. Night lighting and the driving RV were not checked.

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

## Player Death Replay Leaks Jolt Bodies at Exit

- **Symptom.** Quitting after the replay prints `RID allocations of type 'P10JoltBody3D' were leaked at exit`. One run leaked 1 body, an earlier one also 6 shapes. The replay itself passes.
- **Reproduction.** `uv run scripts/agent/launch-godot.py --hidden -- res://tests/playgrounds/player_death_playground.tscn -- --recovery-replay` on Windows, Godot 4.7.2, at 4aa18e61 and with the console death screen.
- **Attempts.** None.
- **Unknowns.** Which body leaks, and whether it only happens because the playground quits mid-scene.

## macOS Compatibility Renderer Logs Texture Leaks at Exit

- **Symptom.** Godot 4.7.2 logs four `Texture with GL ID ... leaked 349524 bytes` errors at shutdown after a native seed-42 caption capture. Both screenshots finish and the process exits with code 0.
- **Reproduction.** Launch the seed-42 main world on macOS with `--rendering-method gl_compatibility --audio-driver Dummy`. The audit probe placed a production service entrance, captured the carried radio caption outdoors and in the bunker, then freed the world. The probe and logs under `.godot/audit-e/` were not kept; commit `eb5fcad0` recorded the finding.
- **Tried.** Waiting for navigation, retiring the interior viewport, and freeing the world before quitting still produced the errors. The same capture and cleanup with the default Metal Forward+ renderer exited cleanly.
- **Also on Windows.** The same four errors appear after the main world runs with `--rendering-method gl_compatibility --quit-after 900` (NVIDIA driver, 2026-12-26).
- **Unknown.** Which textures remain allocated and whether a regular game exit on Compatibility reproduces the errors.

## Compatibility Renders the Outdoor World Darker Than Forward+

- **Symptom.** With `--rendering-method gl_compatibility` the ground from the driver's seat is about 7 times darker at noon than in Forward+, and at night gray dark adaptation adds nothing in that view, while the left mirror shows a flat gray image.
- **Reproduction.** Run `weather_playground` with `--scenario="Moonlit drive"` and seed 42 in both renderers on Windows (NVIDIA driver, 2026-12-26) and compare 12:00 and a night with full cloud cover. Turning `DarkAdaptation` off changes no measured pixel of the road or verge in Compatibility.
- **Tried.** Turning the retro filter and shadows off does not close the gap. Moonlight alone is compensated by `WorldMoon.COMPATIBILITY_GAIN`. Remove that gain when this is fixed.
- **Unknown.** Whether the light pass or the display conversion loses the brightness.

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

## Tile Borders Still Part Beside One-Sided Obstacles

- **Symptom.** Where an obstacle stands on one side of a tile border only, the two tiles divide it differently and one shared edge does not join. The Slender Speaker's map is affected most, because its shared edges reach 17.6 m; other monsters' edges reach 4 m.
- **Reproduction.** Sampling every border at 2 m around 13 places (seeds 42, 1234 and 7; 25 loaded tiles each) and asking for a path between points 0.7 m to either side: 538 of 33811 giant crossings detour by over 5 m, the longest by about 38 m, for example 97 of 2495 around (1045, 1163) with seed 1234. On the ordinary map 14 of 34553 do, the longest route being 18.4 m at (300, -196) with seed 1234. Eleven of those are openings of 2 to 4 m between staggered obstacles; the other three are hillsides where the polygon surface lies far from the terrain.
- **Attempts.** Limiting giant edges to 4.4 m (`NavigationSeams.GIANT_LARGEST` = 4) left 2 of 10350 at the four seed 42 places first measured, but made its oblique routes about 2% longer on average. It was not adopted, to keep the giant's pursuit unchanged.
- **Unknown.** Whether this ever holds up a giant's chase.

## Winched Wreck Drags the RV When a Person Stands Between

- **Symptom.** With the winch hooked to a road wreck, a player standing between the wreck and the parked RV stops the wreck. The line then drags the RV about 0.5 m with its handbrake on.
- **Reproduction.** Open the [grid streaming playground](tests/playgrounds/grid_streaming_playground.tscn), choose Blocked road, park, hook a wreck with the winch and stand in its path while it reels in. Seen in a temporary test while building `RoadWreck`.
- **Tried.** Nothing yet. `RoadWreck._integrate_forces` holds a wreck that a walking body touches, unless a winch pulled it within the last two physics steps.
- **Unknown.** Whether the player should be pushed aside, hurt, or make the winch stop.

## Overprint Return Check Failed Once

- **Symptom.** `test_overprint` failed one check: "Once woken it is still up on the next visit".
- **Reproduction.** Failed once in a full `uv run scripts/test.py --keep-going` on the `claude/san-rules` branch. The next run of the test alone passed, with no change to the Overprint.
- **Tried.** One rerun.
- **Unknown.** Whether it depends on machine load or on that branch.

## Demo Capture Missed the Battery Socket Notice Once

- **Symptom.** `--capture` of the ten-minute demo failed the battery socket HUD check once. Every other check in the run passed. The check expects the battery installation order when the player enters the dead station.
- **Reproduction.** Not reproduced. It happened on top of d96bb7aa in `tests/playgrounds/dispatch_demo_playground.tscn` with `--scenario=At the end of the road --capture --fixed-fps 60` (then named `At the fallen trees`), while a second capture of `Station supplied` ran from the same folder.
- **Tried.** The same command run alone passed every check.
- **Unknown.** Whether the second process caused it, for example through the shared user folder, or the check's timing is loose.

## Demo Capture Reports Resources Still in Use at Exit

- **Symptom.** The foreground console reported leaked `ObjectDB` instances, resources still in use and `Pages in use exist at exit` after `DISPATCH_DEMO_DONE`. The process exited with code 0.
- **Reproduction.** On Windows at `212c7d7f`, run `uv run scripts/export-demo.py --check` and watch the terminal after the seed-2 `Wake on the print bed` scenario. The shutdown messages appear in the terminal while the scenario log ends at `DISPATCH_DEMO_DONE` and the script reports `PASS`. The project capture also reproduces it with `uv run scripts/agent/launch-godot.py -- --fixed-fps 60 res://tests/playgrounds/dispatch_demo_playground.tscn -- '--scenario=Wake on the print bed' --capture`.
- **Tried.** A second solo capture passed every check and reproduced the shutdown messages, with four leaked `P11JoltShape3D` allocations also reported. Passing invisible-desktop opening captures reproduced the shutdown messages while verifying the backpack changes. A seed-2 movie capture of `dispatch_demo_world.tscn` on Windows also reported 12 leaked ObjectDB instances and 6 resources still in use when a temporary harness quit after the first order repeat, before leaving the RV. The recording, caption and repeat checks passed. The resources were not isolated. The stage 1 production opening changes on base 9f7dec6d reproduced the same exit diagnostics after all 100 seed-2 checks passed with the default hidden capture. Generation 34 reproduced them after 100 passing checks, with 30 ObjectDB instances, two resources and four Jolt shapes reported. The road-end scenario exited cleanly.
- **Unknown.** Which objects remain allocated and whether quitting during regular play reproduces it.

## Headless Demo Capture Misses Cab Order Repeats

- **Symptom.** The opening capture missed the first spoken repeat and the second text-only repeat. The driving capture missed the cab speaker repeat after leaving without a radar fix. Both scenarios reached `DISPATCH_DEMO_DONE`.
- **Reproduction.** On Windows with Godot 4.7.2 and seed 2, run `uv run scripts/agent/launch-godot.py -- --headless --fixed-fps 60 res://tests/playgrounds/dispatch_demo_playground.tscn -- '--scenario=Wake on the print bed' --capture` on top of `999c1bd1` with the backpack changes. Repeat with `--scenario=Battery ready, before the drive`.
- **Tried.** Both scenarios passed in invisible-desktop captures before and after the rebase. The headless fallen-trees and station-supplied captures passed after the rebase.
- **Unknown.** Whether audio playback timing, concurrent load, or another difference in the headless run caused the missed repeats.

## Loose Paving Slabs Hang Above the Ground at a Relay Station

- **Symptom.** Tilted slabs outside the court's paving hang visibly above the sand and cast no shadow.
- **Reproduction.** On top of f790e1ff, run `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/megashelter_world_playground.tscn -- --road-end --mix=line,wreck --world-seed=7 --capture --quit-after-review` and look at `wreck-0` and `wreck-0-side` in `.godot/`. The station is `region:0,2:slot:relay`.
- **Tried.** Nothing. [RelayApron](world/terrain/relay_apron.gd) puts every slab at the yard's level, also the lifted ones up to 3.6 m outside the paving, and does not ask for the ground's height there.
- **Unknown.** How many stations show it.

## Glove Enters the Held Tomato Seeds

- **Symptom.** The glove's palm sinks up to 5 mm into the seed packet, which uses the generic PINCH grip.
- **Reproduction.** On top of 4ed21e79, equip Tomato Seeds in [player_carry_playground](tests/playgrounds/player_carry_playground.tscn) with the Hands camera. To measure it, call `check_cradle` on the packet in [test_item_player.gd](tests/test_item_player.gd). Its regular check, `check_packet_contacts`, only covers the fingertips.
- **Tried.** Nothing on the seeds. The painkiller blister, the other pinched item, passed the same measurement.
- **Unknown.** Whether items that keep the ordinary small-item pose clip by a visible amount.

## Patrolling Lighthouse Giant Once Stayed in One Spot

- **Symptom.** In one headless run the giant stayed 207–215 m from the player from minute 6 to minute 20 without leaving its patrol. A player would see its lamp sweep from one place for the rest of the night.
- **Reproduction.** Not reproduced. It was [lighthouse_giant_playground](tests/playgrounds/lighthouse_giant_playground.tscn) with `"--scenario=As in the game" --seed=2` at normal difficulty, on top of e5d2c372 with `patrol_drift` 120. The giant's spot is random on every run.
- **Tried.** About 45 later runs of up to 20 minutes, 11 of them on the same seed, watched for a giant that moved less than 15 m in 75 seconds. None did.
- **Unknown.** Where it stood, and whether it was walking in place or cut off by water or slopes on every side.
