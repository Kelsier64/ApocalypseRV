# POI Shared Creation and Integration Guidelines

Update: 2026-11-01. Applies to current POI. Exceptions for existing assets' visual assembly are in the final section. This document is the POI shared guidelines, room interface details are still managed by [Room/Furniture Specifications](../../world/poi_kit/README.md).

## 1. Types and Responsibilities

| Types | Space and Entrance | World Manager is responsible |
|---|---|---|
| `INSTANCE_ENTRANCE` | Outdoor entrance enters an independent World3D through PoiEntrance. Has ReturnPoint | Copy transition, return, safe restoration and copy memory |
| `WALK_IN` | Indoor and outdoor within the same World3D, walk through real doorways. Must not contain PoiEntrance/SubViewport | Terrain placement, continuous navigation, resource status, streaming and saving |

Shared the three layers of 'building assets + definition Resource + world address'. Assets only include static geometry, furniture, functional objects and markers. Definition provides creation data. World manager holds the identity and dynamic status for each generation.

## 2. Definition and Registration

Each type of asset creates one [PoiDefinition](../../world/poi_definition.gd) `.tres`, placed into `world/poi_definitions/`, registered in [POIConfig.DEFINITIONS](../../world/poi_config.gd). The path is parsed by the definition, generation and cross-area navigation must not be manually concatenated with type string to scene filename.

| Fields | Rules |
|---|---|
| `definition_id` | Unique, stable asset definition ID. Changing display name does not change ID |
| `display_name` | Display name, can be different from filename |
| `kind` | Copy entrance or direct exploration, both have different validation requirements |
| `scene_path` | `res://` PackedScene path. Centralized in definition to avoid using different assets for appearance loading and navigation |
| `content_version` | Asset content version, starts at 1. Not a checkpoint format or terrain generation version |
| `placement_modes` | Placement category flags `ROADSIDE`, `OFF_ROAD`; can be set simultaneously, separate from `kind` |
| `building_bounds` | Building local AABB, includes store, canopy, collision and landmark complete occupancy volume |
| `site_bounds` | Local AABB, includes building and required clear space entrance, backyard, maintenance path. Contains building_bounds |
| `entrance_path`/`return_path` | Copy entrance only, local PoiEntrance/Marker3D path |
| `access_paths` | Verifiable local Marker3D path. Direct exploration type must have at least one, covering main entry and exit positions |
| `interior_profile` | Copy entrance only. Supports `bunker`/`megashelter`; see [Bunker Specifications](bunker-interior.md)/[Megashelter Interior](megashelter-interiors.md) |
| `legacy_visual_layout` | Only the four existing program appearances can be true, new assets must be false |
| `enemy_count_range` | WALK_IN candidate quota range, default (0,0), upper limit 2. Non-zero requires providing sufficient and located within site_bounds EnemySpawns/Marker3D. Container, shed, Orbit and Mile End use these quotas to draw Barrel Man. |

Placement category is specified by `placement_modes`'s `ROADSIDE`, `OFF_ROAD` flags, separate from `PoiDefinition.kind` (copy entrance / direct exploration). Two flags can be set simultaneously, no need to duplicate definition or scene. Four bunker entrances, camp, shed support both types. Two shelters only support off-road, other four small POI themes remain roadside. Four bunker entrances roadside positions are independent addresses 49 m from road center, partial land clearing only used for building body placement. Off-road candidates use 3 columns horizontally, each 300 × 900 m grid, need to avoid roads, water bodies, steep slopes and existing POI, placed according to natural ground height and random orientation. Roadside-specific road signs, direction signs and parking area configurations cannot be applied to off-road addresses. Off-road bunkers only partially clear land at building local entrance, do not modify surrounding terrain.

Site instance `site.id` and `site.seed` are provided by world planning. `POIConfig.instantiate_site(site, include_visuals)` sets scene instance. Needs formal generation of site geometry and neighboring navigation to share the same `site.exterior_plan` dictionary, making dynamic bounds and collision consistent. `definition_id` identifies asset type, **not a save ID for a specific building**. Same type of building can have many different site ID. Undefined assets cannot be silently sent back to repair station.

Resource is a shared read-only setting. Execution time must not write pickup, door state, enemy health or individual site seed back to Resource. Validation tools need to change values first duplicate.

There are six types of small roadside POI and 18 WALK_IN definitions. The four bunker entrances and the camp/shed definitions also serve the off-road category. In generation v19, off-road sites use a grid with 3 columns across and 300 × 900 m cells. Each cell has a 55% chance of a candidate and up to 8 placement attempts. A candidate rolls 40% bunker, 10% civilian_shelter, 10% courtyard_shelter, and 40% camp/shed. An independent 2% off-road roll replaces the ordinary candidate with `modular_megashelter`, preserving those weights and the 55% candidate rate. Position, theme, layout, art, supplies, and monsters use separate RNG. Outdoor consumers query `WorldField.sites_near_z()` or `stops_in_band()`. In v6, `stop(index % 3 == 2)` returns an empty dictionary, so fixed stop indexes are no longer a complete list of world sites. See the [small POI specifications](../../world/roadside_pois/README.md).

**Adding a registration leaves the generation pool unchanged.** `GENERATION_IDS` is the current stable sampling order for the four instance entrances. WalkInSites schedules gas stations independently. A site must supply a registered definition. There is no maintenance_legacy fallback. Dynamically assembled assets use the `site.exterior_plan` dictionary for scene configuration. Consumers use those appearance and bounds values directly. Adding to or reordering the sampling pool requires verifying current site placement and persistence. Start a new run for unsupported saves.

## 3. Scale, coordinates, and scene hierarchy

- 1 unit = 1 m, Y upward. Building root node unit scaling, origin at the agreed ground position. New buildings mainly face +Z.
- Rooms use floor center for footprint. Free-form outdoor buildings can customize origin, but must record local footprint and entrance positions.
- `AccessPoints`'s local -Z points to the outside of the building; `DoorSockets` still uses local -Z facing outward as the interface contract.
- Do not apply the first six sizes of bunkers to all outdoor buildings or subsequent room types.
- Bunker sizes are free, initial 2.4×2.8 m door opening and 4.5 m floor height according to bunker specifications. New free outdoor door openings need to be validated with official players, expected large items, and enemy capsules. Do not use appearance door width to replace collision clearance.

```text
Building
├── Visuals          Replaceable mesh/GLB without collision, supplies, or game state
├── Collision        Simplified building collision with explicit roof, glass, and doorway behavior
├── Furnishings      Complete subscenes for furniture, doors, and interactable equipment
├── LootSpawns       PoiLootPoint nodes for the building itself, may be empty
├── AccessPoints     Main entrance and exit Marker3D nodes for directly explorable sites
├── Lights           Optional, with separately defined power and shutdown rules
├── Entrance         Instance entrances only, default path
└── ReturnPoint      Instance entrances only, default path
```

Interactive doors, furniture, and equipment should each hold Visuals, Collision, and function markers, moving their entire sub-scene. Do not move all furniture collision to the building root layer, nor hang collision under replaceable models. Replacing Visuals should not remove collision, entrances, supply points, or interaction scripts.

Imported assets are packaged with outer `.tscn`: `Visuals/Model` references GLB, other game nodes remain in outer layer. Do not change `.godot/imported`; source, license, units, orientation, scaling, and necessary rebuild methods are recorded in material directory. Gas station example see [GLB process](../../assets/models/gas_station/README.md).

## 4. Site, Navigation, and Entrance

site_bounds is asset placement requirement. WalkInSites' terrain and vegetation exclusion reads this AABB, plus outer walking margin. After modifying Resource bounds, still need to verify complete terrain and path integration. No placement branch for old generation versions.

Before new assets are added to the production world, the shared site plan must decide complete transform, leveling range, approach route, avoidance, and streaming protection range. Terrain, visual placement, and navigation read the same plan. All entrances, back doors, awnings, signs, RV turns, and moving routes must be included in verification.

Directly explorable sites require continuous outdoor-to-indoor collision and navigation, with actual door openings for access. Instance entrances connect via entrance_path and return_path. Visual scripts leave World3D creation and return state to the transition manager. All four bunker entrances target `bunker`, and `modular_megashelter` targets `megashelter`. `InteriorProfiles` resolves only registered profiles. Checkpoint routes validation by the profile in the saved manifest. It rejects unknown profiles and mismatches between the saved and requested profiles. Implement generation and persistence before adding a new profile.

ReturnPoint's return direction is calculated by PoiInstanceManager based on building orientation. AccessPoints' orientation and actual entrance route are verified together.

## 5. Supplies, Version, and Save

- Keep supply rolls out of building and furniture `_ready()`. PoiLootPoint describes candidates, probabilities, and markers. The world or instance owner rolls these in advance using independent RNG.
- Dynamic items are placed into corresponding World3D's WorldEntities, not held by building visual tree or unloadable chunk.
- Supply point ID is stable within the furniture. Different furniture can reuse point names, need to distinguish by stable furniture identity or scene relative path. Renaming saved node paths is considered content change.
- Saves need to cover taken items, dropped items, enemies, and interaction states, revisit/unload rebuild should not restock.
- Replacing the same-sized appearance without changing the path/collision/marking can be considered as an art asset replacement. Changing walls, furniture, generation rules, or item markings requires validation of the current data. If incompatible, a restart is required.
- `content_version` is written to a checkpoint and validated from an outdoor location. Unsupported versions are rejected. Changing the layout does not require retaining old content or providing migration. Cannot assume geometry is the same with the same seed.

Gas stations extract resources during the initial visit to the location, unload and save remaining actors. Picked-up items do not respawn upon revisiting. Active actors and dormant actors are saved separately to avoid duplicate ownership.

## 6. Production and Acceptance Process

1. Select a type, create an independent `.tscn` and `.tres`, set identity, location range, and entrance marking.
2. First complete the blockout, simplify collision and furniture pathways. Execute `validate()`/`validate_scene()`.
3. Formal players walk through all main entrances and exits to confirm large items, resource support/pickup, return paths, and navigation. Physical accessibility is handled by scene testing, and static field validation cannot replace it.
4. When replacing appearances, confirm size, orientation, collision/resource points are retained. Provide the same viewpoint comparison. Building appearances are assembled using [Building Kit](building-kit.md), and follow the reference images, blockout review, and self-check stages in this guide.
5. After registering the material directory, independently complete location generation, streaming, saving, and revisiting before adding to the official generation pool.
6. Update specifications, current status, and acceptance records. Automatic checks, visible observations, performance, and unaccepted items are recorded separately.

Registration of definitions, ID, type separation, and specialized self-testing for old versions has been removed from the core list. When adding or modifying POI, the defined `validate()`/`validate_scene()` must still be executed and the steps above must be practically reviewed. Current automatic range is seen in [Test Guide](../../tests/README.md).

When changing transition or save logic, run `powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1 -TestFilter test_poi_transition_persistence.gd` from the project root directory. This test includes bunker transition cancellation and saving, as well as sampling layouts, profile, real entry and exit, and resource revisiting for megashelters. Cannot replace visual and player room-by-room walkthroughs. New definitions also need to be added to POIConfig.DEFINITIONS.

## 7. Current Asset Status

| Definition | Type/Access | Current Use |
|---|---|---|
| maintenance/warehouse/pump/research | Current Entrance Generation Pool for Copies | Path, display name, and order centralized. Same room profile |
| orbit_plaza/mile_end | Highway main stop/highway gap | Seed-based gas station, outdoor resources, and barrel man |
| gas_station | Previously sealed Northline independent exhibition venue | For viewing old scenes |
| civilian_shelter | WALK_IN, only OFF_ROAD, content v1 | Abandoned small civilian megashelter. Along user outdoor location resources, streaming, and saving |
| courtyard_shelter | WALK_IN, only OFF_ROAD, content v1 | L-shaped courtyard variant. Along user outdoor location resources, streaming, and saving |
| modular_megashelter | INSTANCE_ENTRANCE, only OFF_ROAD, shell content v7 | Megashelter single-story indoor, independent copy resources, and exploration saving |

Existing entrances are created by exterior_style.gd in Visuals/BunkerFacade with a simple military facade, using service_entrance's entrance/return point and original footprint. Appearance volume additions do not include collision. The existing definition's legacy_visual_layout flag is temporarily retained, and has not been fully changed to editor-assembled assets. New assets cannot use this exception.

Gas station saves content_version. When changing layout, validate current version, do not maintain old asset or save migration.

Abandoned Megashelter uses a dedicated module planner and `modular_megashelter` definition, replacing off-road candidates independently with a 2% chance based on `OFF_ROAD`. `site.exterior_plan` saves the generated plan once. Official visuals/collision call `POIConfig.instantiate_site(site, true)`, neighboring navigation calls `POIConfig.instantiate_site(site, false)`, both share `modules`, `collision_boxes`, `building_bounds`, `site_bounds`, and `access_point`. This asset is now `INSTANCE_ENTRANCE`, providing `Entrance`/`ReturnPoint` and `megashelter` profile. Indoor resources are generated during the first visit to the copy, and the shell itself does not generate resources or enemies. Generation v19 retains v18's candidate and appearance RNG domain, see [Indoor Guide](megashelter-interiors.md).
