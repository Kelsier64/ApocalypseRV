# Mile End Country Stop

The enamel sign, mechanical watch face, and oil pump of the country stop are all original to this project. Godot assembles the store shell, canopy, and furniture in meters, facing +Z. The oil pump origin is at the center of the base, with a total height of about 2 m, installed on a pump island 0.18 m high.

If reconstruction is needed, run `art_source/mile_end/make_artwork.py` with Python installed with Pillow in the project root directory, then run `blender --background --factory-startup --python art_source/mile_end/build_dispenser.py` with Blender 5.2. The former uses Arial Bold and Consolas Bold from Windows to draw the draft, while the latter exports a GLB with the embedded mechanical watch face. [Godot scene](../../world/roadside_pois/mile_end/station.tscn) handles collision, pathways, and supply points.

[Playground scene](../../tests/playgrounds/mile_end_playground.tscn) defaults to using world seed 25, starting from next to RV. Use `-- --seed=3` to view the setup of the landing area, or use `-- --capture` to capture the entrance, front yard, inside the store, and close-up of the oil pump.
