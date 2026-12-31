# Opening

Every production unit wakes on the RV print bed down the road from an online relay. The RV currently works and has fuel. See [the design](../../GDD.md#section-2) and [remaining work](../plans/opening.md).

## Features

- The [title screen](title.md), a new unit after a loss and a direct launch of [main_world](../../world/main_world.tscn) use the same opening. The station's red tower lights guide the walk through fog.
- A first delivery takes one item. The supervisor lists a second station that needs power first. The player can tune its carrier and log a bearing from the parked RV.
- The Field Terminal shows live vitals. Hold it and press RMB to search the manual. All pages are available immediately. The mounted and portable Training Terminal readers use the same [manual](../../equipment/training_manual.gd).

## Rules and values

[RelayOpening](../../world/terrain/relay_opening.gd) searches successive square rings of regions around the origin. For each relay in key order it tries other stations nearest the parking spot first. It accepts the first pair that passes the following checks.

- The opening has a separate road end within `leave_radius` of the building. [Relay grounds](world.md#relay-surroundings) reserve the turning circle, the walking approach, gaps through obstacles and the entrance court. The walk varies by seed.
- The second relay has a reciprocal route of at most `MAX_BORDERS` region crossings. Both station roads run to their local outposts. An arm joins its local road network and needs a matching arm across the border.
- [SignalSurvey](../../core/signal_survey.gd) must lock the abandoned beacon at the panel's default gain and sector width, on the nearest bearing step. Matching carriers are sampled with their actual initial ranges.
- The first demand excludes power items, gasoline and engine repair kits. The second station is abandoned and listed truthfully. See [dispatch](dispatch.md) for distance bands, coverage and quota rules.

## Implementation contracts

- `WorldField.opening` resolves the pair lazily. Workers share cached region keys and build their own site plans. `opening.plan.parking` is the RV centre. The RV faces back along the approach. `opening.id` and `opening.second_id` are stable site IDs. `RelayDirectory.opening_point` uses the building for dispatch, bulletin searches and giant protection.
- [MainWorld](../../world/main_world.gd) places a fresh vehicle before streaming. The title waits for the wheels to settle. Direct launches wake at world readiness. Both call `BodyRecovery.wake_on_bed`, also used by the [fixed demo](../../tests/playgrounds/dispatch_demo_world.gd) with its own [profile](../../tests/playgrounds/support/dispatch_demo_profile.gd).
- [StartRun](../../world/starting_shelter/start_run.gd) holds time, weather and outdoor encounters in `preparing`. The opening ground floor has no enemy spawns during preparation. The bunker uses its own instance ID and normal content rules. The first successful engine start emits `phase_changed("started")` once. Stopping the engine leaves the phase unchanged. The quota waits for `leave_radius` independently.
- [F6/F9](saves.md) restores the phase and vehicle without waking a new body or emitting a start order. The `starting_shelter` profile retains the single-room garage and gate sequence for selected test worlds.
- [Pair tests](../../tests/test_relay_dispatch.gd) cover seeded selection, reception, roads, parking and demand. [Checkpoint tests](../../tests/test_open_checkpoint.gd) exercise the wake, ground floor, ignition and both saved phases.

## Stage 2

The next change will disable the battery, engine and tank, stock the ground floor with repair supplies and fuel, and place the previous driver's body, crater and dud. Use `RelayDispatch.opening_item()` for the carried supply. Add the worked radar example, the manual aboard the RV, the welcome recording and supervisor orders. Use the phase signal for the order naming the second station and remove the previous-unit reminder then.
