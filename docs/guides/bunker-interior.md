# Random Military Bunker: Room Creation and Save Contract

Military bunkers use layout v4 and v2 room definitions.

## Generation and Play

Outdoor Bunker Entrance and the [steel door of a relay station](../systems/poi.md#real-floors) share the same bunker generator, with each site independently saved. New visitors draw 30–60 modules and 1–3 floors as targets. Entrance, passage, and stairs are counted toward the total. No boundary plane, all interface candidates are exhausted and the process stops, allowing fewer than 30 rooms. Each floor shares a common room pool, extending to underground B1/B2/B3, and fewer floors are retained if no valid cross-floor placement is found. No mandatory main path, zones, or locked shortcut. Layout v4 stores collapsed loop sockets. The remaining connections determine exploration, encounters and loot depth. Saved v3 bunker layouts are rejected.

Press E on the exit door of the entrance room to return to the location where you entered the bunker. When coming from the Megashelter, you return to the B1 staircase platform. When coming from outdoors, you return to the ground level. M shows the explored map, Page Up/Down switches floors, and unexplored rooms are not displayed. The map only retains floor, room outline, connections, and staircase icons, without internal room numbers. Scattered parts are picked up by short-pressing E. The deepest eligible room has a large jackpot to carry back to the RV. The pool includes an Upgraded Engine at 70% condition, a charged Large Capacity Battery, and a full Oil Barrel. 2026-11-08 Removed permanent room names, room counts, exploration counts, target positions, and return/button instructions in copies. Load and failure messages are only used for transitions. The outdoor world continues to run. Items brought in and dropped by players can be saved, and outdoor F6/F9 uses checkpoints (path see `Checkpoint.PATH`). Scattered/fixed items in copies return to storage upon unloading, and direct disk saving within copies is not supported.

First visits draw loose loot from three tables by distance along room connections. Check shelves and worktables for small supplies and the floor for bulky pieces. A seeded draw places encounters in rooms beyond the entrance. Dark rooms can hold a waiting Black Apparition or a Raker. Storage, workshop and mechanical rooms sometimes hold a single oil barrel to carry out, and some of those are a Barrel Man. [POI loot and encounter rules](../systems/poi.md#random-military-bunker)

## Service stairs and unlit column hall

Upon first entering the bunker, an independent seed determines a one-third chance to attempt placing a maintenance steel door. The door position is selected from unconnected interfaces of general rooms, must have standing clearance, be walkable from the entrance to the door, and have unobstructed interaction view. Press E to enter the maintenance stairs, go down two turns of the return stairs, and then proceed through the drawn copy from the bottom door.

The independent staircases of the bunker, column hall, and Megashelter share a destination table, currently weighted at 75% for the bunker and 25% for the unlit hall. The column hall is a 36 × 30 m concrete space with a clear height of 12 m under the beams, with 20 square columns spaced 6 m apart. Another maintenance door at the far end of the column hall leads to the next staircase. The column hall is illuminated by flashlights, with near-range grayscale using the shared indoor settings.

When a door is successfully placed in the bunker, the layout writes the room index and interface ID to `stair_access`. The staircase layout is individually written to `stair_destination`, allowing return visits to use the same destination. Existing staircases with subsequent copy saves retain the original connections. Each copy individually saves exploration progress and dropped items, allowing players to return floor by floor along the same path.

## Abandoned Scenarios and Lighting

New visits use room `content_version=2`, located at `world/poi_kit/rooms/bunker/v2/`; the loading support for the original 16 content_version=1 scenarios has been removed. Dimensions, interfaces, and category weights remain unchanged. Small rooms are for guards/supplies/medical storage, medium rooms are for bedrooms/disposal rooms, large rooms are for warehouses/repair workshops, and the hall is for command/mechanical filtration/evacuation living areas. Entrance and stairs are added with labels and emergency facilities.

`BunkerLighting` applies the current content_version=2 room type: after excluding entrance and stairs, the lighting is turned off for 60% of the actual general modules, rounded to the nearest whole number. Including passage/corridor. Each room is determined by saved seed, ID, and fixed `bunker-lights-v1` sorting, prohibiting changes to this version's algorithm that would cause old bunkers to redraw lighting. Light tubes use independent non-light emitting materials, without modifying shared lit materials. Lit rooms use shadows to avoid wall penetration.

2026-11-03: Environmental base light is zeroed, lighting uses local attenuation and soft shadows to form light pools, Forward+ increases contact occlusion. Dedicated [Indoor Grayscale Settings](../../world/instances/interior_dark_adaptation.tres) are darker than outdoor, retaining darker outlines up close, and stopping supplemental lighting at 3 m. Areas not lit by lights are nearly pitch black, requiring flashlights for navigation. Existing lit/unlit selection, flashlight battery, and save format remain unchanged. Parameters and validation commands see [Grayscale Guide](night-vision.md#short-range-grayscale-and-darkness-in-instances).

Pick up a flashlight with E, select it and right-click to toggle it. Flashlights can appear in deep bunker rooms and camps, and are craftable at the workbench. Fully charged illumination lasts 300 seconds. It recharges only in the RV's [charging dock](../systems/items.md#charging-dock). Lighting turns off when switching, retracting, discarding or storing in the warehouse, and stops illumination and power consumption during UI transitions, death, or seating. If being used and caught by Raker before, the light continues to illuminate the monster's face and consumes power during the catch and bite. A generator restores working lamps on its floor. Broken lamps stay dark on return visits. Large engines use the same selection locking, and transportation return requires following the dim light and entrance/stair illumination. Remaining power follows the Prop saving process.

Set a room type's paint, floor and wear in `FINISHES` of [bunker_room_finish.gd](../../world/instances/bunker_room_finish.gd), its furniture in `ROOMS` of [bunker_room_furniture.gd](../../world/instances/bunker_room_furniture.gd), its ceiling runs in `RUNS` of [bunker_room_dressing.gd](../../world/instances/bunker_room_dressing.gd) and its tube colour in `ROOM_TONES` of [bunker_lighting.gd](../../world/instances/bunker_lighting.gd). A type missing from the finish, ceiling and tube tables gets the corridor look. Walls, ceilings and floors in a room scene must use the v2 `concrete`, `paint` and `floor` materials, because the finish replaces exactly those. Do not model broken plaster in the scene. The shader draws it.

16 types of room configurations share dual-tube protective mesh lights, which switch only the light tube material and light source when the lights are turned off. Cabinet, bed, control console, and electromechanical equipment use imported models. Models for blast doors, supply boxes, tables, cargo boxes, grates, and pipelines are concentrated in [Bunker Accessories](../../assets/models/bunker_fittings/README.md), which records the inspection scope for this round. Collision for furniture is managed by the outer scene, and the full width of door openings and 2 meters inside the door must maintain clear space. The supply box body and lid are separated, and the search state is controlled by `Visuals/LidPivot` to open the lid.

## First batch of modules

| Classification | Size m | Variants | Classification Weight |
|---|---|---|---|
| passage | 3×6 | 2 | 18 |
| corridor | 3×12 | 2 | 12 |
| small | 6×6 | 3 | 25 |
| medium | 6×9 | 2 | 22 |
| large | 9×12 | 2 | 15 |
| hall | 12×18 | 3 | 8 |
| entry | 6×6 | 1 | Exclusive |
| stairs | 6×9 switchback, 7.5×7.5 open well, 6×12 straight | 3 | Cross-layer Attempt |

Passageway clear height 3 m, ordinary room 3.6 m, hall 4 m. Initial floor distance 4.5 m. Stair rooms are 7.5 m high and span two floors. [bunker_stairs.gd](../../world/poi_kit/rooms/bunker/bunker_stairs.gd) generates their structure from the scene's `layout` and door sockets: ramp collision under visible steps, landings, parapets and railings taller than a standing jump. The scene holds the doors, route markers and lamps. A new layout must also set `bay`, `bay_size`, `shaft` and `shaft_low` and register its visible soffits, which tell [bunker_stair_variation.gd](../../world/instances/bunker_stair_variation.gd) where props, pipes and cables may go. Its prop lists are `SUPPLIES` and `CLUTTER`. Compare seeds in the [bunker playground](playgrounds.md)'s `Stairs` scenarios. Floor surface is the room origin Y=0, floor below 0.25 m; +X East, -Z North, root node maintains unit scaling.

Wall thickness 0.24 m, **the entire wall must be within its occupied range**. Adjacent rooms do not place visible faces on the same plane. Unconnected interfaces are filled with concrete walls and continue the lower half paint, removing the original door frame. Interfaces selected as duty staircase entrances have an interactive steel door installed in front of the sealed wall. Basic furnishings avoid full door width and 2 m inside door entry area.

## New room type: only change scene and resources

1. Copy `world/poi_kit/rooms/bunker/`'s nearby `.tscn`, set new `room_id`, `footprint: Vector2` (metres), `clear_height`. 7.5×15 m is legal and not restricted by 3 m or integer grid limits.
2. Synchronize editing actual wall panels, collision and furniture, retaining Visuals/Collision/DoorSockets/Furnishings/Walkway. Replace Visuals/Model GLB, do not put collision into replaceable appearance.
3. `PoiDoorSocket` origin is at the center of the door bottom, local -Z outward, Y upward. Set stable socket_id, complete transform, opening and interface_type. First batch is `bunker_240`/2.4×2.8 m. Supports offset doors and multiple doors on the same wall, interfaces need to leave wall corner thickness and actual capsule clear space. `frame_nodes` points to a purely visual door frame that can be removed when sealing the wall.
4. Create `InteriorRoomDefinition` resource: stable id, content_version, PackedScene, role (ordinary/entry/stairs), selection_group, weight, enabled. Dimensions and joints are directly read from the scene, no coordinate duplication.
5. Register to `world/instances/catalog/bunker.tres`. When adding a classification, add weight to group_weights. First draw classification then draw variant, adding a variant does not increase the initial selection probability of the entire category. Room types with weight=0 or enabled=false do not participate in generation, does not represent providing old save compatibility support.
6. Execute Profile.validate, layout testing and preview. Ordinary room Walkway first Marker is a walkable navigation anchor point. Entry must provide Walkway/Spawn and Walkway/Exit. Staircase up and down sockets must match Profile floor distance.

Complete occupancy is a rectangular AABB from floor to ceiling. L-shaped/concave rooms can use conservative bounding box, cannot put other rooms into concave corners. 90° rotation is calculated by interfaces. Adding size, ordinary room and classification does not change the generator. New movement mechanisms like elevator and climbing need separate programming.

7.5×15 m, same wall double doors and new classification were previously tested as independent fixtures. This fixture and its specific self-test have been removed. New room types should be copied from official modules and complete the above checks, current automatic coverage see [Test Guide](../../tests/README.md).

First batch of old room type generators have been removed with compatibility assets. Currently directly edit current scene/Resource.

## Generation and saving boundaries

`InteriorLayout` only generates serializable manifest. Randomly select points from expandable sockets, list non-repeating candidates by group/variant weights, check each available interface, complete 3D occupancy and floor. Single candidate failure continues, single interface exhaustion continues other interfaces. Staircases have 20% chance to prioritize, increase priority when approaching room budget. Atomically add with new floor first room, total two modules. Aligned remaining interfaces are connected into natural loop at the end.

`PoiInterior` Use the same manifest to assemble actual collision, wait for navigation baking, region and map synchronization, and confirm that each room anchor is reachable before returning control. Resource shortages, illegal content, and baking failures will trigger transition cancellation and restoration, and cannot pretend to have fewer rooms. Normal departure and cancellation during waiting period will retain indoor progress before letting players return to the main world.

Save version, profile, seed, target_rooms, target_floors, floor_spacing, each room's id/definition/content_version/transform/connections, as well as links/edges with socket ID, explored rooms, actors and content. Validate by checking version, orthogonal rotation, floors, 3D repulsion, interface alignment, overall connectivity, and content snapshot, without re-drawing based on current seed. Save remaining scattered items, living enemies, jackpot identity and replaced drum slots with stable IDs. Taken resources and dead monsters are not replenished. Adding new room types, changing enabled or weight does not alter saved layouts.

Check current content version and layout when changing size, collision, connections, or furniture pathways. If incompatible, request a restart, without retaining old resources or providing migration. Checkpoints only accept current `Checkpoint.VERSION`, `generation_version`, and current content_version=2 room types. Unknown, missing, or damaged data is directly rejected. Bunker layout version (`InteriorLayout.BUNKER_VERSION`) and checkpoint version are independent.

## Preview and Acceptance

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/bunker.log res://tests/playgrounds/bunker_playground.tscn -- --seed=42 --rooms=12 --floors=3
uv run scripts/agent/launch-godot.py -- --log-file .godot/bunker-replay.log res://tests/playgrounds/bunker_playground.tscn -- --seed=42 --rooms=12 --floors=3 --replay
uv run scripts/agent/launch-godot.py -- --log-file .godot/bunker-main.log res://tests/playgrounds/poi_instance_playground.tscn -- --replay
uv run scripts/test.py --test-filter test_poi_transition_persistence.gd
```

Current automatic entrance only checks POI transition cancellation and saving. Layout, seed scanning, and full indoor pathway specialized self-testing have exited core list, and need to be verified separately as per the scene above. F1 walk, F2 overview, F3 lift roof (collision preserved), F5 continuous input transport playback, R rebuild, F8 screenshot. Commands without providing rooms/floors are randomly generated based on seed. Playback testing engine validates large transport.
