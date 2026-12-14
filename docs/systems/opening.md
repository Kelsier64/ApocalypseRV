# Opening and Tutorial Base

A new game starts from a sealed base: the player repairs a faulty RV inside and opens the door to start the world. This document explains the tutorial base process, departure conditions, and a single-room garage for demonstration. Save rules are in [saves](saves.md), RV repair operations are in [rv](rv.md).

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Opening Phase | Preparation, departure, and automatic sealing. The single-room garage starts simulation as its exit opens | [StartRun](../../world/starting_shelter/start_run.gd), [ShelterGarageGate](../../world/starting_shelter/garage_gate.gd) | |
| Two-room tutorial base | Reception room gets terminal, warehouse prepares RV, drives out of the base | [OrientationController](../../world/tutorial_shelter/orientation_controller.gd), [Asset Description](../../world/tutorial_shelter/README.md) | [orientation](../../tests/playgrounds/orientation_playground.tscn) |
| Faulty Vehicle and Warehouse Guide | New game RV has a fault. The warehouse has spare supplies and an optional guide | [OrientationWorkshop](../../world/tutorial_shelter/orientation_workshop.gd), [OpeningSiteContent](../../world/tutorial_shelter/opening_site_content.gd) | |
| Tutorial Terminal | Power on, take it into the workshop, and read the guide. Completing or skipping the tutorial unlocks the field manual | [TrainingTerminal](../../equipment/training_terminal.gd), [training_manual.gd](../../equipment/training_manual.gd) | |
| Stage Restart and Skip | Restart Stage and Skip Tutorial in the settings menu | [OrientationRecovery](../../world/tutorial_shelter/orientation_recovery.gd), [settings_menu.gd](../../player/settings_menu.gd) | |
| Single-room garage | Wall-button exit for the Demo and cheat test worlds | [garage_button.gd](../../world/starting_shelter/garage_button.gd), [Asset Description](../../world/starting_shelter/README.md) | [starting_shelter](../../tests/playgrounds/starting_shelter_playground.tscn) |

Automatic test: [test_orientation_departure.gd](../../tests/test_orientation_departure.gd) drives through the departure process; [test_checkpoint_failures.gd](../../tests/test_checkpoint_failures.gd) covers tutorial state save/load and stage restart.

## Rules and values

### Which building to start with

`WorldProfile.opening_shelter_id()` selects the opening building. The default profile returns `orientation_shelter`. The Demo overrides its profile's `opening_shelter` field, and the cheat test profile overrides the method. Both select `starting_shelter`. See [world](world.md#world-entry).

### Opening Phase

- **Preparation** (`preparing`). The clock, weather progression, and outdoor monster processing are suspended.
- **Departure** (`started`). The exit gate is fully open and simulation is running.
- **Sealed** (`sealed`). The automatic exit sequence has closed the gate behind the player.

At the tutorial base, preparation continues until the gate is fully open and the player and designated RV clear it. At the single-room garage, simulation resumes when the gate starts opening (`opening`), and `started` is set when it finishes. The gate begins closing (`closing`) once the player and applicable vehicles are at least 8 m beyond the gate in its local forward direction and the gate sweep is clear. If an obstruction appears while closing, the gate reopens and displays `Exit blocked. Move objects away from the gate.`.

### Reception Room

1. Interact with the docked terminal and press Enter to boot it. The duration is `DURATION` in [training_terminal_boot.gd](../../equipment/training_terminal_boot.gd). A click from the terminal confirms startup has finished.
2. After powering on, long press F to remove the terminal and put it in the backpack. It cannot be removed before powering on.
3. Once the terminal is in the backpack, the inner door to the warehouse opens.
4. Bring the terminal into the workshop. The controller advances to the workshop guide when the player body enters the workshop after the designated terminal pickup has been recorded.

### Faulty RV

The original RV receives its initial faults once on a fresh tutorial start:

- Engine durability is zero, engine cannot start.
- Battery charge on the vehicle is zero.
- The middle roof section (`roof_1`) starts at zero health and needs rebuilding.
- Two different wall or door sections are damaged.
- One tire starts at zero health on a one-in-three roll. Otherwise its starting health is capped at a seeded value from 10 to 29.

`OrientationWorkshop.prepare` uses the world seed to choose two distinct wall or door sections, their damage, and the affected wheel and its condition. The guide shows the affected part names.

### Warehouse Spare Supplies

Items in the warehouse are only placed once (`OpeningSiteContent`):

- Equipment includes one Recycling Scrapper and one Crafting Station.
- Repair: fully charged spare battery, two engine repair kits, one spare tire.
- Materials include eight designated scraps, two fixed-yield barrels, two Paint Buckets, and a spare Steel Plate. Scrap yields follow each object's material signature. The warehouse has Chemicals for batteries and ammunition and Rubber & Plastic for a wheel.
- General supplies include one Canned Food, one Energy Bar, one Beef Jerky, an Electronic Compass, a Field Terminal, and a Recovery Jack.

The RV starts with an empty fuel tank and discharged battery. The workshop guide walks through exchanging the battery, recycling a barrel, making a Gasoline Can at the workbench, and refueling.

### Warehouse Guide

The guide lists ten preparations (replace battery, repair engine, install disassembler, install workbench, recycling, making gasoline, repairing walls, rebuilding roof, replacing tire, refueling), all optional and can be completed in any order. The terminal will checkmark each completed item.

The guide records optional work. The departure sensor checks the original RV's approach after workshop entry or a tutorial skip. Driving still depends on the normal RV power, engine, and fuel systems.

### Departure

The [garage gate](../../world/starting_shelter/garage_gate.gd) engages the mechanism when the leaves start or reverse. Both leaves share one motor above the opening. They play a stop only on reaching an endpoint. The musical accent waits for the final seal, so an obstruction can reopen the gate without repeating the music. Restoring a saved pose or loading a chunk is silent.

- The door is sensor-activated. Drive the original RV toward the door, with the front facing the door, and continue forward slightly on the lane in front of the door, and the door will open. The threshold is shown by `OrientationController`'s `DEPARTURE_TRAVEL` and `DEPARTURE_MOTION_SECONDS`.
- A stationary vehicle's suspension movement does not count as forward movement. Using a different vehicle also does not count. The sensor only recognizes the original RV.
- During an active tutorial, the sensor requires the workshop-entry flag. Skipping the tutorial opens the inner door and bypasses that flag requirement.
- The base remains safe after the door opens. The player and the entire RV (including any protruding equipment) must exit the doorway for the world to start operating.

### Restart, Skip, and Manual

- **Restart Stage** restores the current lesson entrance. It appears while the tutorial is active and has a recovery snapshot. The restart leaves the F6 checkpoint file alone.
- **Skip Tutorial**: Open the inner door, and the tutorial record is marked as Skipped. The contents of the warehouse can still be used, but the vehicle still needs to be repaired to drive.
- After completing or skipping the tutorial, the terminal unlocks the manual: a searchable operation reference that can be right-clicked and held for reading throughout the entire game.

### Single Garage

- Press the button on the wall to open the door, no tutorial is needed. If the world is not ready or the player is performing other operations, the button will only display the reason.
- The fixed starting supplies include a Crafting Station, Recycling Scrapper, Flashlight, Pistol, two Pistol Ammo items, a Battery, two Gasoline Cans, an Oil Barrel, a Wheel, and six pieces of scrap. See `OpeningSiteContent._spawn_starter_actors`.
- The RV is fully operable and has no fault settings.

## Implementation contracts

### Stage Owner

- `StartRun` is attached under the world, cross-block streaming preserves the opening stage. The opening block will record the inner door state before unloading, and clear the references to buildings and the door. When the block is rebuilt, `bind_shelter` will reconnect the door, button, and inner door.
- New game will place the player and RV at the building's spawn point (`fresh_start`), and only do it once.
- Monsters report to `register_actor` when spawning: the preparation phase is always disabled, and it resumes after departure. After moving objects during loading, call `apply_actor_state` again.
- When the door or inner door is still moving, `save_block_reason` will block saving.

### Tutorial Progress

- `OrientationController` records the terminal ID, original RV ID, three reception and workshop-entry flags, and current stage. Pickup evidence and the designated RV are tied to those identities.
- Progress is only recorded after the original operation is truly successful: the terminal must be moved from its original seat, powered on, and into the inventory to count as taken. Opening or reading the interface does not count as any progress.
- `OrientationWorkshop` listens to the completion signals of the RV and equipment (placement, recycling, production, construction, tire change, fueling, battery change, engine repair), and checks the ID and result before marking it as complete. `step` is only used to determine the boundary for restarting the stage, and does not authorize exiting the warehouse.
- The opening and closing of the inner door is controlled by `StartRun.apply_tutorial_gates` according to `inner_gate_unlocked`.
- The tutorial only operates during the preparation phase, and not in temporary worlds that are checkpoints (`_active_world`).

### Restarting the Stage

- `OrientationRecovery` waits for a stable interval of at least half a second before capturing the current entrance. It samples chassis linear and angular velocity, checks the player's mode and settings state, and delegates other save blockers to `Checkpoint.capture_world`.
- `Checkpoint.capture_world` produces an in-memory snapshot. `Checkpoint.load_snapshot` stages the replacement and keeps the current world if restoration fails. A normal F6 checkpoint can also include the recovery snapshot. See [saves](saves.md#scene-whitelist).
- Snapshots for the same boundary will not be overwritten by later operations. If the lobby's startup is halfway done, it will not be reshot to avoid treating the half-completed state as an entrance.
- Snapshots are cleared when the tutorial is completed or skipped.

### Manual Unlock

`OrientationRecovery.unlock_manual` updates live instances of the designated terminal, including held presentations, and the matching records in the player inventory, vehicle storage, dormant items, retired outdoor sites, and saved interiors. It updates the unlock and completion fields while retaining identity, charge, and boot state.

The training pages and searchable field manual use the shared terminal components. [Training terminal UI](../../equipment/training_terminal_ui.gd) · [Shared components](economy.md#terminal-ui)

### Save

- `StartRun.capture` stores the phase and, at the tutorial base, bay-gate state and available tutorial progress. `StartRun.valid_state` accepts `preparing`, `started`, and `sealed`.
- Checkpoint validation uses `OrientationController.validation_error` and `OrientationWorkshop.validation_error` to check the tutorial schema, flag order, and identity constraints. Invalid tutorial data causes the checkpoint to be rejected.
- If the save file does not have tutorial data, the tutorial is disabled for this session.
- Workshop supplies have fixed IDs. Before spawning them, `OpeningSiteContent` checks live items, player and vehicle storage, mounted wheel IDs, outdoor site records, and dormant items. Checkpoint restoration uses saved actors and skips fresh site population.
