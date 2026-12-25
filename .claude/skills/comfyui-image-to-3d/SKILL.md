---
name: comfyui-image-to-3d
description: Generate, review and integrate textured ApocalypseRV props from reference images with local ComfyUI TRELLIS.2, using the queue in art_source/image_to_3d.toml. Use for static props, decoration, and equipment with clear silhouettes and room for approximate geometry.
---

# ApocalypseRV Image to 3D

Follow the [image-to-3D workflow](../../../docs/guides/image-to-3d-workflow.md). It covers every step from the reference image to the landed commit, and what to do when one fails. The props waiting for a model are in the [queue](../../../art_source/image_to_3d.toml).

```console
uv run scripts/comfyui-image-to-3d/scripts/asset.py check              # prompts for missing references, one sheet of the rest
uv run scripts/comfyui-image-to-3d/scripts/asset.py make <asset> ...   # generate, fit, reduce, one review sheet each
uv run scripts/comfyui-image-to-3d/scripts/asset.py publish <asset> ...
```

- Send the user the reference sheet and wait for approval before the first `make`. That is the only planned stop.
- Look at every `review.png` before `publish`. The script checks files, not looks. Never call something verified that you did not inspect.
- Integrate only through `publish`, or by hand when it refuses the scene. Never move collision to fit the look.

## Reference images

<!-- claude-only: image-tool -->
Claude cannot generate images. Give the user the prompts that `check` prints and the paths to save to. agy and Codex are paused ([Delegation](../../../CLAUDE.md#delegation)).
<!-- /claude-only -->

## Long commands

<!-- claude-only: wait -->
Launch `make` with `run_in_background` and wait for the exit notification.
<!-- /claude-only -->
