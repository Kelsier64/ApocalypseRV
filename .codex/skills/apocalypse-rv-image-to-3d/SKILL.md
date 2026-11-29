---
name: apocalypse-rv-image-to-3d
description: Generate, fit, review, and integrate a textured ApocalypseRV prop using local ComfyUI TRELLIS.2. Use for static props with room for approximate geometry.
---

# ApocalypseRV Image to 3D

Use this for static props, decoration, and equipment with clear silhouettes. Build simple walls, precise openings, joints, collisions, and rigs separately. Inspect the back and underside for missing or fused parts from single-view generation.

## Reference image

Reuse a suitable image or follow the [Codex ImageGen reference workflow](references/reference-images.md). Inspect the image before submission.

## Generate

Run from the repository root using Python with Pillow and numpy. Keep each run in a fresh ignored directory. Repeat the variable assignments when opening a new PowerShell call.

```powershell
$propPython = "$env:USERPROFILE/Apps/ComfyUI/pixal3d-runtime/.venv/Scripts/python.exe"
$propTools = 'scripts/comfyui-image-to-3d/scripts'
$propWork = '.godot/art-work/<asset>/run-01'
& $propPython "$propTools/generate.py" preflight
& $propPython "$propTools/generate.py" run --image '<reference.png>' --asset-id '<asset>' --output "$propWork/generation"
```

Use a short `exec_command` yield and poll the returned session for long commands. Collect `raw.glb` before submitting the next asset. If the service is unavailable, the queue is busy, or submission is uncertain, follow [service and job operations](references/operations.md).

The [pinned TRELLIS.2 graph](../../../scripts/comfyui-image-to-3d/assets/trellis-single-1024-50k.json) is the source for generation settings. Save experiments in the run folder. Set a separate runtime triangle budget from size, viewing distance, and on-screen count.

## Review and fit

```powershell
& $propPython "$propTools/review.py" --source "$propWork/generation/raw.glb" --output "$propWork/review-raw"
```

Open the six textured and six clay views. Check proportion, support, the back and underside, missing or fused details, and materials. Correct size, rotation, and origin with [static prop preparation](references/static-props.md). If the structure is wrong, revise the reference or repair the mesh. If gltfpack damages the shape or cannot reach the budget, see [decimation](references/decimation.md).

Review the final GLB as its own `--source` after resizing. Reserve `--candidate` for comparisons in the same coordinate frame.

## Integrate

Use the [graybox publish steps](references/static-props.md#publish-into-a-graybox-wrapper) when the scene has a supported `Visuals/Model` wrapper. Follow `apocalypse-rv-3d-scenes` for integration and in-context captures. Check actual scale, lighting, collision, interaction, and every use site.

Use the [delivery guide](../../../docs/guides/image-to-3d-workflow.md#交付) for runtime and source files. Keep intermediate jobs, candidates, logs, and renders under `.godot/`. Report the final triangle count, views or behavior checked, and any remaining issues. If the tooling changes, run `test_client.py` and `test_prepare_prop.py` with the same Python. Both run offline.
