# NORTHLINE Gas Station Model

## Dual-Wing Canopy and Building Artwork

The dual-wing canopy, forked steel columns, and canopy lights share a custom mesh. The model is placed with the ground between two rows of fuel pumps as the origin, at Z=7 in the building's local coordinates. It extends 10.4 meters outward on both sides, with column centers at X=±6 meters. Static collision is saved in [Gas Station Scene](../../../world/poi_kit/buildings/gas_station.tscn).

Rebuilt [Canopy Model](../../../scripts/build_northline_canopy.py) in Blender's background mode, then imported into Godot.

```console
blender --background --factory-startup --python-exit-code 1 --python scripts/build_northline_canopy.py
```

The `northline_*.jpg` in the same directory are the assets created for this project: fuel price sign, storefront sign, interior highway poster, repair tool board, chessboard tiles, and front yard concrete drawings. The front yard drawing corresponds to the positions of the two rows of fuel islands, including drain cover, oil stains, expansion joints, and worn yellow lines.

## Fuel Pump

`fuel_pump.glb` is a low-poly external model self-made for this project, used to verify the 'GLB → Godot Appearance → Preserve Game Collision' workflow. **Not a downloaded or purchased third-party asset, and has not been verified for specific asset stores.** No external textures, fonts, or third-party model dependencies. Uses six embedded PBR materials, 1400 triangles.

The source can be rebuilt from [build_fuel_pump_glb.py](../../../scripts/build_fuel_pump_glb.py), using only Python standard libraries. Outputs a glTF 2.0 binary model, which can be imported into Godot or Blender. This round actually verified Godot import, and no operations were performed in Blender.

```console
uv run scripts/build_fuel_pump_glb.py
uv run scripts/agent/launch-godot.py -- --headless --editor --import --quit
```

## Model Specifications

- Meters, Y upward, facing +Z, origin at the center of the base on the ground.
- Height 2.255 m, base 1.35 × 1.10 m, oil pipe protrudes toward +X side. Overall X range approximately -0.675 to 0.842 m.
- Model / Godot outer root node scale is `(1,1,1)`, no need for rotation or scaling adjustments after import.
- All meshes and materials are included in the GLB. Does not include collision, scripts, items, or interaction nodes.
- The GLB does not use Godot's `-col` etc. Automatic collision naming. `.glb.import` is saved together with import settings.

## Game Outer Layer and Replacement Steps

[fuel_pump.tscn](../../../world/poi_kit/furniture/fuel_pump.tscn) is a stable game scene:

```text
FuelPump
├── Visuals
│   └── Model      Imported fuel_pump.glb
└── Collision
    ├── Base
    ├── Pedestal
    └── Head
```

1. Place the new GLB in the asset directory, record the source, license, author, and modifications. Save the original assets separately, do not directly modify Godot import cache.
2. Align dimensions, origin, and orientation in external modeling tools to this specification. Replace the scene reference of `Visuals/Model`.
3. Keep Collision, outer scene path, and game nodes for items / interactions. The Readout / Notice text nodes on the model have been removed, and cannot be added back with prompt text. If the model shape or size changes, redesign and verify collision, cannot just assume the old collision still fits.
4. View up close in the Gas Station Playground F6, compare with the original graybox in F7. Check support, penetration, orientation, and materials. F8 can save the image.
5. Run `uv run scripts/test.py --test-filter test_gas_station.gd`, check import size, collision unchanged, navigation, walking, and E pickup.

The original graybox is saved in [fuel_pump_graybox.tscn](../../../world/poi_kit/furniture/fuel_pump_graybox.tscn). F7 only loads its Visuals in the Playground. Does not replace the actual fuel pump, does not add a second set of collision, does not rebuild items. Four fuel pumps share the same model, no need to modify each individually. The fuel pumps are still disabled scenery.
