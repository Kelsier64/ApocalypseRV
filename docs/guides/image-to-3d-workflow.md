# Image-to-3D workflow

Turn one reference image into a textured static prop with the local ComfyUI TRELLIS.2 graph. The agent runs every step when the user starts the batch: Codex generates the reference images itself, and Claude gets them from Codex. Until then, agents only add entries to the list.

The work list is [art_source/image_to_3d.toml](../../art_source/image_to_3d.toml). Each entry holds the scene, finished size, triangle budget and description of one prop, so commands take only the asset name. Run them from the repository root on the GPU machine:

```console
uv run scripts/comfyui-image-to-3d/scripts/asset.py check
uv run scripts/comfyui-image-to-3d/scripts/asset.py make <asset> [<asset> ...]
uv run scripts/comfyui-image-to-3d/scripts/asset.py publish <asset> [<asset> ...]
```

The user approves once, on the reference images. After that, carry the batch through to the game without asking again unless a listed size, scene or description turns out to be wrong.

## Steps

### 1. Make the references

Run `check`. For every missing image it prints the full prompt, which is the entry's description plus the shared style, and the path to save to. Generate one image per prompt, look at it, and save it there. Change the prompt freely when a result is poor, and put lasting improvements into the entry's `look`.

### 2. Get the references approved

Run `check` again. It rejects images without real transparency or with something touching the edge, and draws all the accepted ones on one sheet, `.godot/art-work/references.png`. Fix the rejected ones, send the user the sheet and wait for approval. Redo only the ones the user turns down.

### 3. Make the models

Start ComfyUI if `http://127.0.0.1:8188` is down, then run `make` with every approved asset. It works through them one at a time, up to 30 minutes each, so run it as a long command. For each asset it generates the mesh, limits textures to 512 px, fits the size, reduces the triangles and renders a review sheet. It prints one JSON line per asset with the path to `review.png`.

`make` is safe to repeat. It resumes an interrupted job, reuses a finished mesh, and generates again only when the reference image has changed.

### 4. Review each sheet

Open every `review.png`. It shows the reference, the inventory icon, and six views, each textured and in plain clay. Use the clay row to tell a shape problem from a texture problem.

| What you see | What to do |
|---|---|
| The front is not in the `front +Z` view | `make <asset> --rotation-y <90, -90 or 180>`. It takes seconds and does not generate again |
| The shape looks squashed, or `axis_stretch` is above about 1.5 | Check the rotation first. Otherwise the reference has the wrong proportions: change it |
| Parts missing, fused, bent or badly skewed | Change the reference so the part is thicker, clearer or simpler, then `make` again |
| Holes, folds or smeared textures that the raw mesh does not have | Raise `triangles` in the entry, or use [Blender](#when-reduction-fails) |
| `triangles` far above `budget` | Accept it if the prop is rare on screen. Otherwise use [Blender](#when-reduction-fails) |
| Small flaws on the back or underside | Accept, and record them with `--note` in step 5 |

After two changed references without a usable shape, stop on that asset, tell the user what fails, and suggest building it in Blender.

### 5. Publish

Run `publish` for the accepted assets. Add `--note "<known issues>"` when there are any. For each asset it:

- writes the runtime model to `assets/models/<asset>/` and the reference, editable mesh, parameters and README to `art_source/<asset>/`
- replaces everything under the scene's `Visuals/Model` with the model, and keeps the collision, script and every other node
- replaces the inventory icon when the scene has one
- removes the entry from the queue, then runs the Godot import

It prints the paths to stage. To redo a published asset, revert its commit, which also brings back the old visuals and the queue entry.

### 6. Check in the game and land

1. Run `uv run scripts/test.py test_item_catalog test_item_player` when items changed.
2. Capture the props in the game and look at size, ground contact and materials. All scavenge loot stands in one playground:

   ```console
   uv run scripts/agent/launch-godot.py -- res://tests/playgrounds/loot_expansion_playground.tscn -- --scenario=Salvage --capture
   ```

   The images go to `.godot/loot-expansion-captures/`. For large carried items, also compare the scene's `GripLeft` and `GripRight` markers with the new surface.
3. Commit the published paths, push, and send the user the captures with each asset's triangle count, known issues and anything you did not check.

## Reference images

These rules are already in the shared style prompt. Use them to judge a result:

- One complete object on a truly transparent background. No floor, cast shadow, glow, second view or painted checkerboard. Anything visible becomes geometry.
- Three-quarter view from the front and slightly above with weak perspective. Keep the camera near horizontal for tall objects.
- Proportions match the entry's `size`. The fit scales each axis separately, so a wrong ratio distorts the prop.
- Feet, holes, handles and joints are clearly visible. Thin wires, rods and chains are thickened or left out.
- Wear is painted on the surface, never loose geometry. Lighting is flat, since highlights end up in the texture.
- No readable text, following the [project text rules](../../AGENTS.md#project-rules).

A building style reference is different: show the massing, openings, finishes and damage. The single-object and transparency rules do not apply.

## Model requests

When work needs a complex model that does not exist, add an entry and move on. Build a simple stand-in with final collision and interaction so the feature works, and make the model later, when the user starts a batch. Tell the user what was added.

The default method suits an object that is static, has a clear silhouette and tolerates approximate geometry. The comments at the top of the [queue](../../art_source/image_to_3d.toml) explain the fields. Take `size` from the collision that is already in the scene, and never move collision to fit the look. The scene needs a `Node3D` at `Visuals/Model`.

Budget about 4,000 to 6,000 triangles for a hand-held prop and 8,000 to 10,000 for a waist-high one. Generation yields about 50,000.

Other cases:

- Precise openings, mating surfaces, moving parts, glass you see through, and rigs: queue them with `method = "blender"`, and list the parts, pivots, sockets and dimensions in `look`. `check` lists them, `make` and `publish` refuse them. Build them with the [Blender guide](blender-authoring.md) and remove the entry in the same commit.
- Walls, floors, whole buildings and simple shapes: build them directly, without an entry.

## When something goes wrong

| Message | What to do |
|---|---|
| Connection refused, missing nodes or weights | Start or repair the local ComfyUI. Never download weights without asking |
| Queue is busy | Another job is using ComfyUI. Let it finish, then repeat the command |
| Still generating | Repeat the same `make` command to keep waiting |
| Submission state unknown | `make` already searched ComfyUI for the lost job. Look at its queue and history. Use `--fresh` only when the job is really gone |
| ComfyUI no longer knows this job | It was restarted. Use `--fresh` |
| Missing tool | gltfpack 1.3 belongs on PATH or in `.godot/gltfpack-1.3/bin/`. See the [development tools](../../README.md#development-tools) for Godot and uv |
| Unsupported mesh or scene | The tool handles one static mesh and one `Visuals/Model`. Integrate that asset by hand |

`make` stops the batch when generation fails, so it never piles jobs onto a queue in an unknown state. Work files stay in `.godot/art-work/<asset>/run-NN/`, outside Git: `generation/` holds the raw mesh and job records, and each `fit-NN/` one fitted attempt with its sheet.

The graph is [pinned](../../scripts/comfyui-image-to-3d/assets/trellis-single-1024-50k.json) with seed 42. The same image gives the same mesh, so change the image to get a different one.

## When reduction fails

`asset.py` reduces with gltfpack and an error limit of 0.025, which can stop above the budget. Raising the limit tends to wreck textures. Instead, work in Blender on a copy of `generation/raw.glb`:

1. Voxel remesh, reduce, and unwrap with Smart UV.
2. Bake color, roughness, metalness and normals from the raw mesh with Cycles, selected to active.
3. Export one mesh with embedded PNG textures and pass it back with `make <asset> --source <repaired.glb>`.

Starting values from the oil barrel (0.85 m, 499,846 down to about 3,000 triangles): 0.0035 m voxels, Smart UV at 66° with margin 0.012, 0.015 m cage, 0.06 m ray distance, 12 px padding. Scale them to the object. A remesh softens thin plates and small holes, and cannot restore missing parts. [bake_alternator.py](../../art_source/alternator/bake_alternator.py) is a working example.

## Lower-level tools

`asset.py` drives three scripts in the same folder. Use them directly for unusual cases and read their `--help`: `generate.py` for single ComfyUI jobs, `prepare_prop.py` for fitting a GLB outside the queue, and `review.py` for comparing candidates against a source in the same coordinate frame.

After editing any of them, run the offline tests:

```console
uv run scripts/comfyui-image-to-3d/scripts/test_asset.py
uv run scripts/comfyui-image-to-3d/scripts/test_client.py
uv run scripts/comfyui-image-to-3d/scripts/test_prepare_prop.py
```
