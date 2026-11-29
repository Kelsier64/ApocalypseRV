# Building Kit Material Sources

[BuildingKitMaterials](../../../world/building_kit/building_kit_materials.gd) uses photographs textures, all from [Poly Haven](https://polyhaven.com), licensed under CC0. Downloaded 1K JPG (albedo, OpenGL normal, roughness) via Poly Haven API on 2026-11-22, matched official MD5, resized to 512×512 with Pillow LANCZOS, quality 88. Roughness stored as grayscale.

| Filename Prefix | Poly Haven Assets | Actual Size | Author |
|---|---|---|---|
| `concrete_wall` | [painted_concrete](https://polyhaven.com/a/painted_concrete) | 2.0 m | Dario Barresi, Dimitrios Savva |
| `concrete_floor` | [concrete_floor](https://polyhaven.com/a/concrete_floor) | 2.08 m | eye-candy.xyz |
| `block_wall` | [concrete_block_wall](https://polyhaven.com/a/concrete_block_wall) | 2.0 m | Charlotte Baglioni |
| `plaster` | [peeling_painted_wall](https://polyhaven.com/a/peeling_painted_wall) | 1.8 m | Dimitrios Savva |
| `corrugated` | [rusty_corrugated_iron](https://polyhaven.com/a/rusty_corrugated_iron) | 2.0 m | Charlotte Baglioni |
| `steel` | [rusty_metal_02](https://polyhaven.com/a/rusty_metal_02) | 1.0 m | Rob Tuytel |
| `tiles` | [dirty_tiles](https://polyhaven.com/a/dirty_tiles) | 2.26 m | Matterfield, Jenelle van Heerden |
| `planks` | [distressed_painted_planks](https://polyhaven.com/a/distressed_painted_planks) | 1.6 m | Rob Tuytel |

Actual size is the edge length a texture covers in the world, corresponding to material table's `meters`; material table's `mean` is the average color of albedo, used to convert the photo into light and dark details. Both need to be recalculated when changing textures.

Import Settings: VRAM compression, generate mipmap, `*_normal.jpg` marked as normal map. After adding new textures, first `godot --headless --path. --import`, then change corresponding `.import` to the same settings and re-import.
