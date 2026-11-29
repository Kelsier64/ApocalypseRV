# Split Claws v012: Head and Body Encryption

2026-09-22, created based on user feedback regarding low polygon count on the body and head, made in Blender 5.2.2 LTS.

- [Blender Original File](monster_refined_v012.blend): Editing Scene `MONSTER_REFINED_V012`, preserving previous versions and shared animations.
- [GLB Model](raker_refined_v012.glb): Copied to [Official Game Assets](../../assets/models/raker/raker.glb), 45 deformation bones, 22 segments of animation, using the embedded v011 2K dirt texture.
- [Head Preview](head.png), [Full Body Preview](threequarter.png), [Front](front.png), [Side](side.png), [Back](back.png), [Low Posture](crouch.png) are all actual model renders.

## Geometry Changes

| Item | v011 | v012 |
| --- | ---: | ---: |
| Source Vertices | 2,966 | 8,060 |
| Triangle Faces | 5,928 | 16,116 |
| Neutral Height | 2.18 m | 2.18 m |

Refined details on the head, neck, and body, and actually smoothed vertex positions, smoothing the chest, back, and head contours. Full body uses smooth normals. Deep eye sockets and mouth areas use lower smoothing intensity to retain indentations. Original deformation areas on shoulders, hips, and limb joints maintain existing topology, avoiding evenly distributing polygon count across all areas. The top of the head is locally adjusted to maintain 2.18 m, skeleton and collision size are not scaled.

Retained v011's UV, skin texture, and 22 segments of animation. Added vertex interpolation for UV/ bone weights. The mouth still moves with the skull, no new independent mouth opening animation was added.

[Blender Data Check](validation.json): 0 non-manifold edges, 0 zero-area faces, 0 unbound vertices; 729 frames of zero non-adjacent triangle intersections. Low posture is approximately 1.501 m. Not exhaustively tested across animation blending, nor tested GPU performance with large numbers of on-screen monsters.

## Reconstruction

Open the source file containing v011 scene, sequentially execute [refine.py](refine.py), [audit.py](audit.py), [finish.py](finish.py). Refine only reconstructs its own v012 scene, manual editing should first save a copy. Finish uses already packaged v011 textures, does not re-bake or modify old materials. Output path is at the top of the file.

