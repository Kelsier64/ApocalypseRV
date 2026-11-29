# Monster v011: Dirt, Deep Eye Sockets and Mouth

2026-09-22, based on user feedback 'material not dirty enough, eye sockets not deep enough, missing mouth', modified v010 in Blender 5.2.2 LTS.

- [Blender Original File](monster_refined_v011.blend): Scene `MONSTER_REFINED_V011`, containing textures. Retains previous scene and shared animation.
- [GLB Model](raker_refined_v011.glb): 22 segments of animation, 45 deformation bones, PNG is embedded. Has been integrated with [Official Game Assets](../../assets/models/raker/raker.glb) as per subsequent user requests.
- [2048 × 2048 Skin Texture](raker_albedo_2k.png): Deeper earthy dirt spots, eye area and under-eye drag marks, neck and armpit buildup, dirtier hands and feet.
- [Head Close-up](head.png), [Full Body Diagonal](threequarter.png), [Front](front.png), [Side](side.png), [Back](back.png), [Low Posture](crouch.png). All images are Blender renderings of the actual model.

Eye sockets are expanded and deepened inward, with a maximum additional indentation of approximately 3.4 cm. Added a narrow, geometrically deep mouth with an inward-facing dark side and irregular lip edges, with a maximum sculpt displacement of approximately 3.1 cm. The mouth moves with the skull, without an independent lower jaw or mouth opening animation.

[Validation Data](validation.json): 2.180000067 m, 2,966 vertices, 5,928 triangles; 0 non-manifold edges, 0 zero-area faces, 0 unbound vertices. Non-adjacent triangle intersections across 729 frames of 22 segments of animation passed all checks, no exhaustive cross-animation blending.

Modeling Phase: Godot 4.7.2 directly loads this GLB, checks height, 45 bones, 22 segments of animation, UVs and textures of two materials, results PASS. Log `.godot/refined-v011-import.log`.

Reconstruction Order: [refine.py](refine.py) → [audit.py](audit.py) → [finish.py](finish.py). Requires v010 scene to exist. Script paths are at the top of the file. Refine only rebuilds its own v011 scene, manual edits should save separately first. Finish bakes textures, exports the model and renders the view. Regenerate validation.json after modifications.
