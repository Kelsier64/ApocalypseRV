# Lighthouse giant model

A 15 m thin figure whose head is a wartime air-defence searchlight in a fork, with a generator pack on its back, cable-wrapped limbs, disc feet and open five-finger hands. The hands are rigged for a later grab.

- Built from code by [build.py](../../../art_source/lighthouse_giant/build.py): `blender --background --factory-startup --python-exit-code 1 --python art_source/lighthouse_giant/build.py`. No external sources or images.
- [import_giant.gd](import_giant.gd) loops `idle`, `walk`, `chase` and `turn` and applies the building kit's surface textures; dirt and rust are vertex colours. `stomp` plays once.
- The build script's `STRIDES` and `STOMP_IMPACT` are repeated in [lighthouse_giant.gd](../../../enemies/lighthouse_giant/lighthouse_giant.gd). Change both together.
- The `yoke` and `lamp` bones are aimed by code at runtime; the `lamp` bone's Y axis is the beam.
