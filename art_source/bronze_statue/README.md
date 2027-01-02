# Bronze statue

[Model](../../assets/models/bronze_statue/bronze_statue.glb) · [Concept](../../docs/reference/ref_picture/monsters/bronze-statue.png) · [Encounter](../../docs/systems/enemies.md#bronze-statue)

The soldier is rigid. The separate Ladle mesh pivots at the pot ear on a stop. The shoulders turn 34 degrees and the boots turn 43 degrees to the viewer’s left. The forward boot rests flat and the trailing heel lifts off the ground. The line of travel is +Z in Godot. The origin is on the floor halfway across the elbow span. The nearest fingertip reaches 0.700 m ahead of it. There are no animation clips, bones, collision shapes or gameplay scripts.

The mesh has 8,818 triangles and measures 0.962 m wide, 2.106 m tall and 0.948 m deep. A straight pass centered in the [column hall exit](../../world/poi_kit/rooms/bunker/dark_column_hall.tscn) leaves at least 0.046 m on each side and 0.213 m overhead. Turning needs a separate clearance check.

## Rebuild

Run from the repository root with Blender 5.2. [build.py](build.py) imports the [pot](../../assets/models/scavenge_loot/field_pot.glb) and [ladle](../../assets/models/scavenge_loot/field_ladle.glb) as geometry. The ladle hook meets the lower bar of the left handle. The brim narrows below it to clear the shaft. The script automatically runs [patina.py](patina.py) to bake the bronze, copper and black iron finishes into a shared 1536 × 1536 albedo map. Godot extracts the PNG on import. Keep it and both import sidecars with the GLB.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/bronze_statue/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/bronze_statue/bronze_statue.glb --size 0.96 0.95 2.10 --ground 0 --budget 12000 --render-dir .godot/art-work/bronze-statue/check-01 --strict
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py --hidden -- -s res://scripts/agent/review_creatures.gd -- --only=BronzeStatue
```

Use a fresh render directory for each audit. Check the flashlight and close shots in `.godot/creature-review/` for open finger gaps and a clear break in the face below the brim.
