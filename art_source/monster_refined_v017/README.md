# Raker v017: Face-to-face bite attack and oral refinement

Copied independently from v016, including scene, skeleton, mesh and 41 animation segments. Maintained neutral height of 2.18 m, 46 deforming bones, hunched posture and closed mouth base. Added upper and lower lip edges, 18 misaligned yellowish teeth and tongue surface. Inner lining of the mouth expanded to the inner side of the lower lip, eliminating the jagged color blocks during mouth opening. Model consists of 8,847 vertices/17,556 triangles, 6 materials, with new materials using embedded textures.

Source `monster_refined_v017.blend`, scene `MONSTER_REFINED_V017`; official export `raker_refined_v017.glb` has been installed to [game assets](../../assets/models/raker/raker.glb). [Close-up mouth shot](mouth_review.png) is a dedicated bite pose in Blender.

Reconstruction: executed `refine_mouth.py` in Blender source including v016, then executed `audit.py`, `finish.py`. Scripts inside `OUT`/output path need to correspond to the working directory. Do not re-create on existing v017 scene. Historical v016 files remain unchanged.

Face-to-face probing in the game is solved by `raker_pose_modifier.gd` with three vertebrae rotation in animation, root and bone length remain unchanged. Player head can pull forward up to 28 cm, sphere sweep blocking wall penetration, body/seat not moving. Base animation time and bite damage points carry over from v016.

[Frame-by-frame scan](validation.json) checked body self-intersections and tooth interpenetration in 41 segments/2,121 frames. Lip edges and tooth roots embedded into skin/gums are intentional joins, excluding these junctions. This scan does not cover all runtime pose calculations.
