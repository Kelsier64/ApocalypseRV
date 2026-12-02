# Raker v022 Motion Refinement

[Editable Source](raker_motion_v022.blend) · [Official GLB](../../assets/models/raker/raker.glb) · [Playback Controls](../../enemies/raker_visual.gd)

Blender 5.2.3 LTS, Scene `RAKER_MOTION_V022`, Object `Motion022_Rig`/`Motion022_Mesh`. Copied independent skeleton, mesh, and animation from [v021](../monster_refined_v021/README.md), preserving original source. 54 deformation bones, rest pose, skinning, and texture remain unchanged; 60 fps, 41 NLA tracks. Preview walk after opening. Keep all NLA tracks muted before switching action, and use corresponding action slot.

This update includes nine segments:

- idle/crouch_idle: Smaller pelvis movement, chest and back breathing, shoulder and wrist delay, avoiding full-body synchronized squatting.
- walk/chase/sprint/crouch_walk: Weight-bearing side shift, hip and shoulder counter-rotation, different leg swing timing, ankle rotation after foot sole lifts off. Support phase foot sole moves backward at constant speed. Two-segment leg IK is baked after solving during production, no solver is added during execution.
- attack_left/attack_right/crouch_attack: Lowered stance, hip-driven swing, recovery stabilization. Standing animation start and end align with hunched standby. Contact time at 0.72 seconds for standing, 0.60 seconds for crouched, and 1.2 seconds for full segment.

Original gait design speed is walk 1.13, chase 2.3, sprint 6.0, crouch_walk 0.4 m/s. production model scaled up 1.2 times, playback control synchronized with proportional conversion. Left foot swing center at phase 0, right foot at 0.5, faster gait shortens support phase. Cross-gait blending continues to use phase transfer.

## Export

Select skeleton and skin, temporarily name `Raker_Rig`/`Raker_Mesh`; clear active action and open NLA tracks. Use glTF Binary, Selected Objects, Active Scene, NLA Tracks, Force Sampling, Deformation Bones, Y-up, no vertex color. Restore original object names and preview action after export. Texture is embedded from source.

production asset only replaces nine segments of animation: map exported channels to original GLB node by bone name, copy animation sampler, accessor, and bufferView data. Keep original nodes/meshes/skins/materials/images and another 32 segments of animation, so no visual or binding differences caused by re-exporting mesh. Godot still uses existing 30 fps import settings. Production, export, and intermediate file checks are located in gitignored `.godot/raker-motion/`.

## 2026-11-08 This round of inspection

- Check nine segments export duration, finite values, root no drift, and loop start and end consistency. Other 32 segments of animation fully retain original mesh, skeleton, skin, material, and texture data.
- Blender checks deformed mesh after each integer frame for nine segments: lowest foot sole during walking and running about +0.16 mm. Other segments have minimum error less than 0.1 mm. Three segments of crouched stance have maximum height 1.508 m, multiplied by 1.2 becomes about 1.810 m, below 1.85 m collision clearance.
- Godot import and `uv run scripts/test.py --test-filter test_raker_grab.gd` passed, including grab bite, input/ownership cleanup, and added low-speed gait frequency, sprint delay, gait phase, and independent animation resource checks.
- Flat animation display uses official Raker scene and game rendering. It is an animation view, not representing complete AI navigation, slopes, sharp turns, climbing, wheel drive, or group monster verification. No new terrain foot sole IK added, and no exhaustive enumeration of self-intersections under all cross-animation blends.
