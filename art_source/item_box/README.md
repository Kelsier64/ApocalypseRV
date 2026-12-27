# Item storage box

[build.py](build.py) models the trunk with the shared shapes, finishes and bake in [baked_prop.py](../../scripts/blender/baked_prop.py).

## Rebuild

From the repository root, run Blender 5.2, import the assets in Godot, then render the inventory icon.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/item_box/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py -- -s art_source/item_box/render_icon.gd
```

Add `-- --draft` to the Blender command to check the shapes without baking or exporting. Both modes save an editable file to `.godot/art-work/item_box/item_box.blend`.
