# POI Assets and Bunker Room Types

Current indoor is 16 module random military bunker. Dimensions, interfaces, versions, new room types and preview process are based on [Bunker Contract](../../docs/guides/bunker-interior.md). Outdoor types/locations are based on [Shared Specifications](../../docs/guides/poi-authoring.md).

- Current room: `rooms/bunker/v2/`, 16 content_version=2 scenes provide footprint, clear_height and complete interfaces. Original content_version=1 room loading support has been removed.
- Room Assets: `world/instances/catalog/bunker/`, Profile: `world/instances/catalog/bunker.tres`.
- Base Appearance: `materials/bunker/`, concrete texture uses `assets/materials/poi_kit/` original materials.
- Outdoor Entrance: `exteriors/bunker_entrance.tscn`, assembled from the site seed by [bunker_entrance.gd](exteriors/bunker_entrance.gd). See the [entrance contract](../../docs/systems/poi.md#bunker-entrance).
- Historical furniture `furniture/shelf.tscn`, `workbench.tscn`, `cabinet.tscn` and fuel_pump are preserved with [Northline Independent Exhibition](../poi_kit/buildings/README.md).

Room retains Visuals/Collision/DoorSockets/Furnishings/Walkway. Furniture origins are at the bottom center of the footprint. Collision excludes replaceable models. `furniture/bunker/` contains v2 furniture and complex object blockouts. PoiLootPoint describes a roll from the caller's RNG using a loot table or authored candidates. BunkerContent draws supplies and caches from depth-band tables and picks one large jackpot for the deepest eligible room. BunkerLighting turns off 60% of the normal module's lighting, entrance and stairs retain lighting.

Previous layout system's old rooms, workshop and bunker content_version=1 loading support has been removed. Playground is `tests/playgrounds/bunker_playground.tscn`. Original records below only represent the version at that time.

## Current Validation Record (2026-09-15)

- Engine: Local Godot 4.7.2/GL Compatibility, no changes to existing 4.7 project settings. CI's 4.6.1 has not been tested separately.
- Automation: Final unified runner import, 11 test suites and main scene 120 frames all passed. Replica testing covers 100 seeds' topology, official entrance, independent world, external power, streaming anchor points, item/enemy preservation, and each connection navigation in 96-room replicas. Original mobile RV roof removal test once failed non-fixed, re-run passed, record retained.
- Additional Replay: headless `--fixed-fps 60 --quit-after 800` with exhibition field `-- --replay`, entrance and traversal all passed.
- Computer Use Actual Observation: Asset display entrance appearance, small room, large room, roofed room. Official scene F6 replay enters 96-room replica from roadside entrance, continuously walks through connection corridor and returns to entrance by pressing E, screen shows PASS. Interaction log has no SCRIPT ERROR/ERROR/FAIL. Outdoor RV continues to be attacked by zombies. Test game window has been closed, editor retained.
- Unverified: Complete real-time exploration for each random seed, long-term performance at 100-room limit, group zombie combat, all furniture pathfinding routes, production model appearance, all material seams and 4.6.1 compatibility.
- Logs: `.godot/test-logs/`, `.godot/poi-visible.log`, `.godot/climb-recheck.log`, also retain previous asset display logs. Headless system credential reading messages are excluded according to original test runner rules, no exclusion of scripts or other errors.
