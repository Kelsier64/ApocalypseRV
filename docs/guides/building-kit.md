# Building Kit and Building Creation Process

[Documentation Index](../README.md) · [POI Shared Guidelines](poi-authoring.md) · [Exhibition Field Guide](playgrounds.md)

Building appearance uses [BuildingKit](../../world/building_kit/building_kit.gd)'s building vocabulary to assemble: walls with door and window openings, rooms, floors, roofs, columns, beams, stairs, and moldings, no longer writing `box()` for each building. The kit outputs one ArrayMesh (one surface per material) and a StaticBody3D with a block collision, and uses `validate()` to check openings, suspended parts, and penetration. [Reference Building](../../world/building_kit/samples/service_block.gd) demonstrates each part, also serving as a test fixture for the kit.

## Conventions

- Units in meters, Y upward, building main facade facing +Z. `frame(at, yaw)` sets the origin for the next part, allowing rooms or floors to be positioned separately.
- Standard dimensions are the constants starting with [building_kit.gd](../../world/building_kit/building_kit.gd): ceiling height, wall thickness, floor thickness, door and window size, sill height, and step height. New buildings first use these dimensions, deviations should have a reason.
- Wall center line is drawn from a to b, outer side facing `(-d.y, 0, d.x)`. `room()` allows front and back walls to enclose corners, side walls top inside, so corners have no overlapping faces. The `at` of an opening is the distance from the opening center to the wall start.
- Openings are created using `BuildingKit.door()` and `BuildingKit.window()`; windows can be full glass (with collision), broken windows, or without glass. The kit adds frames and a middle post for wide windows. Windows with a raised sill also get a sill board. The collision clearance for door openings maintains original size.
- `raked_wall()` draws a free-standing wall whose top follows a list of distance and height points, for retaining walls, steps and broken ends. Its collision is the exact mesh, not a box.
- Stairs are only drawn for steps. Collision is a slope passing through the middle of the tread, with a solid block below one step lower, so you cannot walk into the stairs from the side. Platform floors need to be added separately.
- Hanging parts (signs, lights on cables) transmit `hung: true`, otherwise `validate()` will be considered suspended.
- `validate()` also catches two types of penetration:
  - Parts passing through walls, floors, or glass these thin plates, both sides are exposed, for example, walls of two rooms crossing, stairs passing through walls.
  - Two faces facing the same direction overlapping, causing flickering (z-fighting), for example, repeated walls, platform and floor top faces overlapping, or the top face exactly at ground level. Faces covered by a third part are not visible and are not counted.

  Parts sinking into another part not exceeding 3 cm (e.g., bottom of door frame sinking into floor) are not considered penetration. Intentionally passing through parts (sill boards, sills, eaves, glass) transmit `embedded: true`, the kit's own parts are already marked. `corner: &"none"`'s wall ends are covered by sills and eaves. Two collinear walls should be merged, not connected head-to-tail.
- By default, collision is enabled for walls, floors, columns, glass, and roof eaves. Frames, moldings, sills, and beams are not. Parts that look solid and are touchable by players (canopies, railings) should transmit `solid: true`. According to [POI Scene Level](poi-authoring.md#3-scale-coordinates-and-scene-hierarchy), call the kit twice for the same kit: `build(visuals, true, false)` goes into `Visuals`, `build(collision, false, true)` goes into `Collision`, reference building does this. Only call the latter when navigation collision is needed.

## Materials and Color Palette

Materials are in [BuildingKitMaterials](../../world/building_kit/building_kit_materials.gd). Each finish is a set of CC0 photo textures plus a color palette color: the shader only takes the lighting details from the photo, color is determined by tint, so all buildings stay within the cold gray low saturation range of [GDD](../../GDD.md#section-7). `keep` allows rust and stains to retain some original color. The shader also adds wall base stains based on building local height, and wear on chamfer edges.

- Built-in finishes: `concrete`, `weathered` (concrete after decades outdoors: runoff streaks, board marks, moss), `slab`, `block`, `plaster`, `paint`, `corrugated`, `steel`, `trim`, `tiles`, `wood`, `accent`, `glass`.
- When a building needs its own color tone, use `BuildingKitMaterials.register(name, base, tint)` to derive from existing finishes, do not directly modify built-in colors.
- Texture sources, licensing, and thumbnail processing see [Material Description](../../assets/materials/building_kit/README.md).

## Production Process

Each new building or major exterior change goes through the following stages. The previous stage must be passed to proceed to the next.

1. **Reference and Style Sheet.** First, have a reference image (provided by the user, or generated according to [Reference Image Guide](image-to-3d-workflow.md#reference-images)), then write a short style sheet: finishes used, color tones, detail density, and damage level. Submit to the user for confirmation.
2. **Gray Box and Pathfinding.** Only use the kit's walls, openings, floors, and stairs to create the volume, run `validate()`, place it in the exhibition field for the user to walk through. After the user agrees on the volume and pathfinding, start on details.
3. **Details.** Add frames, moldings, eaves, canopies, equipment, and damage. Special shapes (curved canopies, signs, key equipment) are handed to Blender or image-to-3D conversion, then integrated via a wrapper.
4. **Self-check and Delivery.** Use `uv run scripts/agent/review-scene.py` to render four corner views, front, side, top, and specified eye height views, compare each image against the reference image. Then hand the exhibition field to the user for final confirmation. Self-checking screenshots does not count as acceptance.

```console
uv run scripts/agent/review-scene.py --scene res://world/building_kit/samples/service_block.tscn --eye '0,1.6,9:0,1.8,0;0,1.6,-3.5:0,1.4,3' --clay
```

Output is in `.godot/scene-review/<scene name>/`, including each PNG and `review.json` (range, triangle count, surface and material count).

The script also compares appearance and collision: shooting rays from above and four sides, respectively checking visible grids and scene collision, only counting layers that players can collide with, finding faces within 0.25 m that do not have a corresponding face. `review.json`'s `probe` lists the two types by node and position:
- Visible but no collision, walkable.
- Has collision but not visible, which is an invisible wall.

`*_probe.png` will mark these two types through wall penetration, red for only appearance, blue for only collision. In self-made buildings, every group that players or climbing monsters can collide with must be fixed, or explained why it's intentional, such as broken window glass. Details on the roof that cannot be collided with can be kept. Moving grids with skeletons are not checked. Do not submit `-NoProbe` if not needed.

## Current status

The reference buildings, the [seeded roadside sites](../../world/roadside_pois/README.md#seeded-sites) and the [bunker entrance](../systems/poi.md#bunker-entrance) use the kit. Other buildings still use their own block functions; their migration is in the [backlog](../plans/README.md#待辦).
