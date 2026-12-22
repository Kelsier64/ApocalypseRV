# Dispatch network devices

Sources for the supervisor's wartime hardware. Every device uses the finishes in `kit.py`: dark worn steel shared with the [cab dispatch speaker](../../equipment/dispatch_speaker.tscn), black rubber, bakelite controls, an amber lamp and blank plates. Apart from the sealed door's `NO ENTRY` plate, models and textures carry no readable text.

Run from the repository root with Blender 5.2:

```console
uv run art_source/dispatch_network/steel.py
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/dispatch_screen.py
blender --background --factory-startup .godot/art-work/dispatch_network/dispatch_screen.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 0.60 0.312 0.51 --ground -0.26 --budget 14000 --render-dir .godot/art-work/dispatch_network/review --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/supervisor_terminal.py
blender --background --factory-startup .godot/art-work/dispatch_network/supervisor_terminal.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 1.25 0.44 1.86 --ground -0.91 --budget 16000 --render-dir .godot/art-work/dispatch_network/review_terminal --strict
```

The delivery port, tube kit, sealed door, machine wall, room fittings, beacon box, antenna tower and strike rocket follow the same pattern:

```console
uv run art_source/dispatch_network/no_entry.py
uv run art_source/dispatch_network/station_code.py
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/delivery_port.py
blender --background --factory-startup .godot/art-work/dispatch_network/delivery_port.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 0.86 0.98 2.03 --budget 16000 --render-dir .godot/art-work/dispatch_network/review_port --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/pneumatic_tube.py
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/sealed_door.py
blender --background --factory-startup .godot/art-work/dispatch_network/sealed_door.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 1.40 0.18 2.56 --budget 16000 --render-dir .godot/art-work/dispatch_network/review_door --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/supervisor_mainframe.py
blender --background --factory-startup .godot/art-work/dispatch_network/supervisor_mainframe.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 4.41 2.71 3.63 --budget 60000 --render-dir .godot/art-work/dispatch_network/review_wall --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/dispatch_fittings.py
blender --background --factory-startup .godot/art-work/dispatch_network/dispatch_fittings.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 2.56 0.526 0.89 --ground -0.047 --budget 8000 --render-dir .godot/art-work/dispatch_network/review_fittings --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/beacon_box.py
blender --background --factory-startup .godot/art-work/dispatch_network/beacon_box.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 0.33 0.20 2.34 --ground -0.44 --budget 16000 --render-dir .godot/art-work/dispatch_network/review_beacon --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/antenna_tower.py
blender --background --factory-startup .godot/art-work/dispatch_network/antenna_tower.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 7.95 7.95 31.98 --size-tolerance 0.2 --budget 22000 --render-dir .godot/art-work/dispatch_network/review_tower --strict
blender --background --factory-startup --python-exit-code 1 --python art_source/dispatch_network/warhead.py
blender --background --factory-startup .godot/art-work/dispatch_network/warhead.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 0.72 0.72 2.40 --size-tolerance 0.1 --budget 9000 --render-dir .godot/art-work/dispatch_network/review_warhead --strict
blender --background --factory-startup .godot/art-work/dispatch_network/strike_debris.blend --python-exit-code 1 --python scripts/blender/asset_audit.py -- --size 3.6 2.7 0.35 --size-tolerance 0.4 --budget 1500 --render-dir .godot/art-work/dispatch_network/review_debris --strict
```

The tube kit has no strict audit: its loose pieces share one origin, so the ground and contact checks do not apply. Review it in the playground.

- `no_entry.py` engraves the door's plate, colour and normal map. It is the only readable text on the models.
- `station_code.py` paints the stencil alphabet for the station codes on the outer walls.
- `steel.py` grows the seamless [steel sheet](../../assets/materials/dispatch_network/steel.jpg) from the speaker's housing texture. Run it only to change the sheet.
- `kit.py` holds the shapes, finishes, export and the parts every device repeats: visor, glass, lamp, key, fuses, louvres and plate. The `.blend` it writes is a review file. The GLB leaves out the steel image, and its import settings map `Network steel` to the shared [steel.tres](../../assets/materials/dispatch_network/steel.tres), `Entry plate` to `no_entry.tres`, `Tube glass` to `tube_glass.tres`, `Old asphalt` to `old_asphalt.tres` and `Subsoil` to `subsoil.tres`. Copy that `_subresources` entry to the `.import` file of each new device.
- Blender's -Y becomes Godot's +Z, the side the player reads.

Node names, sizes and mounting are in the [dispatch system file](../../docs/systems/dispatch.md#device-models).
