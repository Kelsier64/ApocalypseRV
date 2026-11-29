# Opening and Tutorial Base

A new game starts from a sealed base: the player repairs a faulty RV inside and opens the door to start the world. This document explains the tutorial base process, departure conditions, and a single-room garage for demonstration. Save rules are in [saves](saves.md), RV repair operations are in [rv](rv.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Opening Phase | Preparation, Door Opening, Departure, and Sealing stages. Time, weather, and monsters stop before departure | [StartRun](../../world/starting_shelter/start_run.gd), [ShelterGarageGate](../../world/starting_shelter/garage_gate.gd) | |
| Two-room tutorial base | Reception room gets terminal, warehouse prepares RV, drives out of the base | [OrientationController](../../world/tutorial_shelter/orientation_controller.gd), [Asset Description](../../world/tutorial_shelter/README.md) | [orientation](../../tests/playgrounds/orientation_playground.tscn) |
| Faulty Vehicle and Warehouse Guide | New game RV has a fault. The warehouse has spare supplies and an optional guide | [OrientationWorkshop](../../world/tutorial_shelter/orientation_workshop.gd), [OpeningSiteContent](../../world/tutorial_shelter/opening_site_content.gd) | |
| Tutorial Terminal | Power on, take away, read guide. Becomes a manual after leaving the base | [TrainingTerminal](../../equipment/training_terminal.gd), [training_manual.gd](../../equipment/training_manual.gd) | |
| Stage Restart and Skip | Restart Stage and Skip Tutorial in the settings menu | [OrientationRecovery](../../world/tutorial_shelter/orientation_recovery.gd), [settings_menu.gd](../../player/settings_menu.gd) | |
| Single-room garage | Old opening with a button to open the door, for Demo and cheat test worlds | [garage_button.gd](../../world/starting_shelter/garage_button.gd), [Asset Description](../../world/starting_shelter/README.md) | [starting_shelter](../../tests/playgrounds/starting_shelter_playground.tscn) |

Automatic test: [test_orientation_departure.gd](../../tests/test_orientation_departure.gd) drives through the departure process; [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd) covers tutorial state save/load and stage restart.

## Rules and values

### Which building to start with

`WorldProfile.opening_shelter` determines the starting building, default is two-room tutorial base (`orientation_shelter`). Demo and cheat test worlds use single-room garage (`starting_shelter`), see [world](world.md#world-entry).

### Opening Phase

- **Preparation** (`preparing`): Player is inside the base. Time and weather do not advance, monsters are inactive.
- **Departure** (`started`): Time, weather, and monsters start operating.
- **Sealing** (`sealed`): The door closes, and you can't go back.

Tutorial base enters the departure phase after the player and the entire RV pass through the door. Single-room garage enters the departure phase when the door is fully open. Both automatically close the door after the player and RV leave the door. If something blocks the door during closing, it reopens and displays `Exit blocked. Move objects away from the gate.`.

### Reception Room

1. Open the terminal fixed on the seat, press Enter to power on, power-on time see `training_terminal_boot.gd`'s `DURATION`.
2. After powering on, long press F to remove the terminal and put it in the backpack. It cannot be removed before powering on.
3. Once the terminal is in the backpack, the inner door to the warehouse opens.
4. Take the terminal into the warehouse, the terminal's page changes to the warehouse guide.

### Faulty RV

New game RV is set with a single fault during the first preparation, and it won't reset during save or returning to the base:

- Engine durability is zero, engine cannot start.
- Battery charge on the vehicle is zero.
- Roof middle section (`roof_1`) is damaged.
- Two different wall or door sections are damaged.
- One tire is worn, with a one-third chance of bursting.

Damaged parts, wheel positions, and severity are determined by the world seed (`OrientationWorkshop.prepare`). The guide on the terminal will list the actual damaged part names.

### Warehouse Spare Supplies

Items in the warehouse are only placed once (`OpeningSiteContent`):

- Equipment: one disassembler and one workbench.
- Repair: fully charged spare battery, two engine repair kits, one spare tire.
- Materials include eight designated scraps, two fixed-yield barrels, two Paint Buckets, and a spare Steel Plate. Scrap yields follow each object's material signature. The warehouse has Chemicals for batteries and ammunition and Rubber & Plastic for a wheel.
- General supplies: one of each food, electronic compass, wilderness terminal, and rescue jack.

No free fuel or electricity: electricity requires replacing the spare battery, fuel requires collecting barrels, making gasoline with the workbench, and adding it in.

### Warehouse Guide

The guide lists ten preparations (replace battery, repair engine, install disassembler, install workbench, recycling, making gasoline, repairing walls, rebuilding roof, replacing tire, refueling), all optional and can be completed in any order. The terminal will checkmark each completed item.

The guide does not determine whether you can leave. Whether you can drive the vehicle out depends on the RV's condition: has electricity, engine can start, has fuel.

### Departure

- The door is sensor-activated. Drive the original RV toward the door, with the front facing the door, and continue forward slightly on the lane in front of the door, and the door will open. The threshold is shown by `OrientationController`'s `DEPARTURE_TRAVEL` and `DEPARTURE_MOTION_SECONDS`.
- A stationary vehicle's suspension movement does not count as forward movement. Using a different vehicle also does not count. The sensor only recognizes the original RV.
- The door will not open if the player is still in the lobby and has not brought the terminal into the warehouse.
- The base remains safe after the door opens. The player and the entire RV (including any protruding equipment) must exit the doorway for the world to start operating.

### Restart, Skip, and Manual

- **Restart Stage**: The entrance to revert the world back to the current stage. Only appears during tutorial progression when there is an entrance snapshot. Does not affect F6 save files.
- **Skip Tutorial**: Open the inner door, and the tutorial record is marked as Skipped. The contents of the warehouse can still be used, but the vehicle still needs to be repaired to drive.
- After completing or skipping the tutorial, the terminal unlocks the manual: a searchable operation reference that can be right-clicked and held for reading throughout the entire game.

### Single Garage

- Press the button on the wall to open the door, no tutorial is needed. If the world is not ready or the player is performing other operations, the button will only display the reason.
- The garage has fixed starting supplies: workbench, disassembler, flashlight, handgun and two magazines, battery, two cans of gasoline, barrel, tire and six pieces of scrap (`OpeningSiteContent._spawn_starter_actors`).
- The RV is fully operable and has no fault settings.

## Implementation contracts

### Stage Owner

- `StartRun` is attached under the world, cross-block streaming preserves the opening stage. The opening block will record the inner door state before unloading, and clear the references to buildings and the door. When the block is rebuilt, `bind_shelter` will reconnect the door, button, and inner door.
- New game will place the player and RV at the building's spawn point (`fresh_start`), and only do it once.
- Monsters report to `register_actor` when spawning: the preparation phase is always disabled, and it resumes after departure. After moving objects during loading, call `apply_actor_state` again.
- When the door or inner door is still moving, `save_block_reason` will block saving.

### Tutorial Progress

- `OrientationController` records the terminal's ID, the original RV's ID, the three flags of the lobby, and the current stage. All determinations recognize the ID, not 'any terminal on the field' or 'any vehicle'.
- Progress is only recorded after the original operation is truly successful: the terminal must be moved from its original seat, powered on, and into the inventory to count as taken. Opening or reading the interface does not count as any progress.
- `OrientationWorkshop` listens to the completion signals of the RV and equipment (placement, recycling, production, construction, tire change, fueling, battery change, engine repair), and checks the ID and result before marking it as complete. `step` is only used to determine the boundary for restarting the stage, and does not authorize exiting the warehouse.
- The opening and closing of the inner door is controlled by `StartRun.apply_tutorial_gates` according to `inner_gate_unlocked`.
- The tutorial only operates during the preparation phase, and not in temporary worlds that are checkpoints (`_active_world`).

### Restarting the Stage

- `OrientationRecovery` waits for half a second for the world to stabilize after entering a new boundary (the lobby, or the next step in the warehouse guide), then takes a snapshot: the vehicle is stopped, the player is not in other operations, and there are no save file blocking conditions.
- The snapshot is taken by `Checkpoint.capture_world` in memory, without writing to a file. During a restart, it is handed over to `Checkpoint.load_snapshot`, and if it fails, the current world remains unchanged. Details see [saves](saves.md#scene-whitelist).
- Snapshots for the same boundary will not be overwritten by later operations. If the lobby's startup is halfway done, it will not be reshot to avoid treating the half-completed state as an entrance.
- Snapshots are cleared when the tutorial is completed or skipped.

### Manual Unlock

`unlock_manual` must be changed on the terminal on the field, as well as the inventory, vehicle inventory, items in unloaded blocks, and terminal records in saved copies. Only the completion status is changed, without altering the terminal's ID, battery level, and startup records.

### Save

- `StartRun.capture` saves the stage, inner door state, and tutorial progress. Only accepts stable stages (preparation, departure, closure).
- Tutorial progress is checked by `OrientationController.validation_error` and `OrientationWorkshop.validation_error`: version, field, order between flags, and IDs must not be reused. If it is not qualified, the entire save file is rejected, and there is no path to upgrade old data.
- If the save file does not have tutorial data, the tutorial is disabled for this session.
- Each item in the warehouse has a fixed ID. Before placing an item, it will first search for this ID on the field, inventory, vehicle, and sleep records. If it is found, it will not be placed again, so loading will not replenish it.
