# Blender authoring

Rules for modeling in Blender with Python, headless or through the MCP. They target the failures agents hit most in procedural 3D work: Blender API mismatches, parts that float or do not touch, wrong proportions, and judging by screenshots alone.

## Script structure

- **The script is the source.** Keep build steps as scripts in `art_source/<asset>/` with a rebuild order in its README, so any session can rerun them. Hand edits in the GUI are lost on the next rebuild unless saved into the `.blend` the scripts start from.
- **Build per part.** Give every part a name and build it in its own function with explicit dimensions taken from the design size. State how each part meets its neighbour (which faces touch, which joint it hangs on) in a comment or a small table, and position it from that contact, not by eye.
- **One step per run.** Run a script, read its output, then run the next. On an exception, fix the script from the traceback and rerun the same step; do not rewrite the whole asset.

## Blender 5.x API

- The installed version is Blender 5.2. Your API memory may be older: when a call fails, print `dir()` of the object or `bpy.app.version` and adapt rather than guessing again.
- Look shader nodes up by type, never by name (names are localized): `next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")`.
- Read enum identifiers at run time, for example `[i.identifier for i in bpy.types.ImageFormatSettings.bl_rna.properties["file_format"].enum_items]`.
- Material colours go on shader node inputs; `material.diffuse_color` only changes the viewport.
- Actions use slots since 4.4: set `animation_data.action_slot` after assigning an action.

## Live sessions

The Blender MCP (`mcp-for-blender`) drives a Blender the user has open. Its version is pinned in `.mcp.json` and `.codex/config.toml`; change both together.

- **Safe mode** limits MCP scripts to `bpy`, `bmesh`, `mathutils` and pure-Python standard modules: no `sys`, `os`, numpy, file access, drivers, handlers, class registration, or datablocks loaded from another `.blend`. Rendering, saving, and import and export operators work. Put anything else in a background CLI script, which has none of these limits.
- **Windows Smart App Control.** Both clients use the package's Python module entry point. If Windows blocks a uv-managed interpreter, install signed Python 3.13 from python.org and set `python-preference = "system"` in `%APPDATA%\uv\uv.toml`. Check the selected interpreter with `uv python find 3.13`.
- **Outdated addon.** When the MCP reports one, run `uvx --python 3.13 --from mcp-for-blender==<pinned version> python -I -X utf8 -m blender_mcp install-addon` in the user's own terminal, because an agent sandbox or packaged app may write to a private copy of `%APPDATA%`. Then ask the user to disable and re-enable the MCP for Blender add-on (or restart Blender) and start its server from the 3D Viewport sidebar. Do the same after changing the pin.

## Audit with numbers

Run the [shared audit](../../scripts/blender/asset_audit.py) after every structural step and before export. It reports floating or disconnected parts, ground offset, size against the design, triangle budget, non-manifold and degenerate geometry, missing UVs, skin weights over the glTF limit and, on request, self-intersection.

```console
blender --background 'art_source/<asset>/<asset>.blend' --python scripts/blender/asset_audit.py -- --objects Body,Lid --size 0.6 0.6 0.9 --budget 8000 --output '.godot/art-work/<asset>/audit.json'
blender --background --factory-startup --python scripts/blender/asset_audit.py -- --glb 'assets/models/<asset>/<asset>.glb'
```

Sizes are in Blender axes (Z up). For a model whose origin is not on the floor, pass `--ground <z>`. Pass `--self-intersection` when you need the self-intersection audit. The Blender MCP cannot import the audit (see [live sessions](#live-sessions)): save the file with `bpy.ops.wm.save_mainfile()` and run the first command on it.

Keep asset-specific checks (animation clips, tooth occlusion, finger flexion) in the asset's own script and call `audit()` for the shared part. After changing `asset_audit.py`, run `blender --background --factory-startup --python scripts/blender/test_asset_audit.py`.

## Look, then hand off

Render a fixed set of review views (front, side, back, three-quarter, top; clay and textured), read each once against the reference, and fix what the numbers and the views show. Verify integration with a gameplay capture, then hand the in-game result to the user with a playground. Do not loop on more renders to decide taste.
