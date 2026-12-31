# Player Dismemberment and Injury Animations

The [dispatcher build](../../../art_source/dispatcher/README.md) dresses the original v020 segmented body and preserves its neck cut at Blender Z = 1.36 m. The production donor has 23 meshes, 21,554 triangles including closures, eight materials and 41 deform bones. Five cuts separate the head and whole arms and legs from the torso.

- `Part_<part>__*` supplies the surface. The storm cape stays on the torso. The pocket follows the left leg and the lower zip follows the right leg.
- `Wound_<part>` closes the body and `Cap_<part>` closes the detached limb. The closures retain their cloth, muscle, bone and marrow materials.
- `player_injury_animations.glb` supplies six 60 fps clips. Its preview mesh and texture are independent of the live uniform.

The [injury animation source](../../../art_source/player_dismemberment/player_dismemberment.blend) holds the crawl clips. [The injury animation script](../../../scripts/build_player_injury_animations.py) exports `prone_idle`, `crawl_missing_left_leg`, `crawl_missing_right_leg`, `crawl_no_legs`, `crawl_onearm_L` and `crawl_onearm_R`. The one-arm suffix indicates the supporting hand. For surface changes, rebuild both live and segmented meshes from the same glove-corrected inputs.

Game retains official Skeleton3D and Skin, disassembly only serves as mesh source, bind index mapped by bone name. Animations converted with global rest differences and cached. GlTF omitted fixed channels filled with rest, parent matrix directly calculated, avoiding delayed caching for untree skeletons. All tracks still point to official 41 bones after conversion.

Detached pieces create independent skeletons, cross-cut weight re-bound to detached root bones, maintaining vertex world positions. Arms 2, legs 3, head 1 physics collision shapes, root not connected back to invisible torso.

Ground blood puddles use [Wet Red Material](../../../player/player_blood_pool.gdshader): Smooth merged liquid surface contour, random splashes, thin/thick color difference, low roughness, micro normal, and fading transparency. Use limited size plane grounded, follows hit carrier, no self-emission. Does not simulate liquid flow across stairs.
