---
name: apocalypse-rv-3d-scenes
description: Build, integrate, or review ApocalypseRV Godot 3D scenes, buildings, POIs, RV parts, equipment, props, meshes, and materials.
---

# ApocalypseRV 3D Scenes

## Choose the geometry

- Use [BuildingKit](../../../world/building_kit/building_kit.gd) for building walls, doors, windows, floors, roofs, columns, and stairs. Follow the [building kit guide](../../../docs/guides/building-kit.md) for dimensions, collision, and assembly.
- Build simple ramps and shells directly in Godot. Use precise native geometry for openings, mating parts, moving joints, interaction, and collision. Use `apocalypse-rv-image-to-3d` for static props with clear silhouettes and room for approximate shapes.
- Split large buildings into replaceable components. Record each component's target node, local placement and orientation, adjoining dimensions, and openings. Reuse one asset for repeated instances.
- When replacing a graybox, fit the new visual to the existing wrapper, node names, collision, and interaction. Verify axes, origin, scale, and lighting in the scene.

## New buildings and major visual redesigns

1. Prepare a reference and a short style sheet covering finishes, tints, detail density, and damage. Use the supplied reference or the [Codex reference-image workflow](../apocalypse-rv-image-to-3d/SKILL.md#reference-image). Confirm the direction with the user before modeling, reusing any approval already given.
2. Block out massing, openings, floors, and circulation with the kit. Run `validate()` and launch a playable blockout with `apocalypse-rv-playgrounds`. Get the user's approval on massing and routes before detailing.
3. Add detail in the project's cool, low-saturation palette. Derive specific tints with `BuildingKitMaterials.register()` and keep the shared defaults. Review fixed views against the reference, then launch the final gameplay check.

## Inspect the integrated result

```powershell
./scripts/agent/review-scene.ps1 -Scene res://world/building_kit/samples/service_block.tscn -Eye '0,1.6,9:0,1.8,0' -Clay
```

The review script renders fixed views, accepts `-Eye` for interiors and doorways and `-Call 'configure,42,true'` for site-configured POIs, and saves PNGs and `review.json` under `.godot/scene-review/<name>/`. Inspect the bounds and collision probe as well as the visuals. Red probe marks indicate visible geometry without nearby collision. Blue marks indicate collision without nearby visuals. Resolve reachable mismatches in your work or explain the intended cases.

For a standalone GLB, use the textured and clay views in `apocalypse-rv-image-to-3d`. For generated worlds, use a playground capture from the gameplay camera. Open the relevant local PNGs and check fit, contact, clipping, materials, and legibility at play distance.

## Textures and text

For 3D textures added outside the editor, import once, verify `mipmaps/generate=true` in the generated `.import` file, and reimport after correcting it. Follow the [project text rules](../../../AGENTS.md#project-rules). Keep hints, controls, item names, and status in screen-space UI. Use authored surface textures, decals, or instrument artwork for essential in-fiction text. Apply the same rule to reference images and final assets.

## Blender

Use the background CLI for repeatable build, inspection, baking, and export steps. The installed Blender is at `C:/Program Files/Blender Foundation/Blender 5.2/blender.exe`. Use the Codex Blender MCP for a live file when the task needs it. Before procedural authoring, read [Blender authoring](../../../docs/guides/blender-authoring.md) for API checks and the shared mesh audit.
