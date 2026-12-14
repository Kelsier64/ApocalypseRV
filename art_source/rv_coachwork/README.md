# WAYFARER exterior fittings

The [front wall](../../equipment/rv_wall_front.tscn) carries the four sealed-beam lamps, folded grille, windshield seals and parked wipers. The [side wall](../../equipment/rv_side_panel.tscn) uses the same seal section around its two panes. The lower inspection covers mount directly to the [chassis skirts](../../rv/chassis.tscn) with clearance for the wheels and boarding ladder.

![WAYFARER exterior before and after, captured in the Godot design workshop](preview.jpg)

![Installed engine and chassis underside in Godot](service_bay.jpg)

## Rebuild

From the repository root, run Blender 5.2 and then import the assets in Godot.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --python-exit-code 1 --python art_source/rv_coachwork/build.py
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --python-exit-code 1 --python art_source/rv_coachwork/underframe.py
godot --headless --path . --import
```

[The exterior script](build.py) builds and audits four meshes in metres. Godot +Z faces out from each mounting surface. The 3.48 m grille face fits below the front stripe. Each wiper bridges the 105 mm step from the sill to the glass. The window seal has an open centre and a rear lip against the pane. Its flange overlaps the painted uprights. Each 1.35 m skirt cover includes a recessed latch, pressed ribs and hinge barrels. The GLB import settings bind the cover paint and grille backing to the existing textured vehicle finishes.

[The underframe script](underframe.py) builds the two channel rails, their crossmembers, spring hangers, leaf packs, rear differential and propeller shaft, the fixed service well, and the ventilated hatch. The forward crossmember sits behind the well. The two rails in the well line up with the four feet of the [standard engine](../standard_engine/README.md). The hatch mesh uses the production hinge origin and leaves each vent slot open.
