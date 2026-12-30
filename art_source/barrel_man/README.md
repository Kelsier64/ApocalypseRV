# Barrel Man Blender Source

2026-10-07, modeling, UV, skin baking, rigging, animation, viewing, and GLB export completed using local Blender **5.2.2 LTS + Blender MCP**. No overwrite of original barrel. Work scene is `BARREL_MAN_AUTHORING`, originally opened Blender scene preserved.

- [Editable Source](barrel_man.blend): Human leg mesh, 11 bones, 10 sets of 60 Hz Actions, packed skin texture, barrel body reference and viewing studio.
- [Game GLB](../../assets/models/barrel_man/barrel_man.glb): Only output legs, toenails, skeleton, and animation, total of **42,846 triangles**. Barrel body shared with [original barrel](../../assets/models/oil_barrel/oil_barrel.glb), not repeated baking into GLB.
- [Skin Texture](skin_basecolor.png): 2048×2048, Blender procedural dirt material baking. Material and mesh are from this production. Barrel body source reused from [Barrel Source Record](../oil_barrel/README.md).

Second version of feet reshaped inner and outer ankle, Achilles tendon, heel, medial arch, and forefoot. Five toes have different lengths, rounded toe pads, and shallow joint wrinkles. Toenails are positioned based on actual toe surface rays, using thin curved surfaces that fit the skin and narrow free edges. Ankle skinning is limited to the lower leg/tendon area, avoiding pulling the entire sole when bending the ankle. First version complete `.blend` and GLB preserved in [versions/feet_v1](versions/feet_v1/).

Barrel height 1 m, diameter approximately 0.65918 m, total standing height approximately 1.9 m. Godot root origin on the ground. Blender Z upward, facing -Y, game visual child node rotated 180° to align with character -Z forward. `barrel` bone attached to original barrel, `pelvis`, left and right thigh/shin/foot/toes control both legs. Mesh includes patella, lower leg, ankle, heel, arch, five toes, and toenails.

## Production and Re-export

The following scripts require a live Blender session through **Blender MCP `execute_blender_code`**. They depend on `BARREL_MAN_AUTHORING` and the existing scenes being open together. That MCP is disabled, so port them to background scripts before changing this model. For new assets, follow the background Blender workflow in the 3D scenes skill for [Claude](../../.claude/skills/apocalypse-rv-3d-scenes/SKILL.md#blender) or [Codex](../../.codex/skills/apocalypse-rv-3d-scenes/SKILL.md#blender). Run model creation once in a clean work scene. You can rerun the animation and rendering scripts.

1. [build_model.py](build_model.py): Create and merge anatomical meshes, UV, baking, skinning. This script creates a new scene, save your own modifications before rerunning.
2. [optimize_model.py](optimize_model.py): Reduce polygon count on static mesh to game budget, correct sole. Has executed marker to avoid repeated reduction.
3. [refine_feet.py](refine_feet.py): Rebuild feet based on saved first version upper leg mesh, connect into closed mesh, rebind lower limbs and bake 2K skin. Can rerun. Does not repeat reduction on upper leg. After baking, remove old packed payload, reload and repack PNG, preventing GLB from including outdated textures.
4. [animate_export.py](animate_export.py): Rebuild Actions for this asset, 60 Hz baking and selection/active-scene-only export. Preserve other scenes. GLB does not include studio or barrel reference.
5. [render_review.py](render_review.py): Create studio and full-body view; [render_feet_review.py](render_feet_review.py) outputs new front view, heel, arch, toenails, and action close-up of feet, and save `.blend` copy.

| Animation | Second | Playback |
|---|---:|---|
| disguised | 1 | Loop, legs fully hidden inside barrel |
| rise / retract | 0.8 | Single, first landing then lifting. Retract legs in reverse |
| idle | 2 | Loop, slight center of gravity fluctuation |
| run / turn_left / turn_right | 34/60 | Loop, 6 m/s benchmark |
| sprint | 28/60 | Loop, 10 m/s benchmark |
| fall | 1 | Loop |
| land | 0.4 | Single |

Godot adjusts step frequency based on actual speed, transition by game scene seek. Limited double bone IK only corrects ground height of supporting foot (-8 to +10 cm), preserves original animation's heel/toe ground height, does not move root node of character. Running landing preserves gait and overlays brief center of gravity depression, stop landing plays land. Game only triggers explosion based on actual collision, animation does not provide attack events.

`test_barrel_man_assets.gd` After import into Godot, check all animations' 60 Hz poses, bones/weights, loop endpoints, barrel internal hiding, barrel wall junction, sole and explosion attachment points. Numerical and geometric testing does not replace game view verification.
