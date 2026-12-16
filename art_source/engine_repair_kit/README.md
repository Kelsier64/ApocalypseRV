# Engine Repair Kit

`build.py` builds the closed molded case, applies the shared loot wear texture, exports the GLB, and renders the inventory PNG. Run it from the repository root with Blender 5.2.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/engine_repair_kit/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/engine_repair_kit/engine_repair_kit.glb --size 0.4 0.28 0.24 --size-tolerance 0.002 --ground -0.12 --budget 5000 --render-dir .godot/art-work/engine_repair_kit/export-review --strict
```

Use `-- --blockout` after the build script to export just the shells, gasket and feet under `.godot/art-work/engine_repair_kit/`. Use `-- --model <path> --icon <path>` to preview the full build outside the delivery paths.

The [Godot scene](../../props/engine_repair_kit.tscn) uses the original 400 × 240 × 280 mm box collider at the origin. The feet reach Godot Y = −0.12 m, and the front latches face Godot +Z. The handle folds into the lid well and meets its blocks at the two pivot ends. The charcoal gasket sits between the base and lid. The hinges and latches span that seam. The closed case has six materials on one mesh.
