# Image-to-3D workflow

Each agent uses its own image-to-3D skill. The shared [generation tool](../../scripts/comfyui-image-to-3d/scripts/generate.py) provides `preflight`, `run`, `status`, and `wait`. Use `--help` for arguments.

## Tools

| Tool | Use | Location |
|---|---|---|
| ComfyUI and TRELLIS.2 weights | Generation | `C:/Users/evan4/Apps`, started by `Pixal3D-API-v2/start.ps1` |
| Python 3.11+, Pillow, numpy | Workflow scripts | `uv`, through `Invoke-Python` (see [Operations](#operations)) |
| [Godot 4.7.2](https://godotengine.org/download/archive/) | Six-angle review renders | `godot` on PATH |
| [gltfpack 1.3](https://github.com/zeux/meshoptimizer/releases/tag/v1.3) | Decimation | Extract to the ignored `.godot/gltfpack-1.3/bin/` |
| Blender (optional) | Repairs, UV unwrapping, baking | Local installation |

If a tool is missing, stop and report what needs to be installed. Reuse the installed environment, service, and weights.

## Delivery

- Use a fresh `.godot/art-work/<asset>/<run>/` for each run. Keep jobs, histories, candidates, review renders, and logs there, outside Git. Keep the folder for later recovery or review.
- Commit the runtime model in `assets/models/<asset>/` and the reference image, editable sources, `model_parameters.json`, and a short README in `art_source/<asset>/`. Record the source, prompt ID, parameters, triangle count, and known issues. Include a few representative images when needed.
- Keep `art_source/`, `*.glb`, and `*.png` eligible for tracking. `.gitignore` cannot remove already tracked files from Git. Check `git diff --cached --stat` before committing to review file counts and sizes.
- Report the asset name, stage, evidence paths, current status, and remaining issues. Leave unchecked items marked `UNKNOWN`.

## Model requests

Use model requests for furniture, props, equipment, and standalone building components. Build whole buildings, shells, walls, floors, roofs, and scene layouts directly in Godot. Build simple objects directly without a request.

For a complex object, write `art_source/<asset>/request.md` and keep the reference images beside it. If the scene needs to work first, build the blockout, collision, and interaction, then replace the visuals. Split large buildings into independently replaceable components with one request per component. Repeated instances share the request. Keep one request per model. Once the model is integrated, delete the request and retain the asset README.

Include the following details.

- **What to build.** Describe the object's purpose and the parts to make.
- **Placement, dimensions, and orientation.** Identify the scene or visual node, width, height, and depth in meters, origin, and front direction. Say whether dimensions are measured or designed.
- **Appearance.** Describe the silhouette, colors, materials, and essential details in a short brief suitable for making a reference image. Follow the project's desaturated industrial horror style.
- **Delivery.** Give the paths for the GLB, textures, and editable source. Replace the appearance while preserving collision, interaction, and existing node interfaces.
- **Building components.** Identify the parent building, position and orientation relative to the parent node, mating dimensions, and openings to preserve.
- **Moving parts, sockets, and rigged animation.** When needed, specify names, positions, pivot axes, and movement. Plan these features separately from single-image generation.

## Reference images

Look in `art_source/<asset>/` for a suitable reference first. Use the image-generation procedure in the active skill if needed. If the user asked to approve the reference, show it and wait before submitting it to TRELLIS.2.

Use a PNG with a true transparent background, one complete object, and a three-quarter view with weak perspective. Keep the camera near horizontal for tall objects. Show the outline, feet, holes, joints, and important contact points. Keep the intended colors and material style. Leave out flooring, shadows, background scenery, collages, and orthographic sheets. Thicken thin wires or chains, or plan to model them separately. Put wear in the texture so it does not appear as loose geometry. Follow the [project text rules](../../AGENTS.md#project-rules) for any in-fiction lettering.

For a building style reference, show the massing, openings, finishes, and damage. The single-object and alpha requirements apply to TRELLIS.2 inputs.

Open the image and check that the object is complete and the edges are clean. Define `Invoke-Python` as shown under [Operations](#operations) and check the actual alpha channel with Pillow.

```powershell
Invoke-Python -I -c "import sys;from PIL import Image;im=Image.open(sys.argv[1]);a=im.getchannel('A') if 'A' in im.getbands() else None;print(im.size,im.mode,a.getextrema() if a else 'NO ALPHA')" '<reference.png>'
```

Expect `RGBA` and alpha extrema `(0, 255)`. Fix a painted checkerboard, missing alpha, or a clipped outline before generation. Save the accepted image as `art_source/<asset>/reference.png` and record its source or prompt in the asset README.

## Operations

Run from the repository root. Set these for the shared command examples, using a fresh run directory for your task. `Invoke-Python` runs Python with Pillow and numpy through [uv](https://docs.astral.sh/uv/), which caches the packages instead of installing them globally.

```powershell
function Invoke-Python { uv run --no-project --with pillow --with numpy python @args }
$tools = 'scripts/comfyui-image-to-3d/scripts'
$work = '.godot/art-work/<asset>/run-01'
```

### Start the service

If `preflight` cannot connect to `http://127.0.0.1:8000/health` during a generation task, check the service. Start it with the existing launcher when needed.

```powershell
& "$env:USERPROFILE/Apps/Pixal3D-API-v2/start.ps1"
```

The launcher starts ComfyUI (8188) and the API (8000) in the background and returns immediately if they are already running. Wait for `/health` to report `backend.available=true`, then run preflight. If it is still unavailable after about two minutes, read `deployment/comfy.stderr.log` and `deployment/api-8000.stderr.log` beside the launcher. If the API is up and ComfyUI is down, diagnose the backend before restarting the shared service. On another machine, use the installed launcher. When only plain ComfyUI is installed, pass `--backend http://127.0.0.1:8188` to `preflight`, `submit`, and `run`.

### Step-by-step commands

```powershell
$job = "$work/generation"
Invoke-Python "$tools/generate.py" preflight                        # nodes, weights, idle queue
Invoke-Python "$tools/generate.py" submit --image '<ref.png>' --asset-id '<asset>' --output $job
Invoke-Python "$tools/generate.py" status --output $job             # check once
Invoke-Python "$tools/generate.py" wait --output $job --timeout 900 # poll until done, then collect
Invoke-Python "$tools/generate.py" collect --output $job            # collect once
Invoke-Python "$tools/generate.py" inspect --glb "$job/raw.glb"     # GLB technical check only
```

| Exit | Meaning |
|---|---|
| 0 | Command succeeded (`READY`, `SUBMITTED`, `ART_REVIEW_REQUIRED`, …) |
| 1 | `STOPPED`. Read `error` |
| 2 | Backend does not know this prompt (`UNKNOWN`) |
| 3 | Still `RUNNING` or `QUEUED` |

- `submit` and `run` check that both the API and the ComfyUI queue are idle. They POST at most once per output folder. There is no cross-process lock. Submit one job at a time, and collect `raw.glb` before submitting another. If the shared queue is busy, let other clients' jobs finish.
- `status`, `wait`, `collect`, and `reconcile` only read the backend and are safe to repeat. Resume the saved job after a wait is interrupted. Collection verifies the saved reference, graph, and client ID. It reuses byte-identical files by SHA and stops on a mismatch while preserving existing files.
- The scripts leave service startup, shutdown, weight downloads, and graph edits to the operator. `inspect` leaves files untouched. It checks the GLB technically. Topology checks such as duplicate faces and non-manifold edges happen separately.
- `ART_REVIEW_REQUIRED` means the result is ready for visual review.

### Unknown submission

On `SUBMISSION_INTENT` or `SUBMISSION_UNKNOWN`, such as after a POST timeout, keep the job folder and stop new submissions. Query the same backend's `/queue` or `/history?max_items=100`. Find the prompt ID matching the `client_id` in `job.json` and `prompt.json`, then run these commands.

```powershell
Invoke-Python "$tools/generate.py" reconcile --output $job --prompt-id '<prompt-id>'
Invoke-Python "$tools/generate.py" wait --output $job
```

`reconcile` verifies the graph and client ID without submitting new work. If there is no confirmed match, keep the job `UNKNOWN` and report it. `NOT_SUBMITTED`, a failure after upload and before POST, also stops the batch and gets reported.

### Environment problems

- `python` on PATH may be the Windows Store stub; use `Invoke-Python`. Do not create a venv inside the repository: Windows Application Control may block its `python.exe` launcher. If `uv` is missing or cannot reach the package index, use an existing Python 3.11+ environment with Pillow and, for static prop preparation, numpy.
- If the Windows temp directory refuses writes, point process-local `TEMP` and `TMP` at an ignored folder under `.godot/` before running tests or reviews.
- If Godot is missing from PATH, pass the engine path with `review.py --godot '<path to Godot.exe>'`.

## Static prop preparation

[prepare_prop.py](../../scripts/comfyui-image-to-3d/scripts/prepare_prop.py) runs offline, requires numpy, and preserves the source GLB. It accepts a single untransformed mesh node, one indexed `TRIANGLES` primitive, float32 `POSITION`, `NORMAL`, and `TEXCOORD_0`, optional `TANGENT`, and embedded PNGs. Use Blender for animation, skins, morphs, extensions, and multi-material models. Preserve those features when preparing the mesh.

### Prepare and review

```powershell
Invoke-Python "$tools/prepare_prop.py" prepare --source "$work/generation/raw.glb" --output "$work/prepared" `
  --asset '<asset>' --size 1.2 2.35 0.72 --origin bottom-center --front +Z --rotation-y 0 --ratio 0.12 --error 0.025
Invoke-Python "$tools/review.py" --source "$work/prepared/final.glb" --output "$work/reviews/final"
```

| Flag | Meaning |
|---|---|
| `--size X Y Z` | Final bounding box in meters, scaled per axis. Use the same scale factor on all three input dimensions to preserve proportions |
| `--origin` | `bottom-center` for grounded props or `center` for a centered origin, common for pickups |
| `--rotation-y` | Degrees, applied before scaling. Decide from the raw front render |
| `--front` | Records the intended front. Confirm it by eye |
| `--ratio`, `--error` | gltfpack simplification. Omit `--ratio` to skip it. `--gltfpack` selects the executable |

The new output folder contains `fitted.glb`, `reduced.glb` when decimation runs, `final.glb`, `model_parameters.json` with size, triangles, topology counts, hashes, and generation source, and `editable/` with glTF/BIN and external textures. Normals use the inverse transpose. Collapsed tangents are rebuilt from UVs and orthogonalized. The tool counts topology problems and preserves image bytes.

Open the final textured and clay views and confirm scale, orientation, silhouette, support, and materials. Review the resized GLB as its own `--source`. Reserve `--candidate` for geometry in the same coordinate frame as the source.

### Rescale only

If the shape is right and only scale needs correction, scale it uniformly against characters and the scene. Keep the Godot rigid-body root at scale 1. Adjust the visual node to the intended physical size. When resizing the prop itself, synchronize collision size and placement height with the design. When replacing an existing graybox visual, fit the new visual to the established collision. Check grounding, pickup, and held behavior where applicable. Record the GLB size and final in-scene size separately.

### Publish into a graybox wrapper

Use `publish` for a `Visuals/Model` Node3D without an existing `Asset` instance. Back up the wrapper in the ignored run directory and list the graybox children to hide with `--hide`.

```powershell
Copy-Item '<wrapper>.tscn' "$work/wrapper.before.tscn"
Invoke-Python "$tools/prepare_prop.py" publish --prepared "$work/prepared" --scene '<wrapper>.tscn' `
  --expected-scene "$work/wrapper.before.tscn" --hide Blockout Panel
```

The tool checks the backup and the final GLB hash. It preserves line endings, Model properties, node names, and collision. It adds the GLB instance and hides the supplied graybox children. It writes `assets/models/<asset>/<asset>.glb` and `art_source/<asset>/{editable/,model_parameters.json}`, and stops if delivery files already exist or the scene has changed. Add the reference image and README separately. Import in Godot and verify size, origin, orientation, every use site, and related behavior.

Edit other wrappers and already integrated assets directly. Fit the visual to the existing collision.

## Decimation

Set the budget from size, viewing distance, on-screen count, silhouette, and important joints or holes. Skip reduction if the mesh already fits the budget. Briefly explain the retained count when it is higher than usual. Decimation cannot straighten a skewed shape or restore missing features. Keep the raw source and record candidates in `.godot/art-work/<asset>/<run>/`. Commit the runtime asset, sources, and compact parameters.

### Pick a method

| Method | When |
|---|---|
| gltfpack 1.3 (`prepare_prop.py --ratio`) | Default. Fast, preserves UVs, normals, and texture bytes |
| Blender remesh and bake | gltfpack stalls above the budget, creates folds, or damages UVs or textures |
| Local rebuild or new reference | The structure is wrong. Voxel remeshing also softens thin plates, small holes, and joints |

### gltfpack

Use [gltfpack v1.3](https://github.com/zeux/meshoptimizer/releases/tag/v1.3) on PATH or at `.godot/gltfpack-1.3/bin/gltfpack.exe`. The executable is an authoring tool. `prepare_prop.py` runs `-si <ratio> -se <error> -sp -sv -noq -kn -km`.

- `-si` sets the fraction of triangles to keep. `-se` sets the algorithmic error threshold, with a default of 0.025. The threshold is unitless.
- `-sp -sv` allow simplification across attribute seams and update vertex attributes. `-noq` disables quantization. `-kn -km` keep nodes and materials.
- The error limit can stop reduction above the requested ratio. Check actual `triangles` in `model_parameters.json` before reporting the count. Raising `-se` or using `-sa` can wreck textures or delete all geometry.

Create a standalone candidate in the raw GLB's coordinate frame for a side-by-side comparison with `review.py --candidate`.

```powershell
$gltfpack = '.godot/gltfpack-1.3/bin/gltfpack.exe'
New-Item -ItemType Directory -Force "$work/candidates" | Out-Null
& $gltfpack -i "$work/generation/raw.glb" -o "$work/candidates/r012.glb" -si 0.12 -se 0.025 -sp -sv -noq -kn -km
Invoke-Python "$tools/generate.py" inspect --glb "$work/candidates/r012.glb"
Invoke-Python "$tools/review.py" --source "$work/generation/raw.glb" --candidate "$work/candidates/r012.glb" --output "$work/reviews/r012"
```

Check clay silhouettes, thin rods, holes, and material views, even when the command exits 0 or the file is smaller. Compare image SHAs before reporting full texture preservation. `prepare_prop.py` does this automatically.

### Blender remesh and bake

Run Blender 5.2 headless with a script in the work folder. Use the full path if Blender is missing from PATH.

```powershell
$blender = 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe'
& $blender --background --python '<script.py>'
```

On a copy, voxel remesh, reduce, unwrap with Smart UV, then bake from the raw high-poly mesh. For the oil barrel, the starting point was a 0.0035 m voxel, Smart UV at 66° with margin 0.012, Cycles selected-to-active, a 0.015 m cage, a 0.06 m ray distance, 12 px padding, and three 1024 maps. Bake color as DIFFUSE with color only. Transfer roughness and metalness through emission, with roughness in G and metallic in B. Scale voxels and cages to the object, taking care with thin plates and fine holes. Verify the final shape with textured and clay renders and use the [shared Blender audit](blender-authoring.md#audit-with-numbers) for mesh checks.

### Measured results

| Object | Result |
|---|---|
| Most props (food, service fan, air compressor, scavenge loot) | gltfpack ratio 0.06–0.12 and error 0.025 yielded about 5k–13k faces with texture bytes preserved |
| Oil can, 0.85 m | Ratio 0.12 and error 0.02 yielded 8,280 faces. Error 0.01 stopped near 11k |
| Diesel generator | Ratio 0.4 yielded 19,968 faces. Ratio 0.2 stopped at 15,657 due to the error limit |
| Oil barrel, 499,846 faces | Aggressive direct reduction folded geometry and damaged UVs. A Blender remesh and bake yielded about 3,000 faces with an appearance close to the original |

Use these results as starting points. Results vary by model.
