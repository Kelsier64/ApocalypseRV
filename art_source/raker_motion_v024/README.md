# Raker v024 Heavy Gaits

[Gait script](author_gait.py) · [Build](build.py) · [Official GLB](../../assets/models/raker/raker.glb) · [Playback](../../enemies/raker_visual.gd)

Re-authors `idle`, `walk`, `chase` and `sprint` and adds `alert`, the stand-off before a charge. The model, skeleton and every other clip come unchanged from [v023](../raker_motion_v023/README.md).

```console
blender --background --factory-startup art_source/raker_motion_v023/raker_motion_v023.blend --python-exit-code 1 --python art_source/raker_motion_v024/build.py
```

The scripts are the source. The build writes the export, `build-report.json` and an inspectable `.blend` to `.godot/raker-motion-v024/` and overwrites the official GLB. Add `-- --no-install` to leave the GLB alone. Rebuilding v023 overwrites it with the old gaits, so run this build after it.

## Motion

- **Weight.** The body sinks quickly onto each landing foot and is pushed up slowly. The hips shift over the planted leg, the swing side drops, and the shoulder above the planted leg rises.
- **Trailing arms.** Upper arms lag the legs, and forearms lag the upper arms.
- **Level head.** The neck cancels the body's roll and turn. The runtime face aim still applies on top.
- **Feet.** The planted sole moves back at constant speed, with a heel strike, a roll onto the ball and flat toes at push-off. Each foot leaves and meets the ground at ground speed.
- **Alert.** It drops into a low coil with the face on the victim, one shoulder ahead and the arms tucked and drawn back, sinks a little further, then rolls forward into the first step.

`GAITS` in the script holds all tuning. Three values are mirrored in code: each gait's `speed` in `GAIT_SPEEDS` of `enemies/raker_visual.gd`, `ALERT_SECONDS` in `enemies/raker.gd`, and the plant phases in `enemies/raker_audio.gd`. The left foot swings through at phase 0 and the right at 0.5 in every gait, because gait changes keep the step phase.

## Checks

The build measures every frame of the five clips. It fails if a sole sinks more than 12 mm, a leg overreaches its target by 4 mm, or the head passes the standing height. Self-intersection and cross-clip blends are not scanned.
