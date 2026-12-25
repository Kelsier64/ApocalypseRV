# Small POI assets

Six roadside themes, each with three layouts, all registered as `PoiDefinition.WALK_IN`; also includes [civilian_shelter](civilian_shelter.tscn) small civilian shelter and [courtyard_shelter](courtyard_shelter.tscn) courtyard variant. Asset definitions can be reused by different placement categories: camp/shed also support off-road generation. Wreck, checkpoint, cargo, rest only roadside. Local +Z is positive, 1 unit = 1 m, root node not scaled. Wreck, camp and rest are static scenes first authored by [build_minor_pois.gd](../../scripts/build_minor_pois.gd), which refuses to overwrite them; edit the `.tscn` directly. Shed, checkpoint and cargo are [assembled from the seed](#seeded-sites).

| Theme | 0 | 1 | 2 | Secondary supplies |
|---|---|---|---|---|
| wreck | Stranded, open hood | Two-vehicle accident | Upside-down vehicle | Gasoline drum |
| camp | Single tent | Double tent with fire | Campsite after evacuation | Standard battery |
| shed | Repair shop with a roller door | Open-fronted equipment barn | Shop with a fallen roof end | Tire |
| checkpoint | Gate with guardhouse and tent | Strongpoint with a watch platform | Covered search lane | Standard battery |
| cargo | Jackknifed lorry with a boarding ramp | Container drop | Overturned lorry, roof torn open | Gasoline drum |
| rest | Campfire table | Resting tent | Forest trail sign | Standard battery |

Each of the six roadside themes has two guaranteed supply draws and two supply draws with a 50% chance. Rest sites also have a dedicated guaranteed food draw. Bulky salvage is skipped without a redraw if its spawn point lacks floor support or clearance. When cargo and sheds are first loaded, 0–2 non-repeating markers are drawn from `EnemySpawns`, each with 15% chance to generate Barrel Man. The scene itself does not generate actor; `WalkInSites` generates and saves uniformly.

Scenes are separated into Visuals, Collision, Furnishings, LootSpawns, AccessPoints, EnemySpawns. In the static themes the main pathways run along the front side and central passage, and supplies lie on mats without collision. `minor_appearance.gd` serves the static themes only: it copies paint material tinting, switches collision-free DecorSlot, without changing collision and markers. Metal surfaces use existing project wear paint textures, other surfaces use noise material. Models are all made within the project, no new external materials added.

## Seeded sites

[seeded_site.gd](seeded/seeded_site.gd) assembles the shed, checkpoint and cargo sites with [BuildingKit](../building_kit/building_kit.gd) and PropMesh; [shed.gd](seeded/shed.gd), [checkpoint.gd](seeded/checkpoint.gd) and [cargo.gd](seeded/cargo.gd) hold the layouts. The `.tscn` files keep only the script, the `layout` number, the layers and the markers. The seed mirrors the plan, varies damage and dressing, and picks where supplies lie. Supply counts, chances and loot tables stay in the scenes.

- `configure(seed, with_meshes)` also builds the collision-only copy for neighbouring navigation. Draw every random value before any `with_meshes` return, or the two copies stop matching.
- Write layout code in unmirrored coordinates. `at`, `pose`, `wall`, `room` and the prop helpers apply the mirror.
- `spot(x, y, z, floor)` declares a supply position. The optional floor point lets bulky salvage land there, and those spots go to the two guaranteed draws first. Each layout needs at least four spots.
- Loose crates avoid supply spots and markers. Add doorways and ramps with `keep_clear`.
- Doors and stairs a monster must use are at least 1.6 m wide.

[seeded_site_contracts.gd](../../tests/support/seeded_site_contracts.gd) checks every layout for several seeds: geometry, matching navigation collision, bounds, reachable supplies and room for bulky salvage.

## Bounds and shelters

The above roadside assets `building_bounds` are (-14,-0.5,-11)/(28,7,20), `site_bounds` are (-16,-0.5,-12)/(32,14,42), including front parking clearance. World parking area center is 33 m from road center, scene center 49 m; 12×24 m parking area aligned with road coordinates. RV can reverse along entry route to exit, no need to turn around in small site.

`civilian_shelter` main body is about 18 × 13 m, with recessed entrance hall and front porch. Cement thick walls, window openings, beams, broken parapet walls, broken roof rebar, drainage pipes and ventilation seats use native grids, continuing project cement, rusted metal and low resolution style. Six beds, tables, chairs and supply racks are temporary simple models, retaining independent Furnishings for future replacement. Building boundaries are (-10,-0.5,-7.5)/(20,6.5,17), site boundaries are (-13,-0.5,-10)/(26,11,24). Front and back entrances directly accessible. First visit guaranteed battery and scrap, also 65% engine repair kit and 50% scrap.

`courtyard_shelter` is L-shaped concrete building, north and west wings enclose open courtyard, front and back entrances and both sides indoor spaces directly connected. Using same set of cement and rusted metal materials. Building boundaries are (-11,-0.5,-9.3)/(22,7,19.3), site boundaries are (-14,-0.5,-12)/(28,11,25). Supplies use WalkInSites first visit/return visit saving, content version is 1.

Modifying collision, layout or markers must handle content_version. Cannot just add version number and let existing saves load at different positions. Old v2–v5 retain original roadside assets, roadside small POI rules are v6. World generation v15 includes bunker4, camp, shed in independent off-road sites. V16 adds civilian_shelter, v17 adds courtyard_shelter (both content_version=1, only OFF_ROAD). Current candidate ratio is 40% bunker, 10% civilian shelter, 10% courtyard shelter, 40% camp/shed, actual density still affected by terrain avoidance. V17 continues v15's RNG domain and original road/terrain streaming, but site types may change, old world must restart according to policy. Site ID is stably generated based on generation version, seed and grid row/column. Off-road sites are arranged on natural ground, without road signs, directional signs, lanes, parking lines, forest trails, mazes or perimeter walls.

playground and commands see [Test Guide](../../docs/guides/playgrounds.md#minor-pois).
