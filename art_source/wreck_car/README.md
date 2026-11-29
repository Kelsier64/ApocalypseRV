# Shared Wreck Car Source

User confirmed V3 reference image in `../../docs/modeling/requests/wreck-car/wreck-car-image-to-3d-reference.png`, made according to the game D version simplified low poly / rough material direction.
editable/ contains the final editable glTF, BIN, and three PNGs, with the same geometry and texture as the official GLB. Parameters, source hash, and access transformation are in model_parameters.json.

5,366 triangles. X [-1.22,1.22], Y [0,2], Z [-2.34,2.39] m, ground vehicle center origin, Y up, vehicle front +Z.
BodyPaint, Metal, Glass, Rubber are four separate meshes. Official wrapper `../../assets/models/wreck_car/wreck_car.tscn` applies material_override with resource_name=RoadsidePaint to BodyPaint. Does not rely on GLB material names to trigger color variation. Materials and meshes are shared, scene script copies paint override after _ready and adjusts color.
Metal chassis retains full detail. Glass and tires reduced reflectivity to match game style. No animations, skeleton, collision, or additional game scripts.

Back and bottom of single image are generated guesses. Merged with 1 µm position diagnostics, still has 199 non-manifold edges, 88 duplicate triangles. No open edges or zero-area faces. This is a static appearance, physics use scene-independent box collision.
Raw, graph, candidate, check tools, scene backup, and full screenshots are retained in the ignored directory `.godot/art-work/wreck_car/20261009-01/`, not included in Git delivery.
