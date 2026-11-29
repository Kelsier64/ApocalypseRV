# Oil Barrel Low Poly Source

2026-10-06 Modified directly as per user request the provided GLB. Original Downloads file and [Original File](../retired_props/2026-09-29/oil_barrel.glb) have the same SHA-256: `58326447acdfb7d8ba9fc90c8efc345fd9b8e365d93393f287aba8b192646694`. Both original files remain unchanged. Author, license status carry over from the unknown state of the stored record.

- [Editable Blender Source](oil_barrel_optimized.blend): `OilBarrel_Optimization_20261006` Scene retains hidden high poly `OilBarrel_Source_High` and low poly `oil_barrel`. Originally opened Blender Scene is retained. Saved as a copy, no overwrite of user's original file.
- [Color](oil_barrel_basecolor.png), [Normal](oil_barrel_normal.png), [Metallic/Roughness](oil_barrel_metalrough.png): All are 1024×1024, also packed into Blend. Metallic/Roughness map's G is roughness, B is metallic. R is carried over from source, not used for AO.
- [Game GLB](../../assets/models/oil_barrel/oil_barrel.glb): Contains only selected low poly, single material, and three embedded PNGs.
- GLB itself remains unmodified.
- 2026-10-07 [meshoptimizer direct poly reduction comparison](meshoptimizer-v1.3/README.md) saved to subdirectory. No replacement for this Blender candidate.

## Production Parameters

Blender 5.2.2 LTS, Blender MCP. Directly reducing original UV to about 12,000 triangles leaves fragmentation. Merging original UV vertices and reducing to about 3,000 results in folded barrel body. Neither of these failed attempts were delivered as assets.

Successful Process: From a copy of the original GLB, create a closed mesh using **0.0035 m voxel remesh**, then reduce to **3,000 triangles** using collapse decimation, enable triangulate and smooth shading. Not redesigning the barrel shape. Using the original model surface.

Smart UV Project angle limit is 66°, island margin is 0.012. Cycles 1 sample, selected-to-active, cage extrusion 0.015 m, max ray distance 0.06 m, padding 12 px. Color uses DIFFUSE color-only. Normal uses tangent NORMAL. Source metallic/roughness map is transferred to new UV via emission. No additional adjustment of original blue color saturation.

After baking, dimensions are aligned with original prop, origin centered, exported Y-up. A few vertices exceeding the cylinder boundary are internally restricted, ensuring the entire appearance fits within an existing collision volume of radius 0.32958984 m and height 1 m. Export restrictions are active scene + selection, avoiding inclusion of the original Blender scene's Cube.

When exporting again, select `oil_barrel` in the work scene, use GLB, Y-up, active scene + selection, disable animation. Retain original high poly and textures, do not overwrite stored original.
