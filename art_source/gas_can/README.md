# Gas Can: Shared appearance for full/empty states

2026-10-09: production asset `assets/models/gas_can/gas_can.glb`, 8,280 triangles, 8,777 vertices, 1 mesh/material, 3 embedded 1024² PNGs. Full/empty cans share the same shape, distinguished by existing name and item data.

Dimensions X×Y×Z = 0.39759523 × 0.84584963 × 0.82353514 m. GLB bounding box center origin, +Y upward, wide face front +X, thickness X, handle length Z. The original `(0.0022521876, -0.028735355, -0.0045410395)` remains at `gas_can` instance position in the scene, not baked into GLB. Handle and closed lid are inside the bounding box. Handle hole is a through geometry, no liquid surface, rig, or animation.

`editable/gas_can.gltf`＋BIN＋PNG can be imported into Blender for editing; `raw.glb` retains the bytes generated in this TRELLIS.2. `reference.png`, `reference_prompt.txt`, `conditioning.png`, `prompt.json` and `generation.json` record the source. New reference images are generated using the built-in imagegen, without using unverified authorized models or overwriting originals.

`refinement.json` records raw Y-axis +90° rotation, dimension calibration, tangent repair, and gltfpack 1.3 parameters. Two candidates with 0.01 error tolerance stop around 11k. Selected the 8,280 face version with 0.02 tolerance. After comparing materials/gray model, original up and front calibration of six views, the handle hole, lid, and embossing are readable, and the three texture bytes are fully retained. Budget prioritizes shared props with approximate 8k/10k upper limit at 0.85 m for close-up viewing. No measurement of multiple cans FPS, and not equating face reduction with performance testing.

Reconstruction requires existing Python/numpy and **gltfpack 1.3**, run in the project root. Output must be a new non-existent folder, will not overwrite manually edited glTF or official GLB.

```powershell
python -B art_source/gas_can/rebuild.py --gltfpack '.godot/gltfpack-1.3/bin/gltfpack.exe' --output '.godot/art-work/gas_can/rebuild-new'
python -B art_source/gas_can/audit_geometry.py assets/models/gas_can/gas_can.glb .godot/art-work/gas_can/geometry-check.json
godot --path . --script res://art_source/gas_can/preview.gd -- .godot/art-work/gas_can/context-new
```

The Python path on this machine is a Windows alias that cannot be started locally. Tested using the full path returned by `load_workspace_dependencies`'s Codex bundled Python.

Two official scenes retain original BoxMesh/materials, `GasCanGraybox` is hidden; `graybox/` saves the bytes of the two original scenes before delivery. Restore by switching `gas_can`/blockout display, or using source backup. Do not modify collision or add model parts again.

Verification see `validation/geometry.json`, `context.json`, `behavior.json`, `checkpoint.json`, `review.json` and `six_views.png`/`full_empty_context.png`. `preview.gd` instance official props and players and check dimensions/position/collision ray. Seven behavioral regressions and main scene smoke have passed. New fueling generates empty can, disk serialization after empty can, re-grasping/dropping, full/empty can holding size continuity, full world checkpoint saving/rebuilding scene path, ID, quality, and shared model coverage.

Limitations: Original generated mesh has non-manifold topology, face-reduced version has 1,234 non-manifold edges and 221 groups of repeated geometry triangle remainders under 1 µm merge diagnosis. No claim of closed manifold or re-topology. Rendering acceptance did not show holes/obvious flickering, physics uses existing independent box collision. Back and bottom are inferred from single image. Player holding position uses existing scene, close-up is very close to the camera.

During the first Skill test, `collect` was missing NORMAL/UV/TANGENT and zero-length tangent check. Subsequent updates added limited value/quantity validation and direction anomaly reports, 11 offline tests passed. Topology is still checked separately. Original GLB's 4 zero tangents are repaired by `refine.py` in the copy according to UV neighbor. Complete issues and environment investigation see `docs/validation/2026-10-09-gas-can-skills.md`. Complete job, history, all candidates and batch rendering remain in the ignored `.godot/art-work/gas_can/20261009-01/`.
