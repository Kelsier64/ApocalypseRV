# Overprint

The bunker's main monster: player bodies printed over each other until they fused. [Design and remaining work](../../../docs/plans/overprint.md).

- The body is built from segments: `head_0` to `head_2`, `mid_0` to `mid_2`, and `tail_0` to `tail_1`. Each GLB is generated from the [player v020 model](../player_test_v020/README.md). Rebuild it with [build.py](../../../art_source/overprint/build.py), which poses, fuses, colours and rigs the mass, then [animate.py](../../../art_source/overprint/animate.py), which authors the clips and exports. `CORES`, `layout()` and the part number set the shape of a segment.
- [OverprintVisual](../../../enemies/overprint/overprint_visual.gd) chains the segments, applies the materials and picks modules. The GLB's own materials are only names. In play the shader bends the model along [OverprintSpine](../../../enemies/overprint/overprint_spine.gd).
- `door_trace.png` holds the hand marks it leaves beside doorways, painted by [door_trace.py](../../../art_source/overprint/door_trace.py).
- Delivered front is +Z, floor at the origin, with the middle of the segment above it. The visual scene turns it to -Z.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/overprint/build.py -- --part head_0 --out .godot/art-work/overprint/head_0
blender --background --factory-startup .godot/art-work/overprint/head_0/overprint.blend --python-exit-code 1 --python art_source/overprint/animate.py -- --glb assets/models/overprint/head_0.glb
```

## Modules

| Mesh | Holds |
|---|---|
| `Core` | The melted skin over every body |
| `Limbs` | Walkers and front bodies whose arms carry the weight, bodies thrown over the back, and what the tail drags behind |
| `Crest`, `Reach` | One body printed repeatedly with a slip: the masks, and the fan of arms. Only heads have `Reach`; `mid_2` has a `Crest` too |
| `Shell0` to `Shell2` | Bodies across the surface. A hidden group leaves only its melted shape in the core |
| `Joined0` to `Joined2` | Heads only. The player's own bodies, hidden until a death adds one. They hang out of the front at eye height, the first in the middle |

## Rig and clips

- Nine `mass_*` sections per segment (front, middle, back by left, centre, right) carry the core and the bodies, so a doorway can press the sides in row by row. Each loose arm, leg and head has its own bones.
- `UV2` holds the print's age and the height it was printed at, for the layer lines. Vertex colour holds grime, wet and melted shares on the bodies, and the square root of the colour on the core.
- Clips are in place at 30 fps: `sleep`, `listen`, `feel`, `crawl`, `charge`, `squeeze`, `seize` loop and `strike` plays once. `CLIP_SPEEDS` in the visual script holds the ground speed each travelling clip was authored for. Planted hands do not slide at that speed, except that some fall short of their mark for part of `squeeze`; animate.py prints by how much.
- At rest a segment is up to 3.6 m wide and 2.5 to 3.1 m high with its arms out. Segments stand `PITCH` apart, so the body is about 5 m long without middles and 11 m with four. `squeeze` stays within a 3 m doorway.
