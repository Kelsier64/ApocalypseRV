# Raker v018: Crouched posture with raised head, native lip seam and hidden teeth

The mouth was rebuilt using the v016 grid preserved in the v017 file, so it did not adopt the v017 external lip ring, gum, and exposed teeth. Native facial geometry connects to three layers of skin transition and four layers of inner oral wall, with 18 teeth arranged along the arc of the mouth. The teeth are covered by skin when the mouth is closed and become visible when the mouth is open. The skin retains its original dirty texture map, and the mouth area UV has area, avoiding zero-area UV stretching into stripes. The skin backside is removed to prevent the back of the chin skin from being visible from inside the mouth.

- Scene `MONSTER_REFINED_V018`; Mesh `Refined018_Mesh`, Skeleton `Refined018_Rig`.
- Neutral height 2.18 m, 9,129 source vertices, 18,182 triangles, 4 materials, 46 deforming bones, 41 segments of animation.
- Lower jaw closes in non-bite segments. During bite, the lower jaw gradually opens from 0.045–0.22 s to 27°, remains at that position until 0.285 s, completes rapid bite at 0.38 s, and has a 2.5° minor rebound from 0.40–0.53 s.
- Root bone does not move. The game's head-neck tracking, contact IK, and face-to-shoulder spine correction is located at `enemies/raker_pose_modifier.gd`, and is not baked into the animation.

## Rebuild

In the project root directory, run with Blender 5.2.2 LTS:

```powershell
blender --background art_source/monster_refined_v017/monster_refined_v017.blend --python art_source/monster_refined_v018/build.py --python art_source/monster_refined_v018/finish.py
blender --background art_source/monster_refined_v018/monster_refined_v018.blend --python art_source/monster_refined_v018/audit.py
```

`build.py` copies source and animation for rebuild; `finish.py` exports only the newly selected model/skeleton, keeping formal node names; `render_review.py` can re-shoot front-facing closed mouth/open mouth preview. Copy `raker_refined_v018.glb` to `assets/models/raker/raker.glb`, then run import and Raker regression.

## Validation Scope

[validation.json](validation.json) saves frame-by-frame check of 41 animation segments, root bone translation, lower jaw angle, tooth collision, and five-directional occlusion raycasting. Body self-intersection scan excludes intentional contact areas of the mouth seam/oral cavity and root embedding. Raycasting sampling does not equal pixel-perfect guarantee for all angles. Mouth appearance is additionally previewed in Blender and checked in the game first-person view.

Historical models and scenes are preserved. Does not overwrite user opened but unsaved Blender windows.
