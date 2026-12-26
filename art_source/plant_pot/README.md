# Plant pot

`build.py` builds the plant pot, the tomato plant's growth stages, the harvested tomatoes and the seed packet, exports four GLBs to `assets/models/plant_pot/`, and renders the three inventory PNGs. Colours are painted on the vertices, and [import_painted.gd](../../assets/models/plant_pot/import_painted.gd) makes Godot show them. Run it from the repository root with Blender 5.2, then reimport in Godot.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/plant_pot/build.py
```

Use `-- --models <path> --icons <path>` to preview a build outside the delivery paths. [PlantPot](../../equipment/plant_pot.gd) looks up these parts by name:

| Model | Parts |
|---|---|
| `plant_pot.glb` | `Pot`, and `Soil`, which the script darkens while the soil is wet |
| `tomato_plant.glb` | `Sprout`, `Young`, `Ripe` and the same names with `Dry` for a drooping plant. They stand on the pot's soil at `SOIL_TOP` and share the pot's origin |
