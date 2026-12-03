# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message.

## Vehicle Damage Depends on Same-Step Obstacle Order

- **Symptom.** Changing the physics contact order of a yielding tree and a yielding fence post changes total RV damage, even when the final speed matches.
- **Reproduction.** On `95ad2b70`, drive an RV into a tree and destructible fence post on the same physics step. Compare the `new_trunks` damage loop in `rv/impact.gd` with the contacts in reverse order. The loop uses the remaining speed for each obstacle's damage.
- **Tried.** Traced both orders through the impact calculation. A proposed rule is to apportion the measured step loss by each obstacle's nominal loss at incoming speed before calculating individual damage.
- **Unknown.** Which damage distribution should be the gameplay rule.

## Headless Chunk Mesh Errors Can Fail Passing Tests

- **Symptom.** The runner fails a test that reaches its `PASS:` marker when Godot's dummy renderer logs `Parameter "m" is null` and `unimplemented base type encountered in renderer scene cull`. The stack runs through chunk generation, starting at `POIConfig.instantiate_site()` or at a road-detail `PropMesh`.
- **Reproduction.** The runner flagged the seed-42 main-world journey during a full headless run of the SlenderSpeaker extraction based on `ee78bb0c`. To retry that scene, use `uv run scripts/test.py --test-filter test_orientation_departure.gd --skip-import` after import with Godot 4.7.2.
- **Tried.** The filtered retry passed. A headless `test_promo_world` run at `d52d4fcc` logged the same errors at the same POI instantiation call. On macOS at `e2822330` (now `b806ad72`), a filtered `test_promo_trailer.gd --skip-import` run passed every assertion and exited 0 but was failed by the same two errors, this time without a POI in the stack: `PropMesh.commit()` (`world/scatter/prop_mesh.gd:188`, `surface_set_material`) from `RoadDetails._build_shoulders()` (`world/terrain/road_details.gd:141`) during `ChunkGenerator.generate()`. The full suite on the same commit passed just before it.
- **Unknown.** What triggers the renderer errors and which scene resource is involved.

## Streaming Benchmark Leaks Objects at Shutdown

- **Symptom.** The headless streaming benchmark exits successfully but reports 10 leaked ObjectDB instances.
- **Reproduction.** On Windows with Godot 4.7.2, run `uv run scripts/agent/launch-godot.py -- --headless --script res://scripts/benchmark_streaming.gd -- --fingerprint --profile-streaming` with the seed-42 benchmark from the performance experiment. The warning appeared with the benchmark harness on `36a53ef1` before any generation changes and again after them.
- **Tried.** Waited for both navigation layers and freed each chunk and its host before exit. A verbose run with a log file still reproduced the warning. At `95dc2775`, the seed-42 bands 0 and 3 fixture with dynamic spawns disabled also reproduced it with the `LocalLights` autoload enabled and disabled, inside and outside the sandbox. Both bands published navigation and the process exited with code 0.
- **Unknown.** Which objects are retained at shutdown and whether ordinary gameplay exits retain the same objects.

## macOS Compatibility Renderer Logs Texture Leaks at Exit

- **Symptom.** Godot 4.7.2 logs four `Texture with GL ID ... leaked 349524 bytes` errors at shutdown after a native seed-42 caption capture. Both screenshots finish and the process exits with code 0.
- **Reproduction.** Launch the seed-42 main world on macOS with `--rendering-method gl_compatibility --audio-driver Dummy`. The audit probe placed a production service entrance, captured the carried radio caption outdoors and in the bunker, then freed the world. The local probe and logs are under `.godot/audit-e/`.
- **Tried.** Waiting for navigation, retiring the interior viewport, and freeing the world before quitting still produced the errors. The same capture and cleanup with the default Metal Forward+ renderer exited cleanly.
- **Unknown.** Which textures remain allocated and whether a regular game exit on Compatibility reproduces the errors.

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

## Broadcast Captions Overlap the Hotbar

- **Symptom.** With captions on, the dispatch caption panel overlaps the hotbar, both outdoors and inside a bunker.
- **Reproduction.** Seen by the audit E Codex run in native seed-42 macOS captures at `8e40fe69` while carrying the shortwave radio with captions enabled. The probe was not kept.
- **Tried.** Untried. The audit E fix only moved the caption layer above the POI interior view.
- **Unknown.** Whether the overlap depends on window size or UI scale.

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


## World Generation Audit Decisions

- **Symptom and reproduction.** Section A of [issue #87](https://github.com/Kelsier64/ApocalypseRV/issues/87) identifies the following cases in v20. The observations were checked against main at `95ad2b70`.

| Finding | Reproduction and symptom |
| --- | --- |
| A-05 | Save before band -1 first loads, then F9 with a player, RV, or item on a pristine wreck footprint. Checkpoint exclusion boxes can move the first generated wrecks. |
| A-09 | Inspect a dry carriageway and a band seam on a viaduct in `test_streaming_generation.gd`, seed 42. Dry navigation uses the ground under the asphalt. Shoulder rendering and the seam's simplified barriers differ from physical collision. |
| A-10 | In the same seed-42 test, compare analytical tree root heights with the terrain triangles, and foliage mesh trunks with their straight 0.7 m collision. |
| A-11 | Inspect a pond jetty in `test_world_contracts.gd`, seed 42. The continuous collider bridges missing boards, and the projected water obstruction reaches above the deck. |
| A-12 | Run the narrow corridor case in `test_streaming_generation.gd`. At 100 m half-width the routed road leaves the terrain, and site placement does not consistently validate full footprints against the profile. |
| A-13 | Sample stops 1, 4 and 7 with `stop_spacing=1` and `stop_jitter=0` on the straight opening section. Major walk-in footprints can overlap. |
| A-14 | Sample `RoadDetails.markers` at band boundaries where the road bends. Ownership uses the final world Z, but the search only considers the nominal station's band, so a station can be omitted. |
| A-19 | Add a solid placement to an earlier scatter layer. A later layer rejects blocked candidates before drawing their poses and variants, which shifts its subsequent samples. |
| A-20 | Submit an F6 capture with 20,001 distinct valid tree IDs. The destruction ledger rejects the whole checkpoint. |

- **Tried.** Traced these paths and added a regression that detects the existing narrow-profile overflow. No replacement geometry, placement algorithm, or save schema was trialled for the open cases.
- **Unknown.** Which geometry and placement changes should ship with a generation migration, how to resolve F9 actor overlaps without moving the seeded wrecks, and how long-distance destruction should be retained.

The same audit also noted that F6 can spend a giant encounter before a later capture rejection, and that the [outdoor horror playground](tests/playgrounds/outdoor_horror_playground.gd) edits the cached stop dictionary when switching exteriors. Both were confirmed by source inspection. Runtime frequency and gameplay effects remain unmeasured.
