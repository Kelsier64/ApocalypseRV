# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message.

## Headless POI Mesh Errors Can Fail Passing Tests

- **Symptom.** The runner fails a test that reaches its `PASS:` marker when Godot's dummy renderer logs `Parameter "m" is null` and `unimplemented base type encountered in renderer scene cull`. The stack starts at `POIConfig.instantiate_site()` during chunk generation.
- **Reproduction.** The runner flagged the seed-42 main-world journey during a full headless run of the SlenderSpeaker extraction based on `ee78bb0c`. To retry that scene, use `uv run scripts/test.py --test-filter test_orientation_departure.gd --skip-import` after import with Godot 4.7.2.
- **Tried.** The filtered retry passed. A headless `test_promo_world` run at `d52d4fcc` logged the same errors at the same POI instantiation call.
- **Unknown.** What triggers the renderer errors and which scene resource is involved.

## T1 Trailer Silent Driving Check Can Fail

- **Symptom.** `test_promo_trailer` can report less than two seconds of driving with eyes open before the dispatch ident in T1.
- **Reproduction.** The full `uv run scripts/test.py --keep-going` run on Godot 4.7.2 at `ee78bb0c` plus the UI physics fix failed with T1 variant 0 and seed 42. The same assertion failed in a full suite on the SlenderSpeaker extraction based on `ee78bb0c` and at `36a53ef1` plus the stage 5 bunker changes. The UI physics and SlenderSpeaker extraction runs shared the machine with other Godot runs. It also failed alone in the first two Windows CI runs after the Python runner landed: 46942086444 on `6fc07f31` (PR #100 head, 146 s) and 46948800699 on `3cdd8f43` (105 s). The run on `6962254d` with the PowerShell runner passed, and the same check passed in the Mac full run on the Python runner. Both runners pass Godot the same `--headless --log-file -s --fixed-fps 60` arguments.
- **Tried.** `uv run scripts/test.py --test-filter test_promo_trailer.gd --skip-import` passed with the original player and POI code and again with the UI physics fix restored. The stage 5 rerun with `--test-filter 'test_promo_trailer.gd,test_rv_audio.gd' --skip-import --keep-going` passed both checks. An isolated retry also passed on the SlenderSpeaker extraction branch.
- **Unknown.** Which sampled condition shortened the silent driving interval and whether machine load contributes.

## T6 Trailer Take Stops at Chase on macOS

- **Symptom.** `test_promo_trailer` fails T6 on the Mac: it records only `roof_open` and `chase` marks, then fails `T6 reaches 5`, `7`, `8` and `death`, plus the grab pose, third-person cut and grab-through-opening checks.
- **Reproduction.** On macOS (Apple silicon) with Godot 4.7.2 at `7188e0d4` (T6 re-staged from the settled crash), run `uv run scripts/test.py --test-filter test_promo_trailer.gd`. It failed identically at `7188e0d4` alone and merged with the Python tooling branch on 2026-12-03. The re-staged take was verified on Windows.
- **Tried.** Nothing beyond the two runs.
- **Unknown.** Whether the crash settles into a different pose on the Mac (platform float differences like those that broke the road fingerprint before it was quantized), and where the take diverges after `chase`.

## Streaming Benchmark Leaks Objects at Shutdown

- **Symptom.** The headless streaming benchmark exits successfully but reports 10 leaked ObjectDB instances.
- **Reproduction.** On Windows with Godot 4.7.2, run `uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/benchmark_streaming.gd -- --fingerprint --profile-streaming` with the seed-42 benchmark from the performance experiment. The warning appeared with the benchmark harness on `36a53ef1` before any generation changes and again after them.
- **Tried.** Waited for both navigation layers and freed each chunk and its host before exit. A verbose run with a log file still reproduced the warning. At `95dc2775`, the seed-42 bands 0 and 3 fixture with dynamic spawns disabled also reproduced it with the `LocalLights` autoload enabled and disabled, inside and outside the sandbox. Both bands published navigation and the process exited with code 0.
- **Unknown.** Which objects are retained at shutdown and whether ordinary gameplay exits retain the same objects.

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

## Mile End Furniture Has Overlapping Finish Faces

- **Symptom.** The Mile End shelf shows contrasting slivers across its end panel, and the workbench shows dark squares on the tabletop where the legs meet it.
- **Reproduction.** Render `res://world/roadside_pois/mile_end/station.tscn` with `uv run scripts/agent/review-scene.py --scene res://world/roadside_pois/mile_end/station.tscn --call 'configure,2,true' --eye '0.1,1.7,-2.2:2.8,0.95,-4.3'` for the store. Use `--call 'configure,0,true' --eye '1,1.7,-1.8:3.5,0.95,-3.3'` for the workshop. Observed on Godot 4.7.2 at `ed786036` with the audit B wall-clearance fix.
- **Tried.** Confirmed the furniture clears the side wall after the fix. The shelf boards still share an outer plane with the end panels, and the table legs share the tabletop's upper plane.
- **Unknown.** How much the artifacts flicker while moving through the shop.

## Megashelter Supply Crate Wall Placement

- **Symptom.** A supply crate was reported away from the wall in Megashelter seed 913.
- **Reproduction.** Walk the generated floor in the [Megashelter interior playground](tests/playgrounds/megashelter_interior_playground.tscn) with `--seed=913`.
- **Tried.** The bunker placement audit covers bunker caches. The Megashelter uses a separate content generator.
- **Unknown.** The placement in seed 913 still needs visual confirmation. [Bunker overhaul stage 3](docs/plans/bunker-overhaul.md#3-共用內容生成器停用補給箱與物資分布) will retire these generated caches.

## Existing POI's appearance and collision do not match

- **Symptom.** The awnings at both ends of the Northline gas station and the oil machine parts have no collision. Orbit's roof ridge, eaves trim, and indoor objects have no collision, and there is one place with collision but no visible object (`Collision/VisualsSolids` around 14.4, 1.3, -17.1), possibly an invisible wall.
- **Reproduction.** Collision detection of `uv run scripts/agent/review-scene.py`; Orbit uses `--call configure,42,true`.
- **Tried.** None.
- **Unknown.** First handle positions the player can reach, the rest will be checked when [Switching to Building Kit](docs/plans/README.md#待辦).

## Standing Campsite Tent Roof Slopes Inward

- **Symptom.** The two canvas panels meet at ground level in a V, leaving the center support post above the fabric and the outer edges raised.
- **Reproduction.** On Godot 4.7.2 at `00529cc0`, run `uv run scripts/agent/review-scene.py --scene res://world/roadside_pois/camp_0.tscn --eye '-2.7,1.65,-0.5:-5,1.05,-5' --no-probe` and open `eye_1_textured.png`. The baked scene requires no seed.
- **Tried.** Confirmed the shape in the eye-level render and checked that the [tent builder](scripts/build_minor_pois.gd#L99) applies the same panel rotations to the meshes and their collision shapes.
- **Unknown.** How the current panel collision affects movement through the tent during play.
