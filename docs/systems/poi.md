# POI, Site, and Interior

Locations along roads and in the wilderness where loot can be scavenged: gas stations, roadside small sites, civilian shelters, military bunkers, and megashelters. This document explains what each site contains, how to enter and exit interiors, and their generation and save contracts. Where sites appear see [world](world.md#where-sites-appear), the two buildings at the start see [opening](opening.md), and the steps to add a POI see [POI Making](../guides/poi-authoring.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| POI Definition | One resource per POI: scene, type, placement, area, entrance | [PoiDefinition](../../world/poi_definition.gd), [POIConfig](../../world/poi_config.gd), `world/poi_definitions/` | |
| Site generation | Validate the definition and scene, place the site in the world, and register instance entrances separately with the transition manager | [POISpawner](../../world/poi_spawner.gd) | |
| Walkable Sites | Buildings that can be walked into: draw supplies on first visit, save the remaining items upon leaving | [WalkInSites](../../world/terrain/walk_in_sites.gd) | |
| Orbit Large Gas Station | Double arch spanning three fuel islands. The rear passenger service building has a breakfast counter, cold drink market, dispatch window, and receiving area. | [Site Scene](../../world/roadside_pois/orbit_plaza/plaza.tscn) | [Official Highway Playground](../../tests/playgrounds/production_gas_station_playground.tscn) |
| Mile End Rural Station | A folded panel roof shelter has a deactivated mechanical oil pump. Access can be made from the front to the rear loading yard. | [Small Station Scene](../../world/roadside_pois/mile_end/station.tscn) | [mile_end](../../tests/playgrounds/mile_end_playground.tscn) |
| Roadside Small Site | Six themes with three layouts each. Sheds, checkpoints and cargo sites also vary by seed | [SitePlanner](../../world/terrain/site_planner.gd), [Asset Description](../../world/roadside_pois/README.md) | [minor_poi](../../tests/playgrounds/minor_poi_playground.tscn), [production](../../tests/playgrounds/production_minor_poi_playground.tscn) |
| Instance transition | Enter a separate indoor world, traverse linked interiors, and return to the outdoors | [PoiInstanceManager](../../world/instances/poi_instance_manager.gd) | [poi_instance](../../tests/playgrounds/poi_instance_playground.tscn) |
| Interior Assembly | Arrange rooms according to configuration, seal walls, bake navigation, place content, save and restore | [PoiInterior](../../world/instances/poi_interior.gd), [InteriorLayout](../../world/instances/interior_layout.gd), [InteriorProfiles](../../world/instances/interior_profiles.gd) | |
| Random Military Bunker | Multi-level room maze with depth-based loose supplies, monsters, and a heavy jackpot | [InteriorContentGenerator](../../world/instances/interior_content_generator.gd), [Bunker rules](../../world/instances/catalog/bunker/content.tres), [BunkerLighting](../../world/instances/bunker_lighting.gd), [Bunker Guide](../guides/bunker-interior.md) | [bunker](../../tests/playgrounds/bunker_playground.tscn) |
| Service stairs and unlit column hall | Linked interiors extend the route below bunker and Megashelter service doors | [bunker_stair_access.gd](../../world/instances/bunker_stair_access.gd), `InteriorProfiles.STAIR_DESTINATIONS` | |
| Megashelter Exterior | A sealed, windowless building grown from a seed | [MegashelterPlan](../../world/megashelter/megashelter_plan.gd), [ModularMegashelter](../../world/megashelter/modular_megashelter.gd), [Exterior Guide](../guides/megashelter-exteriors.md) | [megashelter](../../tests/playgrounds/megashelter_playground.tscn), [world](../../tests/playgrounds/megashelter_world_playground.tscn), [viewer](../../tests/playgrounds/megashelter_viewer.tscn) |
| Megashelter Interior | A small public shelter on the ground floor | [MegashelterInteriorLayout](../../world/instances/megashelter_interior_layout.gd), [MegashelterInteriorContent](../../world/instances/megashelter_interior_content.gd), [Interior Guide](../guides/megashelter-interiors.md) | [interior](../../tests/playgrounds/megashelter_interior_playground.tscn) |
| Exploration map | Press M indoors to show visited rooms | [interior_map.gd](../../world/instances/interior_map.gd) | |
| Room Kit | Shared components for rooms, door interfaces, furniture, supply points, and entrances | [world/poi_kit/](../../world/poi_kit/README.md) | |

Automatic Testing: [test_poi_transition_persistence.gd](../../tests/test_poi_transition_persistence.gd) covers transitions, cancellation, saving, megashelter interiors, and staircase connections; [test_world_contracts.gd](../../tests/test_world_contracts.gd) covers the generation contracts for off-road sites and megashelter exteriors; [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd) covers the save and load for bunkers and megashelters.

## Rules and values

### Two Types of POI

- **Walkable Site** (`WALK_IN`): The building is in the outdoor world, and you can walk into it to scavenge.
- **Copy Entrance** (`INSTANCE_ENTRANCE`): The outdoor has only an exterior and a door, and pressing E enters another independent indoor world.

| Site | Definition ID | Type | Appearance Location | Content |
|---|---|---|---|---|
| Bunker Entrance | `maintenance`, `warehouse`, `pump`, `research` | Copy Entrance | Main roadside stop, wilderness | One [seeded entrance](#bunker-entrance) for all four, all are random military bunkers |
| Orbit Large Gas Station | `orbit_plaza` | Walkable | Connected supply slot | Arch height, missing roof, sealed windows, dining seats or snack counter, shelf positions, waiting seats, and rear cargo areas determined by the seed. A breakfast counter always has a food item, and the kitchen, market, dispatch, and receiving areas each draw supplies, with the rear door drawing an oil can separately. |
| Mile End rural station | `mile_end` | Walkable | Connected supply slot | Store dimensions and furnishing variants follow the site seed. Grocery shelves, the workshop, the refuge, and the outside delivery area have separate loot markers. |
| Small roadside site | `roadside_<theme>_<0–2>` with themes `wreck`, `camp`, `shed`, `checkpoint`, `cargo`, and `rest` | Walk-in | Roadside or spur. `camp` and `shed` also appear in wild slots | A small amount of supplies. For `shed`, `checkpoint` and `cargo` the seed also decides mirroring, damage, dressing and where the supplies lie (see [seeded sites](../../world/roadside_pois/README.md#seeded-sites)). `cargo` and `shed` may hide a Barrel Man |
| Civilian shelter | `civilian_shelter`, `courtyard_shelter` | Walkable | Roadside, spur or wild slots | Abandoned small concrete shelter with supplies |
| Megashelter | `modular_megashelter` | Instance entrance | Relay station, one per relay group | Ground-floor public shelter. Its service stair can lead to a bunker or an unlit column hall |

[SitePlanner](../../world/terrain/site_planner.gd) rolls each slot's role first. A connected slot is a supply stop (fuel station) 22% of the time, a deep site (bunker entrance) 13%, and a scavenging site otherwise. A wild slot is deep 13% of the time and scavenging otherwise. The planner then picks a definition with that role whose `access_modes` allow the slot, weighted by `PoiDefinition.weight`; a definition allowed both roadside and on a spur goes roadside 65% of the time. Up to 24 positions are tried per slot, and placement can still reject the candidate. Megashelters appear only as relay stations. Civilian and courtyard shelters share the same access and weight, so they split shelter rolls evenly.

### Site loot tables

After each marker's spawn check, its table draws from common, uncommon, and rare tiers, with weights of 75/22/3 by default. Empty tiers are skipped and each entry within a tier has equal weight. The table assets directly reference existing Item scenes, including named salvage with different recycling yields.

| Site | Typical contents | Rare finds |
|---|---|---|
| Wreck | Brake drums, mufflers, damaged vehicle parts, tire patches and flares | Engine Repair Kit or Winch |
| Camp | Food, household salvage, Propane Tank, Bandage, lightstick and Battery | Flashlight, Painkillers |
| Checkpoint | Pistol Ammo, radios, field phones, empty ammo crates, Gas Mask, ration and flare | Pistol, Military Radio Pack, First Aid Kit |
| Shed | Wire, household and vehicle salvage, Wheel, Duct Tape, Tire Patch Kit and Plastic Water Drum | Recovery Jack |
| Cargo | Metal salvage, empty ammo crates, Gasoline Can, Plastic Water Drum and Propane Tank | Battery |
| Rest | Coffee, peaches and light salvage, plus a guaranteed Canned Food at the food marker | Flashlight, Painkillers |
| Civilian shelters | Medical salvage, household items, food and Bandage | First Aid Kit |
| Megashelter | Network rations, Bandage, medical and electronic salvage | Field Terminal, First Aid Kit |

Orbit uses separate kitchen, market, dispatch, and receiving tables. Cash Register and Field Telephone can appear at dispatch. Both receiving variants can draw a Vending Machine Core or Plastic Water Drum. Mile End's workshop can draw an Alternator or repair supplies, and its refuge can draw treatment supplies. Orbit's market and Mile End's snack shelf share a table with coffee and peaches. Orbit's breakfast counter always gets food. Separate Gasoline Can rolls run at the Orbit freight marker (33%) and Mile End delivery marker (25%).

Sites in the wilderness are placed based on natural ground height and random orientation, only the building area and outer walkable space are cleared, without roads, signs, or fences. Roadside sites face the road, with parking space left in front.

### Walkable site

- On first activation with the owning chunk, the site rolls loot from the building's markers. Revisits restore its saved contents.
- Bulky salvage rolls use a marked floor patch with room for the collision bounds and level support under the footprint. If the marker lacks a floor patch or fails the fit check, the roll is skipped.
- Cargo and shed sites roll zero to two enemy positions. Orbit and Mile End each use one candidate marker. Each candidate rolls `BarrelManSettings.MINOR_CHANCE` for a Barrel Man, and these sites also place a regular decoy barrel. See [GDD Section 9](../../GDD.md#section-9) for the planned encounter redesign.
- On chunk retirement, the site snapshots eligible items and living monsters inside its bounds, including dropped items. Revisits restore those actors. Vehicles and their contents have a separate lifecycle.
- Gas pumps are scenery with no fueling function. Pickable gasoline cans are used according to general item rules.

### Entering and exiting instances

- Press E on the door facing the entrance. Players cannot operate during loading, and the screen displays `Preparing <name>...`.
- When players are indoors, the outdoor world continues to operate normally: RV continues to consume fuel and electricity, and external threats do not pause. Chunk streaming is centered on the entrance location.
- Audio follows the active listening world. Interiors provide profile-specific reverb and may supply a room tone.
- Indoors is another world, and monsters do not cross doors to chase out or in. Encounters with Black apparition indoors are described in [enemies](enemies.md#white-apparition-and-black-apparition).
- Press E at the interior exit to return outdoors. The manager tries the return marker and a short series of positions outward from it, checking ground and player clearance. It also checks a higher fallback with the same ground and clearance tests. If every landing is blocked, the player stays indoors and can retry the exit.
- Press M to toggle the map, Page Up/Page Down to switch floors. The map only shows visited rooms, connections between rooms, and stairs.
- When re-entering the same instance, the room configuration, remaining supplies, living monsters, and items left by the player are the same as when leaving. No restocking occurs, and dead monsters do not respawn.
- Saving is not possible with F6 indoors, see [saves](saves.md#when-saving-and-loading-are-available).

### Bunker entrance

- A grassed mound is cut open at the front. Two retaining wings hold the soil back and lead to a steel blast door, with a caged lamp that always works above it.
- The site seed draws the mound, the angle and top of each wing, the portal, one of three door types and its paint, the air shafts, an optional radio mast, the guard rail and the damage. One wing may have collapsed and spilled soil and rubble into the cut.
- The straight way in and the door always stay clear. Players and monsters can walk up the mound. Its soil takes the colour of the ground around it, and sand or ash ground grows dry stems instead of grass.
- The entrance holds no supplies or monsters.

### Random military bunker

- **Scale**: New bunkers draw a target number of rooms and floors, within the range of `world/instances/catalog/bunker.tres`'s `min_rooms`, `max_rooms`, `max_floors`. Rooms extend outward from the entrance along door interfaces, and if interfaces are used up or stairs don't fit, the actual scale will be smaller than the target.
- **Room types.** The layout draws from hand-furnished entrance, stairs, passage, corridor, small, medium, large, and hall scenes. The catalog's `group_weights` control the draw. The dormitory has two bunk beds with four berths, and the medical room has three cots.
- **Stairs.** Every pair of floors is joined by one stair room. The layout draws a switchback, an open well or a straight flight with equal weight. A switchback hides one flight from the other, a well lets both floors see each other, and a straight flight gives no cover. Dark recesses sit under the upper flights and landings. Rails cannot be jumped. The seed picks what fills the space below (nothing, supplies, leaking pipes or clutter) and varies broken treads, cracks, stains, conduit, riser pipes and hanging cables. The supplies are scenery. [Builder](../../world/poi_kit/rooms/bunker/bunker_stairs.gd), [variation](../../world/instances/bunker_stair_variation.gd)
- **Jackpot.** The deepest eligible room with a usable placement gets one large item. The choices have equal roll weight: an Upgraded Engine at 70% condition, a fully charged Large Capacity Battery, or an Oil Barrel with maximum Unrefined Fuel yield.
- **Supplies.** Shortest paths from the entry divide rooms into three equal distance bands. The budget scales with eligible rooms in each band. A seeded room order distributes most supplies in ones or twos and reserves some rooms for stashes of three or more. The whole band is rolled first. Items then go to the rooms whose purpose suits them, such as medicine in the infirmary, without changing the totals or odds. Small items rest at a varied spot and angle in fitting furniture slots. Bulky salvage, jackpots and overflow lean against a wall or a solid piece of furniture that a walking path reaches. All items land on their collision bounds, with slender ones lying down. [Bunker content rules](../../world/instances/catalog/bunker/content.tres)

| Depth | Tier weights (common/uncommon/rare) | Typical contents |
|---|---|---|
| Shallow | 85/14/1 | Scrap, empty ammo crates, Gas Mask and military rations |
| Mid | 72/26/2 | Chemical and electronic salvage, Bandage, portable lights, Pistol Ammo, Battery and Gasoline Can. Rare finds include the Winch. |
| Deep | 67/30/3 | Electronics, including the Military Radio Pack and Circuit Board Rack, plus First Aid Kit. Pistol and Painkillers share the rare tier. |
- **Supply crates.** Bunkers and Megashelters generate loose supplies. The standalone crate and its hold-E interaction remain available for the trailer.
- **Monsters.** Bunker size gives one to four independent encounter rolls. Only the entry is excluded from the room draw. Shallow, mid and deep odds are 20%, 35% and 50%. The corresponding Black Apparition / Raker weights are 70/10, 40/35 and 15/65. A successful roll searches for a valid spawn of the selected species. Black Apparitions and Rakers start in dark rooms, away from doors. Bunker apparitions start on the map and use the existing gaze and light triggers.
- **Oil barrels.** Each storage, workshop and mechanical room has a 25% chance of one Oil Barrel, wherever `_place_item` finds a reachable spot. 30% of those are a Barrel Man standing in the same pose instead. Real ones are ordinary Oil Barrels: they can be carried, scrapped and detonated. These rolls are separate from the encounter rolls. [Bunker content rules](../../world/instances/catalog/bunker/content.tres)
- **Lighting.** The entrance and stairs are lit. The generator picks a rounded `BunkerLighting.DARK_FRACTION` of eligible rooms by seed and leaves them unlit. The bunker environment has zero ambient light. Each purpose has its usual tube colour, some rooms have odd replacement tubes, and output varies per tube. A few lit rooms run on red emergency wall lamps. They still count as lit.
- **Room character.** Every purpose has its own wall paint, wainscot, floor and overhead services. A seed sets how far the paint has peeled, how high damp has climbed, where concrete has broken away and which cables hang loose. Corridors have low concrete ribs. A thin haze and drifting dust show only where light reaches them.
- **Floor power.** Each of the first two floors has one standby generator. Placement prefers a mechanical hall, then a workshop, then another room with a clear approach. Press E holding a standard or large battery or a full Gasoline Can to consume it. Each previously unlit fixture has a seeded 30% chance of remaining broken. Working fixtures retain their flicker rules. [Facility settings](../../world/instances/bunker_facility_settings.tres)
- **Facility life.** Some lit fixtures have intermittent dips and outages. Ventilation fans sit in passages and rooms that need circulation. PA speakers serve the entrance, corridors, and shared rooms. Where an [Overprint](enemies.md#overprint) lives, their broadcasts also read out its number of units. Terminals sit in guard, medical, and command areas, with illuminated displays in lit rooms. Leaking pipes appear in storage and maintenance areas and drip all the time into a shallow cosmetic puddle.
- **Ceiling leaks.** Every flooded room and standing pool has water dripping into it, and some dry rooms have a leak over a small puddle. Drops gather, fall and splash at uneven intervals, and each one rings the water below. Concrete sources carry a damp stain and a lime tip; pipes and ducts just drip. A leak sounds quieter from outside its room and does not alert enemies. [Leak](../../world/instances/bunker_drip.gd) · [Puddle](../../world/instances/bunker_puddle.gd)

The [generator](../../world/instances/bunker_generator.gd) starts audibly on payment. Its starter fades into a short-range motor loop. Walking away or changing listening worlds stops the loop. Returning to a powered floor resumes only the motor. The startup is the only part that alerts nearby enemies.

Steam vents hiss before discharging. Their warning and jet recordings match the [phase durations](../../world/instances/bunker_hazard_settings.tres). Lower-floor pools slow movement and layer [splashes](../../assets/audio/bunker_hazards/README.md) over concrete footfalls. Restoring power energizes pools on that floor. Hanging live ends spark independently of the standby generators. Venting steam and falling rubble dust publish spatial indoor noise. Contact damage uses the player's injury system.

Some rooms below B1 are flooded wall to wall. The water is ankle deep, slows like a pool, and never carries current. Patches of grey-green skin float on black water. The thin film reflects the room, with froth, slime and old waterlines at the walls. Bodies moving through tear the skin, which closes from its edges over `skin_close_seconds`. Each [sucking step](../../assets/audio/events/player/step_mire.tres) lifts the water mesh at the boot and pushes a short fan of water in the direction of travel. The crest carries the film aside and bends reflections. Moving boots also kick up a few drops. Each drop follows an arc to a fixed spot in the room and starts a small ripple when it lands. Those ripples overlap and fade before the film closes. Up to two small bubbles rise at the outer edge of a boot only where it breaks intact film. Open water and fresh tears release no bubbles. Standing still holds a gap open without sending new ripples. Drops from the ceiling ring the surface and open a small hole in the film where they land. In a roomy flooded room part of the slab may have collapsed into a pit deeper than the player is tall. The skin, froth and bubbles ignore depth. In the gaps between them, light that reaches a shallow floor comes back as a faint brown glow, while a pit stays black under its reflections. A flashlight is what makes the difference readable in a dark room. A lit room shows a weaker version. Drifting silt frays the rim so it never reads as a clean line, and a tear in the skin opens the view for as long as it lasts. `bed_glow` and `murk` in the [water shader](../../world/poi_kit/materials/bunker/flood_water.gdshader) set how strong the glow is and how fast depth swallows it. Anything that steps in sinks: the player [drowns](player.md#death-and-respawn), a Raker or Barrel Man dies, and a Black Apparition disappears. Pits stay clear of the straight lanes from each door to the room center and of the straight line between every pair of doors (each as wide as a walking lane; a room where no pit then fits gets none), keep walkable floor on every side, never sit above another room, and never bake into the navigation mesh. Rooms with a generator stay dry, and rooms entered by a staircase get no pit. Loot stays out of pits and above the waterline. Floods draw from their own stream of the layout seed, so a revisit rebuilds the same ones. Chances, depth and pit size are in the [hazard settings](../../world/instances/bunker_hazard_settings.tres). [Flood](../../world/instances/bunker_flood.gd) · [Placement](../../world/instances/bunker_flood_placement.gd)

The bunker layout records up to one retired loop in `collapses`. Its sockets remain unavailable for service doors. Active links determine map connections, patrol neighbors and loot depth. The spanning tree reaches every room. Reentry restores the retired link record and reconstructs hazards from the saved seed. Perimeter hazards reserve a clear bypass during content placement: nothing with a collider, rubble from the retired loop included, stands in it. A fixture's empty use space and the dressing's flat debris may overlap it. [Layout](../../world/instances/interior_layout.gd) · [Placement](../../world/instances/bunker_hazard_placement.gd)

### Maintenance stairs and unlit hall

- The Megashelter ground floor and some bunkers have a service door. A bunker seed must pass a one-in-three check. Both entrances require an unused socket with a viable landing and path from the entry.
- A service door leads to a stairwell. The lower landing gives the bottom door its full approach clearance. That door leads to a bunker or unlit column hall, using `InteriorProfiles.STAIR_DESTINATIONS`. The stair destination is deterministic and reused on revisits.
- The unlit column hall is a passive interior with no supply or enemy population. Its far door leads to another stairwell. The chain can continue when a bunker has a service door.
- Returning along the original path, one floor at a time, each door returns to the original entrance position. Each instance is saved separately.

### Megashelter

- **Shell**: A sealed, windowless building in one of five [silhouette families](../guides/megashelter-exteriors.md#silhouette-families). The seed rolls its dimensions, arrangement and annexes, without a fixed planar template. The shell itself has no supplies or monsters. [Forest and undergrowth](world.md#relay-surroundings) crowd it on every side. Specifications see [Shell Guide](../guides/megashelter-exteriors.md), materials see [Material Description](../../assets/materials/megashelter/README.md).
- **Interior Configuration**: Reception room, lobby, service corridor, plus three to five functional rooms (bedroom, medical, storage, dining, service, hygiene, selected randomly). The larger the shell area, the more functional rooms there are. When the area is large enough, larger room types are used. The formula is in `MegashelterInteriorLayout.generate`.
- **Furniture.** [Station furniture](../../world/instances/megashelter_room_furniture.gd) furnishes every room but the dispatch room from its `ROOMS` table, with the layout seed and room ID. Working rooms stand in ranks. The hall is a makeshift refuge whose camps gather around the four piers. Nothing taller than `SIGHT_HEIGHT` stands in the quarter of the hall between the entrance and the dispatch room. The first candidate for the stairs door is reserved before furnishing. Built-in pieces (desk, counter, benches, stalls, piers) stay in `MegashelterRoom`, which lists them in `fittings` because its visuals are batched into room-sized meshes.
- **Ambience.** Rooms in the `LEAKS` table can hold one leaking pipe. It drips all the time, and the same [facility scheduler](../../world/instances/bunker_facility.gd) as the bunkers plays its knocks and falling clamps. The station's own ducts already supply air and speech, so there are no separate fans, speakers or terminals.
- **Content.** One ration-table draw and one general supply are guaranteed as loose items. The generator adds two to four loose items by functional-room area, alternating those tables, and places a Circuit Board Rack on the services room floor when it fits. The timed apparition still runs. [Megashelter content rules](../../world/instances/catalog/megashelter/content.tres)
- **Lighting**: Functional rooms have `MegashelterInteriorLighting.DARK_FRACTION` of the lights turned off, reception room, lobby, and corridors remain lit. Lit rooms draw the same seeded lamp faults as the bunkers, both on entry and after a repair restores power. Abandoned stations have no working lamps.
- **Exit**: The main and small doors in the reception room can leave.

### Not yet done

- Fuel pump's fueling or trading function.
- Floors of the Megashelter other than the ground floor.

## Implementation contracts

### Definition and Generation

- Each POI is a `PoiDefinition` resource, registered in `POIConfig.DEFINITIONS`. `kind` determines if it is walkable or a instance entrance, `placement_modes` determines if it can be placed on the roadside, in the wild, or both, and the two fields are unrelated.
- `POIConfig.GENERATION_IDS` is the selection order for the bunker entrance. Changing the order will make existing seeds select different entrances.
- `POISpawner.spawn_site` will issue a warning and give up, without returning to the default scene: unregistered ID, definition does not support this placement category, `PoiDefinition.validate` or `validate_scene` has errors, or instance entrance specifies an unregistered indoor profile.
- `validate_scene` requires `Visuals`, `Collision`, `Furnishings`, and `LootSpawns` layers. Collision and loot markers are not allowed under `Visuals`. Walk-in scenes prohibit transition nodes. Instance entrances require a `PoiEntrance` and return marker.
- Only instance entrances register with `PoiInstanceManager`. Their save keys use the stable site ID supplied by the placement plan.
- `POIConfig.instantiate_site(site, include_visuals)` is shared by outdoor spawning and adjacent chunk navigation. It applies `site.exterior_plan` to the Megashelter, and calls `configure(seed, include_visuals)` on definitions whose `exterior` is `FUEL` or `SEEDED`. Both copies of a site must produce the same collision.

### Bunker entrance assembly

- [BunkerEntrance](../../world/poi_kit/exteriors/bunker_entrance.gd) builds everything in `configure()` and moves `Entrance` and `ReturnPoint` to the drawn door. The terrain cannot be cut, so the mound stands on the level lot and its foot dips below it.
- The mound is a hollow shell with a mesh collider. Buried decks inside it keep navigation from baking a floor there.
- [ChunkGenerator](../../world/chunk_generator.gd) calls `dress_ground(field)` after spawning to tint the soil. Only the visible copy is dressed.
- [bunker_entrance_contracts.gd](../../tests/support/bunker_entrance_contracts.gd) checks the approach, the door's reach from the return point, bounds, matching collision copies and the buried decks.

### Lifetime of Walkable Scene Locations

- `WalkInSites.activate` executes when the scene's block is loaded. Unrecorded scenes draw supplies and write to `WorldGenerator.outdoor_sites`; recorded scenes only restore the saved objects.
- Supplies, monster counts, and monster types each use their own random stream, and the domain of roadside main scene, roadside small scene, and wild scene are separate (see `activate`'s `rng_for` call).
- `WalkInSites.deactivate` determines actor ownership by site `bounds` during chunk retirement and captures eligible actors with `WorldActorSnapshot` before freeing them.
- The first two buildings are placed with fixed content by `OpeningSiteContent.populate`, without going through supply points.
- Each record in `outdoor_sites` has `definition_id` and `content_version`. If the version and definition in the save file are different, the entire save file is rejected (`WalkInSites.validation_error`).
- `WalkInSites._barrel_site` limits outdoor enemy rolls to cargo and shed variants, Orbit Plaza, and Mile End. Other definitions can have enemy markers and an `enemy_count_range` without producing enemies.

### Instance Transition

- `PoiInstanceManager` has five states (`State`), and each transition takes an incrementing operation number. During the waiting period, if the number changes, the old process ends itself.
- When entering, create a `own_world_3d` of `SubViewport`, and assemble `PoiInterior` inside. Only after assembly is complete does the player node move in. Outdoor world nodes remain unchanged.
- Indoor view is displayed through the root window's `TextureRect`, and input is forwarded to the child window. When the indoor setting menu is opened, the composite layer is raised to a level above the menu.
- When switching between connected indoor areas, save the current indoor area first, and keep its view until the next indoor area is ready. The way back is recorded in `_route_stack`, and when leaving, retrieve it layer by layer.
- If the transition exceeds `transition_timeout_ms`, the player dies, or the assembly fails, go to `cancel_transition`: save the current visit if a transition was leaving a complete interior. Return outdoors if the landing is clear. If it is blocked, resume the source interior with the original return route.
- A final exit to the outdoors waits one process frame for deferred deaths and pickups before writing the interior snapshot to `saved_instances`. Viewport retirement waits for an outstanding navigation bake.
- The saved ID of a sub-instance is composed of the upper-level ID with a suffix (see `enter_link` and `_stair_child_id`). First-time linked interiors derive their seed from the active parent layout, including when that layout came from a save.

### Indoor assembly

`PoiInterior.build` validates the profile and saved data, gets or generates the layout, builds and lights the rooms, seals unused sockets, and adds the exit. It bakes navigation before adding service links, populates reachable content or restores the saved drum slots and actors, then enables monsters. A failed build cancels the transition.

- **Configuration**: Use the saved configuration as is, never re-draw. Adding new room types or changing weights will not affect visited instances. `InteriorLayout.validate` checks room type version, floor, overlap, door interface alignment and connectivity. Unqualified configurations are rejected.
- **Room Type**: Parse with ID plus `content_version`. The position of door interfaces is only taken from markers in the room scene. Adding a normal room type only requires adding the scene and resources, no need to modify the generator.
- **Profile**: `InteriorProfiles.get_profile` only recognizes registered IDs, saved data cannot specify any resources. Staircases and hallways without light poles are passive profiles, no content is placed.
- **Navigation**: Baking source is static collision. Regions use the monotone partition without merging, because other settings drop flights or join stacked levels where a landing sits above its own entrance. After baking, publish a grid that will no longer change, wait for navigation areas and maps to synchronize, then confirm that each room can be reached from the entrance.
- **Content randomness.** The shared generator loads the rules attached to each active interior profile. Layout, supply draws, placement and encounters use seed-derived streams. Dark rooms and service access also use the layout seed.
- **Content is placed only once**: Instances with saved data only restore, do not call `populate`; empty instances remain empty upon revisit.
- **Item ownership.** Indoor actors belong to the interior's `WorldEntities`. The player node and its inventory travel across the transition.
- **Maintenance doors.** A service door requires standing clearance and a reachable landing. An interior can still load without a suitable door. Megashelters recalculate door placement on entry. Bunkers reuse the saved `stair_access` socket.

Bunker content snapshots use `BunkerContent.VERSION`. The `powered_floors` array stores distinct zero-based indices of restored floors. On reentry the layout seed reproduces the generator poses and broken lamps before actor restoration. Megashelter, stairwell and column hall content snapshots use version 2. Return visits restore loose items and surviving encounters by ID, including Raker dormancy and patrol rooms.
Each interior owns an [IndoorNoise](../../world/instances/indoor_noise.gd) signal. Emitters call `emit_noise(world_position, loudness)` on the bus, reached with `IndoorNoise.at(source)`. Loudness is the hearing radius in metres. Upright walking goes out separately through `emit_step()` and the `stepped` signal, which only the [Overprint](enemies.md#overprint) listens to. Rakers use [bunker behavior rules](../../world/instances/catalog/bunker/behavior.tres) for their same-level hearing check. After changing room lighting, call `refresh_bunker_darkness(floor_index)` to move apparitions to eligible rooms or retire them when the floor has no refuge. `BunkerLighting.is_dark` uses persistent room darkness independently of fixture flicker.

### Bunker furniture placement

- [Procedural furniture](../../world/instances/bunker_room_furniture.gd) fills every small, medium, large and hall room from its `ROOMS` table: required wall rows, optional extras and free-standing islands. `arrange()` also places `ranks` across the open floor and `clusters` around free-standing piers, which the relay stations use. It uses the saved layout seed and room ID and runs after unused sockets are sealed, so rows can stand against a sealed doorway. Aisles stay wide enough for the navigation bake. `make_way(room, place)` removes optional pieces when a generator needs the space. The entry, stairs, passages and corridors keep their authored contents.
- [Room finish](../../world/instances/bunker_room_finish.gd) gives walls, wainscots, ceilings and floors one [aged surface shader](../../world/poi_kit/materials/bunker/aged_surface.gdshader) per room. Damage is drawn in world space, and sealed doorways copy the room's materials. It must run before sealing.
- [Room dressing](../../world/instances/bunker_room_dressing.gd) adds ceiling ribs, ducts, pipes, loose cables and concrete chips after the wall services. The meshes have no collision. Rigid parts stay above `HEADROOM`, runs stay above door openings, and debris avoids hazard bypasses.
- [Stair variation](../../world/instances/bunker_stair_variation.gd) redraws each stair room from its own random stream, keyed by layout seed and room ID, so other rooms' draws do not move and nothing is saved. It must run before the room finish, because `rebuild()` replaces the generated meshes. Damage, cables, conduit and stains have no collision. The riser pipes move between positions clear of the walking line. Props and floor pipes stay inside the builder's `bay`, under a slab, so nobody can climb from them over a rail.
- [Bunker air](../../world/instances/bunker_air.gd) enables a thin volumetric haze when the player's fog setting allows it and draws dust motes around the camera. Megashelters, stairwells and the column hall do not use it. `BunkerLighting` clears the haze within `CLEAR_AIR_RADIUS` of each lamp with a child `FogVolume`: light that close is too steep for the coarse fog cells, which would flash as the camera moves. Temporal reprojection does not replace it, because a jittered sample that hits a lamp core lingers for many frames. Only Forward+ creates these volumes (`ForestFog.supported()`): the Compatibility renderer has no fog shaders and logs an error for them.
- [Facility placement](../../world/instances/bunker_facility_placement.gd) fits wall-mounted ventilators, speakers, terminals, and pipes against room geometry with the same placement rules. Candidates reserve all socket approaches before sealing and use the saved bunker seed and room ID. The content generator keeps the drop path below each leaking pipe clear. [Lighting](../../world/instances/bunker_lighting.gd) draws tube tones, emergency lamps and faults from the same room identity. An emergency lamp moves the room's existing light node to the wall.
- [Leak placement](../../world/instances/bunker_leak_placement.gd) runs after room dressing and starts each leak at the lowest ceiling part above the chosen spot. Lamps, loose cables and tall furniture rule a spot out. Each room draws from its own stream of the layout seed, so a revisit rebuilds the same leaks and nothing is saved. Flood spacing, the dry-room chance and drip periods are in the [facility settings](../../world/instances/bunker_facility_settings.tres). `BunkerDrip.landed` drives the ripples through `drip()` on the flood or puddle. Both water shaders share [ripples](../../world/poi_kit/materials/bunker/ripple.gdshaderinc) and [screen reflections](../../world/poi_kit/materials/bunker/reflection.gdshaderinc).
- [Bunker services](../../world/instances/bunker_services.gd) fits visible pipe runs, ducts, conduit and generator exhaust after hazard placement. Each run uses its device's local coordinates and the room's available wall space. Door approaches constrain the runs even at sealed sockets. These room-local meshes rebuild on entry without extra random draws, saved state, collision or changes to sound and damage sources.
- Each bunker and relay station owns one [facility scheduler](../../world/instances/bunker_facility.gd). At runtime it draws an interval and picks a nearby placed source that can perform a cue. The [settings resource](../../world/instances/bunker_facility_settings.tres) supplies timing and sound levels. Fan rotation, a PA activity indicator, a moving pipe collar, and falling clamps accompany the spatial sounds. Events route through `Exterior` and the bunker's profile reverb. Fan start and stop cues bracket a local motor loop that tracks rotor speed and stops at rest. Facility motion and scheduling are transient.

- Each bunker furniture scene assigns a [`PoiFurniturePlacement`](../../world/poi_kit/poi_furniture_placement.gd) resource to its root's `placement` metadata. It declares wall-backed, free-standing, wall-mounted, or ceiling-hung placement, the local occupied bounds, the usable face, front clearance, and row spacing. Coordinates are in metres with +Y up and +Z as the default front. A room fixture can declare scene-relative `hanging_parts` for flexible meshes that may dangle. Their doorway occupancy still applies.
- [`PoiFurniturePlacementRules`](../../world/poi_kit/poi_furniture_placement_rules.gd) validates a candidate with `placement_issues(data, pose, room_geometry, contact, penetration, facing_tolerance)`. Pass a room-local pose, floor and ceiling heights, boundary wall boxes, obstacles, and open doorway thresholds. An empty result means the candidate fits. `reserved_clearance(data, pose)` supplies the front and side volumes for subsequent candidates. Adjacent pieces each contribute half their declared side spacing. The candidate boxes are conservative for rotated shapes. The model audit additionally probes actual collision in the room.
- `loot_slots(room)` lists declared slots in scene order for furniture directly under `Furnishings` or `Visuals`. Each result has the furniture node, its slot index, a room-local pose centred on the support surface, and maximum item size along the slot's axes. Floor placement of loose items uses the item's authored anchor in its physics frame, which also carries checkpoint transforms.
- Doorways reserve the opening width and height for 2 m inside the threshold. Colliders and above-ankle meshes occupy the zone. The audit uses real mesh and collider intersections, and owns the ankle height and measurement tolerances.
- The required [bunker placement test](../../tests/test_bunker_placement.gd) runs the [model audit](../../scripts/agent/audit_bunker_models.gd) against authored v2 rooms, every procedurally furnished room type for seeds 1, 42, and 44, production layouts for those seeds, each stair layout with every kind of space below it, the maintenance stairwell, and the column hall. For stairs it also checks the route both ways and that a seed repeats. It checks furniture support, declared clearance, geometry at doorway thresholds, and deterministic furniture.

### Saving

F6 saves `PoiInstanceManager.saved_instances` into the checkpoint's `poi` field and `WorldGenerator.outdoor_sites` into the `outdoor_sites` field. `CheckpointSchema.poi_error` checks each instance's configuration, exploration records, and content according to `layout.profile`. The overall rules for saving are seen in [saves](saves.md).
