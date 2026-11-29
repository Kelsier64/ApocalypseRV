# Decimation

Choose the budget from view distance, on-screen count, silhouette, and important joints or holes. Skip reduction when the asset is already within budget. Keep candidates in the ignored run folder.

- Try gltfpack via `prepare_prop.py --ratio`. The ratio is a target fraction. `--error` is the simplifier's error threshold. Check the achieved count in `model_parameters.json` and compare silhouettes and textures. The tool looks for gltfpack on PATH and under `.godot/gltfpack-1.3/bin/`.
- If reduction stalls or breaks UVs, try a Blender remesh and bake on a copy. Keep the raw model as the baking source. Rebuild UVs on the reduced mesh, then bake color and material maps from the high-poly model. Resize voxels and bake cages to the actual asset, especially thin plates and holes.
- If reduction cannot preserve a required feature because the raw shape is already wrong, repair it or regenerate from a better reference.

Use textured and clay renders to verify the final shape after either route. See the [Blender audit](../../apocalypse-rv-3d-scenes/references/blender-authoring.md) for additional mesh checks.
