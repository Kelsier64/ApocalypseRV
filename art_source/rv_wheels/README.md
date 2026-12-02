# WAYFARER wheels

Run from the repository root with Blender 5.2.

```powershell
& 'C:/Program Files/Blender Foundation/Blender 5.2/blender.exe' --background --factory-startup --python-exit-code 1 --python art_source/rv_wheels/build.py
```

[The Blender script](build.py) builds and audits both [game meshes](../../assets/models/rv_wheels). The wheel uses an X axle, a 0.5 m radius and a 0.4 m section width before gameplay scaling. The stamped disc, lug seats and valve face −X. The chassis turns the positive-X wheels around at installation. The loose item grips the rolled bead flange.

The separate wheel housing mounts to the chassis, with the outboard flange facing +X in its authored orientation. Its ends meet the two skirt panels 1.8 m apart. The dark inner return covers the tire shoulder.
