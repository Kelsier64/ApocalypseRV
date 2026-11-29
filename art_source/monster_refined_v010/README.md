# Monster Model Refinement v010

2026-09-22, created in Blender 5.2.2 LTS based on the user-provided grayscale long-armed monster reference image. Based on Raker v008 animation model. Currently delivered as standalone art, not yet replaced in the official game `assets/models/raker/raker.glb`.

## Delivery

- [Blender Original File](monster_refined_v010.blend): Current scene `MONSTER_REFINED_V010`, mesh `Refined010_Mesh`, skeleton `Refined010_Rig`. Retains original scene, v009 view scene, and animation.
- [Portable GLB](raker_refined_v010.glb): Only the new model and skeleton, includes 22 animation segments and embedded PNGs. Does not include view lighting, camera, or floor.
- [1024 × 1024 Skin Texture](raker_albedo_1k.png): Already packed into Blender. Uses original UV, texture follows the surface when skeleton deforms.
- Actual Blender Render: [Front](front.png), [Side](side.png), [Back](back.png), [Diagonal Front](threequarter.png), [Low Posture](crouch.png), [Head](head.png).

## This Version Modifications

Head slightly forward, narrowed lower face, adjusted eye socket and brow bone. Increased concave chest and abdomen, rib and sternum undulations. Strengthened shoulder blades, upper back volume, and spine groove. Retained long arm proportions, slightly adjusted hand and forearm tendon surface, fingertips changed to deeper dry keratin color. Added gray and white mottled skin color, retained low polygon appearance.

Only refined chest, neck, and head areas requiring detail. The initial full-body refinement caused shoulder intersection when raising arms, which has been changed to retain original joint mesh and re-scanned through all animations. No changes were made to the original shared animation actions.

## This Version Validation

[Data](validation.json): Neutral mesh height 2.180000067 m, 2,530 vertices, 5,056 triangles, 45 deformation bones; 0 non-manifold edges, 0 zero-area faces, 0 unbound vertices, maximum weight sum error 4.48e-8.

22 animation segments with 729 baked frames: 0 non-adjacent triangle intersections. Low posture segment height up to 1.527 m, still less than 1.60 m low posture capsule. Intersection checks exclude triangles with shared vertices, animation blending not exhaustively checked. Climbing and vaulting model origin relative to foot can have negative height, same as original v008 animation semantics.

Godot 4.7.2 uses GLTFDocument to directly load this version GLB: height, 45 bones, 22 animations, texture and UV of two material surfaces all passed. Log located at `.godot/refined-v010-import.log`. This is new asset loading validation. This version did not re-run game combat or vehicle behavior regression, nor operated game window.

## Reconstruction

Used source copy containing Raker v008 and v009 view scenes, executed sequentially in Blender [refine.py](refine.py), [audit.py](audit.py), [finish.py](finish.py). Script output path located at the top. `refine.py` Only reconstructs its own v010 scene. Reconstruction will clear manual edits in the scene, save a copy first. `finish.py` Baked textures, output GLB, and rendered multi-angle views. After modification, should regenerate `validation.json`.

This version uses skin texture and fixed roughness, no separate normal map, terrain foot IK, or per-finger IK.
