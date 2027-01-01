# Abandoned Megashelter Exterior: Outdoor Shell Construction Guide

This guide describes the implemented procedural exterior shell of the Abandoned Megashelter (resource ID `modular_megashelter`; `MegashelterProfile.CONTENT_VERSION`). The gate's small door opens onto [real floors](../systems/poi.md#real-floors) inside the shell, and `Entrance` is the steel door to the underground. At the opening station `Entrance` leads from the sealed shell into a separate `megashelter` ground-floor interior, as described in the [interior guide](megashelter-interiors.md). The shell itself spawns no supplies or enemies.

## Silhouette families

Every station belongs to one of five families in `MegashelterFamilies.NAMES`. A player should tell them apart through fog, and from the forecourt by the lowest 25 m alone. The family decides what makes the building recognisable. The seed decides everything else.

| Family | Always | Rolled |
|---|---|---|
| `stepped` | A low entrance block with a taller tower behind it and blocks of other heights around them | [Growth rules](#growth-rules) |
| `silo` | At least three round stave silos on both sides of a square entrance block or in a battery on one side of it, with a taller elevator tower. The front silos stand a little before the facade, so a burst one is seen from the yard | Place of the door, number and radius of the silos, equal or stepped heights, conveyor gallery, tower side |
| `flak` | A squat body under an overhanging deck with four eight-sided gun nests | Square, eight or twelve facets, storeys above the deck |
| `topheavy` | A stem under a much wider block, which reaches `OVERHANG` metres over the yard in front and has a loading bay with a hatch above the entrance | Bracketed block, inverted steps, or a block slid to one side on leaning legs; a stair house under the mast |
| `twin` | Two slabs with the entrance between them and open air under at least one bridge | Slab width, depth and heights, one to three bridges, a stair house under the mast, battered fins |

- **Seed carries family.** `MegashelterPlan.family_of(seed)` is the seed modulo five, so every caller with the seed builds the same shell. `seed_for` moves a seed to a given family, and `generate(seed, profile, family)` overrides it. F5 in the viewer therefore steps through the families.
- **Neighbours differ.** `RelayDirectory.silhouette` deals the families over the relay groups, so none of a station's eight neighbouring groups repeats its family. The world seed shuffles the order. A staged scene can pick a station's building seed, and with it the family and the ruin, by overriding `WorldProfile.relay_seed`, as the [dispatch demo](../../tests/playgrounds/support/dispatch_demo_profile.gd) does.
- **Annexes.** Low wings grow from a random side or back of the four new bodies, or from an earlier annex. They keep behind the entrance wall and well below the body, so they change the footprint without hiding the family. Under a top-heavy block they stay at the back.
- **Fixed for the player.** The entrance, canopy, forecourt, roof tower and station code are shared by all families. The turning court stays clear. The code sits above the door, or on the face of the overhanging block, where no beam covers it (`plan.code_point`).
- **Parts.** Boxes stand on the 4 m grid and take the same cassettes, structure types, repairs and rust as the stepped family. Facets of 12 or 16 m take whole cassettes too. The kit adds `drum`, `polygon` and `collar`. [MegashelterHeavyParts](../../world/megashelter/megashelter_heavy_parts.gd) builds the large cast members (`nest`, `soffit`, `haunch`, `fin`, `strut`) with coffers, joints, steel plates and broken edges, and the hoppers, service doors and risers that stand at the silos' feet. Each part fills exactly the box it collides with. A piece's `ledge` starts water runs at its own joint. Shade hardly shows on this surface, so draw detail with relief, steel or a recess shade under 0.2.

## Ruins

A station that [starts the run abandoned](../systems/dispatch.md) is a ruin, and no other station is. `RelayGrounds` passes the state to `MegashelterPlan.generate(seed, profile, family, ruined)`; repair never rebuilds the shell.

- **[MegashelterRuin](../../world/megashelter/megashelter_ruin.gd) decides.** It adds one or two bites (rough ellipsoids, `plan.ruin.bites`) and the debris. `HEAVY` is the share that loses a large part; the others lose a corner. Each family breaks where it is recognised: a burst drum, a sheared gun nest, a corner of the overhanging block, a bridge and the top of a tower. Stepped blocks lose a front corner of the entrance block, low enough to see into from the yard. Silos burst in the front drum beside the entrance block, and the overhanging block breaks on its lowest storeys, for the same reason.
- **What stays.** `_guarded` lists the mast, the station code and the portal, and `LOWEST` keeps the walls near the ground whole. A bite shrinks until it clears them, or moves to another place. Masses, code, door and mast are those of the whole building.
- **Heaps.** Each heap is a stack of upright boxes in `turned_boxes` and `footprint`, so the RV, people, navigation and plants all keep off it. It stays clear of the court and the way in. Debris on lower roofs is visual only. Colliders above the ground keep the shape of the whole building.
- **Drawing.** Modules a bite reaches move to three extra batches with [the ruined surface](../../world/megashelter/megashelter_ruined_surface.gdshader), which discards what is missing; swallowed modules are dropped. [MegashelterBreaks](../../world/megashelter/megashelter_breaks.gd) builds the raw sections, floors, columns, bars, empty drums and rubble as one mesh on the worker. The outline is computed twice, in `MegashelterRuin.fracture` and in `megashelter_bite.gdshaderinc`: change both.

## Geometric Specifications

These sizes are the stepped family's. The others may reach the definition's `building_bounds`.


- Plan height map uses a 4 m grid, visual building height 4.5 m. Exterior walls are assembled in 13.5 m large blocks, equipment band height 1.4 m and actually recessed.
- Core components include wall, rib_wall, corner, pier, beam, vent, entrance, roof, along with roof_plant, drain, service_spine, and buttress. Precise structure uses native geometry, roof reuses existing air conditioning and filtration equipment GLB.
- Generation Range Width: 48, 56, or 64 m. Depth: 40 or 48 m. Height of the tower: 54, 58.5 or 67.5 m, with the stair house on top. Actual volume does not need to fill the range. Existing massing random domain retains these dimension choices.
- No windows or window frames are created. Use wall panels and closed facades. The entrance is 12 × 9 × 3 m. Double blast doors fill an opening about 6 × 6 m and stay closed: three thick plates a leaf, with locking beams across the seam. A pedestrian door (1.5 × 2.7 m) stands shut in its own cast bay to the left, the side that [growth over a dead station](../systems/world.md#relay-surroundings) leaves open and the door lamp lights. Its unlit back is sealed, and the reception inside has its doors on the same sides (`LARGE_DOOR_X`, `PEDESTRIAN_DOOR_X`). Everything between the piers stays behind the collider that closes the portal; both doors share the one `Entrance` interaction.

## Growth Rules

These rules grow the stepped family in `MegashelterPlan._grow`. A low block of 7–8 by 4 cells carries the entrance, and a taller tower stands right behind it. The door lies `ENTRY_EDGE` from one side of the low block, which leaves the other front corner free to break. Further blocks join what stands, stay two cells behind the front and are never lower than the entrance block. A stair house of `HOUSE` metres stands on the tower's roof and carries the mast. Every block but the house is grounded. [StationLayout](../../world/megashelter/station_layout.gd) cuts its rooms from these shapes, so a change here needs `test_relay_floors`. Structure and color use independent random domains.

## Appearance and Assembly

Structure (five types) and entrance style (three types) are selected independently of each other. Each height wing is assembled with facade according to actual exposed silhouette, and segmented by 13.5 m height band. Boundaries obscured by inner courtyard or adjacent wings do not repeat exterior walls. Roof equipment is configured on each wing roof. Entrance position is derived from continuous available segment on the footprint front side boundary.

Every building rolls its own paint hue from the full circle, but only as a faint cast on grey: `ModularMegashelter._surface_colors` keeps the saturation low, and that is the value to change if a wall reads as coloured. The concrete stays a cold or warm grey, and rust is brown. Walls read as heavy cast concrete: bays taller than 9 m are two stacked panels with an open joint, and each panel has a wide chamfer.

`exterior_shell` in [the surface shader](../../world/megashelter/megashelter_surface.gdshaderinc) adds what only the outside has: shutter lines, tie holes, water and rust running down from the panel tops, and peeling kept to panel edges and wall feet. Panels pass their half size to it through vertex colour (`panel` pieces in `MegashelterKit`). The rooms share the shader without this switch.

Thick columns, service recesses, chamfers, door frames, tracks, reinforcing ribs, hinges, louvers, parapets, and peeling patches are presented with geometry, wear is supplemented by low-resolution shading. Tall concrete columns rise above the roof, and deep horizontal equipment bands separate the large closed wall blocks. Flat walls with stains or fog cannot stand in for that depth. Keep simple silhouette, no yellow exterior walls or warning paint. All configurations can be reproduced by seed.

## Site, Collision, and Navigation

Entrance and ground service group includes eaves, service cabinet, double pipe valve set, deep slat louvers, and exposed rebar fragments. Up to ten sets, using independent seed domain. Exhaust fans are disabled, no generation or loading of their GLB, original assets are retained. Prioritize placing grounded wall panels near entrance, avoiding door frames, columns, and other equipment, leaving approach space in front. Various sized cross-section fragments are concentrated at damaged wall footings.

Wall cover configuration continues to use the four improved previous wall tile 0–7 variant selection, 4–6 for repair positions, 3/7 retain original peeling damage and exposed rebar. Repair positions independently select six new models: overlapping patch, corrugated patch, cross-seam reinforcement, hinge maintenance cover, wiring tube set, and missing cover frame. Reinforcement strips retain end fixed plates, bolts, and reinforcing ribs, damage still uses original peeling shape. `repair_variant` and wall tile `variant` are saved separately. Height continues to use original 32%/68% positions and slightly offset, retaining model size and angle variations. According to actual parts, avoid columns, equipment, and other obstacles, retain small old cover if space is insufficient.

No use of per building ten set upper limit or high floor sparse sampling. Wall tiles occupied by ground equipment still remove covers, but retain damage variants. Wall foot damage restores original irregular concrete peeling surface and rebar grid, ground fragments maintain improved version.

Rust level of wall cover and ground service iron parts is independently selected based on building seed and component ID, from light rust to heavy rust, same group parts share rust history. Shader adjusts corrosion coverage rate, retaining continuous rust spots, rain stains, and dirt. Reload remains unchanged, no configuration RNG consumption. The entrance doors carry a fixed light corrosion (`DOOR_CORROSION`) so their plates stay readable. Other structural steel and the roof keep the seeded finish.

Ground attachments avoid physical structures and service groups, only allowing wall-mounted parts to enter the belonging wall's collision skin. Entrance pavement includes threshold, horizontal drainage groove, expansion joint, and damaged edge, visual top surface not exceeding 4 cm above ground, no added walking obstacles. Native decoration and pavement share three material batches, roof configuration remains unchanged.

Planning data includes version, seed, family, growth_steps (annexes in the four new families), width, depth, height, structure, style, rhythm, ruin, volumes, modules, collision_boxes, turned_boxes, building_bounds, site_bounds, access_point and code_point. `footprint` and `rounds` are what plants keep clear of, `overhead` is what trees must stay under, and `floor_area` sizes the interior. `module_bounds()` The bounding boxes are calculated using actual kit parts and roof assets; `solid` the same bounding boxes from the attachment are added to the collision plan. The rendering end, official POI placement, and neighboring area navigation consume the same planning.

Colliders are boxes only, because navigation reads boxes. `turned_boxes` are upright boxes rotated about Y: several of them through one centre fill a silo or a polygonal body. A leaning leg collides in steps.

Collision coverage covers the building shell and should not block the outer approach space. Collision boxes and navigation exclusion areas must be verified against the final module dimensions. Closed facades and doors retain physical collision, with an additional PoiEntrance interaction collision and safety ReturnPoint in front of the door. These are connected by the instance manager and are not included in the shell's physical volume plan. This POI uses the OFF_ROAD placement category and INSTANCE_ENTRANCE type, with interior_profile as megashelter.

## Generation rules

Megashelters appear only as [relay stations](../systems/world.md#where-sites-appear), one per relay group. The paving beyond the threshold, the door lamp and the plants around the shell belong to the [relay surroundings](../systems/world.md#relay-surroundings), not to the exterior plan. Official generation and neighboring area navigation share the same site planning. `ModularMegashelter.configure_exterior(plan, include_visuals)` Assemble the scene based on the planning. The navigation end disables visual nodes but uses the same volume, collision, and bounds.

Dimension selection continues to use the original v1 massing RNG domain. Footprint, wing heights, structure, and roof configuration continue to use the v5 RNG domain. Families, annexes and ground attachments use domains of the current content version. Older saves are rejected by `generation_version`.

## Frame-by-frame construction and test entrance

Pure observation scene: [megashelter_viewer.tscn](../../tests/playgrounds/megashelter_viewer.tscn). Open in Godot and press F6 to run the current scene, default with no fog, fixed sunlight, and no player or world streaming. Right-click and drag to rotate, middle-click to pan, and scroll to zoom; 1 whole building, 2 entrance, 3 roof, F5 next seed, F6 change to a random seed and regrow, F7 show it as a ruin. The root node Inspector can set the initial `seed_value`. You can also execute `uv run scripts/agent/launch-godot.py --  res://tests/playgrounds/megashelter_viewer.tscn`.



Visual models are merged with material batches, native ground attachments and fragments also enter shared batching, and generation equipment reuses GLB. Blocks in motion use approximately 4 ms cooperative frame budget. Single mesh/collision creation still cannot be interrupted, so this budget is not a hard frame time limit.
