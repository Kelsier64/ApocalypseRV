# Blender authoring

## Repeatable builds

- Keep build scripts in `art_source/<asset>/` with their rebuild order in the asset README. Save any manual edits in a source `.blend` the scripts actually load.
- Give parts names and size them from the design. Position joints and contact faces from dimensions. Build and verify distinct structural steps so a traceback points to the step to fix.
- Inspect the installed Blender API on failures, using `bpy.app.version` and runtime properties. Look up shader nodes by type, such as `BSDF_PRINCIPLED`, because names can be localized. Read RNA enum identifiers at runtime when they may differ across versions.
- Set exported colors on shader inputs. `material.diffuse_color` sets the viewport display color. For slotted actions, assign `animation_data.action_slot` after assigning the action.

## Shared mesh audit

Use [asset_audit.py](../../../../scripts/blender/asset_audit.py) to check part contact, ground offset, dimensions, triangle budget, UVs, topology, and skin weights. Run it after structural changes and before export.

```powershell
$assetBlender = 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe'
& $assetBlender --background 'art_source/<asset>/<asset>.blend' --python scripts/blender/asset_audit.py -- --objects Body,Lid --size 0.6 0.6 0.9 --budget 8000 --output '.godot/art-work/<asset>/audit.json'
& $assetBlender --background --factory-startup --python scripts/blender/asset_audit.py -- --glb 'assets/models/<asset>/<asset>.glb'
```

Sizes use Blender axes with Z up. Set `--ground` for a different contact height and `--self-intersection` when needed. Keep asset-specific checks such as clip names in the asset's own script. In the live Blender MCP, add the repo's `scripts/blender` to Python's import path and call the shared `asset_audit.audit()` on the objects returned by `asset_audit.meshes()`.

After changing the shared audit, run `scripts/blender/test_asset_audit.py` in background Blender with `--factory-startup`. Render fixed clay and textured angles to check the silhouette, contact, and materials against the reference. Use a gameplay capture to verify the integration.
