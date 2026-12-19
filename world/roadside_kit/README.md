# Roadside Assets Module

Editable scenes include the tree, pole, sign, camp, and streetlight. The root node origin is on the ground, +Y upwards. Sign text face and facility entrance face +Z. Large objects have simplified static collision, while small vegetation clusters use MultiMesh for batch generation.

The world generator loads the pole and sign through `RoadsideKit.instantiate_module()`. The world contract test also uses the camp. Meshes and materials can be individually replaced. Keep collision reasonable dimensions, and preserve the generator's reserved road/parking/entrance space. Ground color and detail materials are in `world/terrain/`.

[Streetlight](streetlight.tscn) is placed by [OpenRoadside](../terrain/open_roadside.gd) along trunk roads: one lamp every 50 m on the verge opposite the utility poles, facing the road, warm white and steady. Lamp heads face local −Z and turn on after dark. The `DIP` and `BURST` fault modes remain available on `RoadsideStreetlight.configure()`.

`scripts/build_roadside_kit_20260915.gd` is the initial creation script, which refuses to overwrite once any output has been generated. Daily modifications should directly edit the scene, do not rerun the generator to overwrite manual art.
