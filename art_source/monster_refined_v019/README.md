# Raker v019: Blender Source Hand Orientation Correction

v018's idle/walk/chase/sprint used incorrect hand twisting, with both thumbs facing backward and palms facing outward. Previous fix period grip correction did not address source animation. V019 retains v018's mesh, material, 2.18 m height, 46 bones, and 41 animation segments, baking the correct hand orientation into the source.

- Scene `MONSTER_REFINED_V019`; `Refined019_Rig`/`Refined019_Mesh`.
- Idle, walking, running, sprinting, crouched idle/walking: thumbs facing forward, palms facing inward.
- Landing, injury, death and their crouched versions: retain original finger main direction, correct thumbs to face forward projection.
- Three sets of grab bites totaling 18 segments: thumbs facing player's neck, palms facing down, fingers extended forward with the end joints bent downward. Extending/releasing retains blended transitions.
- Forearm twisting is measured based on the actual thumb direction in the bind pose, shared with the wrist, not using the old version's already incorrectly twisted wrist as a reference. Other climbing/structure attack segments are retained.
- Do not change rest pose binding, mesh left and right hand geometry, bone length, root bone, head/neck, or mouth animation. The source rest pose is the binding pose. Opening the file defaults to displaying the corrected idle.

## Reconstruction and Inspection

```powershell
blender --background art_source/monster_refined_v018/monster_refined_v018.blend --python art_source/monster_refined_v019/build.py
blender --background art_source/monster_refined_v019/monster_refined_v019.blend --python art_source/monster_refined_v019/finish.py
blender --background art_source/monster_refined_v019/monster_refined_v019.blend --python art_source/monster_refined_v019/audit.py
blender --background art_source/monster_refined_v019/monster_refined_v019.blend --python art_source/monster_refined_v019/render_review.py
blender --background art_source/monster_refined_v019/monster_refined_v019.blend --python art_source/monster_refined_v019/review_workspace.py
```

Export all 41 NLA tracks from `finish.py`, keeping formal node names. Copy `raker_refined_v019.glb` to `assets/models/raker/raker.glb`. `hand_orientation.json` saves directional samples at the beginning/middle/end of each correction segment; `validation.json` saves frame-by-frame interleaving, root bone, and mouth inspection across the entire animation.

Side view close-up of the thumb of `render_review.py` with a golden temporary mark on the thumb skin, not saved to `.blend` or GLB. Camera fixed, left side is the monster's front:

| Old source: thumb facing backward | v019: thumb facing forward |
| --- | --- |
| ![Old version ](018_thumb_side.png) | ![New version ](019_thumb_side.png) |

![Front view palm facing inward ](019_idle_front.png)

Official Godot verification is `tests/test_raker_source_hands.gd`, especially turning off runtime pose correction during verification, checking the thumb and palm direction of the imported animation itself.
