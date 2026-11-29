# Energy, materials, and crafting

RV operates with three resources: oil, electricity, and materials. Oil powers the engine, the engine charges the battery, and electricity powers the equipment. Materials come from recycling and are used for production and repair. This document explains this cycle, the disassembler, workbench, and in-vehicle tablet. Item sharing rules are in [items](items.md), engines, chassis, and driving are in [rv](rv.md).

The following values are prototype parameters, oil and electricity do not correspond to real units, and long-term balance has not been done yet.

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Fuel | Engine consumes fuel, gas canister refuels | `Chassis.current_fuel`, [fuel_port.gd](../../equipment/fuel_port.gd) | [rv_systems](../../tests/playgrounds/rv_systems_playground.tscn) |
| Electricity | Battery provides power, standby and operation consume electricity, engine charges battery | [VehicleEnergy](../../rv/vehicle_energy.gd), [BatterySocket](../../rv/battery_socket.gd), [BatteryState](../../rv/battery_state.gd) | |
| Materials | Vehicle's internal inventory | [MaterialStorage](../../rv/material_storage.gd) | |
| Disassembler | Turns items and corpses into materials | [scrapper.gd](../../equipment/scrapper.gd), [scrapper_feed_motion.gd](../../equipment/scrapper_feed_motion.gd) | |
| Workbench | Queue items for production, layer-by-layer printing | [CraftingStation](../../equipment/crafting_station.gd) | [crafting_station](../../tests/playgrounds/crafting_station_playground.tscn) |
| Recipe | Each recipe consumes one resource | [RecipeCatalog](../../equipment/recipe_catalog.gd), `equipment/*_recipe.tres` | |
| In-vehicle tablet | Five-page interface for managing energy, equipment, production, and chassis construction | [tablet_ui.gd](../../equipment/tablet_ui.gd), [rv_terminal_presenter.gd](../../equipment/rv_terminal_presenter.gd) | |
| Terminal commands and cheating | Command line in the tablet | [terminal_commands.gd](../../equipment/terminal_commands.gd) | [cheat_test_world](../../world/cheat_test_world.tscn) |

Automated testing: [test_rv_resource_cycle.gd](../../tests/test_rv_resource_cycle.gd) runs through recycling, production, fueling, and charging cycle; [test_rv_engine.gd](../../tests/test_rv_engine.gd) covers engine and fuel consumption.

## Rules and values

### How resources flow

1. Scavenged items are thrown into the disassembler, turning into materials on the vehicle.
2. Materials on the workbench are made into gas canisters, batteries, tires, engines, and various tools.
3. Gas canisters are added into the fuel tank through the fuel inlet.
4. The engine consumes fuel when running and charges the battery.
5. Battery electricity powers equipment: disassembling, production, chassis construction, and vehicle lights.

No step will add resources out of nowhere. When there is no electricity, the disassembler and workbench stop until there is power. When there is no fuel, the engine shuts off.

### Fuel

- Fuel tank capacity and starting fuel amount are `Chassis.max_fuel`, `current_fuel`.
- The engine consumes fuel when running: idle has a fixed base amount (`fuel_idle_burn_per_second`), and when accelerating, it increases based on the throttle depth (`fuel_drive_burn_per_second`). Different engines multiply by their own `fuel_multiplier`, and enhanced engines consume more fuel. The engine does not consume fuel when off.
- When fuel runs out, the engine automatically shuts off.
- **Fueling**: Select a gas canister in hand, press E on the fuel inlet. Each canister adds `Chassis.fuel_per_gas_can`, and any excess beyond the tank capacity is not retained. When the fuel tank is full, the gas canister is not consumed. After successful fueling, the gas canister in hand becomes empty.
- The fuel inlet is just an entry point for fueling. Removing, damaging, or adding another one does not change the fuel amount or capacity.

### Electricity

- Electricity exists in the battery, and the battery in the vehicle's battery slot provides power. A vehicle can only have one battery providing power at a time. Without a battery, there is no electricity, and the vehicle does not hide unseen electricity.
- Batteries come in regular and large capacity types (capacity see `props/battery.gd`'s `initial_capacity` and `props/battery_large.tscn`). Each battery has its own charge level, which follows you, is stored in the warehouse, and is saved with the game.
- **Standby Power Consumption**: As long as the battery is installed, the vehicle continuously consumes electricity (`power_parked_drain_per_second`), even when the engine is off and the vehicle is parked. There is currently no master power switch.
- **Operation Power Consumption**: Equipment consumes electricity based on progress. When electricity is insufficient, operations pause, and there is no free progress.
- **Vehicle Lights**: Headlights, brake lights, reverse lights, interior light strips, and engine compartment work lights consume electricity when on.
- Vehicle equipment processes in a fixed order: charging → standby power consumption → equipment operation → vehicle lights. The tablet displays the actual power generation and load rates.

### Battery Swap

- Select a battery in hand, press E on the slot: install the battery in hand, the original battery returns to the same slot in the backpack. You can swap even if the backpack is full.
- Long-press E to remove the battery and put it into the backpack, which requires the backpack to have space.
- The vehicle must stop to swap batteries.
- When the slot is removed, broken, or damaged, the battery inside falls next to the vehicle. Batteries on the ground do not provide power.

### Engine Charging

- The engine charges the battery in the slot when running, whether driving or idling in place. The engine does not charge when off.
- Charging requires additional fuel consumption, and it is in addition to the engine's own fuel consumption. The upper limits for power generation and fuel consumption are `VehicleEnergy.power_generation_per_second` and `fuel_consumption_per_second`.
- The Energy page on the tablet allows three settings: whether to charge, the charge level below which to start charging (`recharge_below`), and how much fuel to reserve not to use for charging (`fuel_reserve`). New vehicles have charging enabled by default.
- When the battery level drops below the threshold, it starts charging and stops only when fully charged. When the fuel level drops to the reserve amount, additional charging stops, but the engine still idles and consumes fuel.
- The engine can still be started even when the battery is empty. Starting the engine does not require electricity.
- Newly made batteries are empty and need to be charged by the engine when installed on a vehicle.

### Materials

- The RV stores six numeric resources. Metal Parts, Electronic Scrap, Rubber & Plastic, Chemicals, Unrefined Fuel, and Unknown Material appear on the tablet's Crafting page. Unknown Material is anomalous matter from remains and is used exclusively for the Player Body. See [ItemNames](../../core/item_names.gd).
- The total amount of all materials cannot exceed `Chassis.material_capacity`. Capacity belongs to the vehicle and is not provided by equipment.
- Disassembly directly increases materials, while crafting and vehicle shell construction directly deduct materials. The tablet only displays the quantity and does not have the function of converting materials into items.
- Returned materials (e.g., canceling crafting) can temporarily exceed the inventory capacity. The excess can still be used.

### Recycler

- **Input**: Throw scattered items into the hopper from above, or hold large items and press E on the disassembly machine. Oil drums, tires, engines, and other equipment can be thrown in.
- **Items Not Accepted**: Items that are fixed in place, items still in hand or in preview, items already grabbed by another disassembly machine, and the disassembly machine itself and its support.
- **Queueing**: Up to `queue_capacity` items can be processed at the same time, and only the first item is processed at once. The processing time for each item is `crush_time`, and electricity is continuously consumed during processing (`power_draw_per_second`).
- **Output**: Each item has its own output range (each item's scene or definition's `scrap_yields`). The actual quantity is drawn once upon completion, and is not redrawn afterward. Items without declared yields give one Metal Part. Named salvage retains its material signature at the warehouse, outdoors, and in supply caches. See the [item catalog](item-catalog.md) for yield ranges.
- **Materials Full**: Processed items remain in the machine until there is inventory space. The output quantity is already determined, and the inventory is only updated when there is space.
- **Stopping**: When there is no electricity, the machine pauses and retains progress. If the disassembly machine is removed or destroyed, any unfinished items are ejected.

### Bodies and Living Entities

- Monsters' bodies and players' bodies after revival are large items that can be picked up by pressing E on the torso and then thrown into the disassembly machine for recycling (see [corpse.tscn](../../props/corpse.tscn) and [corpse.gd](../../props/corpse.gd)). Player remains yield 10 Unknown Material, enough for the anomalous portion of another body. Bodies do not disappear over time.
- Living players or monsters who fall into the center of a running disassembly machine hopper are crushed: limbs are cut off segment by segment first, and then the torso, and the body is recycled as usual. The cut-off limbs do not yield materials.
- It will not trigger if only touching the hopper edge, the disassembly machine is out of power, stopped, or already full.
- Differences among various monsters: Raker follows the normal death process. Barrel Man still explodes. Slender Speaker is unaffected.
- After a player is crushed, their backpack is retained and they revive according to the normal process, with the revival location avoiding powered hoppers.

### Workbench

- Select the workbench and recipe on the tablet's Crafting page and add to the queue. The queue can have up to `queue_capacity` items.
- **When Adding to the Queue**: Materials are immediately deducted, and the electricity level is checked to see if it is enough for the full cost.
- **In Progress**: Electricity is paid gradually according to progress. If the electricity is insufficient, the process pauses.
- **Canceling**: Materials are returned, and the electricity already spent is not refunded. If the workbench is removed or destroyed, it is equivalent to canceling all items.
- **Output**: The finished product appears at the workbench's output location and is printed layer by layer. If the output location is blocked, the completed work remains until cleared, and it is only output once.
- Finished products are general items that carry the vehicle's speed at the time.

### Recipes

Recipes are registered in `RecipeCatalog.all()`, and the materials, time, and electricity cost for each recipe are in their respective `equipment/*_recipe.tres`:

- Fuel and Electricity: Gas canister, battery, large capacity battery
- Vehicles: Tire, standard engine, reinforced engine, engine repair kit, rescue jack, bed
- Tools: Flashlight, [Road Flare](../../equipment/road_flare_recipe.tres), electronic compass, wilderness terminal, shortwave radio, in-car dispatch speaker
- Weapons: Handgun, handgun ammunition
- Medical: [Bandage](../../equipment/bandage_recipe.tres)
- Field repairs use crafted or scavenged [Duct Tape](../../equipment/duct_tape_recipe.tres) and [Tire Patch Kit](../../equipment/tire_patch_kit_recipe.tres).
- Player Body for revival (see [player](player.md))

Wheel costs 8 Metal Parts and 2 Rubber & Plastic. Battery and Large Capacity Battery add 2 and 4 Chemicals respectively. Pistol Ammo costs 4 Metal Parts and 2 Chemicals. Flashlight, Electronic Compass, and Shortwave Radio add 1 Rubber & Plastic each. Field Terminal adds 2. Player Body costs 20 Metal Parts, 10 Electronic Scrap, and 10 Unknown Material.

### Onboard tablet

- Long-press E to open the tablet fixed on the vehicle. Opening it consumes a little electricity (`power_cost_per_open`). Even without electricity, it can still be opened, with a low battery warning displayed on the screen.
- After opening the tablet, it directly enters the `rvctl` management interface, which has five pages: Overview, Energy, Equipment, Crafting, Structure. F1–F5 switch pages, Tab and arrow keys move focus, Enter activates, and it can also be used with a mouse. Esc closes the tablet.
- The progress of equipment does not depend on the tablet being open.
- The tablet cannot be destroyed.

### Terminal commands

After returning to the command line from the management interface, you can input commands with a history and Tab completion. Commands are registered in `terminal_commands.gd`'s `_init`:

| Commands | Function |
|---|---|
| `help` | List commands or the usage of a specific command |
| `status` | Display the status of this vehicle |
| `rvctl` | Return to the management interface |
| `clear`, `exit` | Clear the screen, close the tablet |
| `cheat` | Toggle infinite fuel, infinite electricity, infinite materials, and flight |
| `time` | Read or immediately set the game time |
| `weather` | Read or immediately set the weather, options see [environment](environment.md) |

Cheating rules:

- Resource cheating only affects the vehicle this tablet is on, restarting the tablet still works, reset after loading a save or starting a new game.
- After enabling, the actual numbers won't be filled up, only the deduction is stopped. Infinite materials only exempt numerical materials. Repair kits, tires, and other physical items are still used up.
- Flight only affects the player using the control terminal: not affected by gravity or collision, no stamina consumption. Sitting down, death, transferring, and loading a save will end flight, and flight cannot be saved during flight.
- `time` and `weather` are just changed immediately once, after that, they follow the natural rules.

## Implementation contracts

### Energy settlement

- `VehicleEnergy` is the only entrance for fuel and electricity settlement, called by `Chassis` each physics step to invoke `step`. The order is fixed: engine fuel consumption → charging → standby electricity consumption → each device's `step_work` → vehicle lights.
- Devices are sorted by `persistent_id` and take turns working, so the settlement order is the same every time for the same state.
- Electricity only exists in the `BatteryState` in the slot. `Chassis.current_power` and `max_power` are just connectors, no separate storage.
- All electricity deduction goes through `Item.consume_rv_power`, which first confirms the device can operate (fixed, enabled, not broken, connected to the vehicle).
- When players are in indoor copies, the vehicles outside still settle normally.

### Transactions cannot be done halfway

- Fueling: first replace the fuel canister with an empty canister, confirm the backpack really has that empty canister, then add the fuel to the fuel tank. If any step fails, revert the backpack.
- Battery swap: first confirm the new battery is valid and the old battery has a place to go, then exchange.
- Production: `craft_rejection_reason` is simultaneously shown on the tablet and used in actual transactions, so the screen says it can be made, pressing it won't be rejected by another set of rules.
- Direct output (`spawn_item`) first verifies the scene, space, and complete cost before deducting the cost. If the electricity is deducted but the materials can't be deducted, the electricity is refunded.
- Recycling: materials inventory accepts the output, then the input items are deleted and `recycle_committed` is issued.

### Recycler inputs

- The recycler claims `processing_owner` when an item enters its hopper. This prevents two machines or players from processing the same item at the same time.
- When taking over, record the item's original physical state, and when canceling, return it to its original state.
- The output quantity is written in the item's `recycle_result`, following the item's state for saving. Loading a save or waiting for inventory space won't redraw.
- The animation of input (flipping, tipping, wrinkling, segmental separation) is handled by `scrapper_feed_motion.gd`, `scrapper_contact_feed.gd`, and `scrapper_crush_effect.gd`, which is just for presentation. They don't produce materials and have no own collision. Only successful electricity payment steps will advance the animation.
- When a living entity falls into the hopper, it is only registered as reserved in the physics signal, and death is delayed by one step to avoid changing collision during the signal. Reserved state is not saved.

### Corpse

`CorpseProp` is a large item with a ragdoll skeleton, shared by players and Raker. Its state (type, missing parts, skeleton posture) exists in `state.corpse`, following the general item process for entering and exiting backpack, warehouse, copies, and saves. Details see [props/corpse.gd](../../props/corpse.gd).

Raker remains yield 4–6 Unknown Material and 1–2 Unrefined Fuel. Player remains yield 10 Unknown Material, enough for one Player Body.

### Workbench queue

- Each work records the materials already paid and the electricity not yet paid, and refunds according to this record when canceled. Works added with infinite materials enabled do not refund materials when canceled.
- The direction of the finished product is decided when the work reaches the front of the queue, and it will not be changed afterwards. If it is blocked later, it will only be delayed for output.
- The queue is saved with the device state.

### Add a new recipe

1. Add a new `RecipeDefinition` resource, add it to `RecipeCatalog.all()`.
2. Finished product scene is registered to `SaveSceneCatalog`, see [saves](saves.md#scene-whitelist).
3. The recycling output of finished products is written in the scene or definition's `scrap_yields`.
