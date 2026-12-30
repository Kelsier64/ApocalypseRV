# Blender authoring

Use the Blender executable in background mode with its bundled Python and `bpy`. Run from the repository root. Use the Blender path from [session context](../../scripts/agent/session-context.py) if needed. In PowerShell, prefix a quoted executable path with `&`.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/<asset>/build.py
```

For a saved source, place the `.blend` path after `--factory-startup` and before `--python-exit-code`. Work on a copy when adapting scripts that depend on an open scene. Select the scene and objects explicitly. Unsaved changes in a separate Blender window are unavailable to the CLI.

## Script structure

- **The script is the source.** Keep build steps as scripts in `art_source/<asset>/` with a rebuild order in its README, so any session can rerun them. Agents make every change through these scripts, never by hand in the Blender window.
- **Build per part.** Give every part a name and build it in its own function with explicit dimensions taken from the design size. State how each part meets its neighbour (which faces touch, which joint it hangs on) in a comment or a small table, and position it from that contact, not by eye.
- **One step per run.** Run a script, read its output, then run the next. On an exception, fix the script from the traceback and rerun the same step; do not rewrite the whole asset.

## Blender 5.x API

- Check the running version with `bpy.app.version`. When a call fails, inspect the object's `dir()` and adapt to the installed API.
- Look shader nodes up by type, never by name (names are localized): `next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")`.
- Read enum identifiers at run time, for example `[i.identifier for i in bpy.types.ImageFormatSettings.bl_rna.properties["file_format"].enum_items]`.
- Material colours go on shader node inputs; `material.diffuse_color` only changes the viewport.
- Actions use slots since 4.4: set `animation_data.action_slot` after assigning an action.

## Audit with numbers

Run the [shared audit](../../scripts/blender/asset_audit.py) after every structural step and before export. It reports floating or disconnected parts, ground offset, size against the design, triangle budget, non-manifold and degenerate geometry, missing UVs, skin weights over the glTF limit and, on request, self-intersection.

```console
blender --background --factory-startup 'art_source/<asset>/<asset>.blend' --python-exit-code 1 --python scripts/blender/asset_audit.py -- --objects Body,Lid --size 0.6 0.6 0.9 --budget 8000 --render-dir '.godot/art-work/<asset>/blockout-01' --strict
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/standard_engine/standard_engine.glb --ground -0.4 --budget 18000 --render-dir .godot/art-work/standard_engine/export-01 --strict
```

The audit leaves out the sphere that Blender's importer adds to draw a rig's bones. Sizes are in Blender axes (Z up). Pass the expected lowest Z with `--ground` for an offset origin. Use `--self-intersection` for a within-mesh check. The support test uses bounding boxes. Inspect the actual contact surfaces, especially around braces and sockets. For a numeric check alone, replace `--render-dir` with `--output <report.json>`.

Keep asset-specific checks (animation clips, tooth occlusion, finger flexion) in the asset's own script and call `audit()` for the shared part. After changing the audit or renderer, run `blender --background --factory-startup --python-exit-code 1 --python scripts/blender/test_asset_audit.py` and the engine example above in a fresh directory.

## Look, then hand off

`--render-dir` creates a new directory with `audit.json`, twelve PNGs, and `sheet.png`. The [renderer](../../scripts/blender/render_review.py) snapshots the audited meshes in their evaluated pose. It uses a separate Cycles studio with fixed lights and fits each view to the bounds. It leaves the saved source untouched. Use the size report to compare absolute scale.

Read the first two rows as front (camera at −Y), side (+X), and back (+Y). The last two rows show oblique, top, and underside. Each material view sits above its clay counterpart. Empty or edge-touching frames appear in `issues`. With `--strict`, any issue gives a failing exit status. The review state stays `needs_visual_review` even on success.

Compare the blockout silhouette and supports with the reference. On the export, check small gaps, fasteners, normals, UV seams, material response, and details lost at play distance. Use a close-up for joints or thin parts. Correct concrete defects in the build script and compare the affected angles in a new run. Verify the integrated asset from the Godot gameplay camera. For animation, inspect contact through the motion between key poses.
