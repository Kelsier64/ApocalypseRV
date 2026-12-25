# Corroded Car Battery

`build.py` turns the RV's [service battery](../rv_service_parts/README.md) GLB into the salvage prop. It resizes it to the item's 303 × 221 × 188 mm box collider, swaps every material for a faded and rusted one, grows sulphate on both posts, bakes one 1024 px texture set, exports the GLB and renders the inventory PNG. The service battery itself is only read. Rebuild this prop after changing that model. Run from the repository root with Blender 5.2.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/corroded_car_battery/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/corroded_car_battery/corroded_car_battery.glb --size 0.303 0.188 0.221 --size-tolerance 0.006 --ground -0.1105 --budget 6000 --render-dir .godot/art-work/corroded_car_battery/export-review --strict
```

Use `-- --blockout` for the untextured shape under `.godot/art-work/corroded_car_battery/`, or `-- --model <path> --icon <path>` to preview outside the delivery paths.

The plate faces Godot +Z and the posts sit toward −Z. The sulphate hangs over the rear edge and the left end by up to 5 mm, which the [scene](../../props/scavenge_loot/corroded_car_battery.tscn)'s collider leaves out.
