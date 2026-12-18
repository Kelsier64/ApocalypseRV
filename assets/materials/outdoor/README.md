# Forest cutouts

[ForestMeshes](../../../world/terrain/forest_meshes.gd) maps the four sprays in [needles.png](needles.png) onto tapered triangles. Hardwoods and shrubs use the four shoots in [leaves.png](leaves.png). A white band below the latter supplies solid stem color on the same foliage surface.

From the project root run `uv run scripts/agent/launch-godot.py -- --headless --script res://art_source/forest/bake.gd` to rebuild both strips from the [seeded drawing code](../../../art_source/forest/bake.gd). Run `uv run scripts/agent/launch-godot.py -- --headless --import` to refresh the mipmaps. The game loads the baked textures directly.
