# Known issues

[Documentation index](docs/README.md) · [Plan index](docs/plans/README.md) · [Architecture](architecture.md)

Record open bugs, crashes, flaky tests, assets that cannot be rebuilt, and mismatches between visuals and collision here. Put unimplemented features in the [plan backlog](docs/plans/README.md#待辦) and accepted structural limits in [architecture section 6](architecture.md#section-6).

- **When to record an issue.** Add it if it is outside the current task, cannot be fixed, or has only been worked around. Record issues fixed in this task in its commit message.
- **Search first.** Add details to an existing entry if there is one.
- **Use four fields per issue.** Record the symptom, reproduction (command, scene, seed, and commit), attempts, and unknowns. State when something was untried or could not be reproduced. Avoid guessing at the cause.
- **When fixed.** Delete the section in the fixing commit and put verification results in its message.

## RV Audio Testing Occasionally Crashes at End

- **Symptom.** `test_rv_audio` and `test_rv_handling` print PASS and occasionally end with an access violation (-1073741819). CI at `80e239c` and `391d93e` also failed due to `test_rv_audio` in this way.
- **Reproduction.** Run `73b064a` 40 times each, crashing 2 times and 5 times respectively; `391d93e`'s `test_rv_handling` ran 12 times without crashing.
- **Tried.** Stopping the audio source pool, clearing streams, retaining scripts, changing `SoundLoop` to composition, and removing distance preset resources all failed to resolve the crash consistently.
- **Unknown.** Cause. Decide whether to continue investigating (change Godot version or get native backtrace) or let the test runner handle the crash after PASS.

## Promo previews report leaked resources on exit

- **Symptom.** A promo preview can finish with exit code 0 and report leaked Canvas, texture and font RIDs and ObjectDB instances during teardown.
- **Reproduction.** At `2d2e71d5`, run `godot --headless --fixed-fps 60 --path . res://tests/playgrounds/promo/promo_world.tscn -- --shot=W1 --variant=4 --preview` (seed 42). The preview finishes and prints the leak diagnostics after the completion line.
- **Tried.** Compared the upstream W1 preview with O6. Both produced the diagnostics in headless mode. O6 also produced them after Movie Maker wrote its AVI and take markers successfully.
- **Unknown.** Which nodes retain the references during shutdown.

## Player Stops Physics When Opening UI

- **Symptom.** [player.gd](player/player.gd)'s `_physics_process` returns directly at `in_ui_mode`, skipping gravity, collision, and RVSupport following. Opening a tablet or tool box may result in floating or stopping at the RV's original position during sliding.
- **Reproduction.** Only static verification has been done, not reproduced in the game. The expected method is to open a tablet while inside a moving or sloped RV.
- **Tried.** None.
- **Unknown.** The method to fix it should separate operation locking and passive physics: block movement, jumping, climbing, and shortcuts when UI is open, but retain gravity, collision, and support following, and keep existing modes for seating, death, being grabbed, and transitions unchanged.

## Normal Dynamic Objects Are Not Removed at a Distance

- **Symptom.** The architecture review pointed out that normal dynamic objects are not removed when they are far from the player.
- **Reproduction.** None. No re-verification after the review, confirm the current state before taking action.
- **Tried.** None.
- **Unknown.** Whether it still exists and its impact on long-term play.

## Minor Issues with Driving and Installation

- **Symptom.** Steering wheel left and right, battery slot and equipment default directions, fuel hole size, and corner flickering.
- **Reproduction.** No stable reproduction steps yet, reproduce before fixing.
- **Tried.** None.
- **Unknown.** Reasons for each.

## Indoor Supply Crates Sit Away from Walls

- **Symptom.** Bunker and Megashelter supply crates face the same world direction and can sit away from walls.
- **Reproduction.** Build a bunker with seed 42 or a Megashelter with seed 913 through `PoiInterior.build`. Inspect crate positions and rotations under the navigation node.
- **Tried.** Loot expansion updated loose-item placement to use each item's collision bounds. Crates still use floor points.
- **Unknown.** Which rooms can support wall-facing crates without narrowing the path. Placement work is tracked in the [bunker overhaul](docs/plans/bunker-overhaul.md).

## Monster Encounters in Bunkers Are Silently Discarded

- **Symptom.** A successful encounter roll is discarded if its room has no valid position. It never tries a different room. Across seeds 1–40, 103 encounter opportunities yielded only 12 monsters (about 12% versus the intended 30%). There were no monsters in 31 bunkers.
- **Reproduction.** At `8cefc194`, generate bunkers with `PoiInterior.build` for seeds 1–40 and count `Monster` nodes under `entities`.
- **Tried.** Measured only. The code suggests that doorway clearance in `BunkerContent._position` and the supply crates and loose items already in the room use up the reserved area. This was not verified step by step.
- **Unknown.** How much positions are blocked by each clear condition. Fix is listed in [Bunker Rebuild](docs/plans/bunker-overhaul.md) Item 3.

## Bunker room models interweave and appear to float in the air

- **Symptom.**
  - `medium_02`'s `medical_cot_graybox_0` overlaps with `wall_shelf_2` by 0.3 m.
  - The lower part of the staircase room `stairs` has a light at 2.8 m above the ground, hanging from a ceiling 7.5 m high with two poles of 18 mm diameter and about 4.5 m long, looking floating in the game, and players have seen it in the game.
  - The ceiling pipelines in 11 types of rooms other than the hall and main room are approximately 0.3 m below the ceiling, without hangers, and end at 0.3 m away from the walls; `hall_03`'s two `ConduitBox` are suspended at 1.8 m high, not touching anything. These two items have not been confirmed in the game view.
- **Reproduction.** In `8cefc194` using a no-view script to instantiate `world/poi_kit/rooms/bunker/v2/` scene, compare furniture frame overlaps and the height of the lighting and pipeline grid.
- **Tried.** Only measurement.
- **Unknown.** Whether frame overlap equals collision overlap. The lighting generated by the maintenance staircase is not checked by the program. Fix is listed in [Bunker Rebuild](docs/plans/bunker-overhaul.md) Items 1, 2.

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
