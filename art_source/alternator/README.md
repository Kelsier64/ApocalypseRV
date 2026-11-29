# Alternator

The [item scene](../../props/scavenge_loot/alternator.tscn) uses the centered 0.24 × 0.205 × 0.193 m [runtime model](../../assets/models/alternator/alternator.glb).

The [reference](reference.png) was generated with Codex ImageGen. The prompt requested a single object in a three-quarter view, on a transparent background and without readable markings. Worn cast-aluminum alternator with cooling vents, a grooved pulley and two mounting ears.

TRELLIS.2 ran the 1024 single-image profile with seed 42 and prompt ID `6aad2b77-cfb1-4a7d-ac44-10d33d6e8a7f`. Rotated 180 degrees in the fitted mesh. Blender 5.2 voxel remesh at 1.15 mm and selective bake of base color and normal onto the reduced mesh. The runtime uses up to 512 px textures and 5,782 triangles. The editable mesh and textures are in `editable/`. See [model parameters](model_parameters.json) for the fit and hashes.

The final mesh was reviewed in six textured and six clay views. The recesses around the vent spokes show some baked texture variation. The compact centered collision is shared by the pickup and placement preview.
