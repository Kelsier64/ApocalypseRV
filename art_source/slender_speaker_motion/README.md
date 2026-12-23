# Slender Speaker motion

[build.py](build.py) authors the giant's walk_short, walk, run, turn, idle, scan and smash clips and writes them into [slender_speaker_rigged.glb](../../assets/models/slender_speaker/slender_speaker_rigged.glb). It takes the mesh, skin, textures and every other clip from the GLB in commit `55c0f878`, so it can be rerun after any edit.

```console
uv run art_source/slender_speaker_motion/build.py --check
uv run art_source/slender_speaker_motion/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/test.py --test-filter test_slender_speaker_gait.gd
```

`--check` prints sole height, sliding, knee bend and leg reach without writing. Reach above 100% means a leg cannot get to its ankle target; lower the pelvis or shorten the step.

- `GAITS` holds one entry per gait: foot path, foot pitch, pelvis, torso and arm amounts. Phase 0 is the right heel strike, and all gaits share the phase so the game can blend them.
- `STRIDES`, the `ahead` value of each foot path and `TURN_DEGREES` must match `GAIT_STRIDES`, `GAIT_REACH` and `TURN_CLIP_DEGREES` in [slender_speaker.gd](../../enemies/slender_speaker/slender_speaker.gd). The gait test fails when they drift apart.
- The smash keeps the original right-fist path and the body pose at 1.8 s, which aiming reads.
- Grab, lift, hold, crush and retract are untouched. The older local `slender_speaker_stage2.blend` still holds the previous versions of the clips built here.
