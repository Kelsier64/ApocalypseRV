# Raker v020: Four fingers' knuckles bend toward the palm

Retain the confirmed thumb and palm orientation from v019. Correct the flexion of the index, middle, ring, and pinky fingers in Blender binding pose, mesh, and full 41-segment animation.

- Scene `MONSTER_REFINED_V020`; `Refined020_Rig`/`Refined020_Mesh`. Open default display idle.
- Create left and right palm faces based on the actual positions of wrist/middle/thumb. Do not use global Euler axis to determine finger flexion.
- In v019 REST, the second joint flexion angle of the fingers was −20.22° to −23.59°, bending toward the back of the hand. In v020, both joints' bind pose and skinning vertices are synchronized reset. When the hand is hanging naturally, the palm side is +20.22° to +23.59°, with the base joint at least +3°.
- All 41-segment animations are resampled and redirected for the four fingers. The second joint is limited to 12–70° on the palm side, retaining the original flexion range and finger spreading direction. The grip source second joint is approximately 47.5–50°.
- The world transformation of `hand`, `thumb_01`, and `thumb_02` compared frame by frame with v019 has an error less than 1e-5. The wrist, thumb, head and neck, mouth, materials, and neutral height of 2.18 m are retained.
- 9,129 vertices/18,182 triangles/4 materials/46 bones/41 animations, quantity remains unchanged.

## Rebuilt

```console
blender --background art_source/monster_refined_v019/monster_refined_v019.blend --python art_source/monster_refined_v020/build.py
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v020/finish.py
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v020/audit_fingers.py
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v020/audit.py
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v020/render_review.py
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v020/review_workspace.py
```

Copy `raker_refined_v020.glb` to `assets/models/raker/raker.glb`, `validation.json` to the same directory `animation_audit.json`, and re-import into Godot.

`finger_validation.json` records REST and frame-by-frame finger flexion angles, thumb/palm preservation errors. `validation.json` records frame-by-frame non-adjacent body face intersections, teeth, fixed root, and closed mouth hidden teeth scan. Mouth seam, oral cavity, and tooth root contact areas are excluded according to existing rules.

| v019: Bend toward the back of the hand | v020: Bend toward the palm |
| --- | --- |
| ![Before correction](019_idle_fingers.png) | ![After correction](020_idle_fingers.png) |

`render_runtime.gd` is rendered with the formal Godot model and activated pose corrector for fixed grip pose. The four `runtime-grip-*.png` are Forward+ GPU outputs, not manually operated playback. It can be reproduced using `uv run scripts/agent/launch-godot.py --  --log-file.godot/grip-v020-runtime.log --script art_source/monster_refined_v020/render_runtime.gd`.

