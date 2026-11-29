# Raker v021: Complete Rebuild of Both Hands

Create an independent `MONSTER_REFINED_V021` scene from the v020 file. Remove the original palm, thumb, and four fingers below the wrist, totaling 392 vertices, and rebuild both hands. Not rotating or adding faces to the old finger mesh.

- New palm/thickness of the back of the hand, thumb bulb and palm-side bulge, saddle-shaped transition at the base of the thumb, four independent finger gaps, finger joint support rings, rounded fingertips, and a nail surface embedded mesh.
- Three phalanges (proximal/middle/distal) for each of the four fingers, two phalanges for the thumb. Add `index/middle/ring/pinky_03_L/R`, totaling 54 exported deformation bones. Blender also retains 10 existing control bones.
- New vertex weights are rebuilt from the bone joints and support rings. The wrist gradually connects to the original forearm. Each hand has 3,211 new vertices, `RebuiltHand_L/R` non-bone vertices are marked to indicate their range for verification.
- Re-extracted hand UVs, 1024² hand dirt texture and worn nail material. The wrist seam has an independent UV strip, without black stripes from cross-old UV island interpolation.
- All 41 segments of animation are re-made for three-finger bending and thumb closing, arranged according to standby, walking, climbing, and grasping phases. Natural hanging hands and three sets of biting and gripping all bend toward the palm.
- Retain 2.18 m height. The whole body now has 15,159 vertices, 30,242 triangles, and 6 materials. The positions of the 8,737 source vertices outside the hands are completely preserved.

## Rebuild order

```powershell
blender --background art_source/monster_refined_v020/monster_refined_v020.blend --python art_source/monster_refined_v021/build.py
blender --background art_source/monster_refined_v021/monster_refined_v021.blend --python art_source/monster_refined_v021/audit_hands.py
blender --background art_source/monster_refined_v021/monster_refined_v021.blend --python art_source/monster_refined_v021/audit.py
blender --background art_source/monster_refined_v021/monster_refined_v021.blend --python art_source/monster_refined_v021/finish.py
blender --background art_source/monster_refined_v021/monster_refined_v021.blend --python art_source/monster_refined_v021/render_review.py
blender --background art_source/monster_refined_v021/monster_refined_v021.blend --python art_source/monster_refined_v021/review_workspace.py
```

Copy `raker_refined_v021.glb` to `assets/models/raker/raker.glb`, copy `validation.json` to the same directory `animation_audit.json`, and import into Godot. Godot will extract `raker_hand_albedo.png` for production asset reference.

Verify actual deletion/replacement of vertices, preservation of body vertices, no non-manifold edges on the hands, weight sum, continuity of three-phalanx bones, and 41 segments of frame-by-frame bending for `audit_hands.py`. `audit.py` continues to use body/self-intersection, root, and closed-mouth hidden teeth checks. Switch to material and connected components for teeth, no longer assuming teeth are at the end of the vertex array.

`render_review.py` provides REST, idle, grab_stand_hold palm/backs/side/slope low-poly models and material-rich close-ups. `render_runtime.gd` uses the official game model and SkeletonModifier3D; `render_playground.gd` automatically triggers official ground grabbing and captures a first-person view. Both are GPU rendered and automated processes, not manual playback.

| New palm and finger gap low-poly models | New materials and three-phalanx gripping |
| --- | --- |
| ![Low-poly](idle_oblique_clay.png) | ![Gripping](grab_stand_hold_skin.png) |

[Game Close-up](runtime-grip-hinges.png) · [Model and Weight Verification](hand_validation.json)
