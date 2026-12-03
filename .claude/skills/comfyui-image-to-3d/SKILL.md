---
name: comfyui-image-to-3d
description: Turn one reference image into a textured, game-ready GLB with the local ComfyUI TRELLIS.2 service, then review it in Godot renders, fit and decimate it, and wire it into ApocalypseRV. Use for static props, decoration, crates, barrels, components and equipment with clear silhouettes where approximate detail is acceptable — whenever a task asks to generate, replace or upgrade a model from an image, or to make a graybox prop look finished.
---

# Image → 3D

Run the whole pipeline yourself: reference image → generate → review → fit/decimate → integrate. Start as soon as the asset is clear; ask the user only for real choices (look, scale, which reference).

## Fit for purpose

- **Good:** static props, decoration, crates and barrels, components, equipment — clear silhouette, approximate detail is fine.
- **Not directly:** wall panels, floors, precise openings, parts that must mate exactly, moving joints, rigged characters. Generate the look if useful, but build structure, moving parts and rigs separately; simple geometry is faster to model by hand.
- **Expect:** the hidden back is guessed, so parts can be missing, fused or skewed, and straight lines may bend. The GLB almost always needs size, orientation and origin fixes; collision and interaction are separate work.

## Setup

Run from the repository root on the GPU machine. The scripts declare their Python dependencies inline. Use a fresh ignored directory for each run.

## 1. Reference image

Follow the [shared reference image requirements](../../../docs/guides/image-to-3d-workflow.md#reference-images). Reuse a suitable existing image from `art_source/<asset>/`. If none fits, use Gemini through Antigravity CLI. Its `image-generator` subagent generates the image and agy removes the background.

Run agy in a fresh, empty folder **outside the repository**. Use `--mode auto` to allow background removal. `accept-edits` blocks that step and ends early. Allow about 4–5 minutes and launch with `run_in_background`.

Save the image brief as a UTF-8 file. Ask for one complete object in three-quarter view, near-horizontal camera, transparent background, and no floor, shadow, text, or labels. Instruct agy to save `<asset>.png` and wait until it exists. Use the agy path from the SessionStart machine line and run this command in the Bash tool inside the scratch folder.

```bash
"<agy executable>" --output-format json --mode auto --sandbox --print-timeout 480s < "<scratchpad>/image-brief.md"
```

## 2. Generate

```console
uv run scripts/comfyui-image-to-3d/scripts/generate.py preflight
uv run scripts/comfyui-image-to-3d/scripts/generate.py run --image '<reference.png>' --asset-id '<asset>' --output '.godot/art-work/<asset>/run-01/generation'
```

`run` submits once, waits (30 min default, `--timeout` to change) and collects. One asset can take several minutes, which can exceed the tool timeout, so launch `run` with `run_in_background` and wait for the notification. On success `.godot/art-work/<asset>/run-01/generation/` holds `raw.glb`, `conditioning.png` and `result.json` with status `ART_REVIEW_REQUIRED` (technical checks passed; the art still needs review).

| Result | Action |
|---|---|
| exit 3 / `RUNNING`, `QUEUED` | Not done: `generate.py wait --output <job>` (in the background). **Never submit again** |
| `STOPPED` busy | The shared queue is busy; retry later. Never clear or interrupt other jobs |
| `SUBMISSION_UNKNOWN` | Outcome unknown: follow [reconcile](../../../docs/guides/image-to-3d-workflow.md#unknown-submission). Do not resubmit |
| `attribute_issues` non-empty | Normal/tangent problems; `prepare_prop.py` rebuilds tangents, fix anything else on a copy |

The scripts refuse an existing output folder, so a rerun can never overwrite or double-submit. Run `wait` with `run_in_background` too. Step-by-step commands are in [operations](../../../docs/guides/image-to-3d-workflow.md#operations); graph settings in [profile](references/profile.md).

## 3. Review

```console
uv run scripts/comfyui-image-to-3d/scripts/review.py --source '.godot/art-work/<asset>/run-01/generation/raw.glb' --output '.godot/art-work/<asset>/run-01/reviews/raw'
```

This renders six views (front, side, back, oblique, top, underside) × textured and lit clay, 12 PNGs, plus `review.json` (initially `UNKNOWN`), in an isolated temporary Godot project. **Read every image.** Judge proportions, bending, missing parts, holes, ground support, materials and joints; use the clay views to tell geometry problems from texture problems.

- Small issues (orientation, size, origin) → fix in step 4.
- Structural errors (missing parts, fused or badly skewed geometry) → change the reference and regenerate. Decimation cannot straighten or add parts.
- Record checks and defects in `review.json` when useful. A technical PASS is not art approval.

## 4. Fit and decimate

Set a triangle budget from size, viewing distance and how many appear on screen; the ~50k faces from generation are not a game budget. Close-up small props usually land at 5k–13k. For single-mesh static props, one command applies rotation, size, origin and gltfpack decimation:

```console
uv run scripts/comfyui-image-to-3d/scripts/prepare_prop.py prepare --source '.godot/art-work/<asset>/run-01/generation/raw.glb' --output '.godot/art-work/<asset>/run-01/prepared' --asset <asset> --size <X> <Y> <Z> --origin bottom-center --front +Z --rotation-y 0 --ratio 0.12
uv run scripts/comfyui-image-to-3d/scripts/review.py --source '.godot/art-work/<asset>/run-01/prepared/final.glb' --output '.godot/art-work/<asset>/run-01/reviews/final'
```

`--size` is in meters and scales each axis independently (compute uniform factors yourself to keep proportions). `--rotation-y` applies before scaling. gltfpack is found on PATH or in `.godot/gltfpack-1.3/bin/`. Read all 12 images again and confirm orientation, silhouette and textures survived. Details: [static props](../../../docs/guides/image-to-3d-workflow.md#static-prop-preparation). When gltfpack cannot reach the budget or breaks textures: [decimation](../../../docs/guides/image-to-3d-workflow.md#decimation) (Blender remesh + bake).

Use `review.py --candidate <glb>` only for candidates in the **same coordinate frame** as the source (for example, different decimations of one raw). `final.glb` has been resized, so review it as its own `--source`, as above.

## 5. Integrate and deliver

- Graybox wrappers (`Visuals/Model` is a Node3D): integrate with `prepare_prop.py publish`, see [static props](../../../docs/guides/image-to-3d-workflow.md#publish-into-a-graybox-wrapper). Edit other scenes directly and never move collision to fit the look.
- Verify real size, lighting, collision, interaction and every use site in the game scene (see the `apocalypse-rv-3d-scenes` skill for in-context captures). Keep existing behavior.
- Runtime model → `assets/models/<asset>/`. Reference image, `editable/`, `model_parameters.json` and a short README (source, prompt ID, parameters, triangle count, known issues) → `art_source/<asset>/`.
- Jobs, candidates, review renders and logs under `.godot/art-work/` stay local and out of Git.
- Report the result, triangle count, what you looked at and what remains. Never call something verified that you did not inspect.

## Batches and tool tests

Generate one asset at a time: collect its `raw.glb` before submitting the next. After editing the scripts, run the offline tests (no service, no GPU):

```console
uv run scripts/comfyui-image-to-3d/scripts/test_client.py
uv run scripts/comfyui-image-to-3d/scripts/test_prepare_prop.py
```
