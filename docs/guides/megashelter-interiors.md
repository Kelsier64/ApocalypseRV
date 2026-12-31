# Megashelter interiors

## Walkable floors

[ModularMegashelter](../../world/megashelter/modular_megashelter.gd) places the entrance block relative to the front face of each [shell](megashelter-exteriors.md). Keep the openings in [Relay shell cuts](../../world/megashelter/relay_shell_cut.gd) aligned with the slab edges in [Relay landing](../../world/megashelter/relay_landing.gd). Both facade shaders and collision use those cuts. Leave space to turn at each half landing and keep the middle of the damaged fourth-floor opening clear.

[Relay floors](../../world/megashelter/relay_floors.gd) pairs a landing with a room on each level. The ground floor has the dispatch room and the service door. A separate seeded draw picks distinct room uses upstairs. Keep furniture out of the central aisle and use the tile's loot list for loose supplies. This lets the player carry objects out through the doorway or drop them through a breach. The map shows discovered rooms until the tile unloads. Use M to toggle it and Page Up or Page Down to switch floors.

## Underground passage

Use E at the steel door in the hall to enter the service stairs. [PoiInstanceManager](../../world/instances/poi_instance_manager.gd) derives the stair seed and `:stairs` ID directly from the station. The bottom door still uses the seeded destination and separate manifest for a bunker or unlit column hall. Returning brings the player back beside the same steel door.

## Validation

Run `uv run scripts/test.py --test-filter test_relay_floors.gd,test_poi_transition_persistence.gd`. The [walk test](../../tests/test_relay_floors.gd) moves a player through rotated shells, climbs and descends the stairs, checks the opening over the court and uses the service door. The [transition suite](../../tests/test_poi_transition_persistence.gd) covers repairs, deliveries and linked interiors.

For a world visit, run `uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/megashelter_world_playground.tscn -- --world-seed=7 --mix=grass` and press F4. Append `--capture --floors --quit-after-review` for fixed views of this station.

The [isolated interior playground](../../tests/playgrounds/megashelter_interior_playground.tscn) explicitly selects the former single-floor layout for room authoring and transition tests. Use the world scene above to review production stations.
