# Industrial Artistic Material Sample

This directory contains original SVGs for this project, directly created with vector and procedural arrangements. This round did not use image_gen, nor did it use Lethal Company's game assets.

- `panel.svg`: Panel dark seam, edge highlights, bolts, bottom large wear. Each face uses its own UV.
- `concrete.svg`: Casting seam, rain streaks, lower edge dirt. Three-way projection maintains world scale.
- `bark.svg`: Vertical cracks and knots.
- `needles.svg`: Transparent base foliage silhouette, using alpha scissor. Avoids fully enclosed conical tree canopy.

All use mipmap, with nearest with mipmaps. Needles use double-sided material. Cut leaves with depth writing are different from transparent blending, but still need to measure the rendering cost of a large number of overlapping leaves.

Sample ground continues to use the `../industrial/forest_floor.png` generated in the previous round. Its source and prompt can be found in the README of that directory. The sky uses fixed procedural cloud layers, with no dynamic weather.

Usage is not limited to samples: `bark.svg` is also loaded by the official forest's `world/terrain/forest_meshes.gd`. `panel.svg` and `concrete.svg` are also referenced in `world/industrial_art.gd`'s `dress_exterior()`; currently, it is not confirmed that this function has callers during execution, so it cannot be determined that both are displayed in official scenes. The confirmed consumers of `needles.svg` are still `world/art_sample/sample_materials.gd`.
