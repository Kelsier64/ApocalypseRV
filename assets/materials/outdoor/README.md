# Outdoor foliage

The project uses two original, hand-authored SVG patterns. `bough.svg` follows the central vein of a conifer spray. `leaf_spray.svg` layers angular leaves on hardwoods and shrubs. [ForestMeshes](../../../world/terrain/forest_meshes.gd) maps the centre of each pattern to the ridge of the folded geometry. The silhouettes and gaps come from opaque triangles. Linear mipmap filtering softens the patterns at a distance.

Trunks and limbs use [bark](../style_sample/bark.svg) wrapped around each tapered segment.
