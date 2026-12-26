# Camp chair

[build.py](build.py) models the folding rest chair. [rest_chair.tscn](../../equipment/rest_chair.tscn) adds colliders and the markers for the sitting body.

## Rebuild

From the repository root, run Blender 5.2, import the assets in Godot, then render the inventory icon.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/rest_chair/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py -- -s art_source/rest_chair/render_icon.gd
```

Add `-- --draft` to the Blender command to check the shapes without baking or exporting. Both modes save an editable file to `.godot/art-work/rest_chair/rest_chair.blend`.

## Fit

Dimensions in the script use the item's space: metres, +Y up, floor at 0, the sitter faces −Z. When the seat, backrest or armrests move, move the colliders and these markers in the scene:

| Marker | Where |
|---|---|
| `SitPelvis` | Hip joint above the seat pad |
| `SitAnkle` | Right ankle on the floor in front; the left one is mirrored |
| `SitPalm` | Right palm on the armrest; the left one is mirrored |
