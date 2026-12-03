<!-- Generated from .claude/skills/comfyui-image-to-3d/references/profile.md by `uv run scripts/agent/sync-skills.py`. -->
# Generation profile

`generate.py` uses the [pinned TRELLIS.2 graph](../../../../scripts/comfyui-image-to-3d/assets/trellis-single-1024-50k.json) and changes only the input image and output prefix when submitting a job. The graph defines the weights, alpha padding, seed, sampler, texture, remesh, and generation face settings. Save parameter experiments as a separate graph through ComfyUI.

Run `generate.py preflight` to verify that the service, graph node classes, and four configured weights are available. Set the runtime triangle budget in the prop preparation step.

TRELLIS.2 and Pixal3D use different conditioning. Keep each graph with its own inputs and model. The local generation script takes one reference image.
