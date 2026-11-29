---
name: apocalypse-rv-3d-scenes
description: Workflow and rules for building or editing ApocalypseRV 3D content in Godot — scenes, POIs, buildings, RV parts, props, equipment — and for replacing graybox or placeholder visuals with finished assets. Use before creating, modeling, re-skinning, placing or reviewing any 3D content in .tscn/.glb files, when choosing between hand-built meshes and image-to-3D generation, or when a task touches text or labels on models.
---

# ApocalypseRV 3D Scenes

Default loop: build what the task needs → review it once in its real scene → run the checks the change affects → report briefly. Keep small changes to local checks; expand only for new changes, failures or open concerns. Add scripts, delegation, long reports or delivery packages only when the work needs them or the user asks.

## Choose how to build

| Content | Approach |
|---|---|
| Buildings: walls, openings, floors, roofs, stairs, columns | Compose with `BuildingKit` (`world/building_kit/`); see Buildings below. Never write another per-building `box()` helper |
| Ramps, shells and other simple non-building geometry | Build it directly in Godot, visuals and function together |
| Static props, decoration, crates, barrels, components, equipment with clear silhouettes where approximate detail is fine | Generate with the `comfyui-image-to-3d` skill |
| Precise structure, openings, mating parts, moving joints, collision, interaction | Native meshes. A generated mesh may only be a visual shell over them |
| Large buildings | Split into components (facade sections, entrance assemblies, roof equipment, interior fittings) |

For split buildings, keep the layout and assembly in Godot and make each component replaceable on its own. Record each component's target node, local placement, orientation, and the adjoining dimensions or openings it must fit. Repeated instances share one asset. Build simple structural parts directly rather than generating them.

## Buildings

Agents are weak at judging their own architecture from screenshots, so a building passes the user at two gates. The full workflow, conventions and palette are in [the building kit guide](../../../docs/guides/building-kit.md).

1. **Reference and style sheet first.** Get a reference image (from the user, or generated per [reference images](../comfyui-image-to-3d/SKILL.md#1-reference-image)) and write a short style sheet: finishes, tints, detail density, damage. Ask the user to confirm it with an `AskUserQuestion` card before modeling.
2. **Blockout gate.** Build only massing, openings, floors and stairs with the kit, make `validate()` return no issues, put it in a playground and hand it to the user. Do not add detail until the user approves the massing and routes.
3. **Detail**, then self-review with `scripts/agent/review-scene.ps1` against the reference, then the final playground hand-off. Your own captures are a check, not acceptance.

Stay inside the GDD palette (cold grey, low saturation). Derive a building's own tints with `BuildingKitMaterials.register()` instead of editing the shared finishes. Use the standard sizes in `building_kit.gd` (storey, wall, door, window, step) unless the design needs otherwise.

## Replace visuals without breaking gameplay

- Swap only the visual node. Keep the wrapper tree, collision, node names and gameplay behavior; never move collision to fit a new look.
- Check local axes, origin, design dimensions and placement in the target scene, not just in isolation.
- A graybox in the right place is not a finished visual. Inspect the integrated asset itself.

## Look at the result

You can read PNGs with the Read tool, so render and look rather than infer from numbers.

- **A single GLB:** `comfyui-image-to-3d`'s `review.py` renders 12 views (six angles, textured and clay).
- **Any scene (building, POI, prop wrapper):** `scripts/agent/review-scene.ps1 -Scene res://<scene>.tscn [-Eye 'x,y,z:x,y,z;...'] [-Clay]` renders four obliques, front, side, top and eye-level views to `.godot/scene-review/<name>/` with a `review.json` of bounds, triangles, surfaces and materials. It also probes visuals against collision: `review.json` `probe` lists, by node and place, visible surfaces with no collision within 0.25 m (looks solid, walks through) and collision with nothing visible (invisible walls), and `*_probe.png` marks them red and blue through walls. On work you build, fix each cluster the player or a climbing monster can reach, or say why it is intended (broken glass, foliage); unreachable roof detail may stay. Findings on existing scenes you are not changing go to the backlog in `docs/plans/README.md`, not into this task. Use `-Eye` for interiors and doorways, and `-Call 'configure,<seed>,true'` for site-configured POIs such as Orbit and Mile End. It needs a renderer, so it opens a window briefly. Scenes that need a generated world still need a playground capture.
- **In context:** render the integrated asset from the gameplay camera with a playground capture flag and read the PNGs before reporting. The `godot-playgrounds` skill has the command and pitfalls.
- Read a few fixed views carefully rather than looping on many screenshots; more looking does not fix judgement. Check numbers (bounds, `validate()`, the probe, the Blender audit) for contact, floating parts, clipping and size.
- Compare against the surrounding cab or room: clean vector art and self-lit flat panels read as UI pasted into the world.
- Use computer use only when the check needs live interaction.

## Textures added outside the editor

`godot --headless --path . --import` creates the `.import` file without mipmaps. For any texture shown in 3D, set `mipmaps/generate=true` in it and import again, or thin lines shimmer at the default render scale.

## Text on models

The full rule is hard rule 1 in [CLAUDE.md](../../../CLAUDE.md); a hook blocks `Label3D`/`TextMesh` in game code. For 3D work in practice:

- Never put hints, controls, instructions, item names or status labels on models, textures or in the world. No `Label3D`, `TextMesh`, floating, camera-facing, white/glowing or unshaded text.
- Add words only where the fiction needs them (an essential sign, a manufacturer plate, a real instrument screen), as an authored texture, decal or device screen that matches the surface's lighting, wear and scale.
- Do not add decorative wording by default, disguise hints as texture art, or let scene generators restore removed labels. Reference images and generated assets follow the same rule.

## Blender

Blender 5.2 is **not** on PATH. Call it by full path:

```powershell
$blender = 'C:\Program Files\Blender Foundation\Blender 5.2\blender.exe'
& $blender --background <file.blend> --python <script.py> -- <args>
```

Prefer headless scripts: they are reproducible and leave a rebuild order in the asset README. Use the Blender MCP (`mcp-for-blender`, safe mode, in `.mcp.json`) only to inspect or edit a scene the user has open, and ask the user to open Blender only when the CLI cannot do the job. Some older asset READMEs (for example `art_source/barrel_man/`) say their scripts must run through the MCP; that holds for those scripts only.

Before authoring in Blender, read [Blender authoring](../../../docs/guides/blender-authoring.md): build per part, retry with the traceback, read enums at run time, and run the shared audit `scripts/blender/asset_audit.py` instead of writing a new audit per asset.
