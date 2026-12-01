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

## Headless POI Mesh Errors Can Fail Passing Tests

- **Symptom.** The runner fails a test that reaches its `PASS:` marker when Godot's dummy renderer logs `Parameter "m" is null` and `unimplemented base type encountered in renderer scene cull`. The stack starts at `POIConfig.instantiate_site()` during chunk generation.
- **Reproduction.** The runner flagged the seed-42 main-world journey during a full headless run of the SlenderSpeaker extraction based on `ee78bb0c`. To retry that scene, use `scripts/test.ps1 -TestFilter test_orientation_departure.gd -SkipImport` after import with Godot 4.7.2.
- **Tried.** The filtered retry passed. A headless `test_promo_world` run at `d52d4fcc` logged the same errors at the same POI instantiation call.
- **Unknown.** What triggers the renderer errors and which scene resource is involved.

## T1 Trailer Silent Driving Check Can Fail

- **Symptom.** `test_promo_trailer` can report less than two seconds of driving with eyes open before the dispatch ident in T1.
- **Reproduction.** Full `scripts/test.ps1 -KeepGoing` runs on Godot 4.7.2 based on `ee78bb0c` failed with T1 variant 0 and seed 42, in both the UI physics and the SlenderSpeaker extraction worktrees. Both runs shared the machine with other parallel Godot runs.
- **Tried.** `scripts/test.ps1 -TestFilter test_promo_trailer.gd -SkipImport` passed at `ee78bb0c`, with the UI physics fix, and on the extraction branch.
- **Unknown.** Which sampled condition shortened the silent driving interval in the full run, and whether machine load is the cause.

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

## Megashelter Supply Crate Wall Placement

- **Symptom.** A supply crate was reported away from the wall in Megashelter seed 913.
- **Reproduction.** Walk the generated floor in the [Megashelter interior playground](tests/playgrounds/megashelter_interior_playground.tscn) with `--seed=913`.
- **Tried.** The bunker placement audit covers bunker caches. The Megashelter uses a separate content generator.
- **Unknown.** The placement in seed 913 still needs visual confirmation. [Bunker overhaul stage 3](docs/plans/bunker-overhaul.md#3-共用內容生成器停用補給箱與物資分布) will retire these generated caches.

## Existing POI's appearance and collision do not match

- **Symptom.** The awnings at both ends of the Northline gas station and the oil machine parts have no collision. Orbit's roof ridge, eaves trim, and indoor objects have no collision, and there is one place with collision but no visible object (`Collision/VisualsSolids` around 14.4, 1.3, -17.1), possibly an invisible wall.
- **Reproduction.** Collision detection of `scripts/agent/review-scene.ps1`; Orbit uses `-Call configure,42,true`.
- **Tried.** None.
- **Unknown.** First handle positions the player can reach, the rest will be checked when [Switching to Building Kit](docs/plans/README.md#待辦).
