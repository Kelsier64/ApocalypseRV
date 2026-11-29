# Shelter roof air handler

Static roof decoration, production model is `../../assets/models/shelter_roof_air_handler/shelter_roof_air_handler.glb`.
Bounding box 6 × 2 × 4 m, origin at center, Y up, intake face +Z. Model not baked into scene position.
Specified `world/starting_shelter/exterior_extension.tscn`'s `Visuals/RoofPlantA` is currently placed at (-17.7,10,9.8) on the left wing roof edge, maintaining unit scaling.
Independent collision synchronization translation / navigation marker fully preserved. Hidden RoofPlantAGraybox and graybox/ original scene available for comparison.

Using the transparent reference image provided by the project, generated on 2026-10-09 with TRELLIS.2 / 1024 / seed 42.
raw.glb is the unmodified 49,998 face source. Editable/ is the edited 5,998 face editable glTF, BIN, and PNG.
Three embedded texture bytes fully preserved. Textures used base color, ORM, and tangent normal according to glTF material.
First Y -90°, axis dimension correction and centering, then gltfpack 1.3 -si.12 -se.02 -sp -sv -noq -kn -km,
Finally recentering dimensions and orthogonalizing tangents. Parameters, hash, geometry, and actual scene checks stored in JSON.

Reconstruction requires Python + numpy and gltfpack 1.3, must specify new working directory:
`python -B rebuild.py --gltfpack <gltfpack.exe> --output <new-directory>`。
Script checks source / output SHA256. Generation and candidate local evidence in ignored `.godot/art-work/shelter_roof_air_handler/20261009-01/`.

Limitation: back louvers inferred from single image. Hood / louvers are static appearance approximations, no internal mechanics.
Merged statistics at 1 µm position, finished product has 11 non-manifold edges and 2 duplicate triangles. No open edges, zero-area faces.
Applicable to existing independent BoxShape3D roof decorations, not claimed to produce manifold or physics mesh.
No multi-unit FPS measurement or manual game inspection. Reference image source uses project existing files, no new sources / licensing verification added.
