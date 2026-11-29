# Monster GLB Test Import

This page records the Zombie model test import and acceptance on 2026-09-22. The Zombie scene and this test GLB have been removed from the working tree. The following scene paths and behavior descriptions are historical states. Current enemy models see [Raker](../raker/README.md).

Source: `C:/Users/evan4/Projects/3d/exports/godot/monster_export_test.glb`, copied on 2026-09-22. Source file not modified.

SHA-256：`7B50DED7AD30BB9F7568E5C2531378A1FBE273B64722AA17BEAA50CA6CDBC2A0`。

- 1 skinned mesh, 45 deformation bones, 2 materials, 3,146 triangles. No UV map.
- Source height 2.18 m, front +Z, foot origin. Godot import preserves original size and skeleton.
- The `enemies/zombie.tscn` scene at that time rotated `BodyMesh/Model` Y 180°, scaled `1.5 / 2.18` proportionally. BodyMesh was moved up 0.25 m to align with the original capsule bottom. Collision, health, navigation, and climbing parameters remain unchanged.
- [Appearance Script](../../../enemies/monster_model_visual.gd) copied `TEST_InPlace` as a looping preview animation. Injured uses each monster's independent material overlay, preserving imported materials. Old capsule arms are no longer overlaid on the model, trailer sound effects are retained.
- `TEST_RootMotion` retains imported but does not play in the game, avoiding duplication with AI movement. Its root position data still retains +Z 1 m. Not yet integrated with root-motion extraction.
- This is a model test import, with no official idle/walk/attack/climb/death animations. All states currently play the original in-place test posture, hence limitations of sliding and actions not matching the context. Death uses shrink and disappear.
- Retains original capsule collision, arms and long limbs do not hit individually, may intersect with near walls/climbing surfaces. If using the source 2.18 m size, additional acceptance of collision, interior height, and climbing geometry is required.

[Close-up Preview](../../../tests/playgrounds/monster_model_playground.tscn): official monster approaches the player, F6 shoots the monster 5 HP, R resets. F3/F4 uses wall checks from the pursuit scene.

