# Charging dock

`build.py` builds the dock, exports `assets/models/charging_dock/charging_dock.glb` and renders its inventory PNG. It reuses the painted material and icon studio of the [plant pot build](../plant_pot/build.py). Colours are painted on the faces, and [import_painted.gd](../../assets/models/charging_dock/import_painted.gd) makes Godot show them. Run it from the repository root with Blender 5.2, then reimport in Godot.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/charging_dock/build.py
```

[ChargingDock](../../equipment/charging_dock.gd) finds the `Lamp` mesh by name and adds its glow. The mat and contacts end at the height of the `Seat` marker in [charging_dock.tscn](../../equipment/charging_dock.tscn).
