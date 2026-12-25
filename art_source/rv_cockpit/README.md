# WAYFARER cockpit

[build.py](build.py) models the driver's seat, dash with pedals and side console, steering wheel, gear lever and parking lever. The [cockpit scene](../../rv/visuals/cockpit.tscn) places them under the production pivots. The instrument binnacle on top of the dash is separate and comes from [instrument_cluster.gd](../../rv/instrument_cluster.gd).

![Cockpit in the Godot design workshop](preview.jpg)

## Rebuild

From the repository root, run Blender 5.2, import the assets in Godot, then render the inventory icon.

```console
blender --background --factory-startup --python-exit-code 1 --python art_source/rv_cockpit/build.py
uv run scripts/agent/launch-godot.py -- --headless --import
uv run scripts/agent/launch-godot.py -- -s art_source/rv_cockpit/render_icon.gd
```

Add `-- --draft` to the Blender command to check the shapes without baking or exporting. Both modes save an editable file to `.godot/art-work/cockpit/cockpit.blend`.

## Fit

Dimensions in the script use DriverSeat space: metres, +X right, +Y up, nose toward −Z. The wheel and both levers are built around their own pivots.

| Contact | Kept at |
|---|---|
| Steering rim | 0.2225 m radius, where the driving pose places both palms |
| Cushion top | About y 0.76, below the `SeatedPelvis` marker |
| Pedal treads | Under the soles posed from the `PedalBrake` and `PedalThrottle` markers |
| Dash crown | Flat at y 1.03 for the tablet bracket, behind the binnacle's face |

Each asset has one baked colour and one roughness/metal texture. The bake uses the shared worn paint and adds contact shade, because the cab is lit almost only by ambient light. The scene carries no collision; [driver_seat.tscn](../../equipment/driver_seat.tscn) owns it.
