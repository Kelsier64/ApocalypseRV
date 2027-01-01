# Godot engine build

The project runs on its own build of the Godot version in [.godot-version](../../.godot-version). It is the official source compiled with `precision=double` and one [patch](../../scripts/engine/double-precision.patch). Official builds keep positions as 32-bit floats, which are only accurate to about 0.5 mm at 8 km from the world origin and 2 mm at 21 km. Dials, screens and mirrors sit about 1 mm above their backing, so they flickered there.

## Use it

The [tools](../../scripts/agent/tooling.py) download the build on first use, check its hash and keep one copy per machine under `~/.cache/apocalypse-rv/`. Open the editor with the launcher, not with a Godot from the website:

```console
uv run scripts/agent/launch-godot.py -- --editor
```

An official Godot on PATH is ignored. The [test runner](../../scripts/test.py) rejects one passed by hand. It would still open the project, but flicker far from the origin and place a few roads and sites differently. The build covers 64-bit Windows with Vulkan or OpenGL. It leaves out Direct3D 12, ANGLE and screen reader support.

## What the patch does

- `RandomNumberGenerator.randf_range()` and `randfn()` draw numbers as official builds do. Unpatched double-precision builds draw more bits per call, so every later roll of a seed changes.
- `xatlas.cpp` includes a header that newer compilers require.

## Write code for it

- `Vector2`, `Vector3`, `Transform3D` and physics results hold 64-bit numbers. `PackedVector3Array` does too, while `PackedFloat32Array`, mesh vertices and shaders stay at 32 bits.
- In shaders `CAMERA_POSITION_WORLD` and `INV_VIEW_MATRIX[3]` come out negated in Forward+; Compatibility gives them right. Take the eye in model space from `inverse(MODELVIEW_MATRIX)` or work in view space, as [lighthouse_shaft.gdshader](../../enemies/lighthouse_giant/lighthouse_shaft.gdshader) does.
- Results of `cast_motion()` and `HeightMapShape3D.map_data` are `PackedFloat64Array`. Do not annotate them as `PackedFloat32Array`.
- Vectors no longer round results that were reached in two ways to the same value. Compare with `is_equal_approx()`. Snap a value that neighbouring tiles must agree on, as [forest_stands.gd](../../world/terrain/forest_stands.gd) does for tree roots.

## Change or upgrade it

1. Edit [build.py](../../scripts/engine/build.py), the patch, or the commit in [engine.json](../../scripts/engine/engine.json) together with `.godot-version`. Raise the number at the end of `release`.
2. Try it locally. The first build downloads a compiler and the source into `.godot/engine-build/`. Pass the result to the tests with `--godot`.

   ```console
   uv run scripts/engine/build.py
   ```

3. Push. The [engine workflow](../../.github/workflows/engine.yml) builds the archive and publishes it as a prerelease. Copy the SHA-256 from the release notes into `engine.json` and push again. CI fails until the hash matches.

If worlds change for the same seed, raise `CURRENT_GENERATION` in [world_profile.gd](../../world/terrain/world_profile.gd).
