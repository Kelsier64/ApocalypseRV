---
name: apocalypse-rv-3d-scenes
description: Build, integrate, or review ApocalypseRV Godot 3D scenes, buildings, POIs, RV parts, equipment, props, characters, monsters, meshes, and materials. Use for Blender modeling and renders, monster or player models, graybox replacements, choosing a modeling approach, or text on models.
---

# ApocalypseRV 3D Scenes

Use the [game reference gallery](../../../docs/reference/gallery/README.md) for the current art style, scale, and lighting.

Review changes in the scene where the player meets them and run the covering checks. Keep small changes to focused checks.

Skip small details that cost a lot of work for little visible gain at play distance, such as tiny fasteners, hidden faces, or minor shading flaws. Spend the effort on silhouette, scale, materials, and anything the player touches. Mention a skipped detail in one line when the user would notice it.

## Choose the geometry

- Use [BuildingKit](../../../world/building_kit/building_kit.gd) for walls, doors, windows, floors, roofs, columns, and stairs. Follow the [building kit guide](../../../docs/guides/building-kit.md) for dimensions, collision, and assembly.
- Build simple ramps and shells directly in Godot. Use precise native geometry for openings, mating parts, moving joints, interaction, and collision. Use [image to 3D](../apocalypse-rv-image-to-3d/SKILL.md) for static props with clear silhouettes and room for approximate shapes.
- When a complex model is missing, do not make it on the spot. Add it to the [model queue](../../../docs/guides/image-to-3d-workflow.md#model-requests), use a simple stand-in with final collision and interaction, and tell the user. Build it now only when the user asks for that model.
- Split large buildings into replaceable components such as facade sections, entrances, roof equipment, and interior fittings. Assemble them in Godot. Record each component's target node, local placement and orientation, adjoining dimensions, and openings. Reuse one asset for repeated instances.
- When replacing a graybox, swap the visual and fit it to the existing wrapper, node names, collision, and interaction. Verify axes, origin, scale, placement, and lighting in the scene. Refresh the [inventory icon](../../../docs/systems/items.md#adding-items) when an item’s appearance changes enough for its old icon to be misleading.

## New buildings and major visual redesigns

1. Prepare a reference and a style sheet covering finishes, tints, detail density, and damage. Use the supplied reference or follow the [reference-image workflow](../../../docs/guides/image-to-3d-workflow.md#reference-images). List where the reference views disagree with each other or with the wrapper's dimensions and openings, and settle those points with the user before modeling. Confirm the direction with the user before modeling, reusing any approval already given.
2. Block out massing, openings, floors, and circulation with the kit. Run `validate()` and send the user captures of the massing and routes. Hand over a playable blockout with the [playground skill](../apocalypse-rv-playgrounds/SKILL.md) only when a route has to be walked to judge it. Get the user's approval on massing and routes before detailing.
3. Add detail in the project's cool, low-saturation palette. Derive specific tints with `BuildingKitMaterials.register()` and keep the shared finishes. Start with the kit's standard dimensions. Review fixed views against the reference and send the user the final captures.

<!-- claude-only: approval -->
Use an `AskUserQuestion` card for each approval gate.
<!-- /claude-only -->

## Characters and monsters

Read the [character guide](../../../docs/guides/character-modeling.md) before designing, modeling or restyling the player or a monster. It holds the look standard, the steps with the user's three approvals (design, the blockout in the game, then the motion), and the review commands for images and for a video from the player's view and the side. When the shape or idea is wrong, go back to the reference or the blockout. Do not add surface detail to fix it.

## Inspect the integrated result

```console
uv run scripts/agent/review-scene.py --scene res://world/building_kit/samples/service_block.tscn --eye '0,1.6,9:0,1.8,0' --clay
```

[The review script](../../../scripts/agent/review-scene.py) opens a renderer window and saves PNGs and `review.json` under `.godot/scene-review/<name>/`. Repeat `--eye` for multiple views. For replacements, capture before and after with the same `--eye` values and distinct `--out` directories. Use `--call 'configure,42,true'` for site-configured POIs such as Orbit and Mile End.

For a direct review of a scene rooted at a loose `RigidBody3D`, freeze it before the first physics frame. The preview floor is visual only, so a loose body can fall out of frame and produce false collision markers.

```console
uv run scripts/agent/review-scene.py --scene res://props/engine_repair_kit.tscn --call 'set_freeze_enabled,true' --eye '0.36,0.29,0.55:0,0,0' --clay
```

Inspect bounds, triangles, materials, and the collision probe. Red marks indicate visible geometry with no nearby collision. Blue marks indicate collision with no nearby visuals. Resolve clusters the player or a climbing monster can reach or explain why they are intended. The probe has a 0.25 m match tolerance and a grid spacing of at least 0.25 m. For small props, compare mesh bounds with the collider and inspect the actual support and grip surfaces in Godot. Record out-of-scope scene bugs in `ISSUES.md`.

For Blender assets, use the [Blender review](#blender) below. For image-to-3D candidates, use its [review sheet](../../../docs/guides/image-to-3d-workflow.md#4-review-each-sheet). Inspect the integrated asset from the gameplay camera in Godot. Check fit, contact, clipping, materials, and legibility at play distance. Use live interaction when a fixed capture cannot answer the question.

<!-- claude-only: inspect-png -->
Open the relevant PNGs with `Read`.
<!-- /claude-only -->

## Textures and text

Import 3D textures added outside the editor with `uv run scripts/agent/launch-godot.py -- --headless --import`. Verify `mipmaps/generate=true` in the generated `.import` file and reimport after correcting it.

Keep English hints, controls, item names, and status in screen-space UI. The edit hook blocks `Label3D` and `TextMesh` in game code. Use authored surface textures, decals, or instrument artwork that match the lighting, wear, and scale for essential in-fiction text. Apply the same rule to reference images and final assets.

## Blender

Use the background Blender CLI and `bpy` for all modeling, rigging, animation, inspection, baking, and export. Agents do every model operation; the user only makes key design choices and reviews results, so never ask them to open Blender. Read the [authoring guide](../../../docs/guides/blender-authoring.md) first. Use the session context executable when `blender` is off PATH. Keep rebuildable scripts in `art_source/<asset>/` and record their order in the asset README.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/<asset>/build.py
blender --background --factory-startup --python-exit-code 1 --python scripts/blender/asset_audit.py -- --glb <asset.glb> --render-dir .godot/art-work/<asset>/<run> --strict
```

1. Establish dimensions, contact points, and the target silhouette from the reference and Godot wrapper. Audit each structural change. For a new model, render the blockout before detailing. Render the exported GLB again after changes. Pass the actual ground, size, and triangle budget when known.
2. Open `sheet.png` and read `audit.json`. Compare all six angles against the reference, pairing material and clay views. Check silhouette, joins, gaps, surface shading, and texture scale. Open individual PNGs or render close-ups for ambiguous details.
3. Fix defects that show at play distance at their source and rerender into a fresh directory. Compare the same views and verify the result in Godot. For moving parts check key poses and transitions. Share representative views and report unresolved defects. A clean audit alone cannot establish visual quality.

Blender MCP is disabled for Claude and Codex. Work from saved files in a separate process. If an edit exists only in an unsaved session, ask for a saved copy. Adapt legacy live scripts to use explicit scene names and paths on a copy.
