# Standard RV engine

The transverse inline-six has a petrol-green rocker cover, six exhaust runners facing the service hatch, a three-pulley accessory belt, a spin-on oil filter and four isolated mounting feet. The eight material meshes allow the engine wear shader to tint each finish independently.

From the repository root, rebuild with Blender 5.2.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --python-exit-code 1 --python art_source/standard_engine/build.py
```

The script audits the geometry before writing the [runtime GLB](../../assets/models/standard_engine/standard_engine.glb). The centred item origin puts the soles at −0.40 m. The [bay](../../rv/engine_bay.tscn) scales the engine to 80% and raises it 0.064 m so the soles meet the two fixed mounting rails on the tray. Blender +Y points toward the front service hatch, corresponding to Godot −Z.
