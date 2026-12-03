# Roadside Assets Module

Editable scenes include the tree, pole, sign, camp, and streetlight. The root node origin is on the ground, +Y upwards. Sign text face and facility entrance face +Z. Large objects have simplified static collision, while small vegetation clusters use MultiMesh for batch generation.

The world generator loads the pole and sign through `RoadsideKit.instantiate_module()`. The world contract test also uses the camp. Meshes and materials can be individually replaced. Keep collision reasonable dimensions, and preserve the generator's reserved road/parking/entrance space. Ground color and detail materials are in `world/terrain/`.

[Streetlight ](streetlight.tscn) is divided into single lamps and continuous light rows along the main highway via `RoadsideStreetlights`. Every 900 meters, a section of shoulder road is searched to accommodate a full light row, and the opening prioritizes the nearest position. Each row has 11–16 warm white lamps, placed on the same shoulder side with the same 20–28 meter random spacing along the road centerline. Single lamps are arranged independently, and are at least 95 meters away from the same section's light row. A few use amber or light cool white. Lamp heads face local −Z, and turn on after dark. Both modes may have brief dimming or flickering followed by extinguishing and recovery faults.

`scripts/build_roadside_kit_20260915.gd` is the initial creation script, which refuses to overwrite once any output has been generated. Daily modifications should directly edit the scene, do not rerun the generator to overwrite manual art.
