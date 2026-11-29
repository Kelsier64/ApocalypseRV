# Saves

Single Checkpoint: F6 Save, F9 Load. Save development is frozen to the project's later stages, existing content remains available, but is not expanded for new features.

## Features

| Function | Scope | Source |
|---|---|---|
| Checkpoint | Main world's F6/F9, one file, no multiple slots | [Checkpoint](../../rv/checkpoint.gd) (autoload) |
| Saving and Backup | First write a temporary file and read it back to compare, then replace the official file. The previous valid file is kept as a backup | [CheckpointFiles](../../core/checkpoint_files.gd) |
| Vehicle Snapshot | Body, Engine, Fuel, Materials, Items on Board, Shell Slots, Wheels | [VehicleSnapshot](../../rv/vehicle_snapshot.gd), [RVStructureSlots](../../rv/structure_slots.gd) |
| Items and Monsters in the World | Save and restore one by one, including the support relationships between items | [WorldActorSnapshot](../../core/world_actor_snapshot.gd), [ItemState](../../core/item_state.gd) |
| Data Validation | Run the same set of checks before saving and after loading | `Checkpoint.validation_error`, [CheckpointSchema](../../core/checkpoint_schema.gd) |
| Scene Whitelist | Save can only generate registered Item, Monster, and vehicle scenes | [SaveSceneCatalog](../../core/save_scene_catalog.gd) |
| Tutorial Stage Restart | Setting menu's 'Restart this stage' and tutorial steps restoration, sharing the checkpoint's snapshot | [orientation_recovery.gd](../../world/tutorial_shelter/orientation_recovery.gd), [settings_menu.gd](../../player/settings_menu.gd) |

The main checkpoint test is [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd). It covers save failures, rejected data, and saving and loading survival state, crouching, bunker and Megashelter state, and the tutorial. See the respective system files for other coverage.

## Rules and values

### When saving and loading are available

F6 and F9 only respond in the main world (`world/main_world.tscn`) and tutorial playground (`tests/playgrounds/orientation_playground.tscn`), and do not respond when the setting menu is open. Load always loads the main world.

Saving is blocked by the following situations, with the reason displayed on the left side of the screen:

- Player is inside a POI or in transit.
- Player is not in general operation state: sitting on a seat, operating interface, lying in bed resting, or already dead.
- Terrain is still generating, or loaded chunks have not yet published navigation.
- Player is being grabbed by a monster, or a monster is grabbing or executing the player.
- Cheating flight is enabled.
- Player is placing an item or device preview.
- Shell construction is in progress, or engine compartment cover or rear ramp is still moving.
- Outbound gate or maintenance area gate is still moving.

Load requires the player to be outdoors and in general operation state.

### What is saved

The saved fields are based on `Checkpoint.capture_world` and `VehicleSnapshot.capture`, roughly including:

- **Player**: Position, Backpack and Selected Slot, Health, Stamina, Crouch, Body Part Status, Hunger and SAN.
- **Vehicle**: Position and Speed, Engine and Gear, Handbrake, Fuel, Materials and Items on Board, Headlights and Comfort Settings, Charging Status, Type, Durability, and Door Angle of Each Shell Slot, Four Wheels, and Equipment Fixed on the Vehicle.
- **World**: Seed and Generation Settings, Generated Sections, Items and Monsters in the World, Items in Unloaded Sections, Fallen Trees, Outdoor Sites, Status of POI Indoor, Route Pressure, Time and Weather.
- **Opening**: Outbound Stage, Gates and Tutorial Progress.

Empty Shell Slots and Empty Engine Slots remain empty after loading, and no equipment is issued.

### Incompatible Save

When the file version, vehicle snapshot version, or world generation version differs from the current program, the save is rejected and a restart is prompted. There is no data migration, and old path files are not searched. Version and path see `rv/checkpoint.gd`'s `VERSION`, `PATH`, `rv/vehicle_snapshot.gd`'s `VERSION`, and `WorldProfile.CURRENT_GENERATION`.

Features added after freezing are not included in saves, and their states are reset to initial values after loading.

## Implementation contracts

### Saving

- Data is first written to `PATH + ".tmp"`, read back and compared byte by byte, and only then is the official file updated.
- If the official file exists and can pass the full load validation, it is first copied to `PATH + ".bak"`; broken old files will not overwrite the backup.
- If any step fails, the temporary file is deleted, the official file remains unchanged, and `open`, `write`, `backup`, or `rename` is reported.
- The game does not automatically load `.bak`. It is only for manual recovery of the previous file.

### Loading and Validation

- `read_checkpoint` first blocks files larger than `CheckpointSchema.MAX_BYTES` and nested data exceeding `MAX_ENTRIES`, then compares versions, and finally runs `validation_error`.
- `validation_error` requires all top-level fields to be complete, checks each field's type and value range, and returns the first invalid field path. It only accepts `world_id` as `shelter`, and the world generation version equals `WorldProfile.CURRENT_GENERATION`.
- The number of shell slots in the shell snapshot must equal `RVStructureSlots.layout()`, and the support for on-board equipment must point to slots existing on this vehicle.
- All Item IDs are unique within the entire save file. Support relationships between items must be valid (`WorldActorSnapshot.graph_error`).
- `capture_world` runs the same validation on its own generated data before returning. If invalid, it does not save the file.

### Loading does not break the current world

- `load_snapshot` creates a new main world in an independent `SubViewport` and independent physics space, waits for it `wait_for_play` (timeout see `world_timeout_ms`), then restores vehicles, items, monsters, and players.
- Only replace the new world with the current scene and release the old world if all operations are successful. If validation fails, times out, or vehicle restoration fails, the old world resumes execution, and the new world is discarded.
- When restoring vehicles, restore the vehicle shell slots first, then reconnect the equipment. When restoring items, generate all items first, then reconnect the support relationships.
- When moving the restored vehicles and items into the new world, use `WorldEntities.transfer`; during the movement, equipment does not fall off, return materials, or lose support.

### Scene whitelist

`SaveSceneCatalog.resolve` only returns registered scenes that are actually of the correct type. If an unregistered scene path appears in the save file, the entire save file is rejected.

Restarting a tutorial stage uses the same path. `orientation_recovery.gd` calls `Checkpoint.capture_world` to capture the stage-entry snapshot in memory, then passes it to `Checkpoint.load_snapshot` on restart. A single unregistered scene in the world also causes tutorial restart to fail.

The tutorial snapshot has one relaxation not present in manual saves: it can also take a snapshot when the player is reading the tutorial terminal or tablet. Other blocking conditions remain unchanged.

### Freeze policy

Frozen starting from 2026-11-15. Restart conditions are recorded in [Plan Overview's To-Do ](../plans/README.md#待辦); the system does not restart until the conditions are met.

- The existing F6/F9 save contents and test remain available.
- New features are not integrated into saves, do not add necessary fields, and do not upgrade versions.
- The only exception: each new Item or Monster scene must be registered to `SaveSceneCatalog`; the reason is explained in the previous section.
- When changing the save file format, change it directly without leaving compatibility branches. Old files are directly discarded.
