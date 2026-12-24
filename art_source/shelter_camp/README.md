# Shelter camp

`build.py` models the blanket screen, bedroll and luggage in metres for the makeshift camp in the relay stations' halls. It reuses the mesh helpers of [bunker_facility_devices](../bunker_facility_devices/README.md). `pack.gd` assigns the finishes and writes the compressed meshes to `assets/models/shelter_camp/` and their collision shapes to `world/poi_kit/furniture/bunker/collision/`.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/shelter_camp/build.py
uv run scripts/agent/launch-godot.py -- --headless -s res://art_source/shelter_camp/pack.gd
```

Exports and audit reports stay in `.godot/shelter-camp-work/`. The `camp_*.tscn` and `ward_bed.tscn` furniture scenes combine these meshes with the medical cot and the cargo crate.
