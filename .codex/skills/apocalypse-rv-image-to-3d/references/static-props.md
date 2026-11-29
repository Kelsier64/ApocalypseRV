# Static prop preparation

[prepare_prop.py](../../../../scripts/comfyui-image-to-3d/scripts/prepare_prop.py) works offline on a GLB with one untransformed mesh node, one indexed triangles primitive using float position, normal and UV attributes, and embedded PNG textures. Use Blender for assets with skins, animation, or multiple materials. Keep the raw source.

```powershell
& $propPython "$propTools/prepare_prop.py" prepare --source "$propWork/generation/raw.glb" --output "$propWork/prepared" `
  --asset '<asset>' --size 1.2 2.35 0.72 --origin bottom-center --front +Z --rotation-y 0 --ratio 0.12
& $propPython "$propTools/review.py" --source "$propWork/prepared/final.glb" --output "$propWork/review-final"
```

`--size X Y Z` is in meters and scales each axis independently. Use the same scale factor on all three input dimensions to preserve proportions. Rotation happens first. `--front` records the intended facing, so confirm it in renders. Use `bottom-center` for grounded props or `center` for a centered origin. Omit `--ratio` to skip decimation.

If a visual only needs a scale correction in Godot, keep a rigid-body root at scale 1 and fit the visual to the intended physical size. Verify grounding, pickup and held behavior where applicable. Record the GLB and in-scene sizes when they differ.

## Publish into a graybox wrapper

Use `publish` for a `Visuals/Model` Node3D without an existing Asset instance. Back up the wrapper in the ignored run folder and provide the names of the placeholder children to hide.

```powershell
Copy-Item '<wrapper>.tscn' "$propWork/wrapper.before.tscn"
& $propPython "$propTools/prepare_prop.py" publish --prepared "$propWork/prepared" --scene '<wrapper>.tscn' `
  --expected-scene "$propWork/wrapper.before.tscn" --hide Blockout Panel
```

Publish checks the saved wrapper and GLB hash, and stops if the target files already exist or the scene has changed. It preserves collision and node interfaces. Add the reference and asset README separately, then import and verify every use site.
