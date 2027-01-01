# Ground anchor

[build.py](build.py) models the stake with its ground plate and spikes, and the slide hammer on its rod. [ground_anchor.tscn](../../props/ground_anchor.tscn) places them; [ground_anchor.gd](../../props/ground_anchor.gd) moves the hammer and sinks the stake.

## Rebuild

From the repository root, run Blender 5.2, import the assets in Godot, then render the inventory icon.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/ground_anchor/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py -- -s art_source/ground_anchor/render_icon.gd
```

## Fit

Dimensions use the item's space: metres, +Y up, ground line at the origin. `EYE` matches the constant of the same name in the game script, `DEPTH` there is the buried length less the tip, and `STROKE` must keep the hammer under the upper collar. The GLB has no textures: its import settings assign the recovery jack's shared materials by name.
