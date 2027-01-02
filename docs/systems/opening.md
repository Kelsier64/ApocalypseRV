# Opening

Every production unit wakes on the RV print bed down the road from an online relay. The player follows its red lights, finds the previous driver and brings parts back to the stranded RV. See [the design](../../GDD.md#section-2).

## Features

- The [title screen](title.md), a new unit after a loss and a direct launch of [main_world](../../world/main_world.tscn) use the same opening. The station's red tower lights guide the walk through fog.
- A first delivery takes one item. The supervisor lists a second station that needs power first. The player can tune its carrier and log a bearing from the parked RV.
- The [Field Terminal](items.md#field-terminal) in the item box is the map back to the RV. Hold it and press RMB to search the manual. All pages are available immediately. The mounted and portable Training Terminal readers use the same [manual](../../equipment/training_manual.gd).

## Rules and values

[RelayOpening](../../world/terrain/relay_opening.gd) searches successive square rings of regions around the origin. For each relay in key order it tries other stations nearest the parking spot first. It accepts the first pair that passes the following checks.

- The opening has a separate road end within `leave_radius` of the building. [Relay grounds](world.md#relay-surroundings) reserve the turning circle, the walking approach, gaps through obstacles and the entrance court. The walk varies by seed.
- The second relay has a reciprocal route of at most `MAX_BORDERS` region crossings. Both station roads run to their local outposts. An arm joins its local road network and needs a matching arm across the border.
- [SignalSurvey](../../core/signal_survey.gd) must lock the abandoned beacon at the panel's default gain and sector width, on the nearest bearing step. Matching carriers are sampled with their actual initial ranges.
- The first demand excludes power items, gasoline, engine repair kits and all possible box contents. Pistol Ammo and Tire Patch Kit remain. The second station is abandoned and listed truthfully. See [dispatch](dispatch.md) for distance bands, coverage and quota rules.

## Repair and departure

- [OpeningRun](../../world/relay/opening_run.gd) plays the original welcome recording and first shows `TERMINAL`, the order to take the Field Terminal. Taking it, or going `TERMINAL_RANGE` from the RV without it, changes the order to “Replacement parts at the station. Follow the red lights.” A loaded checkpoint skips the first order. The cab stays powered through the recording even if the player leaves. The old battery then loses all charge and condition. Early removal or a checkpoint yields a ruined cell. A powered cab can repeat the last line once after 45 seconds without progress on the approach.
- The tank is dry and the engine starts at zero durability. One kit restores 150 of 450. The dud side uses cosmetic panel wear. The doors, tires and hull work. Use normal [vehicle service](rv.md). If the print bed has no power and no other bed can take a body order, [death ends the run](player.md).
- The box holds the Field Terminal, a half-charged flashlight, canned food, an energy bar, a bandage, a Recovery Jack, a [Ground Anchor](rv.md#winch-recovery), an empty gasoline can and one seeded extra from Chemical Lightstick, Road Flare, Duct Tape and Painkillers. [DriverBox](../../rv/driver_box.gd) fills it. The preset RVs used by test worlds and playgrounds ([new_rv](../../rv/new_rv.tscn), [starter_rv](../../rv/starter_rv.tscn)) hold the same items, with a fixed extra.
- An empty [Charging Dock](items.md#charging-dock) hangs on the wall beside the box. It works while the recording plays, then stays dead until a charged battery is in the socket.
- [OpeningWalk](../../world/relay/opening_walk.gd) puts a tilted dud on the left of the turnaround. The entrance court holds a fresh crater, carryable player remains and one loose copy of `RelayDispatch.opening_item()`. A delivery counts before ignition. Until ignition this hatch returns service supplies with the usual refusal.
- [OpeningSupplies](../../world/instances/opening_supplies.gd) lays them out on the station's [real ground floor](poi.md#real-floors): a charged battery by the machine in the dispatch room, one kit on an open shelf in storage and full cans by the generator in services. `StationLayout` puts both rooms on the ground floor of this station, and they stay lit without lamp faults. In a block with room for only one function room, services holds the shelf as well. Nothing upstairs or underground is needed, nor are tools.
- Fuel uses the connected road length to the second station, including a turnaround allowance. Budget 25% extra time at 12 m/s, with idle plus drive burn at the standard engine multiplier. Add continuous charging above the fuel reserve only. Round up to whole cans at the chassis fill rate. Carry surplus cans for longer routes.
- After power returns, the map marks the first station as a fix left by the previous driver, and the receiver is tuned to its frequency. The record holds no track or bearings. Bearing, Sector and Gain stay manual.
- Ignition replaces the HUD order with “Station `<code>` requires power. Locate the station.” The cab says “Survey station `<code>`. Battery required.” once it has power and other speech has finished. The engine can start without a battery. The order ends once the player repairs or delivers to any station after the opening one (`RelayDispatch.reached`), so the second station can be skipped.

## Implementation contracts

- In co-op the host's `OpeningRun` sets the current feed order. `StartRun` mirrors it, the run phase and garage motion to each guest. The host tests the gate's sweep, moves the run into its next phase and decides when the exit can close.

- `WorldField.opening` resolves the pair lazily. Workers share cached region keys and build their own site plans. `opening.plan.parking` is the RV centre. The RV faces back along the approach. `opening.id` and `opening.second_id` are stable site IDs. `RelayDirectory.opening_point` uses the building for dispatch, bulletin searches and giant protection.
- [MainWorld](../../world/main_world.gd) places a fresh vehicle before streaming. The title waits for the wheels to settle. Direct launches wake at world readiness. Both call `BodyRecovery.wake_on_bed`, also used by the [fixed demo](../../tests/playgrounds/dispatch_demo_world.gd) with its own [profile](../../tests/playgrounds/support/dispatch_demo_profile.gd).
- [StartRun](../../world/starting_shelter/start_run.gd) holds time, weather and outdoor encounters in `preparing`. No enemy waits in the opening station during preparation. The bunker uses its own instance ID and normal content rules. The first successful engine start emits `phase_changed("started")` once. Stopping the engine leaves the phase unchanged. The quota waits for `leave_radius` independently.
- [F6/F9](saves.md) restores the phase and vehicle without replaying the tape. It remembers the first delivery and any pending cab order. The seed recreates the terrain marks and the survey record. The body, cargo and supplies use ordinary item persistence. The supplies lie in the streamed world and belong to the station's tile. The `starting_shelter` profile retains the single-room garage and gate sequence for selected test worlds. Several players start side by side there, and the gate waits until every living one is out.
- [Pair tests](../../tests/test_relay_dispatch.gd) cover seeded selection, reception, roads, parking, demand, clearance and the survey record. [Opening tests](../../tests/test_opening.gd) check cargo, navigable supply positions and fuel. [Checkpoint tests](../../tests/test_open_checkpoint.gd) exercise wake, blackout, delivery, repair, delayed speech, departure and both saved phases.
