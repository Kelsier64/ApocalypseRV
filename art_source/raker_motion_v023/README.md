# Raker v023 Mouth Reconstruction and Grabbing Motion

[Editable Source](raker_motion_v023.blend) · [Official GLB](../../assets/models/raker/raker.glb) · [Grabbing Timeline](../../enemies/raker_grab.gd) · [Execution Pose](../../enemies/raker_pose_modifier.gd)

Blender 5.2.3 LTS, Scene `RAKER_MOTION_V023`, Objects `Motion023_Rig`/`Motion023_Mesh`. Reconstructed from [v022](../raker_motion_v022/README.md) source via script, no manual edits: skeleton, rest pose, body and hand textures, and additionally 23 segments of animation reused from v022.

## Setup

```console
blender --background art_source/raker_motion_v022/raker_motion_v022.blend --python art_source/raker_motion_v023/build.py
```

[build.py](build.py) sequentially reconstructs the mouth, re-creates 18 segments of grabbing, frame-by-frame checks geometry, exports full GLB, writes this folder's `.blend`, and overwrites the official GLB. Run the [v024 build](../raker_motion_v024/README.md) afterwards to restore the current gaits. Adding `-- --no-install` only generates source and `.godot/raker-motion-v023/` exports and `build-report.json`, without touching official assets. After setup, execute `uv run scripts/test.py --test-filter test_raker_grab.gd` to re-import and verify.

Official GLB is a complete re-export (mesh has changed). When exporting, revert embedded images back to `raker_albedo_2k`/`hand_albedo`, so Godot's extracted texture filenames remain unchanged. And verify the animation name set, 54 joint names, and material order are consistent with the previous version.

## Mouth

[build_mouth.py](build_mouth.py) removes the v018 mouth and 18 cone teeth, then:

- Cuts the mouth split along the original lip surface (z = 2.013, execution mouth anchor point location) backward to the cheek, moving the corners from y −0.158 to approximately −0.090.
- Lips recede behind the teeth (upper 5 mm, lower 7.8 mm, gradually tapering toward the corners with irregular edges), revealing needle-like teeth when closed.
- Reconstructs the gums, upper jaw, floor of the mouth, throat, and tongue. Approximately 32 teeth on each side arranged in a staggered pattern along the gums, with random length and tilt (fixed seed).
- Re-solves the lower jaw weights: skull and nose are fixed at 0, chin and open lower lip are fixed at 1, with relaxation along the mesh in between, resulting in smooth stretching of the cheeks and lower jaw area. The floor of the mouth and tongue follow the weights of the lower jaw area, preventing them from protruding when opening the mouth.

The mouth and teeth use the original material slots (`Raker018_OralCavity`/`Raker018_InternalTeeth`), with textures changed to script-generated gradient `Raker023_MouthLining`/`Raker023_Teeth`.

## Grabbing Segments

[author_grab.py](author_grab.py) overlays the lower jaw, pelvis, spine, shoulders, and head movements on top of the v022 segment's arm and finger poses, with both feet fixed in place using two-section IK pins, then bakes; 60 fps.

| Segments | Seconds | Content |
| --- | ---: | --- |
| reach | 0.6 | Lowering and leaning forward, slightly open mouth. Standing, it dives into a low split-legged crouch with the mouth wide open. Execution period accelerates based on reaching out time |
| hold | 1.0 | Both feet stable, three backward sits, shoulder pulls, repeated lower jaw bites. Last about 0.3 seconds of backward lean and maximum mouth opening |
| bite | 0.667 | Forward lunge, bite, then three gradually intensified pulls: body leans back, shoulder pulls, tight bite. Head twist calculated during execution period |
| release | 0.6 | Pulling away, head shake, two swallows, returning to standby pose |
| escape | 1.0 | Backward lean, right foot step back, mouth open scream, then stabilize |
| miss | 0.45 | Forward lunge, empty bite, then stabilize. Standing, the dive carries past the target and the rear foot stamps through to catch the weight |

Three poses `stand`/`low`/`seat` share the same set of curves. Crouch pose amplitude is 0.6 times, and does not rise or lean back much. Only `stand` adds the pounce (`b` in the script): a drop of about 0.2 m and split feet from reach through bite, brought back together in release, escape and miss.

Constants `BITE_CONTACT`, `BITE_TEAR`, `THRASH_CYCLES`, `HOLD_TUGS`, `HOLD_TUG_ATTACK`, `HOLD_TUG_RELEASE` and [raker_grab.gd](../../enemies/raker_grab.gd) must be consistent, `hold_tug`/`yank`/`thrash` also correspond to their same-named functions: execution period drags the victim and twists the head, segments only apply backward force on the same set of beats, and the pelvis does not swing left or right. `test_raker_grab.gd` checks that the segment length covers all phases, and that the lower jaw opens during charging and closes tightly during biting.

Execution period still calculates facial direction, biting position, and the two arms' grip via `raker_pose_modifier.gd`; head movements in the segments only display during pulling away and struggling (at this time, the tracking weight temporarily drops to 0).

## Check Range

During setup, frame-by-frame checks 18 segments: feet not below the ground, crouch and seat segments' highest points not exceeding crouch clearance or source segment plus 4 cm (the elbow of the seat segment was originally higher than the capsule, and the execution period recalculates the arms). Results in `.godot/raker-motion-v023/build-report.json`.

Not done: self-intersections of v021's body, teeth interpenetration, and closed mouth tooth scan were not rerun for the new mouth (the new design already shows teeth when closed). Self-intersections under any cross-animation blending were not exhaustively checked.
