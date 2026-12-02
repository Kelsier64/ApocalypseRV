# Player glove authoring

[shape_thumbs.py](shape_thumbs.py) reshapes both thumbs in the original v020 Blender export scene. It rotates the oblique cross-sections toward the distal bone, keeps the thumb web attached, and narrows the terminal face. The 36 moved vertices per hand keep their authored weights. The build transfers positions and normals to the corresponding meshes in the intact player and both segmented arms.

From the checkout receiving the outputs, use Blender 5.2 and provide a directory containing the two original GLBs at their repository-relative paths. Commit `e5d1d3e3` contains both inputs. The following commands extract them into the Godot cache. Provide the original Blender export scene path.

```console
git archive --format=zip --output=.godot/glove-inputs.zip e5d1d3e3 assets/models/player_test_v020/player_export_test_v020.glb assets/models/player_dismemberment/player_dismemberment.glb
uv run python -m zipfile -e .godot/glove-inputs.zip .godot/glove-inputs
blender --background '<path to player_godot_export_v020.blend>' --python-exit-code 1 --python art_source/player_gloves/shape_thumbs.py -- .godot/glove-inputs
```
