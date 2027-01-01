# Play and playground guide

See the [system docs](../README.md#systems) for features and integration status and the [README](../../README.md) for production controls. This guide lists all entry points first, followed by detailed controls for each playground.

## Playground controls in the Esc menu

Newer playgrounds start in the state under review and use production controls. Use the mouse on the **Playground** tab in the Esc menu to select or restart a scenario, play or trigger an event, tune values, or inspect live readings. The tab explains its controls. This guide lists the scenes, purposes, and scenarios. See the playground authoring skill for [Claude](../../.claude/skills/apocalypse-rv-playgrounds/SKILL.md) or [Codex](../../.codex/skills/apocalypse-rv-playgrounds/SKILL.md).

Playgrounds using the new controls include [rv_audio_playground](../../tests/playgrounds/rv_audio_playground.tscn), [monster_audio_playground](../../tests/playgrounds/monster_audio_playground.tscn), [footstep_playground](../../tests/playgrounds/footstep_playground.tscn), [ambience_playground](../../tests/playgrounds/ambience_playground.tscn), [weather_playground](../../tests/playgrounds/weather_playground.tscn), [dispatch_speaker_playground](../../tests/playgrounds/dispatch_speaker_playground.tscn) (reception, HUD link state, reminders and alerts, microphone replies, and captions), and [terrain_playground](../../tests/playgrounds/terrain_playground.tscn) (six landforms, river crossings, and road cuttings). Older playgrounds use F-key shortcuts that differ from the main world. Convert them as needed.

## Launch and capture

Use [the gallery tool](../reference/gallery/README.md#refresh) for reference captures so it supplies the `--gallery-shot` and `--gallery-output` arguments.

Launch the scene directly from the project root, outside the editor, and write the log under `.godot/`. See the [complete scene catalog](#complete-scene-catalog-2026-11-02) for the command format. Check the scene script's `_unhandled_input` before trying an unfamiliar key. After exiting, check the log for `ERROR` and `SCRIPT ERROR`.

Before a run, the launcher compares the checkout with Godot's import cache. When a pull or edit brought classes or assets that are not imported yet, it imports them first, which takes about ten seconds, or a minute in a new checkout. The import log is `.godot/launcher-import.log`. A change to import settings alone is not detected; run the launcher with `-- --headless --import` after one.

Use `--background` before the launcher's first `--` in a command for the user to play from. Agents give the user this command and do not run it themselves. The launcher prints the Godot PID and returns when the process starts. Confirm the scenario in its log and close the game window before reusing the same log path.

For a fixed state such as a model, dashboard, lighting, or vehicle condition, use the scene's `--capture` argument and inspect the resulting PNGs. The scene writes them to `.godot/<name>-captures/`, prints each `CAPTURE:` path in the log, and exits.

- Omit `--headless`. Without a renderer, the output is blank.
- On Windows, the launcher runs `--capture` and `--write-movie` on an invisible desktop, and stopping the launcher stops Godot. Runs started by Claude Code (the `CLAUDECODE` environment variable) are hidden too, except `--editor`. Hidden runs make no sound; pass `--audio-driver` to the engine to hear one. Add `--hidden` before the first `--` for other unattended runs that need a renderer. Use `--background` to watch a run on screen.
- To add capture mode, follow [rv_design_workshop.gd](../../tests/playgrounds/rv_design_workshop.gd). Set a fixed vehicle state, use the production camera plus a close-up, and wait for two `frame_post_draw` events before each shot.
- Reposition cameras not parented to the moving vehicle every frame. Spectator cameras should use the gameplay camera's `cull_mask` to keep the player's head out of the shot.
- Outdoors, the default 3D resolution is about 540 lines (`render_mode` in `core/game_settings.gd`). Judge readability at that resolution during play.
- Captures show a fixed frame. Use live play to verify dynamics, feel, and timing. `--replay` scripts vehicle movement. Wheel-driven handling, rollovers, and crowds of monsters still need live play.

The editor and game use the same executable. For window automation, check that the game window is in the foreground. Use `--replay` for sustained movement, since brief key presses cannot reproduce it.

## Promotional shots

[promo-video.py](../../scripts/agent/promo-video.py) films one shot without HUD, with the game's sound, and writes an MP4 to `.godot/promo/`. It needs Blender, which encodes the frames.

```console
uv run scripts/agent/promo-video.py strike-run
uv run scripts/agent/promo-video.py station-tour --final
uv run scripts/agent/promo-video.py strike-run --size 1080x1920 --angle front
```

- `strike-run` follows a player who carries their own corpse down a road under falling strikes. Its angles are `front`, `side`, `eyes` and `dud`. `station-tour` orbits relay stations from different seeds.
- Without `--final` the video is a smaller draft at half the frame rate. `--look=game` keeps the default outdoor resolution.
- [promo_stage](../../tests/playgrounds/promo_stage.tscn) builds the production world around a point, without random actors, and records with the default settings and full rendering quality, whatever the player's own are. A new shot is a script beside [promo_strike_run.gd](../../tests/playgrounds/support/promo_strike_run.gd) with a `film()` method, plus its name in `SHOTS` in both the stage and the tool. Only the frames between `action()` and `cut()` are kept.
- A shot may bend the rules of play for the picture. Do it in the shot, never in game code.
- Godot's movie writer ignores `--resolution`. It reads the project's window size after the first scene is created, so the stage overrides that setting in `_init()`.

The shots still to film are in the [plan](../plans/promo-shots.md).

## SAN playground

Run [san_playground.tscn](../../tests/playgrounds/san_playground.tscn) with `--scenario="Night drive"`, `"Day drive"`, `"Chair in the RV"` or `"Chair on the ground"`:

```console
uv run scripts/agent/launch-godot.py --background -- res://tests/playgrounds/san_playground.tscn -- --scenario="Night drive"
```

The drives start in the driver seat with the engine running. The Esc menu's Playground tab sets SAN and the hour, shows the current rate with its reasons, and triggers single effects: blinks, input delay, drift and vision changes below 20 SAN, and long blinks, a stuck throttle and a pulling wheel at zero and below. A stuck throttle waits for the driver to lift the pedal. Add `--capture` to a chair scenario to save a picture under `.godot/san-captures/`. The [bunker playground](../../tests/playgrounds/bunker_playground.tscn) has the same SAN section.

## Black apparition playground

Run [black_apparition_playground.tscn](../../tests/playgrounds/black_apparition_playground.tscn) in Godot, or run the command below from the project root.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/black-apparition-playground.log res://tests/playgrounds/black_apparition_playground.tscn
```

The player starts with a fully charged flashlight. Turn right to find the white eyes. Move with WASD, look with the mouse, sprint with Shift, and toggle the flashlight with right-click. F6 requests an appearance at another dark point offscreen. R restarts after death. The screen displays gaze duration in seconds and SAN. Check 2 seconds of continuous gaze, reset on looking away, triggering it with direct light, wall occlusion, and lethal contact.

## Complete scene catalog (2026-11-02)

The inventory of scene files and scripts counts **59 local scenes** in `tests/playgrounds/` and at the top level of `tests/`. These include **54 playgrounds** (52 top-level, 2 nested) and **5 viewers, workshops, or review scenes**. **57 are tracked in Git and 2 are local-only and ignored**. The tables cover them all and list 5 play or art entry points under `world/`.

“Production systems” means a playground uses the production actors, equipment, or services. “Main world” means it uses the production world or a derived scene. “Standalone experiment” denotes visual or model research and does not imply main-game integration. A playground can still raise HP, freeze the RV, or remove monsters while using production systems. See the sections below and the scene scripts for details.

Run from the project root and substitute the path of any scene in the tables.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/playground.log res://tests/playgrounds/megashelter_interior_playground.tscn
# Put scene-specific arguments after the second -- (the first starts Godot's arguments)
uv run scripts/agent/launch-godot.py -- --log-file .godot/playground.log res://tests/playgrounds/megashelter_interior_playground.tscn -- --seed=42 --replay
```

### Main game and other world entry points

| Scene | Purpose and integration | Controls or differences |
|---|---|---|
| [main_world](../../world/main_world.tscn) | Production entry point with the print-bed wake, first ignition, and outdoor survival loop | Uses the production controls in the README. Launched directly it skips the menu. |
| [title_screen_playground](../../tests/playgrounds/title_screen_playground.tscn) | [Main menu and failure screen](../systems/title.md) without waiting for the rare moments | `settings` → Playground picks the screen, the unit number, how the unit was lost, each event and each misprint. `--unit=N`, `--misprint=heads` (`neck`, `handstand`), `"--scenario=Failure screen"`, `--capture` (writes `.godot/title-captures/`). |
| [demo_world](../../world/demo_world.tscn) | Demo derived from the main world with the departure flow intact | Fixed light fog, natural weather disabled, and unlimited materials and fuel. Resource balance differs from normal play. |
| [cheat_test_world](../../world/cheat_test_world.tscn) | Cheat test derived from the main world with the old garage setup | Unlimited fuel, power, and materials by default for free testing. |
| [test_world](../../world/test_world.tscn) | Standalone world generation and save/load test | Production player, complete RV, and supplies. |
| [ruined_wall_study](../../world/art_samples/ruined_wall_study.tscn) | Standalone damaged concrete and rebar art sample | F1 overview, F2 detail, F12 export current view. `--capture` exports a preview automatically. |

### Opening, world, and POIs (17)

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|
| [starting_shelter_playground](../../tests/playgrounds/starting_shelter_playground.tscn) | Main world entry for checking departure, the exterior shell, and the old garage | F2 wheel-driven departure, F3 exterior, F4 interior/player, F5 roadblock. `--replay`. |
| [grid_streaming_playground](../../tests/playgrounds/grid_streaming_playground.tscn) | Drive the RV on open terrain. Release the parking brake with Space and accelerate with W | Open (default) starts with a paired [Radar](../systems/items.md#radar) in slot 1 and a [Ground Anchor](../systems/rv.md#winch-recovery) in slot 2. While parked, click a peak, fine-tune the digits until LOCK and press Enter to log a bearing. Drive across it, park and log again. Press S to scan terrain on the same plot. `--scenario=` also takes a bookmark name, such as `Gully`. Esc → Playground offers coordinates, landmarks, road bookmarks and [Mud and Winch approaches](worldgen-baselines.md#off-road-recovery) on seed 42 for wheelspin, moving the winch and pulling free, **Wreck gap** and **Blocked road** in front of the two kinds of [blockade](../systems/world.md#road-events), relay visits, road tier and distance, individual tyre health, tile and region lines, biome boundaries (bright band where neighbours blend) and forest stand edges, the biome and stand under the player, a **Sand edge** bookmark at a forest and sand deadwood boundary, and queue status. On seed 42, choose **Burnt forest**, **Plantation**, **Dense conifers**, **Birch grove** or **Lake** to restart in the driver seat near each landmark. Use the survey to trace the lake shore and look for dry ground around it. Forest, Fog and Empty retain the [automated fixtures](worldgen-baselines.md#square-grid-load-test). |
| [highway_playground](../../tests/playgrounds/highway_playground.tscn) | Main world, following one seeded trunk road with grades, curves, and a roadside walk-in | F1–F3 distance views, F6 driving, F7 parking, F8 driver/follow camera. `--road=N`, `--replay` or `--parking`. |
| [world_detail_playground](../../tests/playgrounds/world_detail_playground.tscn) | Main world with fixed views of world detail, including ponds and lakes, stands of tall grass, branches, roadside and off-road sites, pylons, and road fixtures | `--seed=N --target=<name> [--skip=N]` jumps to the Nth feature of that type. `--list` lists targets and exits. F1 road level, F2 close-up, F3 overhead, F7 capture. `--capture` writes three views in order to `.godot/world-detail-captures/` and exits. Omit `--headless`. |
| [terrain_playground](../../tests/playgrounds/terrain_playground.tscn) | Main world with six landforms (meadow, cliff, wetland, ridge, canyon, and forest basin), river bridges, and dry valleys | New controls. Scenarios `Meadow`, `Cliff`, `Wetland`, `Ridge`, `Canyon`, `Basin`, `River`, and `Valley` park the RV on the road in that terrain. `--seed=N` switches worlds, which changes landform order. Monsters are removed and time and weather are fixed at clear noon. |
| [outdoor_horror_playground](../../tests/playgrounds/outdoor_horror_playground.tscn) | Main world outdoor atmosphere, entrances, and walking with a large item | F2 viewpoint, 1–4 entrance appearances, F3 carry replay, F4 enter/return, F6 RV, F10 tablet. |
| [gas_station_playground](../../tests/playgrounds/gas_station_playground.tscn) | Archived standalone Northline showcase | F1 walk, F2 exterior, F3 shop, F4 service bay, F5 replay, F6 fuel pump, F7 graybox/model. |
| [production_gas_station_playground](../../tests/playgrounds/production_gas_station_playground.tscn) | Main world with the large Orbit station, graded terrain, and forest | F2 overhead, F3 player, F5 wheel-driven parking, F7 capture. Monsters are removed in this scene. |
| [building_kit_playground](../../tests/playgrounds/building_kit_playground.tscn) | Standalone [building kit](building-kit.md) reference building for appearance, scale, openings, and stairs | Production controls. Scenarios `Street`, `Store interior`, and `Upper landing`. The Playground tab in Esc switches to clay. |
| [minor_poi_playground](../../tests/playgrounds/minor_poi_playground.tscn) | Standalone gallery of 18 production minor roadside POIs | Left/right select layout, N changes seed, F1 walk, F2 overview, F7 capture. `--capture-all`. |
| [production_minor_poi_playground](../../tests/playgrounds/production_minor_poi_playground.tscn) | Main world minor POI scheduling, terrain, and parking | `--seed=0 --index=0` selects the Nth nearest roadside walk-in. `--site=roadside_shed_0` or any definition prefix limits the choice, moving to the next seed when none is near; `--site=bunker` picks bunker entrances. `--capture` saves four views under `.godot/production-minor-captures/` and quits. F2 overview, F3 walk, F5 wheel-driven replay. `--replay`. |
| [bunker_playground](../../tests/playgrounds/bunker_playground.tscn) | Multi-floor bunker generation, seeded furniture, facility events, map, and carrying | Esc → Playground for a preview of each procedurally furnished room type and stair layout, seed controls, loot and encounter visits, and facility cues. `-- --seed=42` sets the starting seed. The `Overprint` scenario places the [Overprint](../systems/enemies.md#overprint) alone in a two-floor bunker, with its state, distance and tuning sliders. `Asleep by the jackpot` beds it down in the dark beside an engine to steal, and `Play a broadcast near it` draws it to a speaker once it is awake. Add `--jackpot` to start there. `Indoor alarm` starts beside a beam on a powered floor. `Rain room` starts at the door of a room that leaks like rain, with a Raker to wake next door. Full bunker has F1 walk, F2 overview, F3 cutaway and F5 carry. |
| [poi_instance_playground](../../tests/playgrounds/poi_instance_playground.tscn) | Main world bunker entrance, indoor instance, and return | Starts at the nearest seeded bunker entrance. F6 or `--replay` uses production E interactions to enter and return (`--replay` then closes the game), F7 exterior, F8 capture. |
| [megashelter_playground](../../tests/playgrounds/megashelter_playground.tscn) | Standalone production asset for the Megashelter exterior, growth modules, and parking | F2 exterior, F3 entrance, F4 walk, F5 next seed, F6 random seed, F7 weather/time, F8 modules, F10 wheel-driven replay, F11 or `--ruined` for the abandoned ruin. |
| [megashelter_world_playground](../../tests/playgrounds/megashelter_world_playground.tscn) | Main world Megashelter placement, grades, and parking | Defaults to `--world-seed=42 --relay=0` (nearest). F2 exterior, F3 entrance, F4 walk, F9 capture, F10 parking replay. Use `--road-end --world-seed=1` to start beside the RV in light fog; add `--mix=line,front,fence,grass,wreck` (any of them) for the nearest station whose walk has everything named. Add `--capture --quit-after-review` for road, gap and court views. `'--scenario=Open grassland'` (also Canyon, Marsh, Birch forest, Dense conifers, Burnt forest) starts beside the RV with relay haze, weather, wind and time controls in the Playground tab. `'--scenario=Flak tower online'`, `Flak tower broken open`, `Twin towers online`, `Twin towers broken open`, `Stepped blocks online`, `Stepped blocks broken open`, `Silos online`, `Silos broken open`, `Top-heavy block online` and `Top-heavy block broken open` start beside the RV at a station with real floors, with a flashlight and a battery before the gate, and jumps, a Raker, weather and time in the same tab. |
| [megashelter_interior_playground](../../tests/playgrounds/megashelter_interior_playground.tscn) | Standalone production entrance, indoor manager, and player, covering all rooms and the return carry | F1 walk, F2 overview, F3 cutaway, F4 next room, F5 carry replay, F6 next seed, F7 entrance, F8 capture. E returns, L toggles the flashlight, M opens the map. |
| [megashelter_viewer](../../tests/playgrounds/megashelter_viewer.tscn) | Production exterior viewer without walking or interior checks | Right mouse orbits, middle mouse pans, scroll zooms. 1 overview, 2 entrance, 3 roof, F5 next seed, F6 random seed, F7 ruin. |

### RV, equipment, and items (13)

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|
| [rv_systems_playground](../../tests/playgrounds/rv_systems_playground.tscn) | Production energy, charging, batteries, crafting, and vehicle replay | F2 engine, F3 swap battery, F4 sit, F5 tablet, F6 replay, F7 tablet damage immunity, R reset. `--replay`. |
| [rv_interaction_playground](../../tests/playgrounds/rv_interaction_playground.tscn) | Isolated production raycasts and E interactions with the player at a fixed position | F2 battery socket, F3 seat, F4 fuel port, F5 item box, F6 drop battery. 1 battery, 2 gas can. |
| [rv_door_playground](../../tests/playgrounds/rv_door_playground.tscn) | Production side door and double rear doors, obstruction, and destruction | F2 side door, F3/F4 rear leaves, F5 destroy side door, F6 obstacle crate, F7 destroy rear doors. E uses production open/close interaction. |
| [rv_audio_playground](../../tests/playgrounds/rv_audio_playground.tscn) | Parked production RV with the event library, player condition, music, supervisor reminders, impacts, room reverb and rain. The receiver starts off. Passive hunger and SAN losses are offset for long listening sessions. | Choose `Supplies` for a stocked hotbar, hunger and reduced health. Hold right-click for food or treatment. Use `Outside`, `Cabin` or `Driver seat` to compare shelter and warning direction. Esc → Playground sets warning side and distance, rain and the dispatch speaker. Give the warning six seconds to fade in. |
| [prop_playground](../../tests/playgrounds/prop_playground.tscn) | Catalog props for comparing scale against furniture, a standing player model, and the parked RV, and inspecting surface detail and carry poses | Prop inspection lot. No launch arguments. |
| [first_run_playground](../../tests/playgrounds/first_run_playground.tscn) | The real game from the opening station with seed 42, to play a whole run up to the second station. A lost run continues with the next unit in a random world | Production controls. Scenarios `From the start` (default) and `RV ready to leave` (full tank and battery). Esc → Playground shows the seed, supplied stations, quota and first station on the list. `--seed=N` |
| [dispatch_demo_playground](../../tests/playgrounds/dispatch_demo_playground.tscn) | The ten-minute demo behind the [main menu](../systems/title.md): dispatching a unit starts it, and it ends on the failure screen, which dispatches the next unit into the demo again. [dispatch_demo_world](../../tests/playgrounds/dispatch_demo_world.tscn) holds the demo itself, in the production world with seed 2: wake on the print bed at the broken end of the road to an online relay that has had its delivery, 180 m from its door (`HOME_WALK` and the turnaround), with only its red roof lamps showing through the fog behind the trees, empty-handed with the flashlight stowed in slot 1, walk up to it, go through its cleared ground floor to a three-floor bunker, get past remains and through a flooded room on its second floor, take the battery materials and the tape from a room 46 m in, run back up from the Raker, print a battery, drive to a dead relay under the strike, walk the last 181 m from the end of its road, light the station, deliver the tape it asks for or leave without, and lose the body to the giant. Any death after leaving the lit station ends the demo: the console approves the reprint, but the fabricator answers a day late. The alarm builds while the last body prints. Once the gantry parks, the view cuts straight outside for about 2 s, revealing the clear second morning with the fog and the giant gone. The last round destroys the van and throws the finished body out. The quota that ran out meanwhile is not announced. The Raker sleeps from the start in the dead end behind the passage west of the flooded room, by the game's own rules: a player who finds it early can wake it early. Taking the loot stirs nothing. When a player with any piece of it comes back towards the flooded room, the Raker comes out of that passage across the water, about 2.5 s later. The way out is on the north side, clear of it. It stops, stares and never loses them, but holds its stare for up to 2.5 s while they stay out of the flooded room. A player who sprints through sees it only at the end of the passage and has it come up from behind. Its pace follows the gap, for this scene only: up to 8.5 m/s far behind and down to 5.2 m/s on the heels of a player who keeps running, so a sprint gets out just ahead of it while walking or stopping gets caught. It hits the door behind a player who got out and stays below. The third floor is extra: the seed's own Overprint sleeps there where generation put it, in a large room about 39 m from the stairs, and one of the two Barrel Men is moved to the far end, 90 m from the door. The Overprint keeps its own rules, except that broadcasts, blasts and the Raker do not wake it here. No footstep on the floor above reaches it, not even a sprint. A player it kills loses what they carry and wakes in the RV. No battery lies ready-made on any floor. The fog closes in from light to dense while the player is in the station and hides everything past 38 m, the RV included. When they leave, the giant is already walking 110 m off on the way back to the RV with its melody on, and the station's roof horns stay silent so nothing talks over it. Its arrival disables the RV engine. It is heard coming closer before it is seen. It walks, searches and finds the player by the game's own rules. The entrance only keeps its patrol centred on the player while the fog hides it, starts that patrol at a point beside them, and lets the fog shorten its sight to 28 m. It shows as a huge faint shape about 35 m off and finds them when its searching head turns their way, 22–27 m off in the checked runs. From then on it never loses them, on foot or in the RV. While they are indoors it patrols where it is, and a player who hides inside from the hunt finds it still after them outside. [giant_entrance.gd](../../tests/playgrounds/support/giant_entrance.gd) holds the distances. The demo Radar starts with one bearing from a neighbouring relay's road, tuned to the exact frequency and angled west. Turn south and log from the yard for the fix. The sky stops at 17:30 while time, quota and strike run on, so a slow player still meets the giant at dusk. The road between the two stations is cleared of spike strips, wrecks and the seed's Barrel Man. The dead station is a heavily ruined silo group picked by hand, set by its building seed in [dispatch_demo_profile.gd](../../tests/playgrounds/support/dispatch_demo_profile.gd). The current DSP order and J guide follow the [HUD rules](../systems/environment.md#hud). The staged parts are the orders, the first bearing, the held sky, the bare ground floor, the bunker's fixed layout, lower Barrel Man, remains, loot, missing batteries and Raker, the one-station list, the dead station's look, the first station's walk, the fence, wires and tall grass on both walks, the cleared road, the overdue moment, the giant and the skipped day; the strike and its game over are the game's own | Production controls. Scenarios `Wake on the print bed` (default, from the menu), and straight into the world `Battery ready, before the drive` (the RV still at the end of the relay's road, turned around), `At the end of the road` and `Station supplied`. Esc → Playground restarts the demo or the checkpoint, gives the key materials, a finished battery, the station's supply or a flashlight, ends the quota, brings the giant, toggles the orders or gives the current one at once, and shows the time of each step. `--capture` plays the scenario's beats by itself, prints `ok` or `FAIL` for each and writes images to `.godot/dispatch-demo-captures/`; with `--undelivered`, `At the end of the road` leaves without the delivery. |
| [relay_run_playground](../../tests/playgrounds/relay_run_playground.tscn) | The production world, parked at the second relay with a flashlight: read the RV's dispatch screen, go in, fit the battery, deliver what the station then asks for, and get the next list | Esc → Playground gives the item the station needs, stands the player at the delivery port of the powered station with wanted, unwanted and oversized items, makes it ask for three, drives on to station 1, 2 or 3 on the list or to the nearest dead station listed as online, tunes the dashboard tablet to one of them or to the ordinary signals in range, skips to the next segment, plays a chosen kind of segment, shows what is on the air with its seconds left, and sets the quota to six hours or five minutes left, or overdue, which also triggers the cab alerts. The strike section starts a strike, jumps to its last minute or the final strike, and sends a round at once. Scenario `RV that can reprint` brings a fabricator, power and materials. Choose `1 minute to the final strike`, close the menu and stay in the open to hear the alarm build during the print and see the cut outside. `--capture` walks the loop by itself and prints `RELAY_RUN_DONE`; `--port` sends one item by aiming and pressing E, and prints `RELAY_PORT_DONE`; `--radio` tries every segment and prints `RELAY_RADIO_DONE`. |
| [dispatch_network_playground](../../tests/playgrounds/dispatch_network_playground.tscn) | Models of the supervisor's network devices at their real mounting points, with sample data and no world. Scenarios: RV cab (the mounted dispatch screen), Shelter roof (antenna tower on a production shelter, `--seed=N`), Strike (rocket, crater and a salvageable dud a few steps ahead on a generated trunk road) and Dispatch room (machine wall with the supervisor terminal, delivery port, tube, sealed door, beacon box and fittings in a shelter room, the default) | Esc → Playground picks the scenario, opens and closes the port's hatch, puts the chosen goods in, toggles the abandoned station and the flashlight in it, brings the station online, strike, power, night or room light, makes the supervisor speak and presses the repeat button. On the roof scenario: station online, time, weather, next building and viewing distance. In Strike, plant another dud beside the RV, grant a loaded pistol, drop a round, choose whether it is a dud and where it lands, clear the ground, and set time and weather. `--capture` (add `--stills` to skip the long sequences, or `--fixed-fps 60` before the scene path for the strike's frame sequences), `'--scenario=RV cab'`. |
| [footstep_playground](../../tests/playgrounds/footstep_playground.tscn) | Nine test surfaces including loose sand and a parked RV with the receiver off. The blue pad plays the shallow-water footstep. | Walk, sprint or crouch in `Surfaces`. Check the Playground tab for the surface and gait. Use the bunker to test movement in real pools and the generated world for terrain classification. |
| [ambience_playground](../../tests/playgrounds/ambience_playground.tscn) | New controls. Parked RV and roofed shelter on flat ground for sparse ambient sounds by time, location, fog, and rain, indoor hum and occasional sounds, wind tiers, treetop rush, RV whistles and rattles, wind masking, and the quiet air bed and building tones | Production controls. Scenario `Lot` starts in a strong wind, `Quiet air` in a calm with the metal building tone under the shed. Controls are on the Esc menu's Playground tab. Weather is fixed and the clock advances to vary gusts. Base wind and treetop rush candidates come from the ignored `.godot/wind-candidates/`. Actual forest and road classification is outside this scene |
| [monster_audio_playground](../../tests/playgrounds/monster_audio_playground.tscn) | New controls. Production monsters on flat ground for when white and black apparitions, Raker, and Barrel Man stay quiet or reveal their location, their attack cues, and Slender Speaker footsteps | Production controls. Scenarios `Raker`, `Barrel man`, `Black apparition`, `White apparition`, and `Slender Speaker` (`-- --scenario="Barrel man"`). Other controls are on the Esc menu's Playground tab. The monsters are live and can kill |
| [lighthouse_giant_playground](../../tests/playgrounds/lighthouse_giant_playground.tscn) | New controls. Production lighthouse giant, player and RV at night on open ground with cover, for the far beam, investigating lights and noise, lock-on and escape. Stay in the driver's seat in Stomp on the RV to watch it break the front roof and aim through the opening | Scenarios Far beam, On foot, Driver seat, Stomp on the RV. `--capture` shoots the review views, `--cost` measures the beam |
| [rv_structure_playground](../../tests/playgrounds/rv_structure_playground.tscn) | Production fixed structure, damage, support loss, and tablet construction | F2 tablet, F3 damage left middle wall, F4 destroy right front wall, F5 destroy middle roof, F1 slow motion, R reset. |
| [window_scare_playground](../../tests/playgrounds/window_scare_playground.tscn) | The night visit at the windows of the starter RV, with the clock stopped at night | Scenarios Flat lot and Beside a bank. Esc → Playground picks a window and forces a visit or only the prints, and sets night, morning, rain and lights. `--capture` writes the face, the retreat and the morning prints at three windows. |
| [rv_roof_playground](../../tests/playgrounds/rv_roof_playground.tscn) | Production three-piece roof and ladder, based on the RV climbing playground | F1 tablet, F11 destroy only the middle roof. Other controls follow the RV climbing playground. `--art-review`. |
| [rv_rebuild_playground](../../tests/playgrounds/rv_rebuild_playground.tscn) | Complete production RV, engine bay, ramp, and fault lights | F8 engine bay, F9 rear doors/ramp, F10 fault, F11 night, F12 wheel-driven replay. `--drive`. |
| [rv_design_workshop](../../tests/playgrounds/rv_design_workshop.tscn) | Comparison of the production WAYFARER and older RV | F2 exterior, F3 interior, F4 driver seat, F5 wheel-driven replay, F6 old model, F7 console. `--capture` writes driver views, dashboard close-ups, and oblique views in four vehicle states, including an all-lights test, to `.godot/rv-workshop-captures/` and exits. |
| [driving_experience_playground](../../tests/playgrounds/driving_experience_playground.tscn) | Production driving view, mirrors, lights, and maintenance | F1 front, F5 interior mirror, F6/F7 left/right mirrors, Backspace remove/repair front wall, F8 engine bay, F9 ramp, F11 night, F12 wheel-driven replay. `--mirror-capture` exports the interior mirror shot. |
| [rv_handling_playground](../../tests/playgrounds/rv_handling_playground.tscn) | Production handling, tire blowouts, rollover, injuries, and recovery | Esc → Playground bursts a chosen tire. Tab selects stations and pauses, F2–F6 jump to stations, F7 retries, F8 switches the camera. |
| [tire_puncture_playground](../../tests/playgrounds/tire_puncture_playground.tscn) | Production punctures, spike strips, and steering pull | 1–4 puncture individual wheels, F6 wheel-driven spike strip crossing, R reset. `--replay`. |
| [tree_impact_playground](../../tests/playgrounds/tree_impact_playground.tscn) | Production wheel-driven tree impacts, broken trunks, and falling leaves without navigation or streaming | F6 one tree, F7 16 consecutive impacts, R reset. `--replay` or `--chain`. |
| [item_playground](../../tests/playgrounds/item_playground.tscn) | Production Item supports, falling, inventory, placement, and recycling | F2 destroy wall, F3 view workbench, F4 camera, F6 repair wall, F7 view recycler, F8 hold-E replay. |
| [loot_expansion_playground](../../tests/playgrounds/loot_expansion_playground.tscn) | Treatment, food, disposable lighting, repair supplies, salvage, explosive cargo, the plant pot, and the charging dock | Select the scenario in Esc → Playground. In Treatment or Food, hold right mouse to use. In Lighting, right-click to activate, G to drop, and F to place. In Field repair, use the aim buttons and hold H with the matching item. In Salvage, `--scenario=Salvage --capture` saves the whole display. Pick up items with E, hold E at the RV scrapper to recycle, and use Aim at test tank for the pistol check. In Recycler intake, replay an off-center toss of scrap metal or an oil barrel, or select Toss a batch to drop more pieces than the queue holds. In Plant pot, plant, water and harvest with E, and skip hours, dry the soil, switch the cabin lights or start rain from the tab. `--capture` saves the plant and the seeds in hand. In Charging dock, put either flashlight in and take it out with E, skip 30 s of charging, and empty or fill the RV battery from the tab. `--capture` saves the empty and charging dock and the dock in hand. |
| [crafting_station_playground](../../tests/playgrounds/crafting_station_playground.tscn) | Observe nozzle paths and audition the three moving axes on a frozen production station at recipe speed | Player Body by default. Choose any catalog recipe, replay, cancel, pause or orbit in Esc → Playground. `--scenario=Recovery Jack`, `--capture` and `--crouch` are supported. |
| [printed_player_playground](../../tests/playgrounds/printed_player_playground.tscn) | Production recipe, energy, and control transfer with the RV frozen for isolation | A 20-second print queues on entry. WASD/mouse, E swap bodies, R fabricate again. `--verify` checks behavior. |

### Player, animation, and bodies (12)

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|
| [player_model_playground](../../tests/playgrounds/player_model_playground.tscn) | Main world with the production player model and cameras | F1 first person, F2 look down, F3 spectator, F4 replay. `--replay --quit-replay`. |
| [player_animation_playground](../../tests/playgrounds/player_animation_playground.tscn) | Production movement, four-way running, death/respawn, and jumping | WASD/Shift, F1 look down, F2 external view, F3 replay. `--jump` for jumping, `--replay` for automatic playback. |
| [player_carry_playground](../../tests/playgrounds/player_carry_playground.tscn) | Production carry and grip review with food, medicine, lights, and larger props | Esc → Playground for item, camera, walk in place, pitch, and hand orbit. |
| [player_climb_animation_playground](../../tests/playgrounds/player_climb_animation_playground.tscn) | Production player ladder animation, hand stowing, and camera | F1 first person, F2 external view, F3 replay. `--animation-review` or `--camera-review`. |
| [player_driving_playground](../../tests/playgrounds/player_driving_playground.tscn) | Production seated pose, steering wheel, and pedals, with the RV frozen and a hideable shell | F1 center, F2 turn left, F3 turn right, F4 camera, F5 pedals, F6 shell. |
| [player_death_playground](../../tests/playgrounds/player_death_playground.tscn) | Main world with the production death ragdoll and seat cleanup | F1 first person, F2 spectator, F3 lethal hit, F4 replay, F5 seated death, F7 supply the Body recipe and trigger death. `--replay --quit-replay`. |
| [player_dismemberment_playground](../../tests/playgrounds/player_dismemberment_playground.tscn) | Isolated production body, injured crawling, and Raker bite outcomes | 1 head, 2/3 left/right arms, 4/5 left/right legs. F1 camera, F6 disabling bite, F7 lethal bite, F8 move forward, R reset. |
| [corpse_playground](../../tests/playgrounds/corpse_playground.tscn) | Production corpse physics, carrying, and recycling | E pick up, G throw, F1 first person, F2 pickup shortcut, F3 spectator, F4 walk, F5 death, F6 recycle shortcut. `--replay`. |
| [pistol_playground](../../tests/playgrounds/pistol_playground.tscn) | Production player, pistol, ammunition, and enemy hit tests with enemy movement disabled | Left-click single shot, right-click aim, R reload. F6 replay, F7 giant raycast, F8 pick up. `--replay --capture` or `--headless-check`. |
| [rv_climb_playground](../../tests/playgrounds/rv_climb_playground.tscn) | Production climbing onto a moving RV for both actors, staying aboard through a turn, and roof smashes. RV movement is scripted | F2 move, F3 roof ladder, F4 camera, F5 seated roof smash, F6 cabin, F7 side ladder, R reset. `--replay`. |
| [player_import_v020/playground](../../tests/playgrounds/player_import_v020/playground.tscn) | Standalone v020 import and rig pose study without ragdoll | F1–F8 poses, F9 look down, F10 hands, F11 spectator, Space TEST clip, P capture. `--capture`. |
| [player_ragdoll_v020/playground](../../tests/playgrounds/player_ragdoll_v020/playground.tscn) | Standalone v020 ragdoll experiment separate from production death | F1–F10 scenarios, Space fall, R recover, C collision shapes, T TEST clip, WASD. `--replay --quit-replay`. |

### Monsters, pursuit, and the giant (11)

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|
| [raker_playground](../../tests/playgrounds/raker_playground.tscn) | Production Raker AI and animation with raised player HP | Space move target, F6 injury, F7 death, F8 next clip, F9 freeze, R restore AI. |
| [raker_vehicle_playground](../../tests/playgrounds/raker_vehicle_playground.tscn) | Production wheel-driven pursuit, gaits, turning, and grab-bites on the ground, in the cabin, or while driving | F2 fixed speed, F4 camera, F6 respawn, F8 preview, F10 turn, F11 grab-bite scenario, F12 retry. `--grab-ground`, `--grab-cabin`, or `--grab-driver`, with `--grab-capture` for fixed frames. |
| [raker_impact_playground](../../tests/playgrounds/raker_impact_playground.tscn) | Production wheel-driven impacts, standing up after surviving, and lethal ragdolls | 1–4 cases, Space start, R replay, F4 camera, F9 pause. `--replay --review --case=0`. |
| [monster_pursuit_playground](../../tests/playgrounds/monster_pursuit_playground.tscn) | Production Raker pursuit, player/equipment damage, and wall occlusion | F3 add a wall and fix movement, F4 remove the wall. Player HP is raised and the attack cooldown is unchanged. |
| [monster_model_playground](../../tests/playgrounds/monster_model_playground.tscn) | Close-up of the production Raker combat above | Uses the pursuit playground controls, plus F6 hit flash and R reset. |
| [monster_boarding_playground](../../tests/playgrounds/monster_boarding_playground.tscn) | Production boarding, door breaches, and roof smashes, with raised panel HP and grip for review | F6 sets door to 15 HP, F5 sets roof to 15 HP, F7 exhausts grip. F2 scripts RV movement. |
| [monster_cabin_playground](../../tests/playgrounds/monster_cabin_playground.tscn) | Production entry through a breach and pursuit in the cabin, with the target panel at 15 HP | Side door breached by default. F3 drop in through roof, F4 move player outside, R reset. The roof visual is hidden and collision stays active. |
| [crawler_encounter_playground](../../tests/playgrounds/crawler_encounter_playground.tscn) | Production Reverse Crawler encounter, night woodland, daytime fog, and close pursuit | In Night and Woodland, right-click to turn on the flashlight, then walk with W. Esc → Playground selects scenarios and replays. |
| [crawler_playground](../../tests/playgrounds/crawler_playground.tscn) | Close-up of the belly-down four-limb gait | Left/right orbit, Space idle/crawl, Tab Raker comparison, R reset. |
| [reverse_crawler_playground](../../tests/playgrounds/reverse_crawler_playground.tscn) | Close-up of the belly-up four-limb gait | Same controls as Crawler. |
| [barrel_man_playground](../../tests/playgrounds/barrel_man_playground.tscn) | Production Barrel Man and oil-barrel detonations, on foot, in an RV impact or pursuit, and on slopes | F1 animation, F2 manual, F3 player replay, F4 vehicle impact, F5 pursuit, F7 slopes, F8 proximity, F10 ordinary barrel, F11 driver POV. |

### Giant-specific and environmental art scenes (6 tracked)

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|
| [slender_speaker_audio_playground](../../tests/playgrounds/slender_speaker_audio_playground.tscn) | Straight 1.5 km road, stationary giant, and drivable RV for listening to the speaker's distance mix | F2 switches and resets the starting distance between 900/400/120 m. F3 changes the giant's offset from the road between 20/60/120 m. The HUD shows distance and mix values. |
| [giant_tree_chase_playground](../../tests/playgrounds/giant_tree_chase_playground.tscn) | New controls. Production giant, player and RV among real seed-42 forest plans on flat ground, for the giant running trees down while hunting and weaving on patrol | Production controls. Scenarios `Dense forest`, `Mixed forest`, `Dense forest in the RV` and `Patrol`. The Esc menu's Playground tab switches charging off, sets the speed kept per tree and makes the giant ignore you. The giant can kill |
| [slender_speaker_playground](../../tests/playgrounds/slender_speaker_playground.tscn) | Production giant, player, and RV for free driving and 8 behavior replays | Defaults to free mode 0. F2 toggles the giant, F6 camera, F7 pause, F11 reset. `--mode=1` to `--mode=8` explicitly enable replay. |
| [day_night_playground](../../tests/playgrounds/day_night_playground.tscn) | Main world with production day/night timing, lighting, and night-vision curve | F1 four times of day, F12 fast-forward, Home pause, F2 viewpoint, 5 sun from above, K reload night curve. |
| [weather_playground](../../tests/playgrounds/weather_playground.tscn) | Generated world with production rain, fog, clear and overcast weather, time, roof shelter from rain and sand, angled rain, dust haze, and sand particles. Uses new controls | Scenarios Roadside, Cabin, Driver seat, Dust storm, Thunderstorm, Moonlit drive and the seed-42 sand route below. `--seed=N`. See [weather verification](#weather-verification). |
| [volumetric_fog_playground](../../tests/playgrounds/volumetric_fog_playground.tscn) | Fog comparison derived from the day/night scene, with local volumetric fog and the old distance fog | B switches mode, 7/8 adjust local density, other controls follow the day/night scene. `--entry` starts at the entrance. |
| [industrial_style_playground](../../tests/playgrounds/industrial_style_playground.tscn) | Standalone industrial art sample. Some conifers, high windows, and RV materials are outside production | F1 sample/current production, F2 viewpoint, F3 carry, F4 enter/return, F6 RV, F9 damage, F10 tablet. |

### Local-only workshops (2, ignored by Git)

These two entries were present in the checkout when inventoried. They are local-only and may be missing from other clones. The inventory records them without adding scenes or generated files to Git.

| Scene | Purpose and integration | Main controls or modes |
|---|---|---|

## Detailed controls and verification scope

Dates and pass results below describe checks at the time. See [tests/README](../../tests/README.md) for current automated entry points. Headless checks exclude visuals, mouse capture, and feel.

## Reverse Crawler encounter

`uv run scripts/agent/launch-godot.py --  res://tests/playgrounds/crawler_encounter_playground.tscn -- --scenario=Night`

This scene uses the production player, flashlight, fog, and encounter logic. In Night or Woodland, right-click to turn on the flashlight, then hold W to walk forward. Watch the end of the beam and listen for the direction of footsteps. In Fog, just walk. Clear daylight is the clear-weather comparison. Scene entry and the replay button under Esc → Playground queue an opportunity immediately. Close the menu and begin eligible walking to start the route search. After seeing the crawler cross, approach it to check the growl, immediate turn into a chase, and lethal contact. Woodland uses production trees and trunk collision to form a short off-road passage.

Add `--capture` to Night, Woodland, or Fog to walk forward automatically and save crossing shots to `.godot/crawler-encounter/`. See [Reverse Crawler encounter](../systems/enemies.md#reverse-crawler-encounter) for trigger and pursuit rules.

To check the flashlight, stand still in Woodland with the light on. Sweep from the ground across the tree trunks and up to the canopy. Check that the main beam follows the view and look for detached bright patches during quick turns.

### Close-up of both gaits

[Crawler](../../tests/playgrounds/crawler_playground.tscn) and [Reverse Crawler](../../tests/playgrounds/reverse_crawler_playground.tscn) are standalone gait previews. Left/right orbit, Space toggles idle/crawl, Tab shows the Raker comparison, and R resets.

<a id="pistol"></a>

## Pistol and boxed ammunition

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/pistol-playground.log res://tests/playgrounds/pistol_playground.tscn
```

Uses the production Player, pistol, ammunition box, Raker, Barrel Man, and forest giant. Left-click once per shot, hold right-click to aim, and press R to reload. E picks up, F places, G throws, and 1/2 switch items. F2 moves in front of the wall, F3 resets, F4 switches the close external camera, F6 runs the full shooting replay, F7 checks the raycast against the giant, and F8 picks up from the table. For the external camera, press F7 first to move to the open area and avoid the test table blocking the view.

Add `-- --replay --capture` to replay automatically and save shots in `.godot/pistol-playground-captures/`. Add `--pickup` to start facing the pistol on the table. The replay checks single shots, dry fire, reloading, Raker death, Barrel Man detonation, wall occlusion, and the giant's immunity. Manual control resumes afterward. Add `--headless-check` to exit with the behavior-check result. Inspect the actual grip, scale, and effects separately. Enemy AI movement is disabled to isolate shooting.

<a id="barrel-man"></a>

## Barrel Man

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/barrel-playground.log res://tests/playgrounds/barrel_man_playground.tscn
```

| Key | Behavior |
|---|---|
| F1 | Side-by-side ordinary barrel, disguise, stand/retract legs, and in-place 6/10 m/s clips |
| F2 | Approach manually with the production player using WASD/mouse. The room, opening, and ramps are accessible |
| F3 | The production player walks continuously to trigger wakeup, pursuit, and contact detonation |
| F4 | Wheel-drive the production RV into the disguised barrel. This mode disables the monster's AI to isolate actual body contact |
| F5 | The monster catches the wheel-driven RV from behind and detonates on contact |
| F7 | Slope and turn route. The production monster follows a marked, non-colliding target up and down slopes, turns left and right, drops, and lands |
| F8 | The production player wakes the barrel, walks into its trigger range and stops. Shows the countdown and measured time to detonation. Contact can trigger it early |
| F6 / F9 | Save or restore the monster in this showcase using a separate file from the full-world checkpoint |
| F10 | Wheel-drive the production RV into an ordinary oil-barrel Item for immediate contact detonation. The front-quarter camera shows the blast origin and body damage |
| F11 | Same wheel-driven sequence as F10 with the production player seated, to check the blast from driver POV |
| P / R / Esc | Pause, reset the current scenario, or release the mouse |

Append `-- --replay`, `-- --vehicle-replay`, `-- --chase-replay`, `-- --terrain-replay`, or `-- --proximity-replay` to start F3/F4/F5/F7/F8 directly. Add `--headless-check` to check actual movement, collision/damage, the slope route, or the countdown after a bounded simulation and exit. It can run with `--headless --fixed-fps 60`. With a renderer, `--capture` records selected times, buffered pre-blast frames, and post-blast frames and logs the paths.

F7 disables the instance's navigation agent to show foot placement and motion as it follows the specified target across platform edges. Acceleration, gravity, collision, and animation still use production code. F1 shows in-place clips without locomotion. F5 covers short-range pursuit. High speeds, rollovers, and dense groups of monsters require separate checks.

`-- --oil-barrel-replay` starts F10 directly. Add `--headless-check --capture` to check the 18-second wheel-driven replay, save renders, and exit. The barrel is the production Item scene. The RV receives only throttle and brake inputs. Nothing sets its motion directly or calls the explosion.

Add `--driver-pov` to oil-barrel, monster-impact, or pursuit replays to use the production driver-seat camera. For capture, use engine arguments `--fixed-fps 60 --resolution 1280x720` so PNG writes do not skip the early flames. This mode retains production player damage and shell occlusion and checks camera ownership at detonation.

## Contents

- [Slender Speaker runtime](#slender-speaker-runtime)
- [Barrel Man](#barrel-man)
- [Raker vehicle impacts and ragdoll](#raker-impact)
- [Starting shelter garage](#starting-shelter)
- [RV energy and maintenance](#section-1)
- [RV body, cab, and doors](#section-2)
- [Fixed RV structure and tablet construction](#structure-construction)
- [Complete RV and replaceable engine](#section-3)
- [Roads and roadside exploration](#section-4)
- [POI assets and instances](#section-5)
- [Day and night](#section-6)
- [Production art and standalone samples](#section-7)
- [Climbing and monster playgrounds](#section-8)
- [Outdoor gas station exploration](#gas-station)
- [Minor roadside POIs](#minor-pois)
- [Player carrying animations](#player-carry)
- [Corpse carrying and recycling](#corpse-carry)
- [Dismemberment and injured crawling](#player-dismemberment)
- [Tree impacts](#tree-impact)
- [Item mounting, falling, and pickup](#unified-item)

<a id="slender-speaker-runtime"></a>

## Slender Speaker runtime

`uv run scripts/agent/launch-godot.py --  --log-file .godot/slender-runtime-review.log res://tests/playgrounds/slender_speaker_playground.tscn`.

Launching directly starts in **free mode (mode 0)**. The player is in the production driver seat with the engine on, first gear selected, and the parking brake set. Press Space to release it. W drives forward and S drives in reverse. Hold the opposite key to brake, then release and press it again after stopping to change direction. A/D steer, B toggles the engine, R/T shift, X selects neutral, and E leaves the seat. Walking, mouse look, and holding E to sit use normal controls. The giant starts paused. Press F2 when ready to enable or pause it. F6 switches to a review camera, F7 pauses or resumes the entire simulation, F11 fully resets, Esc opens normal settings, and Ctrl+F12 ends the test. Free mode leaves throttle, braking, parking, exiting, and restarting to the player. It has no timed exit or R reset.

Add `-- --liveness` in free mode to check liveness. The player starts on a platform the giant can see but cannot navigate onto. The giant starts enabled and facing the platform. Debug text at the top left shows navigation state, seconds stalled, recovery stage, and the last stall reason.

Pass `-- --mode=1` through `--mode=8` explicitly to enable replay. During replay, F1 shows first-person grab and execution, F2 wheel-driven pursuit on a straight road, F3 pursuit through a bend, F4 smashing one panel off a parked RV, and F5 smashing one panel off an RV at a steady cruise. A panel takes two landed swings, and in F5 the first swing misses because the RV is still pulling away. F6 switches camera, F7 pauses, F8 captures, F11 resets, F12 returns to free mode, and Esc exits. The scene uses the production giant, player, and RV. It resolves actual contacts, body panel damage, and death. The RV replay drives through throttle and steering inputs without moving the RV directly.

Append `-- --mode=1 --capture --quit-after-review` to capture automatically and exit. Select mode 1–8. F9 or mode 6 checks steady-speed follow gait. Mode 7 uses a partial breach exposing the chassis. F10 or mode 8 removes the roof from a parked RV and grabs the driver. In mode 8, add `--pov` for driver view and `--review-wait` to start paused, then press F7 to begin. For recording, use engine arguments `--fixed-fps 30 --resolution 1440x900`. Output goes to `.godot/slender-runtime-captures/`. The manifest records per-frame time and behavior plus start and end hashes for the model and code. `--headless-check` runs the behavior replay without capturing frames. The standalone forest uses colliding trunks to check tracking and occlusion independently from production world generation.

Dedicated production forest generation, independent navigation, and save tests are no longer in the core list. Current automated entry points still cover encounter ownership and grabbing. See the [test guide](../../tests/README.md).

<a id="unified-item"></a>

## Item mounting, falling, and pickup

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/item-playground.log res://tests/playgrounds/item_playground.tscn
```

The scene mounts the production workbench to the right RV wall and uses the production inventory, interaction, and placement flow. F2 removes the wall, F3 aims at the fallen workbench, F4 switches to an external camera, F5 aims at the ground, F6 restores the wall, F7 aims at the recycler, and F8 replays the production E action for 1.2 seconds. F6 here does not save the main world. F8 tests insertion by holding E through the interaction.

Check in order that the workbench falls after F2 removes its wall. Aim with F3 and pick it up with E. It uses both hands. Tap F to show a separate outline and hide the held model while keeping the item in inventory. Right-click or Esc restores the held model, and G cancels and throws it. Left-click fixes it in a valid place and preserves its ID and durability. Repair the wall and reinstall it on the RV to check mounting and support. If inventory is full or an arm is missing, failed pickup should leave the object in place.

All Items are immune to monster attacks, while structures can still be torn away. Items retain collision and occlusion. Automated entry points are `test_item_player.gd` and `test_item_persistence.gd`. The manual steps describe what to check.

<a id="corpse-carry"></a>

## Corpse carrying and recycling

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/corpse-playground.log res://tests/playgrounds/corpse_playground.tscn
```

E picks up the torso, G throws it, and WASD moves. F1 first person, F2 pick up a nearby corpse (test shortcut), F3 spectator, F4 walk and turn continuously, F5 player death, F6 recycle the held corpse (test shortcut), and Esc closes. Add `-- --replay` to start automatically. This uses the production player, monster, corpse physics, and recycler.

<a id="tree-impact"></a>

## Tree impacts

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/tree-impact-playground.log res://tests/playgrounds/tree_impact_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/tree-impact-playground.log res://tests/playgrounds/tree_impact_playground.tscn -- --replay
uv run scripts/agent/launch-godot.py -- --log-file .godot/tree-impact-chain.log res://tests/playgrounds/tree_impact_playground.tscn -- --chain
```

F6 drives into the tree ahead using wheel physics, keeps throttle applied for 2 seconds after impact, then brakes. F7 reloads into a chain replay with 8 rows and 16 trees, and R resets the current mode. W/S control throttle/brake, A/D steer, and Space starts the engine and toggles the parking brake. The screen shows engine durability, trees destroyed, and the lowest speed during the chain. Verify that the front pushes light broken trunks with actual collision and keeps moving after impact. Leaf clusters settle in a thin layer and stay visible while in view. Look for wood fragments, dust, and stumps. Trunks and stumps begin to fade 20 seconds after impact and are removed with their collision at 22 seconds. Leaves remain. Out-of-view wood may be reclaimed earlier. Adjacent trees retain their visuals and collision. TREE_REPLAY logs actual wheel-driven impact speed, TREE_VISUAL logs batch instance removal and adjacent tree collision, and TREE_CHAIN_REPLAY logs the 16-tree chain. The replay brakes at 65 m, so it ends at zero speed. The scene excludes navigation and streaming. Historical checks covered saving, rebuilding, navigation, and camera-based cleanup. Verify those separately.

<a id="starting-shelter"></a>

## Starting shelter garage

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/shelter-playground.log res://tests/playgrounds/starting_shelter_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/shelter-replay.log res://tests/playgrounds/starting_shelter_playground.tscn -- --replay
```

Uses the production main scene, RV, supplies, terrain, and opening controller. F2 departs under wheel power from the original parking spot, F3 shows the exterior, F4 switches between an interior overview and the player's view, and F6/F7/F9 show the facade, wall and damage views. `--replay` opens the door, seats the player, drives out with throttle, brake, and steering, turns onto the access road, and exits after confirming the door is sealed. Add `--keep-open` to retain the result window. `--inspect-exterior` and `--inspect-roadblock` only choose the initial camera.

The replay changes player mode only when sitting. It leaves the vehicle transform and speed to physics and keeps normal fuel use. It checks departure in the basic unloaded RV. Dedicated tests for three loaded devices at the old site, door anti-pinch, saves, and compatibility were removed. Rollovers, overloading, and pursuit by large groups need separate playtests.

For wall close-ups, F6 shows the entrance and side-wing openings, F7 shows the interior wall at player height, and F9 shows recesses and sections at the wall base. `--inspect-facade` starts in close-up. Add `--art-daylight` to set 15:00 in this playground only for checking façade lighting. The production opening time and weather stay as configured.

<a id="player-carry"></a>

## Player carrying animations

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/carry-playground.log res://tests/playgrounds/player_carry_playground.tscn
```

Open Esc → Playground to equip an item, choose First person, Observer, or Hands, play a walk cycle in place, set look pitch, or orbit the hand close-up. Close the menu to walk, look down, and crouch with the production controls. To capture a fixed render, add `-- --item=food/canned_food --capture`. Add `--hands` to capture the hand close-up. The PNG is saved under `.godot/`.

Small items normally use the right hand. Large items use both hands according to inventory `is_large`. Carry and movement share the full-body rig. The held copy keeps the scene's original size, so it can block the view. G releases the object from its held position and orientation with a light toss. The default grip comes from the visible meshes. Add `GripRight` or `GripLeft` Marker3D nodes under the Item root to specify contact points. The flashlight already defines the right-hand grip at its handle.

Climbing, pulling up onto the roof, and sitting stow the held item. When grabbed, the grab pose takes over with empty hands. Item placement preview hides the held model and shows an outline at the target while inventory retains ownership. Canceling restores the held model.

For cylinder grips, check that the palm faces the shaft, the fingers curl around it, and the thumb closes from the other side. Compare the grip at level on both cans, instant coffee, bandage, flare, and lightstick. Check the flare tip and lightstick direction, then repeat while walking, looking down, and crouching. Check the flashlight separately by turning it on and pitching the camera. See [held grip authoring](../systems/items.md#held-grip-authoring) for scene settings.

The flashlight uses a dedicated grip. Its head faces forward with limited pitch, and the body fits the natural palm. The four fingers wrap the circular cross-section using each finger's base and segment lengths, with the thumb along the body facing forward. Each frame starts from the original hold transform to avoid accumulating fit offsets. Wrist rotation is still left alone. Right-click to check the light toggle.

<a id="minor-pois"></a>

## Minor roadside POIs

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/minor-gallery.log res://tests/playgrounds/minor_poi_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/minor-production.log res://tests/playgrounds/production_minor_poi_playground.tscn -- --seed=0 --index=0 --replay
```

In the gallery, left/right switch among 18 layouts, N changes the seed, F1 walks, F2 shows a close overview, and F7 captures. WASD/E/G use production controls. Monster AI is paused for inspection. `--capture-all` writes each layout from `.godot/minor-captures/00.png` through `17.png` and leaves the window open.

For the production-road playground, specify a world seed and an index: the scene takes the Nth nearest roadside walk-in site to the opening. F2 shows an overview, F3 walks, F5 uses production tire physics to pull in, reverse onto the road, and leave in a forward gear, and F7 captures. Production streaming, road grade, and supplies are retained. Enemies are removed to isolate vehicle measurements. Other terrain and manual handling still need review.

Dedicated tests for 1,000 seeds, per-layout player and supply placement, streaming persistence, and cross-chunk walking are no longer in the core list.

<a id="section-1"></a>

## RV energy and maintenance

The engine has built-in charging. The battery is a replaceable Item and supplies power only in its socket. Charging is enabled by default. The tablet can set an 80% charge threshold and a 5-unit fuel reserve. The engine can charge while driving or idling, with fuel use for both the engine and power generation. If the battery is dead, sit in the driver seat and press B to start manually, or swap in another battery. Batteries on the ground or in inventory do not supply power.

The default chassis has 300 material units, 24 item storage slots, and 100 fuel capacity. It has a fuel port, item box, and battery socket with a fully charged battery. The tablet can start or stop the engine, toggle equipment, set the charging threshold and fuel reserve, show materials, and queue crafting. B starts or stops the engine while seated, including a manual start with no power. The separate engine switch was removed. Aiming at equipment shows its use, E/F/H controls, and reasons for blocked actions.

Press E at the item box to open shared storage without using power. Moving items to or from inventory preserves charge and durability. Removing the box leaves the contents and capacity intact. Hold a gas can and press E at the installed fuel port to refuel. The chassis owns the fuel. Recycling adds materials by quantity, and crafting and repairs spend them. Material packs are no longer dispensed.

Hold F to detach and pick up the battery socket. Tap F while holding it to mount it again. If the socket is removed, falls, or breaks, the battery drops as a separate pickup Item and keeps its charge. Canceling placement preview leaves the battery out and the socket off its original mount. Tap E to insert or swap a battery, and hold E to remove it to inventory. Only one battery per RV is connected. Batteries in storage do not supply power.

F6 saves to the checkpoint file and F9 loads it, only outdoors in the normal control state. `PATH` and `VERSION` in [Checkpoint](../../rv/checkpoint.gd) give the current file and format, and [Saves](../systems/saves.md#saving) describes the `.bak` backup beside it. Copy both files before testing anything that may replace a run you want to keep. The current game is replaced only after validation and reconstruction, so load failures leave the world active. The checkpoint holds the player, vehicle, individual structure slots, equipment supports, fuel, power, items, jobs, and visited POIs. Breaches, empty engine sockets, and door angles are preserved and equipment is not reissued. Construction and Item placement preview block saves. Construction progress is excluded. There is one checkpoint, and indoor instances cannot be saved from. Checkpoints from another format or world generation version are rejected and need a [new run](../systems/saves.md#incompatible-save).

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/rv-systems-visible.log res://tests/playgrounds/rv_systems_playground.tscn -- --replay
```

This scene uses the production RV and equipment to replay engine-off power use, stationary charging, battery swaps, crafting, and wheel-driven turns. F2 engine, F3 battery swap, F4 sit, F5 tablet, F6 replay, F7 damage the tablet to check immunity, and R reset. Playground shortcuts are separate from the main world's F6 save.

Torque transfer from frozen equipment hit by external objects, extreme rollovers, and monster groups have yet to be fully verified.

<a id="section-2"></a>

## RV body, cab, and doors

The default RV was updated to the WAYFARER industrial camper with dark green bodywork, cream window frames and roof, orange markings, transparent colliding glass, front and rear lights, and wheel rims. Six side sections are arranged wall/door/wall on the right and wall/wall/wall on the left from front to back when facing forward. Two large doors open outward at the rear. Each side wall, the full side-door assembly, and the full rear-door assembly has a fixed slot and can be destroyed independently. The roof has front, middle, and rear panels. Use the tablet to configure and repair the structure. The floor is fixed to the chassis and outside the construction system.

The driver seat groups the seat, steering wheel, dashboard, gear lever, parking brake, and pedals. F moves the whole assembly. The wheel follows chassis steering. Gear lever and parking brake positions, speed, fuel, and power gauges follow vehicle state. The seat uses the production driving controls, including B for the engine, Space for the handbrake, R/T for shifting, and X for neutral. Driving hides the inventory bar and shows vehicle status and prompts along the bottom. Leaving the seat restores the inventory. The fuel port and battery socket are on the exterior service side.

See the [model structure notes](../../rv/visuals/README.md) and [showcase scene](../../tests/playgrounds/rv_design_workshop.tscn) (F2 exterior, F3 interior, F4 driving, F5 wheel drive, F6 old model, F7 console). The old body is in [rv/legacy/new_rv.tscn](../../rv/legacy/new_rv.tscn).

Tap E to toggle the targeted door leaf. The two rear leaves work independently. The six side walls/doors, front wall, rear doors, and three roof panels form eleven fixed structure slots. The panels stay in their chassis slots and cannot be moved with F. H alone cannot repair a mounted panel. With the RV parked, select a roll of Duct Tape, aim at a damaged panel that is still mounted and has HP remaining, and hold H for 3 seconds to restore up to 40 HP. The engine can idle during the repair. Rebuild destroyed panels at the tablet. See the [RV damage and repair rules](../systems/rv.md#damage-repair-and-tire-blowout). Use the tablet to switch side walls and doors or solid and left-opening roofs. The floor keeps its fixed chassis mesh and collision. The tablet has no floor row or action.

Door motion checks the full path and stops when a character or object enters it. Press E again to reverse. Equipment can mount to a fixed door frame but cannot mount to a moving leaf. Destroying a section stops and drops equipment attached to it, including dependent attachments. Other panels remain independent. Rebuilding or changing type reports collision blockers and cannot enclose a character or object inside the new part.

A v6 checkpoint independently saves the types, durability, destroyed states, and door angles of all eleven slots. It restores structure before reconnecting equipment supports. It rejects the old twelve-slot floor and early one-piece roof formats without converting structure or Item supports.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/rv-doors-visible.log res://tests/playgrounds/rv_door_playground.tscn
```

F2 selects the side door, F3/F4 the left/right rear leaf, F5 destroys the side door, F6 toggles the obstacle crate, and F7 destroys the rear doors. E uses production door interaction. F5 and F7 are destruction shortcuts. Old movement checks are historical.

<a id="structure-construction"></a>

## Fixed RV structure and tablet construction

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/rv-structure-playground.log res://tests/playgrounds/rv_structure_playground.tscn
```

F2 opens the tablet, F3 damages the left middle wall, F4 destroys the right front wall, F5 destroys only the middle roof, and R reloads. These are playground shortcuts. F6 still saves in the main world. Choose a type and action on the tablet's 「車體結構」 page. Each slot shows durability, breaches, attachments, and reasons construction is blocked. There are no floor operations.

For the three roof panels and ladder, run `tests/playgrounds/rv_roof_playground.tscn -- --art-review`. F1 tablet, F3 replay climbing the left ladder to the roof, F5 sit, F6 interior/exterior camera, F11 remove only the middle panel, and R reset.

Repair costs 2 Metal Parts and takes 2 seconds to restore 60 HP. A rebuild costs 6 and takes 6 seconds to restore full health. Switching walls and doors in the six side slots, or solid and left-opening variants in the three roof slots, costs 2 and takes 4 seconds. It preserves the durability proportion and new doors start closed. The RV needs power, the engine off, and speed ≤ 0.5 m/s, with one job at a time. Remove directly and indirectly attached equipment before switching type. Materials are deducted on successful completion. Damage, closing the UI, loss of tablet service or power, starting the engine, or exceeding the speed limit cancels the job. Saving is blocked during construction. The tablet is immune to damage, can still be moved with F, and drops if it loses support. It can be opened after reinstalling and shows a warning without power.

Manually check repair and material use, wall and door swapping and E door interaction, mounted equipment falling when its wall breaks, loss of support when the roof is removed, and standing on the fixed floor without any tablet floor actions. `test_rv_structure_modules.gd` retains structure, support, and persistence cases. Material deductions and tablet interaction require separate verification. The steps here do not record a desktop check or full-suite pass.

The front, middle, and rear roof slots are independent and each has 50 kg and 120 HP. They start solid, left-opening, and solid. Switch either type into any selected slot for 2 Metal Parts in 4 seconds, preserving the durability proportion. Rebuild either type for 6 in 6 seconds. The left opening is 1.45 × 1.6 m and the ladder mounts to the left interior wall under the middle panel. Verify that a person or ladder in the opening blocks conversion to a solid roof. The opening adds no invisible collision or rain cover. Destroying one panel leaves the others intact. The v6 save accepts only the current eleven-slot layout.

<a id="section-3"></a>

## Complete RV and replaceable engine

The production RV starts with all equipment and a standard engine, a clear central aisle, and [the opening's everyday items](../systems/opening.md#repair-and-departure) in the item box. It holds no engine repair kit. The chassis now uses a native mesh frame, with a fixed engine bay beneath the front. Engine failure cuts drive power while the body, battery, storage, brakes, and seats remain usable. The tablet crafts standard and upgraded engines and repair kits. The upgraded engine adds 25% power and 15% engine fuel use.

The rear ramp lets the player board while carrying a large item. With the ramp extended, the RV cannot pull away but can idle to charge. If there is no safe exit position, a prompt appears and the player stays seated. Dashboard instruments and the HUD show automotive status lights. Headlights, tail lights, brake lights, and reversing lights consume power. Walls, doors, and glass have three visible damage levels.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/rv-rebuild-visible.log res://tests/playgrounds/rv_rebuild_playground.tscn
```

F8 engine bay (E opens the hatch), F9 rear doors/ramp, F10 fault lights, F11 night, and F12 wheel-driven replay. These are playground shortcuts.

<a id="section-4"></a>

## Roads and roadside exploration

Outdoors uses overcast clouds, day/night lighting, local volumetric fog, and an industrial gray-green palette with tree belts, earth banks, rocks, walls, and signs. Roads come in trunk, county and dirt tiers between relays, outposts and sites; see [world generation](../systems/world.md). Display preferences under Esc save separately. Retro grading affects outdoor 3D only and leaves inventory, tablet, and interaction text at full resolution.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/horror-visible.log res://tests/playgrounds/outdoor_horror_playground.tscn
```

F2 cycles views of the road, parking spot, sheltered trail, entrance, and the view looking back. 1–4 switch exterior variants, F3 replays the production player carrying an engine on foot, F4 sends an E interaction at the door or returns from inside, F5 switches window size, Esc opens production settings, and R resets. The playground swaps entrance models at one location for comparison. The production world places them by seed.

Set `world_seed` on WorldGenerator to reproduce a world, or use `-1` for a fresh seed each run. `profile` collects region, density and streaming settings. The world streams a square tile window around the player in every direction.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/highway-visible.log res://tests/playgrounds/highway_playground.tscn
```

The playground follows one seeded trunk road near the opening: `--road=N` picks the Nth longest trunk road within 2.4 km (default 0). F1/F2/F3 preview scenery at different distances, F6 drives along the road under wheel power, F7 checks parking at a roadside walk-in, reversing out, and returning to the road (sites usually sit at the end of their road; there the run ends once the RV has reversed back onto it), and F8 switches driver/follow cameras. Replay uses production throttle/steering and VehicleBody3D tire physics, with direct placement only at the start, and slows for curves ahead. The playground disables fuel use and removes random monsters, wrecks, and spike strips. After a run, press the replay key once to reload and again to start. Use `-- --replay` or `-- --parking` for automatic playback. `--keep-open` leaves the result window open, and headless runs can use `--fixed-fps 60`. `--from` and `--to` are distances in metres along the chosen road and load the initial tiles only around that stretch. `--driver-view` uses the production seat camera.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/road-drive.log res://tests/playgrounds/highway_playground.tscn -- --replay --driver-view --keep-open
uv run scripts/agent/launch-godot.py -- --log-file .godot/road-parking.log res://tests/playgrounds/highway_playground.tscn -- --parking --keep-open
```

The roadside modules are editable scenes. See the [roadside kit](../../world/roadside_kit/README.md).

<a id="section-5"></a>

## POI assets and instances

The 16 current abandoned bunker modules use content_version=2. Loading content_version=1 is unsupported. There are six initial sizes and a random 1–3 floors. Ordinary modules have 60% dark rooms. Visuals, collision, and doorways are separate and can be extended in the editor. See the [authoring specifications](bunker-interior.md).

For art review, append `--art-inspect` to the bunker command. Optionally add `--inspect-room=hall_03` to choose a starting room type. If the seed lacks it, the view falls back to the entrance. The test-only flashlight is picked up automatically and monsters pause. F4 looks into the four corners, F6/F7 switch to the next or previous room, right-click toggles the flashlight, and F8 captures the room type and light state to `.godot/bunker-art-*.png`. Room positioning is for review. F5's continuous carry replay separately checks traversal. In production, still press E to pick up the flashlight from the ground in the starting world.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/bunker.log res://tests/playgrounds/bunker_playground.tscn -- --rooms=12 --floors=3 --seed=42
uv run scripts/agent/launch-godot.py -- --log-file .godot/bunker-main.log res://tests/playgrounds/poi_instance_playground.tscn -- --replay
```

In the bunker playground, F1 walks, F2 shows an overview, F3 cuts away the roof, F5 runs a continuous carry replay, R rebuilds, and F8 captures. Esc → Playground has visits to the generated stash, Black Apparition, Barrel Man and Raker. M and Page Up/Down use the production exploration map. The main world replay starts at the nearest seeded bunker entrance; F6 or --replay uses E to enter and return, and --replay then closes the game. F7 shows the exterior, and F8 saves it to `.godot/bunker-exterior.png`. The replay engine is test-only and outside production generation. The old asset workshop and v2 playground were removed.

For a direct jackpot check, run the bunker playground with `--seed=42 --art-inspect --inspect-room=r043`. Use the staged flashlight to find and pick up the full Oil Barrel. Use the main world instance playground to pick up a loose item, leave the bunker through the entrance, and verify that a return visit preserves the remaining loot.

Select **Environmental hazards** for a monster-free production layout at the fixed `HAZARD_SEED`. **Visit steam pipe** starts the warning. **Visit standing water** goes to a B2 pool. Wade before and after using **Visit generator B2**, **Hold gasoline can**, and E at the generator. **Visit hanging wire** takes you to the exposed tip. **Visit collapse** triggers falling dust at the blocked passage. Walk the detour and compare it with the explored map.

Select **Flooded rooms** for a monster-free layout with several flooded rooms. **Next flooded room** steps through them. **Next room with deep water** goes to one with a pit, and the **Deep water** readout shows how far away it is. Walk in to drown.

For Raker sight, launch `bunker_playground.tscn` with `--seed=1` and use Esc → Playground → **Raker**. Approach from behind a wall or on another floor, step into view, then turn a corner and stay hidden. Check for no reaction through geometry, pursuit on sight, and a brief search at the last seen position before it gives up.

For encounter behavior, launch with `-- --seed=42` and choose **Encounter behavior** in Esc → Playground. **Spawn dormant Raker** starts with the flashlight off. Try crouching, **Emit noise**, and **Toggle flashlight** from different distances. **Spawn patrolling Raker** lets you track the room changes in the readout before stepping into view. **Spawn standby Black Apparition**, shine the light on it or hold your gaze, then break sight and check that it returns to standby in a dark room. Each spawn replaces the previous fixture.

For floor power, use seed 42 and open Esc → Playground. Choose **Visit generator B1**, then **Hold gasoline can** and press E at the generator. Do the same on B2. The generator refuses the battery from **Hold battery**. Check the startup sound, which floors light up, broken tubes, flicker and encounter reactions. Use the production entrance to check a return visit.

For facility life, open Esc → Playground in the seed 42 bunker. Each event button closes the menu and takes you to a source. Listen for the cue's direction, distance, and room tail. Watch the fan spin up or coast to a stop, the PA indicator during static and speech, the pipe collar jolt, and the falling clamp land by the puddle. Walk between rooms to see the tube and its light flicker together. Right-click a held flashlight to inspect a dark room.

For leaks, choose the **Flooded rooms** scenario, whose default seed has every kind. The **Leaks** buttons visit dripping water in a flooded room, over a live pool and on a dry floor. Press one again for the next leak of that kind.

<a id="section-6"></a>

## Day and night

The production world starts on day 1 at **08:00**, with **30 real minutes per game day**. The HUD shows the day at the top left, not the time. Sun position, shadows, sky, ambient light, and fog color change together. Time continues indoors and stops while SceneTree is paused or a checkpoint load is being prepared. F6/F9 save and restore time, and v6 requires all time fields. Offline time does not count.

For a quick look at four times of day, run `uv run scripts/agent/launch-godot.py --  --log-file .godot/day-night.log res://tests/playgrounds/day_night_playground.tscn`. F1 cycles morning, noon, dusk, and night. F12 speeds time up to 1 minute per day. Home stops or resumes time, F2 switches viewpoint, 5 checks the sun disk from above, and F11 hides test text. These time shortcuts are playground-only.

<a id="section-7"></a>

## Production art and standalone samples

The production outdoors uses a low-poly style with branched low-poly canopies, simplified dirt, cool fog, and fixed clouds. Esc settings offer the older outdoor mode at about 540p or a custom 3D resolution, plus retro grading. There is no additional pixel grid or dithering. The HUD stays sharp.

Run `uv run scripts/agent/launch-godot.py --  --log-file .godot/style-sample.log res://tests/playgrounds/industrial_style_playground.tscn` to compare art on the same seed. F1 switches sample/current art, F2 fixed viewpoints, F3 replays the production player carrying an engine along the entire route, F4 enter/return, F6 RV/cab/equipment views, F7 changes test battery charge, F9 tests panel damage, F10 tablet, F11 hides sample text, and F5 switches window size. Esc opens production settings. Sample shortcuts are separate from production controls.

The standalone sample keeps earlier conifer, high-window service building, and RV material experiments. F1 now compares against current production art. Play the main scene for production gameplay. Use `res://tests/playgrounds/outdoor_horror_playground.tscn` to review production visuals and F11 to hide review text. The high-window massing and experimental RV materials are still outside production. See the [visual research](../reference/research/lethal-company/visual-direction.md) for historical material.

Outdoor vegetation, ground, the four entrances, and RV and equipment now share weathered industrial materials. See the [material notes](../../assets/materials/industrial/README.md) for generated textures and full prompts. HUD, inventory, and tablet keep their controls and use squared dark backgrounds with gray-white and muted yellow colors.
In the outdoor showcase, **F6** cycles RV exterior/cab/equipment, **F7** toggles test battery charge, **F9** toggles side-wall damage, and **F10** opens the production tablet. These shortcuts stay in the showcase. Warm cabin lights use separate light-strip equipment, console requests, and shared power accounting. Display settings use Esc and keep text sharp.

<a id="section-8"></a>

## Climbing and monster playgrounds

### Production player model

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-model.log res://tests/playgrounds/player_model_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-model-replay.log res://tests/playgrounds/player_model_playground.tscn -- --replay --quit-replay
```

Loads the production main world and Player with seed 42 and time fixed at 10 a.m. F1 looks level, F2 looks down, F3 switches to an external view, F4 replays continuous movement, jumping, carrying, boarding, and exiting, and Esc closes the test window. First person captures the mouse and external view releases it. WASD/Space use the production controller. The TEST skeleton clip does not play. Automatic replay writes captures to `.godot/player-model/`. The standalone physics setup is still available in `tests/playgrounds/player_ragdoll_v020/playground.tscn`. See the scene below for production death.

<a id="player-dismemberment"></a>

### Player dismemberment and injured crawling

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-dismemberment.log res://tests/playgrounds/player_dismemberment_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-dismemberment-replay.log res://tests/playgrounds/player_dismemberment_playground.tscn -- --replay
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-gore-review.log res://tests/playgrounds/player_dismemberment_playground.tscn -- --replay --gore-review
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-arm-pov.log res://tests/playgrounds/player_dismemberment_playground.tscn -- --replay --arm-pov
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-head-pov.log res://tests/playgrounds/player_dismemberment_playground.tscn -- --replay --head-pov
```

Loads the production Player, five cuts, injured crawling, and the Raker bite flow. `--replay` plays back automatically and exits, with captures in `.godot/player-dismemberment/`. These are entry points, and visual verification remains separate.

`--gore-review` also captures front and back close-ups of the head on the ground and all three blood pools under bright and dim lighting. It writes to `gore-review/after/` and leaves the production gameplay flow intact.

`--head-pov` records the head bite, death blackout, and revival from the production first-person view in `head-pov/after/`. `--before` only switches output to `before/` for comparing against a capture run on the pre-fix revision. It leaves the current logic active. Frames stay in memory until replay finishes, then write to disk.

`--arm-pov` records first-person struggle, the moment before the bite, severing, the outward tear, the drop, and camera recovery in `arm-pov/`. The first view looks at the monster's face (`00_face`). At 1.05 seconds it takes `01_struggle`, then `01b_before_bite` still facing the monster before contact. Frames `04` and `05` show the camera turning toward the bitten arm after contact, and `07` shows recovery. Add `--arm-observer` for a spectator comparison. Add `--grab-prop` to start with scrap and check that only the empty hand lifts while carrying. Results go into the corresponding `held-prop/` subdirectory. Frames stay in memory and write to PNG at the end so disk writes do not skip the contact moment.

`--replay --prone-review` records prone idle and continuous movement from a low side view, with the left leg missing, right leg missing, both legs missing, or only the left or right arm usable. It saves five points in the loop for each variant plus a first-person eye view under `prone/`. This mode clears detached parts that obscure contact points and buffers the frames before writing PNGs for checking chest, abdomen, forearm, and boot contact.

| Key | Action |
| --- | --- |
| 1/2/3/4/5 | Sever head, left arm, right arm, left leg, and right leg in order. A repeat cut is rejected |
| F1 | First-person or external view |
| F6 | Left-arm bite at the 60% struggle outcome. Escalates to a lethal head bite if the left arm is already missing |
| F7 | Lethal head bite |
| F8 | Move forward for 3 seconds to observe the crawl loop. Sever a leg first to enter crawling |
| R | Reset the intact player and clear detached limbs for the next check |
| Esc | Close the test window |

WASD and mouse use the production controller. Losing a leg prevents jumping, sprinting, climbing, and driving. Check one-legged, legless, and one-armed crawling separately, both cut caps, first-person limb-loss sync, detached-limb physics, 50 HP after the left-arm bite, escalation on the second bite, and safe intact respawn. The number keys are test shortcuts. Production Raker bites can cut only the left arm and head, and ordinary damage does not automatically trigger other cuts. See the [character authoring spec](character-modeling.md#player-five-cuts) for rules and asset contracts.

### Production death ragdoll

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-death.log res://tests/playgrounds/player_death_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-death-replay.log res://tests/playgrounds/player_death_playground.tscn -- --replay --quit-replay
```

Uses the production main world and Player injury, death, and respawn with the current 60 Hz and Jolt 32/32 settings. The local inertia and angular damping setup passed dedicated 60 Hz landing and recovery checks. F1 first person, F2 external, F3 lethal damage, F4 standing/airborne/seated death replay, F5 seated death, and Esc close. Use F3 or F5 to check the fall, fade to black, and muffled sound on ordinary death. F7 supplies materials and power before triggering death, then shows fabrication and the player opening their eyes in the cabin. Use `--recovery-replay` to capture the landing, death fade, black record, first printed layer, printing, waking, and return of control. Screenshots and replay.json go to `.godot/player-death/`. Use `--head-pov` in the dismemberment scene above to verify the immediate blackout and mute on decapitation.

### Climbing a moving RV

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/climb-playground.log res://tests/playgrounds/rv_climb_playground.tscn -- --replay
```

The player climbs the interior ladder against the wall and through the roof opening. The monster climbs the body panels. F2 toggles vehicle movement, F3 replays the interior ladder, F4 switches camera, F5 seats the player to check roof destruction, F6 shows a cabin close-up, F7 replays the side-door ladder, F9 saves the current frame to `.godot/rv-climb-captures/`, F10 moves the interior ladder with the production placement controller, and R resets. Add --animation-review to hide the blue player marker. F10 sets only the player and camera. Aim at the actual wall to set preview placement, adjust with the arrow keys, and left-click to mount. Omit `-- --replay` for manual WASD/Space control. These are playground keys, separate from the main game's R equipment-mode toggle.

Replay scripts the RV's movement. Integration tests also cover a physics-driven RV. Use rendered live play to check camera feel, wheel-driven handling, rollovers, monster crowds, and equipment alignment. Added regression coverage includes crafting transactions, battery swapping, energy, repairs, equipment cleanup, weight, and disk save/load. Long-haul economy still needs tuning.

Monsters choose between hanging on and breaking a door or climbing onto and breaking the roof based on approach position. Grabbing the RV uses relative speed. Hard acceleration, braking, and turning drain grip stamina or interrupt roof attacks. Opening or removing a door breaks the grip. Destroying a roof panel drops the monster when it loses support.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/boarding-visible.log res://tests/playgrounds/monster_boarding_playground.tscn
```

The playground shows both behaviors and raises door and roof durability and door grip stamina for inspection. F6 sets the door to break in one hit, F5 does the same for the roof, F7 exhausts grip, F2 toggles scripted movement, and R resets. Production enemies use ordinary durability.

Pursuit and melee regression scene

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/pursuit-visible.log res://tests/playgrounds/monster_pursuit_playground.tscn
```

The pursuit and melee scene now loads the Raker. A blue column marks the player and a small yellow box is damageable equipment. The player's HP is raised and the UI movement lock is held so attacks can be observed after the monster closes in. F3 adds a wall and fixes monster movement speed, and F4 removes the wall. The current `test_raker_grab.gd` regression covers grab outcomes, ownership, and cleanup. Pursuit and ordinary melee need separate observation.

The model preview below now uses the Raker. Use the dedicated Raker playground below for other animations and the grab-bite flow. The [old asset notes](../../assets/models/monster/README.md) document the early integration.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/monster-model-preview.log res://tests/playgrounds/monster_model_playground.tscn
```

Entering and leaving through breaches and pursuing inside the cabin

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/cabin-visible.log res://tests/playgrounds/monster_cabin_playground.tscn
```

The monster starts by breaking the side door and pursuing the driver. F3 moves it to the roof to break through and fall inside. F4 moves the player outside to watch the monster follow, and R resets. Only the roof visual is hidden initially for visibility. Collision stays active. The target door or roof has 15 HP and the player has 10000 HP in this showcase. Attack and movement rules use production settings.

<a id="gas-station"></a>

## Outdoor gas station exploration

Open [gas_station_playground.tscn](../../tests/playgrounds/gas_station_playground.tscn), or run `uv run scripts/agent/launch-godot.py --  --log-file .godot/gas-station.log res://tests/playgrounds/gas_station_playground.tscn`.
The shop, service bay, rear door, and fuel canopy are in the outdoor world, with no instance entrance. WASD/E/G use production controls. F1 walks, F2 shows the exterior, F3 the shop, F4 the service bay, F5 replays walking, and F8 captures. See the [asset and test specifications](../../world/poi_kit/buildings/README.md).

The fuel pump uses a custom GLB. F6 gives a pump close-up, and F7 switches between graybox and model while keeping the same collision. F6 here does not save. See the [asset import sample](../../assets/models/gas_station/README.md).

## Gas station in the production world

`uv run scripts/agent/launch-godot.py --  --log-file .godot/production-station-visible.log res://tests/playgrounds/production_gas_station_playground.tscn`

By default this starts at the first Orbit station on seed 42 with production terrain, supplies, and RV. Use `-- --seed=<number>` to switch worlds. `--capture` records the forecourt, breakfast bar, market, dispatch area, and receiving room in order. F2 overhead, F3 player view, F5 actual wheel-driven replay from the road into parking, and F7 capture to `.godot/production-station.png`. Replay places the RV only during initialization and leaves its transform to physics while driving. Monsters are removed by default for parking measurements. Use `-- --seed=17 --encounters` to visit a site with Barrel Man and gas cans. Northline is archived as a standalone scene.

## Driving frame-time benchmark

`uv run scripts/agent/launch-godot.py --  --log-file .godot/driving-benchmark.log -s res://scripts/benchmark_driving.gd`

Uses the production main world and RV, seed 42, overcast weather at 08:00, and 1024 × 720 resolution. It samples 4 seconds parked, then 24 seconds moving straight under production wheel physics. VSync is disabled for this benchmark process only, and player preferences stay as configured. The log reports mean, P95, P99, slowest frame, CPU render time, and GPU time. The benchmark exits automatically. Avoid running other tests alongside it. Headless results cannot measure GPU frame time. This is a short route from the opening, with long trips, other weather, and other viewpoints outside its scope.

Add `-- --no-mirrors` for a comparison without mirrors. `-- --night-lights` parks at 22:00 with the hatch open and cabin, work, and maintenance lights on, warms up for 4 seconds, then samples for 12 seconds. Add `--lights-off` for the same scene with lights off. The hatch is opened by benchmark initialization.

## RV handling and rollover recovery

```console
uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/rv_handling_playground.tscn
```

Click a station at startup. Tab pauses and recalls the menu, F7 retries the station, and F8 switches between player and follow views. At the side slope, shoulder, and wall collision stations, click **Start run** or press Enter to begin.

- **F2 slalom and circles**. Press Space to release the parking brake. Drive with W/S, steer with A/D, and shift with R/T. Hold S to brake and shift into reverse as the RV slows. Hold W to brake in reverse and shift into first. Follow the cones through the slalom or turn right into the circle course. Add `-- --direction-slope` to tip this course downhill and try reversing with a single hold while the RV rolls forward.
- **F3 side slope, F4 shoulder**. Watch wheel lift, sideslip, and rollovers from the follow camera. Once stopped, use F8 to check the dashboard from the driver view. At the shoulder, tap E to try leaving the seat to escape.
- **F5 wall impact**. Compare the two poses by toggling **Standing occupant** in the menu. Both use the same starting speed. Check player HP, damage to the front and tires, and dizziness.
- **F6 jack**. The jack is targeted at startup. Tap E to pick it up. Press F9 to stand beside and aim at the RV, then hold E to deploy. Wait for the jack to retract and return to the hotbar as the RV settles on its side. Press F9 and hold E again, then watch the jack retract while the RV rolls onto its wheels. Check that the jack returns to the hotbar after recovery. Use `-- --station=6 --play` to enter directly or `-- --station=6 --capture` to capture the stowed and lifting states.
- **Tire blowout**. In Esc → Playground pick the tire and the run-up speed, then press **Run up and burst**. The RV starts at that speed on a long straight and the tire bursts shortly after. F7 and Enter repeat the run. **Burst while driving** does the same at any station, and **Repair all tires** restores them. Use `-- --station=7` to open it directly.

Use `-- --station=6` to open the recovery station directly. Add `--capture` for fixed-camera jack shots.

## Driving experience

`uv run scripts/agent/launch-godot.py --  --log-file .godot/driving-experience.log res://tests/playgrounds/driving_experience_playground.tscn`

The player begins seated. F5 interior mirror, F6 left mirror, F7 right mirror, F1 forward, and Backspace removes or rebuilds the front wall that supports the interior mirror. Red and blue obstacles stand on the left and right respectively behind the RV. F8 engine bay, then E to open the hatch. F9 ramp, F11 night with work and maintenance lights on, F3 cabin view, and F12 production wheel-driven replay. Lighting and gauge brightness are controlled together from the console. Test camera positioning is for observation and does not indicate that the player walked there.

## Weather verification

The three sand scenarios use seed 42 and face the same riverbank. Select **Forest to sand** to drive from the birch grove through the transition. Use Space to release the parking brake and W to accelerate. Steer around the trees toward X 5066, Z 6969 and turn back before the drop. **Deadwood** starts on foot among the dunes. Compare the ripples, dry footfalls and creaks with the wind at calm and strong. **Deadwood fog** starts in the driver seat on a fresh approach with moderate fog and the natural giant encounter enabled. Listen for the melody before the figure becomes visible. The encounter cell can be spent in clear weather, so use the scenario restart for another approach.

[weather_playground](../../tests/playgrounds/weather_playground.tscn) parks an RV on the generated world's road and starts at overcast noon with strong wind. Use production controls to walk, board, and drive. Dust storm uses clear skies, gale winds, and the driest landform, with a sandstorm already active at startup. Thunderstorm starts in heavy rain at dusk. The strike buttons set off a close, visible or distant strike one second later, in front of the view or behind it. Close the menu to watch the flash, then listen for the thunder. Board the RV and repeat to compare the sound under its roof. Use the Playground tab for weather, time, wind strength, landform, and roof removal. Only Deadwood fog keeps monsters. Weather stays fixed until natural progression is enabled, while the clock runs so gusts can vary.

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/weather-playground.log res://tests/playgrounds/weather_playground.tscn
uv run scripts/agent/launch-godot.py -- --log-file .godot/weather-playground.log res://tests/playgrounds/weather_playground.tscn -- --scenario="Driver seat" --seed=7
```

- **Rain curtains.** Check near-field density, rain in front of distant woods and buildings, no exposed small column of rain when turning or moving, and rain visible outside the windows from the cabin. The height cache takes about half a second to fill the first time. After teleporting, rain stays off in unknown areas until the cache fills so it cannot leak through roofs.
- **Dust.** Check reduced visibility, matching sky and fog colors, sand particles and clumps moving with the wind, shelter in the cabin and under eaves, and visible headlight beams at night. In Dust tuning, Dust style selects sand curtains, distant clumps, and billows. The first option, Sheets only, matches the game. Billows require Forward+. Haze only keeps dust haze and fine sand. Use Landform to compare dust colors. Readouts show surge and gust-wall strengths. Sliders adjust haze distance, surge reach, beam scattering, curtains, gust walls, sun scattering, billows, and distant clumps live. Values represent full dust intensity. Log values prints current settings. Copy the accepted values back to the atmosphere profile.
- **Moonlight.** Moonlight is paused in the game; this scenario turns it on. `--scenario="Moonlit drive"` starts in the driver seat at 22:00 with the headlights off, a breeze and some cloud. Check that the road edge is readable at low speed, that the night turns almost black when a cloud covers the moon, and that the sky warns of it. The Moon section sets the cloud cover or returns it to the night's own, jumps to the next night, and tunes brightness, glow, fade and drift.
- **Fog and wind.** With Strength set to Natural, wind follows the weather fog amount. Medium and heavier fog permit at most a breeze. On cloudy or rainy days without weather fog, white mist in low roadside areas drifts downwind, frays into wisps, and thins as wind rises. This requires Forward+ with fog quality enabled. Distance fog stays in place. Ground mist shows the breakup and drift speed, the Ground mist tuning sliders adjust both, and Log values prints them together.
- `--capture` (for Claude) shoots the RV at 6, 12, and 20 m in Dust storm, then the front and back of the cabin, saves to `.godot/weather-captures`, and exits. With `--scenario=Thunderstorm` it shoots strikes at each distance instead. `--dust-tune=` takes values in slider order, with commas between values and semicolons between sets. `--hour=` sets the time and `--dust-style=N` selects Dust style.
- The log prints `WEATHER METRICS` every 5 seconds for weather, dust amount, submitted rain and sand particles, peak ray count, and mean frame time. Submitted particle counts are measured before occlusion. Wait at least one sample interval after switching weather before comparing.

## Split-Claw Raker (2.18 m)

`uv run scripts/agent/launch-godot.py --  --log-file .godot/raker-visual.log res://tests/playgrounds/raker_playground.tscn`

The new production monster pursues the production player. F6 deals damage and interrupts attacks, F7 kills, Space moves the player away, F8 cycles through 23 clips, F9 freezes at 60% of the clip, and R resets to AI. Player HP is raised for inspection.

### Raker vehicle pursuit and gaits

`uv run scripts/agent/launch-godot.py --  --log-file .godot/raker-vehicle-playground.log res://tests/playgrounds/raker_vehicle_playground.tscn`

Uses a production wheel-driven RV and the updated Raker on a flat 2.4 km road. The player starts seated. This playground raises player HP to 10000 and increases the monster's detection and disengagement ranges for repeat pursuit. F2 uses throttle and braking to hold speed. Vehicle power limits the actual speed and the RV is moved by physics. Add `-- --replay` to select a 36 km/h target automatically.

| Key | Action |
| --- | --- |
| W / S, A / D | Throttle/brake and steering |
| F1 | Return to the RV for manual driving |
| F2 | Cycle speed target through 0 / 18 / 36 / 61 / 90 km/h |
| F3 | Stop the RV |
| F4 | Overview, monster close-up, and side view |
| F5 | Exit to test pursuit on foot |
| F6 | Respawn the monster behind the RV, end preview, and restore AI |
| F7 | Deal 10 damage to observe interruption |
| F8 / F9 | Cycle idle/walk/run/sprint in the open area beside the RV, or pause/resume |
| F10 | Wheel-driven S-turn replay at a 36 km/h target. Press again to stop automatic steering |
| R | Reset the entire scene and vehicle |

The screen shows vehicle speed, monster speed, gait, animation, and distance. First use F2 to check low-speed catch-up, then select 90 km/h to observe the 64.8 km/h sprint cap. A/D still steer while cruise control is active. When the monster reaches the RV, press F6 to retry. In preview, use F4 side view to check the hunched back and neck, and F6 to restore AI. Add `-- --preview` to start at the idle pose or `-- --turns` to start the turn replay. An infinite colliding floor prevents falling off the road, and going beyond the road bounds resets automatically. Check the scene and controls manually. There is no dedicated automated test.

`uv run scripts/agent/launch-godot.py --  --log-file .godot/raker-climb.log res://tests/playgrounds/rv_climb_playground.tscn -- --replay --raker`

The new monster and player climb the moving RV. F5 seats the player to trigger a roof smash, panel destruction, and a fall. Other shortcuts follow the RV climbing playground.

## Multi-floor interiors v2

## Tire punctures and spike strips

`uv run scripts/agent/launch-godot.py --  --log-file .godot/tire-playground.log res://tests/playgrounds/tire_puncture_playground.tscn`

F6 applies throttle to drive over a one-sided spike strip, then brakes progressively after 7 seconds. Add `-- --replay` to start automatically. 1–4 puncture front left, front right, rear left, and rear right respectively. R resets. Space starts the engine and toggles the parking brake. F7 selects reverse and F8 selects a forward gear for the test. W drives forward and S drives in reverse. The other key brakes and A/D steer. Uses production wheel drive and puncture logic. The screen shows each tire's durability and failed location. F6 is a test shortcut here and still saves in the production world.

Dedicated tests for the 16 tire combinations, handling and spike strip contact, repair, replacement and saves, and deterministic generation are no longer in the core list. Verify these separately when changing them.

<a id="raker-impact"></a>

## Raker vehicle impacts and ragdoll

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/raker-impact.log res://tests/playgrounds/raker_impact_playground.tscn -- --replay
```

Uses the production wheel-driven RV and Raker without preset vehicle speed or a direct call to the impact logic. 1–4 select a surviving head-on hit, lethal hit on a wounded target, offset impact, and light impact. R replays, Space starts, F4 switches close/overview, and F9 pauses or resumes. Add `--review` to pause 0.3 seconds after impact, and `--case=0` through `--case=3` to choose the initial case. The screen shows target cruise speed. Actual impact speed comes from the dashboard and log. The Raker starts the lethal case at 60 HP. After a survivor stands up, the test pauses its AI for inspection. Production resumes pursuit.

## Raker grab-bite playground

`uv run scripts/agent/launch-godot.py --  res://tests/playgrounds/raker_vehicle_playground.tscn -- --grab-ground --grab-seed=218`

`--grab-cabin` and `--grab-driver` start walking in the cabin and driving scenarios respectively. Select one of the three scenarios. F11 cycles through them, F12 retries, and F7 interrupts by dealing 10 damage to the monster. The test restores player HP to 100 and uses production AI, wheel physics, seats, collision, and grab-bite checks. The approach starts after 2 seconds of setup. Press and release Space repeatedly. Watch the HUD's 60% mark, camera, open mouth, and both hand contacts. F11/F12/F7 also work while grabbed in the playground.

Add `--grab-slow` to slow the entire playground to 0.1× for inspecting camera, hands, and bite. The grab still lasts 1 second of game time. Production and the default playground use normal time.

`--bite-review` pauses the scene before contact for checking face proximity and contact from both arms. F9 resumes, F12 retries, and F11 switches scenario. This review flag is playground-only.

`--grab-capture` takes a player view and side view at struggle, windup, lunge, bite, three head shakes, tear-away, and swallow. It writes to `.godot/raker-grab-captures/` and exits. Capture uses very slow time in place of a pause so animation and pose evaluation continue. Combine it with `--grab-wounded` and any of the three scenarios. Fixed frames show poses and cannot verify motion timing.

Add `--grab-wounded` to supply the minimum 60% presses through the production struggle interface and check the left-arm bite. The intact 100 HP player is bitten and shaken for about half a second. The tear-away leaves 50 HP and removes the left arm, restores input, and closes the struggle HUD. The camera watches the monster until the bite and then turns toward the tearing shoulder. On release it fades back from that view. A driver with both legs stays seated and regains one-handed control. If the left arm is already missing, the bite escalates to a lethal head bite. Combine with `--bite-review` to pause before contact. The log's `GRAB_RELEASE reason=bitten` indicates release from a bite, and other cancellation reasons are logged too. This option is playground-only.

Dedicated windowed tests for control after a bite on the ground, in the cabin, and in the driver seat were removed. Use the grab-bite playground above to check body displacement, horizontal and vertical look, throttle recovery, and restoring mouse capture after losing it during a grab. The current `test_raker_grab.gd` covers behavior, while OS mouse capture needs a windowed check. Below 60%, or with insufficient remaining HP, the original death rules still apply. Waiting to respawn is a separate state from being grabbed.

## Production player animation v021

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-animation.log res://tests/playgrounds/player_animation_playground.tscn -- --replay
```

Uses the production player and real input to replay idle, four-direction jogging and sprinting, and death and respawn during movement. Omit `-- --replay` for manual WASD/Shift. F1 looks down in first person, F2 shows external view, F3 runs the full replay, and Esc closes. Cameras are playground-only. Physics uses the project's 60 Hz setting. Captures go to `.godot/player-animations-v021/`.

Add `-- --jump` for a closer jump camera and press Space to jump manually. F3 replays standing, jogging, and sprinting jumps and captures ascent, descent, landing, and looking down under `.godot/player-animations-v021/jump/`. Use `-- --jump --replay` to replay automatically and exit. Jump height, speed, stamina, and physics tick follow the production controller.

### Player climbing animation close-ups

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-climb-desktop.log res://tests/playgrounds/player_climb_animation_playground.tscn -- --animation-review
```

Uses the production player and RV to replay climbing and descending the ladder, holding position through a vehicle turn, and stowing the hands on reaching the roof. F1 first person, F2 external, F3 replay, and Esc close. Captures go to `.godot/player-climb-animation/`. Repeating the run replaces files of the same name. The controller still moves the player directly to the standing point on the roof. Animation leaves the path and speed to the controller.

For both climbers, use `rv_climb_playground.tscn -- --replay` with `--animation-review` to hide the blue marker and watch the production model. The RV is frozen in a raised position, and replay starts beneath the interior ladder, matching `test_moving_rv_climbing.gd`. The manual starting point and production controller stay as configured.

Add `--camera-review` to recheck camera sync. It saves looking-down and level climbing views to `.godot/player-climb-animation/camera/`.

### Player driving animation

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/player-driving.log res://tests/playgrounds/player_driving_playground.tscn
```

Uses the production player and driver seat, hides the shell, and freezes the RV to review seated pose and contact with the controls. F1 centers steering, F2 turns left, F3 turns right, F4 cycles external, first-person, and side views, F5 toggles pedal input, and F6 shows or hides the full shell. This scene checks poses. Wheel-driven motion needs its own verification. Dedicated tests for steering direction and centering, rig contact, follow-camera posture, and seat lifecycle were removed. Check them in this scene.
