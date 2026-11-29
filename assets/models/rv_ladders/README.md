# Portable Ladder WAYFARER

This project's original GLB, rebuilt by [build_rv_ladders.py](../../../scripts/build_rv_ladders.py) using Python standard library. No external assets or modeling requirements.

| Model | Ladder | Triangle | Usage |
|---|---|---|---|
| side_door_ladder.glb | 1.30 m | 2,404 | Side door threshold. Ladder pole ends below the door panel |
| roof_ladder.glb | 2.21 m | 3,460 | From the vehicle floor to the ceiling, with an additional 0.37 m gripping end |

Units in meters, Y upward, origin at the ladder foot, +Z for climbing side, -Z for back fixed plate coplanar with wall. Ladder surface parallel to the wall. Short ladder crosses the threshold from -Z, long ladder leaves the wall from +Z to reach the top. Ladder pole width 0.86 m, climbing path defined by equipment scene. Deep green paint, cream white end cap, orange identification tape, metal steps and rubber end covers use five PBR materials, embedded original 128 × 128 wear texture and neighboring mipmap. Ladder_wear.png is an independent copy, *_0.png is the texture extracted by Godot from GLB.

Model contains only visuals, behavior and collision are held by [side door ladder](../../../equipment/side_door_ladder.tscn), [vehicle interior ladder](../../../equipment/roof_ladder.tscn). Model does not handle saving or equipment registration.

2026-10-05 Rebuild: Removed rear hook, replaced with -Z plane bracket and fixed plate. Placement depends on actual wall hit, no scene anchor points or side door adhesion.

2026-10-11 Details: The ladder poles are segmented by paint surface, identification tape, grip sleeve, and end cap, removing overlapping of short ladder grip sleeve and cream white tape. The treads use four separated raised non-slip treads and drainage gaps, adding tread end seat, hexagonal three-dimensional bolt, and back support reinforcement. The back fixing plate connects to the support, no longer sharing the exposed back. Each RV has one set, short and long ladders have budgets of 2,500/3,500 triangles respectively. Five shared material surfaces, original wear texture maps, equipment origins, and collision dimensions are retained.
