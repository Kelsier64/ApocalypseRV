# Oil Barrel Game Model Prototype

[oil_barrel.glb](oil_barrel.glb) is a candidate version refined, reduced polygon count, and re-baked from the original GLB on 2026-10-06. **Not yet integrated into `props/oil_barrel.tscn`**, the official item remains a gray box.

- 3,000 triangles; 1,502 unique geometric positions, GLB exports 2,558 vertices due to UV/normal seam.
- One mesh, one opaque PBR material. Color, normal, metal/roughness three 1024×1024 embedded PNGs, no unnecessary glTF extensions or external texture dependencies.
- GLB origin centered, Y-up. Appearance fully enclosed within the original item radius 0.32958984 m, height 1 m cylindrical collision range.
- Root/mesh named `oil_barrel`. The model does not include collision, rigid body, or item scripts. Integration preserves [original item packaging](../../../props/oil_barrel.tscn) collision, mass, grip marker, and save path.
- Godot defaults to extracting embedded textures into three PNGs in the same directory. Retain GLB, PNG, and respective `.import` together.

[Editable Source and Production Parameters](../../../art_source/oil_barrel/README.md)

Source author and licensing have not been verified. No changes to source records due to polygon reduction.
