# Overprint

The bunker's main monster: player bodies printed over each other until they fused. [Design and remaining work](../../../docs/plans/overprint.md).

- `overprint.glb` is generated from the [player v020 model](../player_test_v020/README.md). Rebuild it with [build.py](../../../art_source/overprint/build.py), which poses, fuses, colours and rigs the mass, then [animate.py](../../../art_source/overprint/animate.py), which authors the clips and exports. The first script's `--seed` changes the bodies and their poses.
- [OverprintVisual](../../../enemies/overprint/overprint_visual.gd) applies the materials and picks modules. The GLB's own materials are only names. In play the shader bends the model along [OverprintSpine](../../../enemies/overprint/overprint_spine.gd).
- Delivered front is +Z, floor at the origin. The visual scene turns it to -Z.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/overprint/build.py -- --out .godot/art-work/overprint/mesh
blender --background --factory-startup .godot/art-work/overprint/mesh/overprint.blend --python-exit-code 1 --python art_source/overprint/animate.py -- --glb assets/models/overprint/overprint.glb
```

## Modules

| Mesh | Holds |
|---|---|
| `Core` | The melted skin over every body |
| `Limbs` | Walkers and front bodies whose arms carry the weight, and the legs that drag behind |
| `Crest`, `Reach` | One body printed repeatedly with a slip: the row of masks, and the fan of arms |
| `Shell0` to `Shell4` | Bodies across the surface. A hidden group leaves only its melted shape in the core |
| `Joined0` to `Joined2` | The player's own bodies, hidden until a death adds one. They hang out of the front at eye height, the first in the middle |

## Rig and clips

- Nine `mass_*` sections (front, middle, back by left, centre, right) carry the core and the bodies, so a doorway can press the sides in row by row. Each loose arm, leg and head has its own bones.
- `UV2` holds the print's age and the height it was printed at, for the layer lines. Vertex colour holds grime, wet and melted shares on the bodies, and the square root of the colour on the core.
- Clips are in place at 30 fps: `sleep`, `listen`, `feel`, `crawl`, `charge`, `squeeze` loop and `strike` plays once. `CLIP_SPEEDS` in the visual script holds the ground speed each travelling clip was authored for. Planted hands do not slide at that speed, except that some fall short of their mark for part of `squeeze`; animate.py prints by how much.
- At rest the mass is about 3.5 m wide, 5 m long and 2.9 m high with its arms out. `squeeze` stays within a 3 m doorway.
