# Northline Gas Station (Archived)

Shared guidelines see [POI Creation Guidelines](../../../docs/guides/poi-authoring.md), old definition saved in [Northline Archive Area](archive/northline.tres). Type is WALK_IN, AccessPoints local -Z faces outward from the building.

`gas_station.tscn` is a highway gas station. From the highway, you can see dual price signs, a central lowered double-wing canopy, and forked steel columns. To the left of the fuel island is a checkerboard tile store, and to the right is a maintenance room with tool hooks. The two rooms are connected, allowing players to pass through the back door to reach the maintenance room and return to the front yard.

## Usage

Drag the scene into a pre-prepared outdoor scene, keeping the root node at unit scale. The origin is at ground Y=0, with the store facing +Z. The store is located at Z=-16～-4, and the canopy is centered at Z=7. Reserve space for X=-18～18 and Z=-20～22 according to the defined site_bounds to allow RV entry and exit, and leave space for the back door path.

- `Visuals`: Store, glass, roof, sign, and canopy, which can be replaced with models of the same size.
- `Collision`: Independent static collision. Glass has collision, front door, maintenance room, and back door remain open.
- `Furnishings`: Shared shelves, work tables, cabinets, and `fuel_pump.tscn` instances, each with their own collision.
- `LootSpawns`: PoiLootPoint, only provides item candidates. The building load does not automatically generate items. Furniture also has existing item points.
- `AccessPoints`: Front door, back door, maintenance room, and test spawn marker, do not trigger teleportation.
- `Lights`: Fixed building lighting, test mode always on, not connected to RV power.

Four fuel pumps are disabled. Players can find gasoline cans at the counter inside the store and in the maintenance room, which can be brought back to the RV for fueling. The doorway is always open, and the sloped sides of the canopy and the store roof have collision.

## Test Entrance

```console
uv run scripts/agent/launch-godot.py -- --log-file .godot/gas-station.log res://tests/playgrounds/gas_station_playground.tscn
```

Official players, complete RV, fixed seed items, and outdoor navigation share one world. WASD/mouse movement, E to pick up, G to drop. RV uses normal driving controls.

| Shortcuts | Function |
|---|---|
| F1 | Return to player view, continue walking |
| F2 | Outdoor Overview |
| F3 | Store Display |
| F4 | Maintenance Room Display |
| F5 | Start continuous walking replay from the front yard |
| F6 | Close-up view of fuel pump |
| F7 | Switch the original blockout/GLB appearance of the four fuel pumps, collision remains the same |
| F8 | Save current view to `.godot/gas-station-preview.png` |

Display view pauses player physics, RV and world continue to operate. F5 only resets player position at the start of testing, after that use formal movement input to walk through the store, back door, back yard, maintenance room, internal connection point, and front yard. No teleportation along the way, no item refresh. Restarting the entire playground rebuilds items. This scene does not support checkpoint saving. F6 here is for model close-up, not the main world save operation.

After starting the command, add `-- --capture` to capture player entry, front yard overview, store, and maintenance room views, output to `.godot/northline-captures/` and exit. Canopy, fuel pump, and sign materials see [Model Description](../../../assets/models/gas_station/README.md).

## Main World Connection Status

Northline is only available for the above independent scene to open. Official roadside main docking points use [Orbit](../../poi_definitions/orbit_plaza.tres).
