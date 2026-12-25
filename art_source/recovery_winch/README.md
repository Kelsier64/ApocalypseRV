# Recovery winch

[build.py](build.py) models the electric winch housing, its forged hook and the tree strap. [recovery_winch.tscn](../../equipment/recovery_winch.tscn) places them; [recovery_winch.gd](../../equipment/recovery_winch.gd) moves the hook, strap and cable.

![Winch in Godot](preview.jpg)

## Rebuild

From the repository root, run Blender 5.2, import the assets in Godot, then render the inventory icon.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/recovery_winch/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py -- -s art_source/recovery_winch/render_icon.gd
```

Add `-- --draft` to the Blender command to check the shapes without baking or exporting. Both modes save an editable file to `.godot/art-work/recovery_winch/recovery_winch.blend`.

## Fit

Dimensions in the script use the item's space: metres, +Y up, cable exit toward −Z. When one of these changes, change its counterpart in the game script.

| Model | Kept at | Read by |
|---|---|---|
| Housing | Inside the 1.08 × 0.40 × 0.45 m collider, standing on its floor with the folded back against its rear face | Scene collider |
| Cable end | (0, −0.05, −0.19), between the fairlead rollers | `EXIT` |
| Hook | Eye at the origin, bowl 0.152 m along −Y | `HOOK_LENGTH` |
| Strap | Loop of 0.25 m radius, shackle toward −Z holding the bowl at 0.388 m; the script scales it to the trunk | `STRAP_RADIUS`, `STRAP_REACH` |

Each model has one baked colour and one roughness/metal texture. The free cable is a stretched cylinder with [strands drawn by a shader](../../equipment/winch_cable.gdshader). The drum is part of the housing and does not turn.
