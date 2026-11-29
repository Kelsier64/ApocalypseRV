# Raker v016: Lower Jaw, Biting, and Movable Neck

Source is v015. Neutral height 2.18 m, 8,060 vertices / 16,116 triangles unchanged. Retains hunched posture, inward-facing palms, slight head-up, and baked dirty texture. Adds lower jaw bone and dark oral material, exports 46 bone deformations, 3 materials, 41 segments 60 fps in-place animations.

`monster_refined_v016.blend` retains editable scene `MONSTER_REFINED_V016`. `raker_refined_v016.glb` has been copied to official [raker.glb](../../assets/models/raker/raker.glb).

Same directory `grab_*.png` is a preview during production, earlier than final shoulder weighting and seated arm raise corrections. Final appearance should be based on Blender / official GLB and game playground.

## Production and Reconstruction

In Blender 5.2.2 LTS on existing v015 source file, execute `author.py` to create v016 scene, lower jaw, and animations. Then execute `refine_skin.py` to smooth shoulder weighting and limit four influencing bones per vertex, add oral material. `rebake.py` only re-bakes existing v016 biting action, suitable for subsequent pose adjustments, cannot replace initial modeling. Do not re-execute `author.py` when existing v016 scene is already present.

Execute `audit.py` to scan all 2,121 frames of 41 segments, then execute `finish.py` to export and save. Source path is set in each script's `OUT`; output is segmented by NLA track, only selecting character mesh and skeleton, only exporting deforming bones. After completion, copy GLB to production asset directory, execute Godot import and Raker test.

## Animation Specifications

- Retains original 23 segments of animation, existing duration, and closed-mouth posture. Uses 60 fps baking to express precise biting timing.
- Six segments for standing / low posture / seated: reaching out 0.6 seconds, gripping cycle 1 second, biting 0.65 seconds, releasing 0.35 seconds, struggling / empty grasp each 0.45 seconds.
- Maximum jaw opening 38°, 0.38 seconds for biting. Seated shoulder and elbow raise to avoid chair back. Shoulder weighting has been corrected, wrist remains natural along forearm.
- Neck tracking and contact point correction is handled by SkeletonModifier3D in the game after animation evaluation. Source file keeps root fixed in place.

Final [interleaved scan](validation.json) excludes non-adjacent triangle intersections. Excludes faces with shared vertices, does not include all runtime IK, arbitrary cross-animation blending, and vehicle roll.
