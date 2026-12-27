# Item storage box

A wartime pressed-steel trunk in worn olive paint: old steel latches, hinges and corner plates, canvas webbing, wood skids and handle grips, and a blank data plate. It matches the camp chair, so it reads as salvaged field gear in the cabin.

- Built by [build.py](../../../art_source/item_box/build.py). Rebuild steps are in the [source README](../../../art_source/item_box/README.md).
- Origin at the centre, +Y up, latches toward -Z. The mesh stays inside the 1.0 x 0.6 x 0.7 m collider and the skids reach Y = -0.3 m.
- One mesh with one 1024 px baked material, embedded in the GLB.
- `rv/visuals/item_box.tscn` owns the model instance. The equipment scene keeps mass, collision, mounting and storage.
