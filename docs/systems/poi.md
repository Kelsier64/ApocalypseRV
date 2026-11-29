# POI, Site, and Interior

Locations along highways and in the wilderness where loot can be scavenged: gas stations, roadside small sites, civilian shelters, military bunkers, and megashelters. This document explains what each site contains, how to enter and exit interiors, and their generation and save contracts. Where sites appear see [world](world.md#where-sites-appear), the two buildings at the start see [opening](opening.md), and the steps to add a POI see [POI Making](../guides/poi-authoring.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| POI Definition | One resource per POI: scene, type, placement, area, entrance | [PoiDefinition](../../world/poi_definition.gd), [POIConfig](../../world/poi_config.gd), `world/poi_definitions/` | |
| Site generation | Validate the definition and scene, place the site in the world, and register instance entrances separately with the transition manager | [POISpawner](../../world/poi_spawner.gd) | |
| Walkable Sites | Buildings that can be walked into: draw supplies on first visit, save the remaining items upon leaving | [WalkInSites](../../world/terrain/walk_in_sites.gd) | |
| Orbit Large Gas Station | Double arch spanning three fuel islands. The rear passenger service building has a breakfast counter, cold drink market, dispatch window, and receiving area. | [Site Scene](../../world/roadside_pois/orbit_plaza/plaza.tscn) | [Official Highway Playground](../../tests/playgrounds/production_gas_station_playground.tscn) |
| Mile End Rural Station | A folded panel roof shelter has a deactivated mechanical oil pump. Access can be made from the front to the rear loading yard. | [Small Station Scene](../../world/roadside_pois/mile_end/station.tscn) | [mile_end](../../tests/playgrounds/mile_end_playground.tscn) |
| Roadside Small Site | Six themes with three configurations each | [MinorSites](../../world/terrain/minor_sites.gd), [Asset Description](../../world/roadside_pois/README.md) | [minor_poi](../../tests/playgrounds/minor_poi_playground.tscn), [production](../../tests/playgrounds/production_minor_poi_playground.tscn) |
| Copy Transition | Enter an independent indoor world from the entrance, switch between connected interiors, and return to the outdoors | [PoiInstanceManager](../../world/instances/poi_instance_manager.gd) | [poi_instance](../../tests/playgrounds/poi_instance_playground.tscn) |
| Interior Assembly | Arrange rooms according to configuration, seal walls, bake navigation, place content, save and restore | [PoiInterior](../../world/instances/poi_interior.gd), [InteriorLayout](../../world/instances/interior_layout.gd), [InteriorProfiles](../../world/instances/interior_profiles.gd) | |
| Random Military Bunker | Multi-level room maze with depth-based supplies, caches, monsters, and a heavy jackpot | [BunkerContent](../../world/instances/bunker_content.gd), [BunkerCache](../../world/instances/bunker_cache.gd), [BunkerLighting](../../world/instances/bunker_lighting.gd), [Bunker Guide](../guides/bunker-interior.md) | [bunker](../../tests/playgrounds/bunker_playground.tscn) |
| Service Staircase and No-Light Column Hall | A side door in the interior leads to the staircase, which connects to another copy | [bunker_stair_access.gd](../../world/instances/bunker_stair_access.gd), `InteriorProfiles.STAIR_DESTINATIONS` | |
| Megashelter Exterior | A sealed, windowless building grown from a seed | [MegashelterPlan](../../world/megashelter/megashelter_plan.gd), [ModularMegashelter](../../world/megashelter/modular_megashelter.gd), [Exterior Guide](../guides/megashelter-exteriors.md) | [megashelter](../../tests/playgrounds/megashelter_playground.tscn), [world](../../tests/playgrounds/megashelter_world_playground.tscn), [viewer](../../tests/playgrounds/megashelter_viewer.tscn) |
| Megashelter Interior | A small public shelter on the ground floor | [MegashelterInteriorLayout](../../world/instances/megashelter_interior_layout.gd), [MegashelterInteriorContent](../../world/instances/megashelter_interior_content.gd), [Interior Guide](../guides/megashelter-interiors.md) | [interior](../../tests/playgrounds/megashelter_interior_playground.tscn) |
| Exploration Map | Rooms passed through are displayed as M in the interior | [interior_map.gd](../../world/instances/interior_map.gd) | |
| Room Kit | Shared components for rooms, door interfaces, furniture, supply points, and entrances | [world/poi_kit/](../../world/poi_kit/README.md) | |

Automatic Testing: [test_poi_transition_persistence.gd](../../tests/test_poi_transition_persistence.gd) covers transitions, cancellation, saving, megashelter interiors, and staircase connections; [test_world_contracts.gd](../../tests/test_world_contracts.gd) covers the generation contracts for off-road sites and megashelter exteriors; [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd) covers the save and load for bunkers and megashelters.

## Rules and values

### Two Types of POI

- **Walkable Site** (`WALK_IN`): The building is in the outdoor world, and you can walk into it to scavenge.
- **Copy Entrance** (`INSTANCE_ENTRANCE`): The outdoor has only an exterior and a door, and pressing E enters another independent indoor world.

| Site | Definition ID | Type | Appearance Location | Content |
|---|---|---|---|---|
| Bunker Entrance | `maintenance`, `warehouse`, `pump`, `research` | Copy Entrance | Main roadside stop, wilderness | Four appearances, all are random military bunkers |
| Orbit Large Gas Station | `orbit_plaza` | Walkable | Main roadside stop | Arch height, missing roof, sealed windows, dining seats or snack counter, shelf positions, waiting seats, and rear cargo areas determined by the seed. A breakfast counter always has a food item, and the kitchen, market, dispatch, and receiving areas each draw supplies, with the rear door drawing an oil can separately. |
| Abandoned Rural Station | `mile_end` | Walkable | Highway gap | Store width and depth, roof distance, sealed panels, and furniture vary with the site seed. The grocery shelves, tool tables, and military beds each have corresponding supplies. The rear door loading area draws an oil can separately. |
| Small roadside site | `roadside_<theme>_<0–2>` with themes `wreck`, `camp`, `shed`, `checkpoint`, `cargo`, and `rest` | Walk-in | Roadside. `camp` and `shed` also appear off-road | A small amount of supplies. `cargo` and `shed` may hide a Barrel Man |
| Civilian shelter | `civilian_shelter`, `courtyard_shelter` | Walkable | Only in the wilderness | Abandoned small concrete shelter with supplies |
| Megashelter | `modular_megashelter` | Instance entrance | Only in the wilderness | Ground floor public shelter, accessible to a bunker below |

When the general site type in the wilderness is drawn, the ratio of types is written in `OffroadSites._plan_site`: 40% is bunker entrance, 20% is civilian shelter (split evenly between the two types), 40% is camp or hut. Megashelter is scheduled separately.

### Site loot tables

After each marker's spawn check, its table draws from common, uncommon, and rare tiers, with weights of 75/22/3 by default. Empty tiers are skipped and each entry within a tier has equal weight. The table assets directly reference existing Item scenes, including named salvage with different recycling yields.

| Site | Typical contents | Rare finds |
|---|---|---|
| Wreck | Brake drums, mufflers, damaged vehicle parts, tire patches and flares | Engine Repair Kit |
| Camp | Food, household salvage, Propane Tank, Bandage, lightstick and Battery | Flashlight, Painkillers |
| Checkpoint | Pistol Ammo, radios, field phones, empty ammo crates, Gas Mask, ration and flare | Pistol, Military Radio Pack, First Aid Kit |
| Shed | Wire, household and vehicle salvage, Wheel, Duct Tape, Tire Patch Kit and Plastic Water Drum | Recovery Jack |
| Cargo | Metal salvage, empty ammo crates, Gasoline Can, Plastic Water Drum and Propane Tank | Battery |
| Rest | Coffee, peaches and light salvage, plus a guaranteed Canned Food at the food marker | Flashlight, Painkillers |
| Civilian shelters | Medical salvage, household items, food and Bandage | Shortwave Radio, First Aid Kit |
| Megashelter | Network rations, Bandage, medical and electronic salvage | Field Terminal, First Aid Kit |

Orbit uses separate kitchen, market, dispatch, and receiving tables. Cash Register and Field Telephone can appear at dispatch. Both receiving variants can draw a Vending Machine Core or Plastic Water Drum. Mile End's workshop stocks an Alternator and repair supplies, while its refuge can draw treatment supplies. Orbit's market and Mile End's snack shelf share a table with coffee and peaches. Orbit's breakfast counter always gets food. The stations' rear doors check separately for a Gasoline Can at their existing chances (33% at Orbit and 25% at Mile End).

Sites in the wilderness are placed based on natural ground height and random orientation, only the building area and outer walkable space are cleared, without roads, signs, or fences. Roadside sites face the road, with parking space left in front.

### Walkable site

- When first approaching, the site draws supplies based on the supplies inside the building. No restocking occurs afterwards.
- Bulky salvage rolls use a marked floor patch with room for the collision bounds and level support under the footprint. If the marker lacks a floor patch or fails the fit check, the roll is skipped.
- `cargo` and `shed` sites will have an extra barrel for cover, and based on the defined `enemy_count_range`, zero to two positions are drawn, each with `BarrelManSettings.MINOR_CHANCE` chance of being Barrel Man, otherwise empty. Orbit draws one candidate position in the receiving area, Mile End draws one in the side or backyard, using the same chance, and also has a regular barrel. The monster spawning rules for the site are to be redesigned, see [GDD Section 9](../../GDD.md#section-9).
- When the player leaves or the site's chunk is unloaded, all items and living monsters within the site's area are collected, including items the player has dropped. They are returned to their original state upon return. Vehicles and their contents are not considered part of the site.
- Gas pumps are scenery with no fueling function. Pickable gasoline cans are used according to general item rules.

The earliest Northline is preserved in [Independent Exhibition Hall](../../tests/playgrounds/gas_station_playground.tscn). The official generation has removed its definition. Local checkpoints containing old `gas_station` site records must restart the game.

### Entering and exiting instances

- Press E on the door facing the entrance. Players cannot operate during loading, and the screen displays `Preparing <name>...`.
- When players are indoors, the outdoor world continues to operate normally: RV continues to consume fuel and electricity, and external threats do not pause. Chunk streaming is centered on the entrance location.
- Indoor sounds can only be heard indoors. Each indoor area has its own echo: bunkers sound like small rooms, staircases like corridors, and the unlit hall and Megashelter like large halls.
- Indoors is another world, and monsters do not cross doors to chase out or in. Encounters with Black apparition indoors are described in [enemies](enemies.md#white-apparition-and-black-apparition).
- Press E on the EXIT at the indoor entrance to return to the outdoors, appearing in front of the building door. If blocked, find the nearest open spot outside.
- Press M to toggle the map, Page Up/Page Down to switch floors. The map only shows visited rooms, connections between rooms, and stairs.
- When re-entering the same instance, the room configuration, remaining supplies, contents of supply boxes, living monsters, and player left items are the same as when leaving. No restocking occurs, and dead monsters do not respawn.
- Saving is not possible with F6 indoors, see [saves](saves.md#when-saving-and-loading-are-available).

### Random military bunker

- **Scale**: New bunkers draw a target number of rooms and floors, within the range of `world/instances/catalog/bunker.tres`'s `min_rooms`, `max_rooms`, `max_floors`. Rooms extend outward from the entrance along door interfaces, and if interfaces are used up or stairs don't fit, the actual scale will be smaller than the target.
- **Room Types**: Entrance, stairs, and passage, corridor, small, medium, large, and hall as six types of common rooms. The proportion of each type drawn is specified in the same file's `group_weights`.
- **Jackpot**. The deepest eligible room with a usable placement gets one large item, drawn equally from an Upgraded Engine at 70% condition, a fully charged Large Capacity Battery, and an Oil Barrel with the maximum Unrefined Fuel yield.
- **Supplies**. Three equal bands divide the distance from the entry along room connections. Each visited supply room gets up to one, two, or three loose items by band. Caches hold one, two, or three items and draw from their depth table with bulky salvage excluded. The number of supply rooms and caches grows with the count of eligible rooms in each band. A Circuit Board Rack can only be rolled as loose deep-band loot. If its collision bounds cannot fit clear of furniture and doors, it is skipped.

| Depth | Tier weights (common/uncommon/rare) | Typical contents |
|---|---|---|
| Shallow | 85/14/1 | Scrap, empty ammo crates, Gas Mask and military rations |
| Mid | 72/26/2 | Chemical and electronic salvage, Bandage, portable lights, Pistol Ammo, Battery and Gasoline Can |
| Deep | 67/30/3 | Electronics, including the Military Radio Pack and Circuit Board Rack, plus First Aid Kit. Pistol and Painkillers share the rare tier. |
- **Supply Boxes**: Hold E for one second to take one item. If the backpack is full, items remain in the box.
- **Monsters**: Based on the number of rooms, one to four chances are obtained, with `BunkerContent.ENCOUNTER_CHANCE` chance of generating one per chance, so there may be none. Generated monsters must be far enough from the entrance (with a minimum distance along room connections and straight line). Generated monsters have `BarrelManSettings.BUNKER_CHANCE` chance of being Barrel Man, otherwise Raker.
- **Lighting**: Entrance and stairs have lights, other rooms have `BunkerLighting.DARK_FRACTION` chance of being dark. Indoors has no ambient light, and dark rooms require a flashlight. Which rooms are dark are determined by the seed, and remain the same on revisits.

### Maintenance stairs and unlit hall

- The ground floor of the Megashelter has a service steel door. There is a one-third chance for the bunker to have one. The door opens on a wall interface not connected to a regular room, and if no suitable position is found, there is no door.
- Behind the door is a stairwell, descending two turns and returning, with a door at the bottom leading to another instance: the bunker or the no-lantern hall, with a ratio of `InteriorProfiles.STAIR_DESTINATIONS`. The destination is determined by the seed, and revisiting does not change.
- The no-lantern hall is a large column hall without lights, no supplies are placed, and no bunker monsters are generated. There is another door leading to the next stairwell at the far end, so the downward path has no fixed end.
- Returning along the original path, one floor at a time, each door returns to the original entrance position. Each instance is saved separately.

### Megashelter

- **Shell**: A sealed, windowless building, with its size generated step by step from the seed, without a fixed planar template. The shell itself has no supplies or monsters. Specifications see [Shell Guide](../guides/megashelter-exteriors.md), materials see [Material Description](../../assets/materials/megashelter/README.md).
- **Interior Configuration**: Reception room, lobby, service corridor, plus three to five functional rooms (bedroom, medical, storage, dining, service, hygiene, selected randomly). The larger the shell area, the more functional rooms there are. When the area is large enough, larger room types are used. The formula is in `MegashelterInteriorLayout.generate`.
- **Content**. One supply cache contains a guaranteed ration and a Megashelter table draw. Two to four loose supplies alternate between rations and that table. Rations use 75/25 weights for Canned Food or Military Ration versus Energy Bar or Beef Jerky. A services room can hold one additional Circuit Board Rack if its floor has room. The Upgraded Engine is exclusive to the bunker jackpot among these two interiors.
- **Lighting**: Functional rooms have `MegashelterInteriorLighting.DARK_FRACTION` of the lights turned off, reception room, lobby, and corridors remain lit.
- **Exit**: The main and small doors in the reception room can leave.

### Not yet done

- Fuel pump's fueling or trading function.
- Floors of the Megashelter other than the ground floor.

## Implementation contracts

### Definition and Generation

- Each POI is a `PoiDefinition` resource, registered in `POIConfig.DEFINITIONS`. `kind` determines if it is walkable or a instance entrance, `placement_modes` determines if it can be placed on the roadside, in the wild, or both, and the two fields are unrelated.
- `POIConfig.GENERATION_IDS` is the selection order for the bunker entrance. Changing the order will make existing seeds select different entrances.
- `POISpawner.spawn_site` will issue a warning and give up, without returning to the default scene: unregistered ID, definition does not support this placement category, `PoiDefinition.validate` or `validate_scene` has errors, or instance entrance specifies an unregistered indoor profile.
- `validate_scene` requires the scene to have `Visuals`, `Collision`, `Furnishings`, `LootSpawns` four layers, and `Visuals` below cannot have collision or supply points. Walkable scene locations cannot contain entrances or `SubViewport`; instance entrances must have `PoiEntrance` and return points.
- Only instance entrances register with `PoiInstanceManager`. The save ID for the instance is the scene's stable ID (generation version, seed, and scene coordinates).
- `POIConfig.instantiate_site(site, include_visuals)` is the only entrance for building the appearance. The block itself and the navigation of adjacent blocks call it, so collision and range are definitely the same. The Megashelter applies `site.exterior_plan` here.

### Lifetime of Walkable Scene Locations

- `WalkInSites.activate` executes when the scene's block is loaded. Unrecorded scenes draw supplies and write to `WorldGenerator.outdoor_sites`; recorded scenes only restore the saved objects.
- Supplies, monster counts, and monster types each use their own random stream, and the domain of roadside main scene, roadside small scene, and wild scene are separate (see `activate`'s `rng_for` call).
- `WalkInSites.deactivate` executes when the block is unloaded, determining ownership by the scene's `bounds`, and using `WorldActorSnapshot` to hide objects.
- The first two buildings are placed with fixed content by `OpeningSiteContent.populate`, without going through supply points.
- Each record in `outdoor_sites` has `definition_id` and `content_version`. If the version and definition in the save file are different, the entire save file is rejected (`WalkInSites.validation_error`).
- The definition of `enemy_count_range` only takes effect in `cargo` and `shed` scenes (`WalkInSites._barrel_site`). Other definitions with filled values will not generate monsters.

### Instance Transition

- `PoiInstanceManager` has five states (`State`), and each transition takes an incrementing operation number. During the waiting period, if the number changes, the old process ends itself.
- When entering, create a `own_world_3d` of `SubViewport`, and assemble `PoiInterior` inside. Only after assembly is complete does the player node move in. Outdoor world nodes remain unchanged.
- Indoor view is displayed through the root window's `TextureRect`, and input is forwarded to the child window. When the indoor setting menu is opened, the composite layer is raised to a level above the menu.
- When switching between connected indoor areas, save the current indoor area first, and keep its view until the next indoor area is ready. The way back is recorded in `_route_stack`, and when leaving, retrieve it layer by layer.
- If the transition exceeds `transition_timeout_ms`, the player dies, or the assembly fails, go to `cancel_transition`: if already inside, save the indoor state, put the player back outdoors, and clear the temporarily built windows.
- When leaving, wait one frame to allow pickup and death settlement, then take a snapshot and write to `saved_instances`. Before releasing the indoor area, wait for navigation baking to complete.
- The saved ID of a sub-instance is composed of the upper-level ID with a suffix (see `enter_link` and `_stair_child_id`). Changing the suffix will cause mismatched sub-instances that have been explored.

### Indoor assembly

`PoiInterior.build` is done in sequence: check profile and saved data → obtain configuration → arrange rooms, apply lighting, seal unused door interfaces → create exits → bake navigation → open connecting doors → place content or restore supply boxes → restore items and monsters → check if content is reachable → activate monsters. If any step fails, return failure and cancel transition.

- **Configuration**: Use the saved configuration as is, never re-draw. Adding new room types or changing weights will not affect visited instances. `InteriorLayout.validate` checks room type version, floor, overlap, door interface alignment and connectivity. Unqualified configurations are rejected.
- **Room Type**: Parse with ID plus `content_version`. The position of door interfaces is only taken from markers in the room scene. Adding a normal room type only requires adding the scene and resources, no need to modify the generator.
- **Profile**: `InteriorProfiles.get_profile` only recognizes registered IDs, saved data cannot specify any resources. Staircases and hallways without light poles are passive profiles, no content is placed.
- **Navigation**: Baking source is static collision. After baking, publish a grid that will no longer change, wait for navigation areas and maps to synchronize, then confirm that each room can be reached from the entrance. Re-bake after placing supply boxes.
- **Content randomness**: Configuration, content, monster types, dark rooms, and maintenance door positions each use their own seeds, all derived from the configuration's seed. Dark rooms and maintenance doors use hash sorting to decide, do not consume randomness, and do not occupy save slots.
- **Content is placed only once**: Instances with saved data only restore, do not call `populate`; empty instances remain empty upon revisit.
- **Item ownership**: Items and monsters inside are attached under the indoor instance's `WorldEntities`. Only players and backpacks can move across worlds.
- **Maintenance doors**: Door positions must have standing clearance and be reachable from the entrance. If no suitable door position is found, do not place a door, the indoor area can still be entered normally (`_add_stair_access`, `bunker_stair_access.gd`). Megashelters recalculate door positions each time they are entered, while bunkers have door positions defined in the configuration's `stair_access`.

### Saving

F6 saves `PoiInstanceManager.saved_instances` into the checkpoint's `poi` field and `WorldGenerator.outdoor_sites` into the `outdoor_sites` field. `CheckpointSchema.poi_error` checks each instance's configuration, exploration records, content, and supply boxes according to `layout.profile`. The overall rules for saving are seen in [saves](saves.md).
