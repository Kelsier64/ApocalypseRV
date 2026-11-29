# Military Radio Pack

The [item scene](../../props/scavenge_loot/military_radio_pack.tscn) uses the centered 0.315 × 0.369 × 0.245 m [runtime model](../../assets/models/military_radio_pack/military_radio_pack.glb).

The [reference](reference.png) was generated with Codex ImageGen. The prompt requested a single object in a three-quarter view, on a transparent background and without readable markings. Cold War analog radio pack with a worn olive case, blank display, rotary controls and two canvas straps.

TRELLIS.2 ran the 1024 single-image profile with seed 42 and prompt ID `6d7e572f-bc5a-4e53-9d60-9df3762de0ff`. gltfpack 1.3 with 0.10 target ratio and 0.025 error limit. The runtime uses up to 512 px textures and 9,074 triangles. The editable mesh and textures are in `editable/`. See [model parameters](model_parameters.json) for the fit and hashes.

The final mesh was reviewed in six textured and six clay views. The front keeps its controls and the back keeps the open space inside the straps. The triangle count preserves the strap edges. The pickup collider encloses both straps and the body.
