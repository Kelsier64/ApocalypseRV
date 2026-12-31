# Dispatch uniform on Player v020

The [production visual](../../../player/player_model_visual.tscn), corpse and import fixtures use [this model](player_export_test_v020.glb). [Rebuild it in Blender](../../../art_source/dispatcher/README.md) with the matching segmented and printed bodies.

- Eight skinned meshes, 41 deform bones, 17,954 triangles and four materials. The [shared 1024 px atlas](dispatch_fabric.png) supplies the colours. Vertex colours add contact shadows.
- Height 1.60 m in the neutral pose. Feet at the origin, +Y up, +Z forward. The visual wrapper turns 180° around Y.
- The original inverse binds, bone transforms and eight-second `TEST_v020_POSE_SAMPLES` clip stay in the file. Keep the [24 fps import](player_export_test_v020.glb.import) with named skins, optimizer and animation compression off.
- Production removes the validation library on its own instance and installs [v021 locomotion](../player_animations_v021/README.md). Camera layers preserve the head and shoulder cape in observer views and shadows.
- The old 512 px texture remains an input to the [Overprint](../../../enemies/overprint/overprint_visual.gd).

Run `uv run tests/playgrounds/player_import_v020/audit_glb.py` for the file contract. The [import fixture](../../../tests/playgrounds/player_import_v020/playground.tscn) displays the original pose samples. The [ragdoll fixture](../../../tests/playgrounds/player_ragdoll_v020/playground.tscn) exercises the 14-body rig.
