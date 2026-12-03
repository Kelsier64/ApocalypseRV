---
name: comfyui-image-to-3d
description: Generate, review, fit, and integrate a textured ApocalypseRV prop from one reference image with local ComfyUI TRELLIS.2. Use for static props, decoration, and equipment with clear silhouettes and room for approximate geometry.
---

# ApocalypseRV Image to 3D

Carry the asset from reference through generation, review, fitting, and integration. Ask the user when the asset's look, scale, or reference needs a decision.

## Fit for purpose

Use single-view generation for static props and components with clear silhouettes. Build simple structural parts, precise openings, mating surfaces, joints, collision, and rigs separately. Inspect the hidden back and underside for missing, fused, or skewed parts and check straight lines for bends.

## Setup

Run from the repository root on the GPU machine. The scripts declare their Python dependencies inline. Use a fresh ignored directory for each run.

## 1. Reference image

Follow the [shared reference image requirements](../../../docs/guides/image-to-3d-workflow.md#reference-images). Reuse a suitable image from `art_source/<asset>/` if available. Open the selected image and inspect it. Get approval before generation when the user requests a reference-image review.

<!-- claude-only: image-tool -->
If a new image is needed, use Gemini through Antigravity CLI. Its `image-generator` subagent generates the image and agy removes the background.

Run agy in a fresh, empty folder **outside the repository**. Use `--mode auto` to allow background removal. `accept-edits` blocks that step and ends early. Allow about 4–5 minutes and launch with `run_in_background`.

Save the image brief as a UTF-8 file. Ask for one complete object in three-quarter view, near-horizontal camera, transparent background, and no floor, shadow, text, or labels. Instruct agy to save `<asset>.png` and wait until it exists. Use the agy path from the SessionStart machine line and run this command in the Bash tool inside the scratch folder.

```bash
"<agy executable>" --output-format json --mode auto --sandbox --print-timeout 480s < "<scratchpad>/image-brief.md"
```
<!-- /claude-only -->

## 2. Generate

```console
uv run scripts/comfyui-image-to-3d/scripts/generate.py preflight
uv run scripts/comfyui-image-to-3d/scripts/generate.py run --image '<reference.png>' --asset-id '<asset>' --output '.godot/art-work/<asset>/run-01/generation'
```

`run` submits once, waits (30 min default, `--timeout` to change) and collects. On success `.godot/art-work/<asset>/run-01/generation/` holds `raw.glb`, `conditioning.png`, and `result.json` with status `ART_REVIEW_REQUIRED`. Review the art after the technical checks pass.

<!-- claude-only: wait -->
Launch the multi-minute `run` and `wait` commands with `run_in_background` and wait for the exit notification.
<!-- /claude-only -->

| Result | Action |
|---|---|
| Exit 3 with `RUNNING` or `QUEUED` | Resume with `generate.py wait --output <job>` |
| `STOPPED` with a busy queue | Retry after the shared queue is idle. Leave other jobs alone |
| `SUBMISSION_UNKNOWN` | Recover the existing job with [reconcile](../../../docs/guides/image-to-3d-workflow.md#unknown-submission) before proceeding |
| Reported `attribute_issues` | `prepare_prop.py` rebuilds tangents. Repair other normal or tangent defects on a copy |

New runs refuse an existing output folder. Keep each pending job's folder and collect its `raw.glb` before submitting another. See [operations](../../../docs/guides/image-to-3d-workflow.md#operations) for service failures and recovery, and the [profile](references/profile.md) for the pinned graph.

## 3. Review

```console
uv run scripts/comfyui-image-to-3d/scripts/review.py --source '.godot/art-work/<asset>/run-01/generation/raw.glb' --output '.godot/art-work/<asset>/run-01/reviews/raw'
```

This renders six views (front, side, back, oblique, top, underside) × textured and lit clay, 12 PNGs, plus `review.json` (initially `UNKNOWN`), in an isolated temporary Godot project. **Read every image.** Judge proportions, bending, missing parts, holes, ground support, materials and joints; use the clay views to tell geometry problems from texture problems.

- Small issues (orientation, size, origin) → fix in step 4.
- Structural errors (missing parts, fused or badly skewed geometry) → change the reference and regenerate. Decimation cannot straighten or add parts.
- Record checks and defects in `review.json` when useful. A technical PASS is not art approval.

## 4. Fit and decimate

Set a runtime triangle budget from size, viewing distance, and the number of props on screen. For a single-mesh static prop, apply rotation, size, origin, and gltfpack decimation with `prepare`.

```console
uv run scripts/comfyui-image-to-3d/scripts/prepare_prop.py prepare --source '.godot/art-work/<asset>/run-01/generation/raw.glb' --output '.godot/art-work/<asset>/run-01/prepared' --asset <asset> --size <X> <Y> <Z> --origin bottom-center --front +Z --rotation-y 0 --ratio 0.12
uv run scripts/comfyui-image-to-3d/scripts/review.py --source '.godot/art-work/<asset>/run-01/prepared/final.glb' --output '.godot/art-work/<asset>/run-01/reviews/final'
```

`--size` is in meters and scales each axis independently (compute uniform factors yourself to keep proportions). `--rotation-y` applies before scaling. gltfpack is found on PATH or in `.godot/gltfpack-1.3/bin/`. Read all 12 images again and confirm orientation, silhouette and textures survived. Details: [static props](../../../docs/guides/image-to-3d-workflow.md#static-prop-preparation). When gltfpack cannot reach the budget or breaks textures: [decimation](../../../docs/guides/image-to-3d-workflow.md#decimation) (Blender remesh + bake).

Use `review.py --candidate <glb>` only for candidates in the **same coordinate frame** as the source (for example, different decimations of one raw). `final.glb` has been resized, so review it as its own `--source`, as above.

## 5. Integrate and deliver

- Graybox wrappers (`Visuals/Model` is a Node3D): integrate with `prepare_prop.py publish`, see [static props](../../../docs/guides/image-to-3d-workflow.md#publish-into-a-graybox-wrapper). Edit other scenes directly and never move collision to fit the look.
- Verify real size, lighting, collision, interaction, and every use site in the game scene. Follow the [3D scenes skill](../apocalypse-rv-3d-scenes/SKILL.md) for captures in context. Keep existing behavior.
- Runtime model → `assets/models/<asset>/`. Reference image, `editable/`, `model_parameters.json` and a short README (source, prompt ID, parameters, triangle count, known issues) → `art_source/<asset>/`.
- Jobs, candidates, review renders and logs under `.godot/art-work/` stay local and out of Git.
- Report the result, triangle count, what you looked at and what remains. Never call something verified that you did not inspect.

## Batches and tool tests

After editing the scripts, run the offline tests.

```console
uv run scripts/comfyui-image-to-3d/scripts/test_client.py
uv run scripts/comfyui-image-to-3d/scripts/test_prepare_prop.py
```
