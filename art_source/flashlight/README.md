# Flashlight

`build.py` builds the worn metal flashlight, paints its wear textures from the lathe profiles, exports the GLB, and renders the inventory PNG. Run it from the repository root with Blender 5.2.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/flashlight/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb assets/models/flashlight/flashlight.glb --size 0.0704 0.0704 0.26 --size-tolerance 0.002 --ground -0.13 --budget 12000 --render-dir .godot/art-work/flashlight/export-review --strict
```

Use `-- --model <path> --icon <path>` to preview a build outside the delivery paths. Reimport in Godot after a rebuild.

The light points along Godot +Y and the switch faces +Z, which is up in the right hand. The [Godot scene](../../props/flashlight.tscn) depends on these parts:

| Part | Role |
|---|---|
| `Barrel` | Tail cap, knurled grip and tube. [The carry overlay](../../player/player_carry_visual.gd) fits the fingers to its bounds, so nothing may stick out of it |
| `Head` | Flare, bezel and switch |
| `Lens` | Reflector and bulb, one material. [Flashlight](../../props/flashlight.gd) turns its emission on with the beam |
| `Glass` | Transparent front glass |

The scene's convex collider follows the tail, collar and head radii, and `Beam` sits just ahead of the bezel so the head cannot shadow it. Update them with the profiles in `build.py`.
