# Saves

F6 saves one checkpoint and F9 loads it. The current checkpoint and tutorial restart remain supported during the save-development freeze.

## Features

| Function | Scope | Source |
|---|---|---|
| Checkpoint | Main world's F6/F9, one file, no multiple slots | [Checkpoint](../../rv/checkpoint.gd) (autoload) |
| Saving and Backup | Verify a temporary file before replacing the checkpoint and retain the previous valid file as a backup | [CheckpointFiles](../../core/checkpoint_files.gd) |
| Vehicle Snapshot | Body slots, engine, fuel, materials, onboard storage and equipment, wheels | [VehicleSnapshot](../../rv/vehicle_snapshot.gd), [RVStructureSlots](../../rv/structure_slots.gd) |
| Items and Monsters in the World | Save and restore one by one, including the support relationships between items | [WorldActorSnapshot](../../core/world_actor_snapshot.gd), [ItemState](../../core/item_state.gd) |
| Data Validation | Run the same set of checks before saving and after loading | `Checkpoint.validation_error`, [CheckpointSchema](../../core/checkpoint_schema.gd) |
| Scene Whitelist | Save can only generate registered Item, Monster, and vehicle scenes | [SaveSceneCatalog](../../core/save_scene_catalog.gd) |
| Tutorial Stage Restart | Settings menu's **Restart this stage** restores an in-memory stage-entry snapshot through the checkpoint loader | [orientation_recovery.gd](../../world/tutorial_shelter/orientation_recovery.gd), [settings_menu.gd](../../player/settings_menu.gd) |

The main checkpoint test is [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd). It covers save failures, rejected data, and saving and loading survival state, crouching, bunker and Megashelter state, and the tutorial. See the respective system files for other coverage.

## Rules and values

### When saving and loading are available

F6 and F9 respond in `world/main_world.tscn` and `tests/playgrounds/orientation_playground.tscn` with the Settings menu closed and no load in progress. Loading either scene's checkpoint restores the main world.

Saving is blocked by the following situations, with the reason displayed on the left side of the screen:

- Player is inside a POI or in transit.
- Player is not in general operation state: sitting on a seat, operating interface, lying in bed resting, or already dead.
- Terrain is still generating, or loaded chunks have not yet published navigation.
- Player is being grabbed by a monster, or a monster is grabbing or executing the player.
- Cheating flight is enabled.
- Player is placing an item or device preview.
- Structure construction is in progress, the engine service hatch is moving, or the rear ramp is moving or blocked.
- Outbound gate or maintenance area gate is still moving.

Loading requires the player to be outdoors, outside a POI transition, and in normal control.

### What is saved

The saved fields are based on `Checkpoint.capture_world` and `VehicleSnapshot.capture`, roughly including:

- **Player** includes transform, inventory and selected slot, health, stamina and exhaustion, crouch, body state, hunger, and SAN.
- **Vehicle** includes transform and linear and angular velocities, engine and gear, handbrake, fuel and capacity, materials and storage capacities, stored items, headlights and comfort settings, charging settings and state, service hatch, rear ramp, structure slots, four wheel slots, and mounted equipment.
- **World** includes seed and generation profile, active and populated chunk keys, generated giant segments, actors, dormant items, destroyed trees, outdoor sites, saved POI interiors, rear wreck layout, route pressure, clock, and weather.
- **Opening** includes the departure phase, bay gates, and tutorial progress, including the stage-entry snapshot when available.

The active window (`chunk_keys`), first-visit ledger (`generated_keys`) and dormant item dictionary use signed column and row pairs. Production validates column zero, bounded rows and unique keys. The same validation applies to nested tutorial snapshots. A loaded preview can be absent from the populated ledger and keeps its ordinary actors deferred.

Destroyed structure slots and empty engine slots stay empty after loading.

The outdoor Reverse Crawler encounter restarts after loading. Its controller owns the temporary actor, and the checkpoint skips any old world-actor record for it.

### Incompatible Save

The loader reads the current checkpoint path and rejects version mismatches. A checkpoint file version mismatch prompts a new run. Vehicle snapshot and world generation version mismatches fail data validation. The file name in `PATH` is built from `VERSION`, so checkouts of different checkpoint versions do not overwrite each other's files. See `VERSION` and `PATH` in [Checkpoint](../../rv/checkpoint.gd), `VERSION` in [VehicleSnapshot](../../rv/vehicle_snapshot.gd), and `CURRENT_GENERATION` in [WorldProfile](../../world/terrain/world_profile.gd).

## Implementation contracts

### Saving

- `CheckpointFiles.write` serializes to `PATH + ".tmp"`, reads it back, and compares the reserialized bytes before replacing the checkpoint.
- If the previous checkpoint passes `read_checkpoint`, the writer stages it as `PATH + ".bak.tmp"` and renames it to `PATH + ".bak"` before replacing the checkpoint. An invalid previous checkpoint leaves the backup alone.
- If any step fails, the temporary file is deleted, the official file remains unchanged, and `open`, `write`, `backup`, or `rename` is reported.
- The game does not automatically load `.bak`. It is only for manual recovery of the previous file.

### Loading and Validation

- `read_checkpoint` checks `CheckpointSchema.MAX_BYTES`, decodes a Variant with objects disabled, and bounds the decoded dictionary by depth and `MAX_ENTRIES`. It then checks the checkpoint version and calls `validation_error`.
- `validation_error` checks required fields, types, ranges, and subrecords and returns the first validation error path. The world ID must be `shelter`, and the snapshot and profile generation versions must agree with `WorldProfile.CURRENT_GENERATION`.
- The structure snapshot must match `RVStructureSlots.layout()`. Mounted equipment can reference its own chassis, a known structure slot on that chassis, or another mounted item on the same vehicle.
- Item owner IDs are unique within each snapshot. The tutorial stage-entry snapshot is a separate ownership domain and can reuse IDs from the live snapshot. `WorldActorSnapshot.graph_error` validates item support graphs.
- `capture_world` runs the same validation on its own generated data before returning. If invalid, it does not save the file.

### Loading does not break the current world

- `load_snapshot` creates a candidate main world in a `SubViewport` with its own physics space. It waits for `wait_for_play` up to `world_timeout_ms` and then restores vehicles, items, monsters, and the player.
- The candidate becomes the current scene only after restoration succeeds. Invalid data is rejected before staging. A preparation timeout or failed vehicle apply discards the candidate and resumes the old world.
- A successful world replacement stops the old world's one-shot sounds and echoes.
- When restoring vehicles, restore the vehicle shell slots first, then reconnect the equipment. When restoring items, generate all items first, then reconnect the support relationships.
- `WorldEntities.transfer` suppresses support-loss shutdown during reparenting. Restoration can still release an item and stop its service if its saved structure support is destroyed.

### Scene whitelist

`SaveSceneCatalog.resolve` only returns registered scenes that are actually of the correct type. If an unregistered scene path appears in the save file, the entire save file is rejected.

The catalog test checks every importable Item and Monster scene. The example driver seat in `rv/legacy/` is excluded. Gas can backups under `art_source/` are outside Godot's import scope.

`OrientationRecovery` captures a settled stage entrance in memory with `Checkpoint.capture_world` and passes that data to `Checkpoint.load_snapshot` on restart. Scene whitelist validation applies to the captured actor and inventory records.

Stage-entry capture can also run while the player owns a visible tutorial terminal, handheld terminal reader, or RV tablet during the active preparation phase. Terrain, placement, grab, and vehicle-operation checks still apply. The UI session is outside the snapshot.

### Freeze policy

Keep the current F6/F9 checkpoint and its tests working until the [save-development trigger](../plans/README.md#待辦) is met. Leave fields and version constants alone for new features during the freeze. Register every new Item or Monster in `SaveSceneCatalog` for checkpoint and tutorial-stage validation. When save-format work resumes, change the format directly and reject incompatible files.
