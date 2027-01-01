# Automated tests

Run [uv run scripts/test.py](../scripts/test.py) from the project root. By default it imports once and runs **all top-level `test_*.gd` core tests and the production main-world smoke test**. [.godot-version](../.godot-version) pins the Godot version.

```console
# Local runs and CI use the same entry point
uv run scripts/test.py
# List the test scope without starting the engine
uv run scripts/test.py --list
# Run related tests only. Comma-separated patterns are combined and deduplicated
uv run scripts/test.py --test-filter 'test_item_*.gd,test_pistol.gd'
# Run related tests and start the production main world
uv run scripts/test.py --test-filter test_item_player.gd --smoke
# Check only production world readiness, the settings menu, and player movement
uv run scripts/test.py --smoke-only
# Skip reimport if this set of changes was already imported and assets have not changed
uv run scripts/test.py --test-filter test_pistol.gd --skip-import
# Run everything, then list all failures together (used by CI)
uv run scripts/test.py --keep-going
# Test the runner itself without Godot
uv run scripts/test-runner.tests.py
```

The runner discovers Godot through [development tools](../README.md#development-tools). Pass `--godot '<Godot path>'` to use a specific executable.

## Retained coverage

| Core tests | Main purpose |
|---|---|
| [charging_dock](test_charging_dock.gd) | What the dock accepts, charging time and cost, pausing without power, lamp and HUD line, taking the item back, any rechargeable item, and dropping it when the dock goes |
| [plant_pot](test_plant_pot.gd) | Planting, growth by game time with light and water, window, lamp and rain sources, pause and recovery, harvest, carrying a planted pot, and seed loot tables |
| [item_catalog](test_item_catalog.gd) | Item names, scene whitelist, icons, recipes, food and loot consistency |
| [item_player](test_item_player.gd), [item_persistence](test_item_persistence.gd) | Production player pickup and placement, item IDs, ownership, persistence and compass LCD clearance at distant coordinates. With a renderer, `test_item_player` also checks the first frame after equipping the compass |
| [difficulty](test_difficulty.gd) | Factors per level, normal unchanged, seeded supplies and encounters, the hard supply guarantee |
| [title_screen](test_title_screen.gd) | How often and how a body comes out wrong, that it is put right, the sequence to the prompt, the failure screen for each reason, menu items typing their commands, commands, input during the sequence and every event, and when a rare event may come |
| [run_lost](test_run_lost.gd), [unit_history](test_unit_history.gd) | Which deaths lose the run (unaffordable, training, power loss, destroyed station, full queue), the cause and the missing part on the failure screen, and the history file including damaged ones |
| [body_recovery](test_body_recovery.gd) | Revival through fabrication, bodies in underground facilities, queues, insufficient materials, and cancellation when work stops |
| [fabricator_audio](test_fabricator_audio.gd) | Local axis velocity, pitch, imported loop format and silence at rest or during placement |
| [fabricator_motion](test_fabricator_motion.gd) | Disconnected cross-sections, infill directions, deterministic seeks, recipe deadlines, commanded rail velocity and return sounds |
| [relay_dispatch](test_relay_dispatch.gd) | Dispatch profile contract, seeded station demands and shares, quota countdown, warning, strike and final strike, stale reveals, repairs that extend the quota, one delivery per station, bearings, the wall stencil alphabet, and greedy delivery runs on real relay plans |
| [strike](test_strike.gd) | Overdue strike: siren, target lock and lead, cancelling, cover, silence indoors, reprint grace, direct hits on the RV and protected equipment, sleep limits, and both endings of the final strike |
| [dispatch_speaker](test_dispatch_speaker.gd) | Preinstalled speaker, crafting, relay coverage, the HUD link state, breakup and static outside it, volume and power, microphone raycast, local replies, dropping when support is lost, and the dispatch screen on both RV presets: power, list, full page, spoken list and key. Supervisor alerts and reminders, their order, timing and wording, which stations are on the air, and the giants they report |
| [rv_resource_cycle](test_rv_resource_cycle.gd), [rv_engine](test_rv_engine.gd) | Recycling, crafting, fuel, repairs, energy, engine, and onboard cheat, time, weather, and wind commands |
| [rv_structure_modules](test_rv_structure_modules.gd), [rv_braking](test_rv_braking.gd) | Body structure and support, and braking on the actual tires |
| [window_scares](test_window_scares.gd) | Night visits at the RV's windows: seeded odds, once per night, footing and reach at each pane, contact with the glass, breaking off at once, prints and rain |
| [rv_handling](test_rv_handling.gd), [rv_rollover](test_rv_rollover.gd) | Combined tire forces, slip on asphalt, tire blowouts at speed, side-slope rollovers, roof damage, and leaving the seat upside down |
| [rv_audio](test_rv_audio.gd) | Sound events, voice limits and priority, repeat selection, cooldown, POI listener and echo isolation, audio sliders, engine layers, shifts, cabin cover, rain, weather and room tone, vehicle contacts, garage gate motion, monster and player gaits, jumping, crawling, breathing and injury feedback |
| [rv_crash_injury](test_rv_crash_injury.gd), [recovery_jack](test_recovery_jack.gd) | Occupant injuries, event deduplication, fixed-seed dismemberment, upside-down snapshots, and two-stage jack recovery |
| [moving_rv_climbing](test_moving_rv_climbing.gd) | Player and Raker climbing on a moving RV |
| [bunker_raker_sight](test_bunker_raker_sight.gd) | Indoor target occlusion, last-seen search, reacquisition, chase range, outdoor distance-only detection, and routes past doorways, loose cargo, low items and benches |
| [bunker_behavior](test_bunker_behavior.gd) | Dormancy, wake sources, silent crouched footfalls, audible running, two-room patrol, apparition refuge, and the seed-42 Playground controls |
| [bunker_placement](test_bunker_placement.gd) | Furniture support, collision, declared clearances and doorway volumes in authored bunker rooms and fixed-seed production interiors, plus stair variants, their repeatability and routes, including the relay stations' ground floor |
| [bunker_hazards](test_bunker_hazards.gd) | Post-collapse routes, clearance, hazard visits, injury, warning and vent timing, water footsteps, powered revisits, flooded rooms, their parting skin, directional waves, spray landings, bubbles at fresh tears, and drowning in a pit |
| [bunker_alarm](test_bunker_alarm.gd) | Seeded sensors and boxes and their guarantees, crouching under a beam or waiting it out, tripping by the player and by monsters, the call to Rakers, unpowered floors, the switch and revisits |
| [bunker_rain](test_bunker_rain.gd) | Seeded choice of the room that leaks like rain, its repeat on revisits, covered footsteps for a Raker and the Overprint, and covered monster sounds for a listener inside |
| [bunker_power](test_bunker_power.gd) | Generator interaction, starter and motor range, floor isolation, seeded lamp failures, encounter reactions, saved power, listening worlds and playground controls |
| [bunker_facility](test_bunker_facility.gd) | Seeded facility placement, lamp tones, overhead dressing and faulty lights on reentry, ceiling headroom, dark room presentation, and visible source changes for every facility cue |
| [pistol](test_pistol.gd), [raker_grab](test_raker_grab.gd), [barrel_explosion](test_barrel_explosion.gd) | Weapons, grab ownership, explosion damage, Barrel Man's countdown trigger and hidden-target pursuit, and when the Raker and Barrel Man make sounds |
| [slender_speaker_gait](test_slender_speaker_gait.gd) | Giant's planted feet hold still and stay above the ground at each speed, while accelerating and braking; footfall sounds match the heel strikes |
| [slender_speaker_replays](test_slender_speaker_replays.gd) | The giant removes exactly one shell panel from a parked and from a moving RV, by landed swings on that panel alone |
| [slender_speaker_encounter](test_slender_speaker_encounter.gd), [slender_speaker_acquisition](test_slender_speaker_acquisition.gd) | Giant encounter states including disengage cooldown, the patrol's searching head finding a survivor to its side, noticing one without breaking its stride, grabs of the production player and RV, and liveness when a patrol point is unreachable or a visible target cannot be reached, pursuit over fallen timber, running trees down while hunting, and stopping at the edge of relay coverage ([fixture](support/slender_speaker_liveness.gd)) |
| [lighthouse_giant](test_lighthouse_giant.gd) | Lighthouse giant biased sweeps, light and noise investigation, lock-on times, peripheral pursuit and escape, fatal and dodged stomps, remembered entry and driver roof priority, targeting through one opening, switching to foot pursuit, relay coverage, dawn and fog, black apparitions ignoring its beam, spawn rules. Spawning on loaded ground is in streaming_generation |
| [white_apparition](test_white_apparition.gd) | Offscreen spawn and repositioning, pursuit and lethal contact, obstacle blocking, distance-based SAN drain, disappearance through occlusion or leaving view, and when the white and black apparitions make sounds |
| [crawler_encounter](test_crawler_encounter.gd) | Reverse Crawler scheduling across three nights and midnight, shared daytime fog chance, sky brightness threshold, open and woodland crossings, retries after missed encounters, close-range pursuit, wall occlusion, and lethal contact |
| [checkpoint_failures](test_checkpoint_failures.gd), [poi_transition_persistence](test_poi_transition_persistence.gd) | Save failures and instance transition ownership. Checkpoints accept only the current world generation (`WorldProfile.CURRENT_GENERATION`), verify the opening phase, and reject earlier versions. Covers fixed-seed and area layouts for the Megashelter, routing by profile, entry and exit, seeded rerolls for timed apparitions, persistence of preplaced apparitions and remaining loose items, and full checkpoint disk round trips. Also visits a relay station: dark until a battery is locked in, then delivery by demanded item only |
| [open_roads](test_open_roads.gd) | Road profiles, smooth bends, markings at junctions, regional permissions, matched exits, forest loops, shortcuts, fading trails, detours and competing links, roadside encounters and wires, material contacts, isolated and connected stations, reverse planning and optional braking and turning measurements |
| [open_blockades](test_open_blockades.gd) | Wreck clusters over twelve seeds: gap width against the production RV, share of closed roads, the way around checked against the finished tile, excluded places, the demo route; resting, pushing in first gear, impact damage, winching a wreck, moved wrecks after a tile reload, one real gap and one bypass driven, paths around wrecks |
| [open_winch](test_open_winch.gd) | Digging into seeded mud, recovery from a gully and a grounded frame, which scenery holds the hook, bumper and tree interaction across tiles, reeling on foot, handbrake hand-over, electric pull in gear, blocked cable, power loss, fallen tree, reverse escape, free placement, rear pull and multiple winches |
| [open_offroad](test_open_offroad.gd) | Dirt ruts, matching triangle heights and seams, protected crossings, gully lines, first-gear climb, downhill engine braking, tyre slip, neutral coasting, wheel ruts, reverse recovery from deep mud, matched pit crossings, frame contact and landing damage |
| [open_crossings](test_open_crossings.gd) | Streamed bridge, box culvert, ford and dry cut, surface contact, water clearance, walking and both navigation layers in each direction, ordinary navigation joined along the tile borders of real terrain |
| [open_sites](test_open_sites.gd) | Seeded catalog coverage, oriented lot conflicts, dry grading, access and tag filters, cache eviction, blocked relay fallback, plants, paving, the seeded mix of fence, power lines and wrecks, and haze around online and abandoned relays ([support](support/relay_grounds_contracts.gd)), compass range and a loaded relay entrance |
| [relay_front](test_relay_front.gd) | The old line outside some relays: where trenches, mines, craters and tall grass may lie, repeatability, hiding from the searchlight and from a blast in a trench, walking out of it, and mines set off by a foot, an item and a tire |
| [open_world](test_open_world.gd) | Cross-region colour continuity, mesh tints, landform bookmarks, dry local relay reservations, cache eviction, river and scenery seams, reproducible breakable brush, cab sightlines, continuous spectrum tuning, lock gating, audio monitoring, the bands' [schedule and wording](support/signal_programme_contracts.gd) (gaps, no two songs in a row, guaranteed and true messages), station broadcasts past the ordinary range, one listening tablet, stopping for the supervisor, bearing recall, tablet links, heading-up terrain and marker alignment, combined map and dial controls, terrain visibility, outward scan progress, startup charges and interrupted scans, a seated RV, pursuit across a forest and distant ground precision |
| [grid_streaming](test_grid_streaming.gd) | Signed tile ownership, four sides and corners on both navigation maps, giant navigation joined along tile borders, off-screen giant pursuit, trunkless ground around the giant, retirement, dormancy and return |
| [streaming_generation](test_streaming_generation.gd) | Frame-sliced and immediate generation agree on site plans, geometry, trunk collision and navigation for both benchmark tiles and a relay, and release their fields on unload. Also covers playable scene profiles and their opening sites, rejected profiles, signed seeds, streetlight faults, and the full distant Slender Speaker spawn path |
| [world_contracts](test_world_contracts.gd) | World detail, wild sites (civilian and courtyard shelters, camps), Mile End and Orbit fuel stops, the [seeded shed, checkpoint and cargo sites](support/seeded_site_contracts.gd), the [bunker entrance](support/bunker_entrance_contracts.gd) (open approach, door in reach, no floor inside the mound), the building locator, the [building kit](support/building_kit_contracts.gd) (no floating or intersecting parts in the reference building, openings and intersections, collision consistency, door and stair traversal, and blocking at stair sides), and Megashelter exterior sampling |
| [world_terrain](test_world_terrain.gd) | Terrain and forest determinism across four seeds and eight points (reverse order included), white mist plans and clock, forest culling and detail, fog appearance, [moonlight](support/moon_contracts.gd) and its limits in fog, shade and monster exposure, natural weather RNG and save isolation, and [wind](support/wind_contracts.gd) determinism, save/load and dust ordering |
| [tall_grass](test_tall_grass.gd) | Seeded stands with lanes, ground kept clear at roads, sites, water and the opening region, hiding from the Slender Speaker crouched but not standing or running, rustling steps, RV tracks across streaming and distance bands |
| [open_biomes](test_open_biomes.gd) | Biome catalog, environment field, reproducible and bounded patch rolls, sand deadwood share, native equivalence, boundary width and continuity, ground and scatter readers, forest stands in both load orders, cross-tile children, ledger-independent indices, mesh budget per biome, trunk records, root heights (A-10), sand deadwood health, cut and collision alignment on leaning trees, planted rows, burnt stands, forest shelter, lake seams, survey water levels, both navigation layers and F9 trunk clearance |
| [open_checkpoint](test_open_checkpoint.gd) | Real main world at seed 42: arrive at a walk-in site at negative X and Z, take one loot Item, F6, F9, and check the taken Item stays gone, the rest does not restock, and the player and RV return to their places. Then knock a tree down, stream away and back, and restore the player and two vehicles (one outside the load window) on tree spots: forest trees are not saved, trees under restored bodies are cleared, shrubs and signs stay destroyed |
| [main_scene_smoke](main_scene_smoke.gd) | A unit started from the title reaches the playable main world, visibility recovery with time and weather frozen until ignition, Esc settings routing, and player movement |

world_contracts runs the world-detail checks in [support/world_detail_contracts.gd](support/world_detail_contracts.gd). It finds a nearby tile with paved roads and breakable props, checks the catalog, compares scatter plans from a fresh and a live field, checks solid scatter legality, and knocks down a prop to check the destruction ledger.

The transition test runs the Megashelter interior contracts in [support/megashelter_interior_contracts.gd](support/megashelter_interior_contracts.gd). world_contracts still checks the exterior entrance and matching collision through [support/megashelter_contracts.gd](support/megashelter_contracts.gd).

[test_relay_dispatch.gd](test_relay_dispatch.gd) checks roads, clearance and the opening survey record across 128 seeds. [test_opening.gd](test_opening.gd) checks the driver's cargo, reachability and fuel budget. [test_open_checkpoint.gd](test_open_checkpoint.gd) runs the opening through departure, including both saves, re-entry, the hatch, service actions, an unpowered ignition and skipping the second station. New top-level `test_*.gd` tests are picked up by both default runs and CI. Prefer extending existing core tests and keep shared fixtures in `support/`.

On 2026-10-19, cleanup removed 196 tests and moved 1 duplicate entry point to support, leaving 16 of the original 213 entry points. This removed disabled duplicate RV-climbing tests, early model templates, approval checks for specific visuals and rigs, tests for the old tutorial and world compatibility, and many long-running scenario variants. **This reduced coverage.** The core suite covers only part of the removed scope. Manual playgrounds remain, and legacy save compatibility code was removed. Earlier acceptance records cover what was checked at the time.

## Execution and CI

Each test runs in a separate Godot process to isolate autoloads and saves. `--fixed-fps 60` disables real-time throttling. Use `--real-time` for comparison with real-time execution. It leaves the physics Hz, solver, and time_scale as configured.

The runner checks the engine version, exit code, nonempty logs, error messages, and `PASS:`. The smoke test requires `WORLD_READY_FOR_PLAY`. The default stops at the first failure. `--keep-going` runs the full set and lists all failures, but still stops immediately if import fails or it cannot terminate a timed-out child. The default per-test timeout is 240 seconds. Change it with `--timeout-seconds` (slower CI uses 480 seconds). A timeout terminates the test and its child processes. Each run creates its own directory under `.godot/test-logs/` with `results.json`, the test selection, environment, commit and worktree details, timings, and logs.

If any filter pattern has no matches, the runner fails before launching Godot. `--smoke-only` and `--test-filter` are mutually exclusive.

[Check changes](../.github/workflows/changes.yml) runs the staged checks across the diff and exercises the Git hook in disposable repositories. Run `uv run scripts/agent/git-hooks.tests.py` locally.

[GitHub Actions](../.github/workflows/tests.yml) self-tests the runner, Codex delegation and Claude hooks in one Windows job and splits the core suite over three more. Each of those downloads the [project's Godot build](../docs/guides/engine.md), imports, and runs every third check with `--keep-going --timeout-seconds 480 --shard <n>/3`. When the parts grow past about 15 minutes, add a number to the job's `shard` list. Pushes to main, PRs, and manual dispatch trigger it. Markdown-only and docs-only changes are skipped, and a PR update cancels that PR's earlier run, while every push to main gets its own run. Each part has a 30-minute limit and uploads its own diagnostics on failure.

Use the [playground guide](../docs/guides/playgrounds.md) when GPU visuals, game feel, extreme rollovers, or monster groups require manual verification. Manual playgrounds live under `tests/playgrounds/` and are excluded from the runner.
