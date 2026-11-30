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

- **Symptoms.** All 10 generated bunker supply crates sat 0.495–3.597 m from the nearest boundary wall. Eight faced 90° or 180° away from that wall's inward normal. The earlier Megashelter observation with seed 913 remains open.

| Seed | Room | Template | Band | Wall gap | Angle from inward |
| --- | --- | --- | --- | --- | --- |
| 1 | `r007` | `large_02` | 0 | 1.995 m | 90.0° |
| 1 | `r020` | `large_02` | 2 | 2.112 m | Within 15° |
| 1 | `r040` | `hall_01` | 1 | 3.597 m | 180.0° |
| 42 | `r009` | `large_02` | 0 | 2.595 m | 90.0° |
| 42 | `r027` | `small_03` | 1 | 1.095 m | 90.0° |
| 42 | `r028` | `large_01` | 2 | 1.095 m | 90.0° |
| 42 | `r029` | `small_03` | 0 | 1.095 m | 90.0° |
| 44 | `r014` | `hall_02` | 0 | 1.212 m | Within 15° |
| 44 | `r017` | `medium_02` | 2 | 0.495 m | 90.0° |
| 44 | `r022` | `medium_02` | 1 | 0.597 m | 180.0° |

- **Reproduction.** From the project root after Godot import, run the following command.

  ```powershell
  godot --headless --path . --script res://scripts/agent/audit_bunker_models.gd --log-file .godot/bunker-model-audit.log
  ```

  The report's `crate-gap` and `crate-facing` lines give the cache IDs.
- **Tried.** Measured generated crate visuals against boundary wall collision and used the closed lid's hinge to identify the rear.
- **Unknown.** Which rooms can support wall-facing crates while keeping their routes clear. Placement work is tracked in the [bunker overhaul](docs/plans/bunker-overhaul.md).

## Bunker room models interweave and appear to float in the air

- **Symptoms.** The report found 178 distinct model and room findings across all 16 authored v2 scenes, 123 generated bunker rooms, and the generated maintenance stairwell from seed 44. Crate placement measurements are in the [supply crate issue](#indoor-supply-crates-sit-away-from-walls). There were zero footprint, scaled-root, or missing-material findings.
- **Reproduction.** From the project root after Godot import, run the following command.

  ```powershell
  godot --headless --path . --script res://scripts/agent/audit_bunker_models.gd --log-file .godot/bunker-model-audit.log
  ```

  The report lists each finding with its authored or generated locations.
- **Tried.** Measured contact against triangle geometry, checked physical shape penetration, and compared sampled visual and collision surfaces in Godot. Used seeds 1, 42, and 44.
- **Unknown.** Support visibility in gameplay and whether the reported silhouette and clearance differences are intentional. Support is measured per mesh instance, so disconnected geometry inside a batched mesh may escape detection. Placement intent is unclassified for `barrel`, `bunk_bed_graybox`, `cargo_crate`, `command_console_graybox`, `diesel_generator_graybox`, `filtration_pump_graybox`, `locker_graybox`, `medical_cot_graybox`, `ration_stack`, `switchgear_graybox`, `utility_table`. The [bunker overhaul](docs/plans/bunker-overhaul.md) tracks fixes and gating.

### Support

The report recorded 50 distinct mesh findings beyond the contact or support-width tolerances. Paths in the room rows are relative to `Visuals/` unless they begin with a generated supply ID.

- `corridor_01` — `PaintFlake`, `Pipe23`, `Pipe24` lacked a measured contact chain.
- `corridor_02` — `LooseCable`, `PaintFlake`, `Pipe29`, `Pipe30` lacked a measured contact chain.
- `entry` — `PaintFlake`, `Pipe33`, `Pipe34` lacked a measured contact chain.
- `hall_02` — `LooseCable`, `PaintCurl`, `PaintFlake` lacked a measured contact chain.
- `hall_03` — `ConduitBox11`, `ConduitBox9` lacked a measured contact chain.
- `large_01` — `bunker:seed:42:band:2:r028:supply:2/Body`, `bunker:seed:42:band:2:r028:supply:2/Grip`, `bunker:seed:42:band:2:r028:supply:2/Lens` lacked a measured contact chain.
- `large_02` — `LooseCable`, `PaintCurl`, `PaintFlake` lacked a measured contact chain.
- `medium_01` — `PaintFlake`, `Pipe39`, `Pipe40` lacked a measured contact chain.
- `medium_02` — `PaintFlake`, `Pipe29`, `Pipe30` lacked a measured contact chain. `bunker:seed:1:band:1:r024:supply:0/Eyelet` relied on supports under 25 mm.
- `passage_01` — `PaintFlake`, `Pipe23`, `Pipe24` lacked a measured contact chain.
- `passage_02` — `LooseCable`, `PaintFlake`, `Pipe23`, `Pipe24` lacked a measured contact chain.
- `small_01` — `PaintFlake`, `Pipe39`, `Pipe40` lacked a measured contact chain.
- `small_02` — `PaintFlake`, `Pipe29`, `Pipe30` lacked a measured contact chain.
- `small_03` — `Pipe31`, `Pipe32` lacked a measured contact chain.
- `stairs` — `LampHousing69`, `LampHousing71`, `LampTube70`, `LampTube72` relied on supports under 25 mm. `PaintFlake`, `Pipe67`, `Pipe68` lacked a measured contact chain.

### Furniture clearance

- In `medium_02`, `Furnishings/medical_cot_graybox_0` overlaps `Furnishings/wall_shelf_2` by 0.300 m in collision.
- In `hall_02`, `Furnishings/diesel_generator_graybox_0` overlaps `Collision/Pier29/Shape` by 0.080 m in collision.
- In `hall_03`, `Furnishings/bunk_bed_graybox_0` overlaps `Collision/Pier31/Shape` by 0.110 m in collision.
- In `hall_03`, `Furnishings/bunk_bed_graybox_1` overlaps `Collision/Pier32/Shape` by 0.110 m in collision.
- In `large_02`, `Furnishings/utility_table_0` overlaps `Collision/Pier29/Shape` by 0.160 m in collision.
- In `large_02`, `Furnishings/utility_table_1` overlaps `Collision/Pier30/Shape` by 0.160 m in collision.
- Five wall shelves missed the 25 mm contact tolerance. `hall_01/wall_shelf_3` (0.040 m), `large_01/wall_shelf_0` (0.030 m), `large_01/wall_shelf_1` (0.030 m), `medium_02/wall_shelf_2` (0.030 m), `small_03/wall_shelf_0` (0.030 m).

### Doorway volume

The 74 entries below include visual and collision geometry inside the measured opening width and height for 2 m into the room. The scan includes floor finishes and closed exit geometry that intersect that volume.

- `corridor_01`. `north` includes `FloorDrain2`, `LampHousing25`, `LampTube26`, `NorthSeep6`, `Pipe23`, `Pipe24`, `ServiceTray0`. `south` includes `LampHousing27`, `LampTube28`, `Pipe23`, `Pipe24`, `ServiceTray0`, `WarningStripe8`.
- `corridor_02`. `north` includes `FloorDrain2`, `LampHousing31`, `LampTube32`, `NorthSeep6`, `Pipe29`, `Pipe30`, `ServiceTray0`, `WetFloor9`. `west` includes `FloorDrain2`, `LampHousing31`, `LampTube32`, `Pipe29`, `Pipe30`, `ServiceTray0`. `east` includes `LampHousing33`, `LampTube34`.
- `entry`. `Exit` includes `CheckpointStripe9`, `ExitLeaf37/Visuals/Model/Asset`.
- `hall_02`. `north` includes `FloorDrain2`. `south` includes `WarningStripe8`.
- `hall_03`. `west_back` includes `ConduitBox11`. `west` includes `ConduitBox9`, `FloorDrain2`.
- `large_02`. `north` includes `FloorDrain2`, `RubbleChunkA`, `RubbleChunkB`. `south` includes `WarningStripe8`.
- `medium_02`. `north` includes `FloorDrain2`. `south` includes `RubbleChunkB`, `WarningStripe8`.
- `passage_01`. `north` includes `FloorDrain2`, `NorthSeep6`, `Pipe23`, `Pipe24`, `ServiceTray0`. `south` includes `Pipe23`, `Pipe24`, `ServiceTray0`, `WarningStripe8`.
- `passage_02`. `north` includes `FloorDrain2`, `NorthSeep6`, `Pipe23`, `Pipe24`, `ServiceTray0`, `WetFloor9`. `east` includes `LampHousing25`, `LampTube26`.
- `small_02`. `north` includes `FloorDrain2`. `south` includes `RubbleChunkB`, `WarningStripe8`.
- `small_03`. `west` includes `FloorDrain2`.
- `stairs`. `lower` includes `Collision/Ramp/Shape`, `LampHousing71`, `LampTube72`, `Tread25`, `Tread26`. `upper` includes `LampHousing69`, `LampTube70`.
- `stairwell`. `Link_bunker_dark_column_hall` includes `Collision/CollisionShape3D#14`, `SteelServices`, `WallStructure`.

Doorway paths without a leading layer are relative to `Visuals/`.

### Single-model origin and collision

The scan found 18 bottom-centre offsets greater than 50 mm and 25 collision findings. The ray counts below cover rays that hit a visual or collider in a 7×7 grid from each of six directions.

| Model scene under `res://` | Bottom-centre offset (m) | Rays hit | Visual only | Collision only | Maximum paired gap (m) |
| --- | --- | ---: | ---: | ---: | ---: |
| `props/battery.tscn` | (0.0, -0.15, 0.0) | 150 | 0 | 18 | 0.172 |
| `props/battery_large.tscn` | (0.0, -0.15, 0.0) | 150 | 0 | 18 | 0.172 |
| `props/electronic_compass.tscn` | (0.0, -0.116, 0.002) | — | — | — | — |
| `props/field_terminal.tscn` | (0.0, -0.137, -0.003) | 78 | 0 | 36 | 0.236 |
| `props/flashlight.tscn` | (0.0, -0.135, 0.0) | 70 | 0 | 44 | 0.256 |
| `props/food/canned_food.tscn` | (0.0, -0.06, 0.0) | — | — | — | — |
| `props/gas_can.tscn` | (0.002, -0.452, -0.005) | 150 | 0 | 0 | 0.123 |
| `props/oil_barrel.tscn` | (0.0, -0.5, 0.0) | — | — | — | — |
| `props/scavenge_loot/broken_pipe_elbow.tscn` | (0.0, -0.162, 0.0) | 150 | 0 | 48 | 0.370 |
| `props/scavenge_loot/broken_shortwave_radio.tscn` | (0.0, -0.137, 0.0) | 110 | 0 | 4 | 0.064 |
| `props/scavenge_loot/empty_ammo_crate.tscn` | (0.0, -0.117, -0.001) | 78 | 0 | 10 | 0.216 |
| `props/scavenge_loot/field_telephone.tscn` | (0.0, -0.092, 0.0) | 78 | 0 | 6 | 0.220 |
| `props/scavenge_loot/medical_tin.tscn` | (0.0, -0.148, 0.0) | 110 | 0 | 12 | 0.135 |
| `props/scavenge_loot/military_radio_pack.tscn` | (0.0, -0.184, 0.0) | 110 | 0 | 44 | 0.162 |
| `props/scavenge_loot/pharmacy_bottles.tscn` | (0.0, -0.067, 0.0) | 54 | 0 | 6 | 0.123 |
| `props/scavenge_loot/salvaged_motor.tscn` | (0.0, -0.21, 0.0) | 150 | 0 | 36 | 0.381 |
| `props/scrap.tscn` | (0.0, -0.15, 0.0) | 150 | 0 | 106 | 0.260 |
| `world/poi_kit/furniture/bunker/blast_door_graybox.tscn` | (0.0, 0.0, -0.083) | — | — | — | No enabled collider |
| `world/poi_kit/furniture/bunker/bunk_bed_graybox.tscn` | — | 238 | 0 | 84 | 0.833 |
| `world/poi_kit/furniture/bunker/command_console_graybox.tscn` | — | 238 | 0 | 58 | 0.495 |
| `world/poi_kit/furniture/bunker/diesel_generator_graybox.tscn` | — | 294 | 0 | 96 | 2.054 |
| `world/poi_kit/furniture/bunker/filtration_pump_graybox.tscn` | — | 238 | 0 | 78 | 1.240 |
| `world/poi_kit/furniture/bunker/locker_graybox.tscn` | — | 190 | 0 | 0 | 0.133 |
| `world/poi_kit/furniture/bunker/medical_cot_graybox.tscn` | — | 190 | 0 | 80 | 0.907 |
| `world/poi_kit/furniture/bunker/ration_stack.tscn` | — | 150 | 0 | 38 | 0.010 |
| `world/poi_kit/furniture/bunker/switchgear_graybox.tscn` | — | 238 | 0 | 48 | 0.214 |
| `world/poi_kit/furniture/bunker/utility_table.tscn` | — | 190 | 0 | 90 | 0.786 |
| `world/poi_kit/furniture/bunker/wall_shelf.tscn` | — | 190 | 0 | 122 | 0.537 |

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
