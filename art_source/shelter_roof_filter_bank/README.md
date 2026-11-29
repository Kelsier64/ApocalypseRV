# Roof Filter Bank

Official GLB: `../../assets/models/shelter_roof_filter_bank/shelter_roof_filter_bank.glb`.
editable/ provides editable glTF, BIN, and three PNGs. Single set of three boxes, common base, and rear sealed duct, no animation or moving mechanisms.
5,998 triangles, bounding box 9 × 1.5 × 5 m, center origin, Y up, main maintenance face +Z.
Scene node RoofPlantB is placed at the front edge of the east wing roof (17.7,11.75,9.8), maintaining unit scale. Collision and concrete supports are moved in sync, navigation markers are retained, original blockout is retained and hidden.

Continuing project reference images, TRELLIS.2 1024/seed 42. Original image/source license has not been verified for this use.
The generated ducts were separate. In the copy, the rear duct and fittings were reattached to the housing at the original Z -0.05 without a Boolean union.
Y 180° orientation correction followed by axis-aligned dimensions and center correction. Gltfpack 1.3 reduces faces with.12 ratio/.02 error, final size correction and tangent orthogonalization performed.
Detailed parameters and source/finished SHA256 in model_parameters.json. Three texture maps bytes retained.

Back/bottom are single-image guesses, filters are mainly presented with materials.
At 1 µm merge diagnostic, the finished product has 18 non-manifold edges and 6 duplicate triangles. No open edges/zero-area faces, not claiming manifold or physics mesh.
Original raw, generated graph, complete candidates, organized/checked tools and screenshots are all retained in the ignored directory `.godot/art-work/shelter_roof_filter_bank/20261009-01/`.
