# Player Dismemberment and Injury Animations

2026-10-03, using existing player v020 grid/41 deforming bones as source, made in Blender 5.2.2 with Blender MCP. Existing v020 model and v021 normal movement animations are kept as original files.

- `player_dismemberment.glb`: Head, left and right whole arms, left and right whole legs, torso pieces. Originally 16,222 clothing/body triangles, after subdivision at the neck, total 16,366 triangles, retaining original surface area. Neck is fixed at source Z=1.36 m cut, single closure replaces the serrated weight boundary through the shoulder.
- `Part_<part>__*`: Visible body; `Wound_<part>_*`: Body end closure; `Cap_<part>_*`: Detached end closure. Closures include four materials: clothing, muscle, bone, and bone marrow.
- `player_injury_animations.glb`: Six sets of 60 fps in-place animations, `prone_idle`, `crawl_missing_left_leg`, `crawl_missing_right_leg`, `crawl_no_legs`, `crawl_onearm_L`, `crawl_onearm_R`. Last two sets suffix indicate still usable hands.
- `*_PLAYER_BaseColor_512.png`: Existing player color texture extracted by Godot from GLB, no new external materials.

2026-10-04, recreated six segments of crawling actions using local Blender 5.2.2: chest and abdomen kept low, forearms alternately supporting the ground, remaining legs dragged backward. Each hand pulled back 0.34 m in the first 67% of the cycle, then lifted low forward in the last 33% to switch hands. Hands differ by half a cycle, single-hand version pulled by the surviving hand. Limbs use joint calculations maintaining bone segment lengths, ground height includes inner lining, gloves, and boots thickness. Camera and animation frame rate adjusted in Godot.

Editable source: [player_dismemberment.blend](../../../art_source/player_dismemberment/player_dismemberment.blend). Currently `Player_Dismemberment_Refined` scene preview lacks left leg crawling posture. Six sets of injured actions retained in temporarily muted NLA tracks. Previous production scene retained for comparison, its objects added `Previous_` prefix.

When rebuilding, first import production player v020 GLB into an independent Blender scene, then execute [Disassembly Script](../../../scripts/build_player_dismemberment.py), followed by [Animation Script](../../../scripts/build_player_injury_animations.py). Both scripts use currently selected production scene and `PLAYER_Rig`; disassembly script's `ROOT` needs adjustment across different checkouts, animation script parses project path from its own file location. Do not execute on scenes containing other work. If only redoing animations, directly execute the second script in the original source scene. Animation script only exports injured animation GLB, not overwriting already adjusted disassembly GLB.

After rebuilding the mesh donor, apply the [shared glove thumb correction](../../../art_source/player_gloves/README.md) to the original exports. Both segmented arms use the same thumb surface as the intact player.

Game retains official Skeleton3D and Skin, disassembly only serves as mesh source, bind index mapped by bone name. Animations converted with global rest differences and cached. GlTF omitted fixed channels filled with rest, parent matrix directly calculated, avoiding delayed caching for untree skeletons. All tracks still point to official 41 bones after conversion.

Detached pieces create independent skeletons, cross-cut weight re-bound to detached root bones, maintaining vertex world positions. Arms 2, legs 3, head 1 physics collision shapes, root not connected back to invisible torso.

Ground blood puddles use [Wet Red Material](../../../player/player_blood_pool.gdshader): Smooth merged liquid surface contour, random splashes, thin/thick color difference, low roughness, micro normal, and fading transparency. Use limited size plane grounded, follows hit carrier, no self-emission. Does not simulate liquid flow across stairs.
