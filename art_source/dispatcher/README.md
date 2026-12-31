# Dispatch uniform

The player is a 1.60 m logistics worker seen at arm's length, on the fabricator and in the RV. The opaque round plate and storm cape identify a copy from across a bunker. Leave the back clear. The orange piping and sleeve bands stay visible on the undamaged green canvas. The gloves, feet, rig and contacts must still fit the driving, carry and ladder poses.

## Rebuild from the repository root

Use the two [thumb-corrected](../player_gloves/README.md) GLBs from commit `810065d9` as inputs. The source files are separate from the outputs so repeated builds never dress an already clothed mesh. The Godot step reads the current v020 rig and samples the standing and crouching idle frames in the scene tree.

```powershell
New-Item -ItemType Directory -Force .godot/dispatch
git archive --format=zip --output=.godot/dispatch/input.zip 810065d9 assets/models/player_test_v020/player_export_test_v020.glb assets/models/player_dismemberment/player_dismemberment.glb
uv run python -m zipfile -e .godot/dispatch/input.zip .godot/dispatch/input
Copy-Item .godot/dispatch/input/assets/models/player_test_v020/player_export_test_v020.glb .godot/dispatch/base.glb
Copy-Item .godot/dispatch/input/assets/models/player_dismemberment/player_dismemberment.glb .godot/dispatch/pieces.glb
uv run scripts/agent/launch-godot.py -- --headless -s res://art_source/dispatcher/poses.gd
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatcher/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run tests/playgrounds/player_import_v020/audit_glb.py
```

[build.py](build.py) uses Blender 5.2. Pass `-- --gray` at the end of the Blender command for a silhouette preview under `.godot/dispatch/`. The normal build writes the [live player](../../assets/models/player_test_v020/README.md), [cut pieces](../../assets/models/player_dismemberment/README.md), [two printed poses](../../assets/models/fabricator/README.md), common texture and inventory icon. Keep the atlas next to the live GLB. The other models reference it by relative URI.

The hood, inner seal and faceplate follow the head. The separate collar spans the shoulders and rises with the upper arms. The cuffs and bands join the body mesh so they stay on the same camera layer as each hand. The belt, pocket and zip sample the underlying surface weights. The cut donor retains its existing closures. [poses.gd](poses.gd) exports skin matrices for both printed bodies. The animation-only donors keep their own preview meshes.
