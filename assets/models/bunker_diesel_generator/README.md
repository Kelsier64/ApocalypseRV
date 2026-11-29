# Bunker diesel generator

Fixed military diesel generator from 2026-10-07, for use in bunker power hall.

- [bunker_diesel_generator.glb](bunker_diesel_generator.glb): Y-up, long axis X, service face +Z, origin at bottom center. Appearance dimensions 3.20 × 1.70 × 1.20 m (including exhaust port). 19,968 triangles/20,921 vertices, one mesh, one material, no animation or collision. Reduced by about 60% from 49,923 source faces, retaining high poly and comparison evidence.
- [basecolor](bunker_diesel_generator_basecolor.png), [ORM](bunker_diesel_generator_orm.png), [normal](bunker_diesel_generator_normal.png): each 1024×1024. ORM's R/G/B are AO/roughness/metallic, normals use glTF tangent-space. GLB embeds same PNG bytes. External files for editing.
- [Editable sources, original generation and reconstruction methods](../../../art_source/bunker_diesel_generator/README.md).

The model is integrated only at `Visuals/Model/Generator` in [diesel_generator_graybox.tscn](../../../world/poi_kit/furniture/bunker/diesel_generator_graybox.tscn). The original `Blockout` and `Cover` keep their names, types, and data and are hidden. The `Stencil` text node was removed on 2026-11-06. Keep model hints out of the asset. The wrapper, `Visuals`, `Model`, and `Collision` retain their names and physics settings.

Belt cover mesh holes are mainly texture bump, back and bottom are generated approximations.
