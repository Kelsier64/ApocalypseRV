# Bunker room furniture

`build.py` models the steel chair, mess bench and table, viced workbench, filter skid and emergency lamp in metres. It reuses the mesh helpers of [bunker_facility_devices](../bunker_facility_devices/README.md). `pack.gd` assigns the shared bunker finishes and writes the compressed meshes to `assets/models/bunker_room_furniture/` and their collision shapes to `world/poi_kit/furniture/bunker/collision/`.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/bunker_room_furniture/build.py
uv run scripts/agent/launch-godot.py -- --headless -s res://art_source/bunker_room_furniture/pack.gd
```

Pass model names after `--` to rebuild only those in Blender. Exports and audit reports stay in `.godot/room-furniture-work/`. Composite pieces such as `crate_stack.tscn` and `briefing_table.tscn` are plain scenes that repeat these meshes.
