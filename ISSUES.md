# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message.

## RV Audio Testing Occasionally Crashes at End

- **Symptom.** `test_rv_audio` and `test_rv_handling` have printed PASS locally and then exited with access violation `0xC0000005` (`-1073741819`). CI at `80e239c` and `391d93e` also recorded this exit code for `test_rv_audio`. See [issue #75](https://github.com/Kelsier64/ApocalypseRV/issues/75).
- **Reproduction.** At `138700a2`, on Windows build 26300 with Godot `4.7.2.stable.official.ed1daf0bf`, both tests passed 40/40 launches with `godot --headless --path . --log-file <log> -s res://tests/<test>.gd --fixed-fps 60`. Each launch required a PASS marker and exit code 0. At `73b064a`, the audio test crashed 2/40 times and the handling test 5/40 times. At `391d93e`, the handling test ran 12 times without a crash.
- **Tried.** Stopping the audio source pool, clearing streams, retaining scripts, changing `SoundLoop` to composition, and removing distance preset resources failed to resolve the crash consistently. At `138700a2`, both tests also passed 8/8 launches under the Windows debugger with `--verbose`. A control process confirmed that the debugger could capture a stack and minidump for `0xC0000005`. The [CI #338 artifact](https://github.com/Kelsier64/ApocalypseRV/actions/runs/45014146919/artifacts/14751845288) confirms that the handling test at `f37f24bd` printed PASS before exiting with `0xC0000005`. It contains test logs and results without a native stack or dump.
- **Unknown.** The cause and whether both tests hit the same native fault.

## Promo crash damage varies between T5 runs

- **Symptom.** `test_promo_world.gd` can fail its T5-to-T6 continuity checks when the T5 collision damages the rear panel and the independently staged T6 starts with that panel undamaged.
- **Reproduction.** At `138700a2` with Godot 4.7.2, run `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1 -TestFilter test_promo_world.gd -TimeoutSeconds 480`. In seed 42, `PROMO CRASH STATE` reported rear durability of `108.212718635801`. This failed both the panel count and rear durability assertions.
- **Tried.** Compared a passing run at `2d2e71d5` with the same T5 and T6 settings. T5 started at a slightly different RV position, struck the wreck one physics tick earlier relative to the swerve, and left the rear panel undamaged. The 480-second budget let the check finish after the full run timed out at 240 seconds and Windows denied process-tree cleanup.
- **Unknown.** What changes the T5 start pose or contact timing, and whether T5 can reliably produce the same damage map for the independently loadable T6.

## Player Stops Physics When Opening UI

- **Symptom.** [player.gd](player/player.gd)'s `_physics_process` returns directly at `in_ui_mode`, skipping gravity, collision, and RVSupport following. Opening a tablet or tool box may result in floating or stopping at the RV's original position during sliding.
- **Reproduction.** Only static verification has been done, not reproduced in the game. The expected method is to open a tablet while inside a moving or sloped RV.
- **Tried.** None.
- **Unknown.** The method to fix it should separate operation locking and passive physics: block movement, jumping, climbing, and shortcuts when UI is open, but retain gravity, collision, and support following, and keep existing modes for seating, death, being grabbed, and transitions unchanged.

## Normal Dynamic Objects Are Not Removed at a Distance

- **Finding.** Normal streamed Items entered dormancy when their band retired. This included loose scrap, scrap spawned through `Player.drop_item()`, and ordinary Oil Barrels under `WorldEntities`. Scene-root Oil Barrel controls remained live and kept their script callbacks even with sleeping rigid bodies. Those controls show the ownership boundary of the sweep. The production frequency of such out-of-container objects remains unknown.
- **Reproduction.** Run Godot 4.7.2 with `--headless --max-fps 120 --script scripts/benchmark_dynamic_cleanup.gd` from commit `8c059349` plus the benchmark. The seed-42 fixture uses the real streamer with one band resident and an elevated anchor to avoid pinning POIs. It places 12 bodies per cohort and moves the streaming anchor south from band 0 to 4 and 12. Each distance has three 120-tick sample windows per metric after settling. Timings below are medians on Windows, Ryzen AI 9 HX 370.

| Route distance | Live loose / dropped / container barrels / scene-root barrels | Dormant records | Scene process per frame / physics per tick | Scene-root barrel callbacks per tick |
| --- | --- | --- | --- | --- |
| 0 m | 12 / 12 / 12 / 12 | 0 | 0.357 / 0.540 ms | 0.033 ms |
| 600 m | 0 / 0 / 0 / 12 | 36 | 0.268 / 0.442 ms | 0.031 ms |
| 1,800 m | 0 / 0 / 0 / 12 | 36 | 0.298 / 0.273 ms | 0.033 ms |

The scene monitors include each band's workload. The last column times the 12 callbacks directly. All tracked bodies still present at each stop were asleep. See [world streaming](docs/systems/world.md) for the ownership rules.

## Godot GPU Profiler Overflows the Driver Viewport With Mirrors

- **Symptom.** In Godot 4.7.2 Forward+, the per-viewport GPU timer reported about 18 trillion ms for the root viewport when the driver's three mirrors exhausted the default 256-entry timestamp buffer.
- **Reproduction.** At `8c059349` plus the benchmark, run `godot --windowed --gpu-profile --script scripts/benchmark_night_rendering.gd` on the RTX 4060 Laptop GPU. The `seat_2` and `seat_3` trials reproduce it.
- **Tried.** An audit-only `override.cfg` with `debug/settings/profiler/max_timestamp_query_elements = 1024` yielded complete GPU frames and valid viewport timers. The benchmark discards saturated timestamp sets and overflowed viewport samples.
- **Unknown.** Whether Godot can flag the truncated viewport timer at the default limit.



## Minor Issues with Driving and Installation

- **Symptom.** Steering wheel left and right, battery slot and equipment default directions, fuel hole size, and corner flickering.
- **Reproduction.** No stable reproduction steps yet, reproduce before fixing.
- **Tried.** None.
- **Unknown.** Reasons for each.

## Indoor Supply Crates Sit Away from Walls

- **Symptom.** All 10 generated bunker supply crates in seeds 1, 42 and 44 sat 0.495–3.597 m from the nearest boundary wall, and 8 faced 90° or 180° away from it. The earlier Megashelter observation with seed 913 is unchecked.
- **Reproduction.** After Godot import, run `godot --headless --path . --script res://scripts/agent/audit_bunker_models.gd --log-file .godot/bunker-model-audit.log`. The `crate-gap` and `crate-facing` lines list each crate with its seed, room and cache ID.
- **Tried.** Measured crate visuals against boundary wall collision; the closed lid's hinge gives the rear.
- **Unknown.** Which rooms can hold wall-facing crates while keeping routes clear. Placement work is tracked in the [bunker overhaul](docs/plans/bunker-overhaul.md).

## Bunker room models interweave and appear to float in the air

- **Symptom.** The bunker model audit (16 authored v2 scenes, 123 generated rooms and one generated stairwell, seeds 1, 42 and 44) reports 178 findings besides the crates. Footprint, scaled-root and missing-material checks are clean.
  - **Support (50).** Ceiling pipes, paint flakes, loose cables and `hall_03` conduit boxes in most rooms have no measured contact chain. The `stairs` lamps hang on rods under 25 mm.
  - **Furniture clearance (11).** `medium_02` cot overlaps a wall shelf by 0.300 m; a generator, two bunk beds and two utility tables overlap piers by 0.08–0.16 m; five wall shelves sit 30–40 mm off the wall.
  - **Doorway volume (74).** Mostly floor drains, warning stripes, rubble, pipes and lamps inside the 2 m clear zone; `stairs` and the stairwell also have ramp and wall geometry there.
  - **Single models (43).** 18 prop origins sit more than 50 mm off bottom centre; most furniture and prop colliders extend past their visuals (largest gap 2.054 m on the diesel generator); the blast door has no enabled collider.
- **Reproduction.** Same command as the crate issue above; the log lists every finding with its location.
- **Tried.** Measured contact against triangle geometry, physical shape penetration, and sampled visual against collision surfaces.
- **Unknown.** Which findings are visible in play or intentional. Support is measured per mesh instance, so disconnected parts of a batched mesh can escape it. Eleven furniture assets have no placement type yet. The [bunker overhaul](docs/plans/bunker-overhaul.md) tracks fixes and gating.

## Indoor monsters start chasing without line of sight

- **Symptom.** When `Monster` is on standby, it enters pursuit if the player is within the straight-line distance of `detection_range`, and `CombatTargeting.select_target` does not check line of sight. The bunker's Raker is set to 10 m, with floor spacing of 4.5 m, theoretically detecting the player through walls or floorboards.
- **Reproduction.** Only read the process (`enemies/monster.gd`'s `_collect_player_candidates`), no reproduction in the game.
- **Tried.** None.
- **Unknown.** Whether it is common in actual gameplay. Fix is listed in [Bunker Rebuild](docs/plans/bunker-overhaul.md) Item 4.

## Existing POI's appearance and collision do not match

- **Symptom.** The awnings at both ends of the Northline gas station and the oil machine parts have no collision. Orbit's roof ridge, eaves trim, and indoor objects have no collision, and there is one place with collision but no visible object (`Collision/VisualsSolids` around 14.4, 1.3, -17.1), possibly an invisible wall.
- **Reproduction.** Collision detection of `scripts/agent/review-scene.ps1`; Orbit uses `-Call configure,42,true`.
- **Tried.** None.
- **Unknown.** First handle positions the player can reach, the rest will be checked when [Switching to Building Kit](docs/plans/README.md#待辦).
