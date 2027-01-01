# Energy, materials, and crafting

Fuel powers the RV engine, the engine can charge the battery, and the battery supplies electricity to mounted equipment. Recycling supplies materials for crafting, construction, and repairs. Fuel and charge use game units. See [items](items.md) for inventory rules and [rv](rv.md) for the engine, chassis, and driving.

## Features

| Function | Scope | Source | Playground |
|---|---|---|---|
| Fuel | Engine consumes fuel, gas canister refuels | `Chassis.current_fuel`, [fuel_port.gd](../../equipment/fuel_port.gd) | [rv_systems](../../tests/playgrounds/rv_systems_playground.tscn) |
| Electricity | Battery provides power, standby and operation consume electricity, engine charges battery | [VehicleEnergy](../../rv/vehicle_energy.gd), [BatterySocket](../../rv/battery_socket.gd), [BatteryState](../../rv/battery_state.gd) | |
| Materials | Vehicle's internal inventory | [MaterialStorage](../../rv/material_storage.gd) | |
| Disassembler | Turns items and corpses into materials | [scrapper.gd](../../equipment/scrapper.gd), [scrapper_feed_motion.gd](../../equipment/scrapper_feed_motion.gd) | |
| Workbench | Queue items for production, layer-by-layer printing | [CraftingStation](../../equipment/crafting_station.gd) | [crafting_station](../../tests/playgrounds/crafting_station_playground.tscn) |
| Recipe | Each recipe defines its output, material costs, duration, and power cost | [RecipeCatalog](../../equipment/recipe_catalog.gd), `equipment/*_recipe.tres` | |
| In-vehicle tablet | Five-page interface for managing energy, equipment, production, and chassis construction | [tablet_ui.gd](../../equipment/tablet_ui.gd), [rv_terminal_presenter.gd](../../equipment/rv_terminal_presenter.gd) | |
| Terminal commands and cheating | Command line in the tablet | [terminal_commands.gd](../../equipment/terminal_commands.gd) | [cheat_test_world](../../world/cheat_test_world.tscn) |

Automated testing: [test_rv_resource_cycle.gd](../../tests/test_rv_resource_cycle.gd) runs through recycling, production, fueling, and charging cycle; [test_rv_engine.gd](../../tests/test_rv_engine.gd) covers engine and fuel consumption.

## Rules and values

### How resources flow

1. Scavenged items are thrown into the disassembler, turning into materials on the vehicle.
2. Materials on the workbench are made into gas canisters, batteries, tires, engines, and various tools.
3. Gas canisters are added into the fuel tank through the fuel inlet.
4. The engine consumes fuel when running and charges the battery.
5. Battery electricity runs the recycler and vehicle lights, pays for powered crafting jobs, and enables tablet construction. The Recovery Jack recipe requires zero electricity.

### Fuel

- Fuel tank capacity is `Chassis.max_fuel`. The scene initializes `Chassis.current_fuel`, which then tracks the remaining fuel.
- A running engine draws the base rate `fuel_idle_burn_per_second` plus `fuel_drive_burn_per_second` scaled by drive intensity. Drive intensity is the throttle position, not speed or load: a held W key reaches full throttle within `Chassis.throttle_apply_seconds` and burns the full drive rate, and a released key burns only the base rate. The engine model's `fuel_multiplier` scales both terms. The Upgraded Engine draws more fuel than the Standard Engine at the same intensity.
- Range target: a full tank covers about 10 km of flat road at full throttle and about 3.4 km of slow off-road driving. Charging fuel is scaled with the engine burn, so one unit of charge costs the same share of driving range when the burn rates change together.
- When fuel runs out, the engine automatically shuts off.
- **Fueling**: Select a gas canister in hand, press E on the fuel inlet. Each canister adds `Chassis.fuel_per_gas_can`, and any excess beyond the tank capacity is not retained. Refueling requires a usable arm and an operational inlet. A full tank leaves the canister in inventory. A successful transfer replaces it with a Gasoline Can (Empty) in inventory.
- The fuel inlet is just an entry point for fueling. Removing, damaging, or adding another one does not change the fuel amount or capacity.

### Electricity

- One usable battery in an operational Battery Socket supplies the vehicle's electricity.
- Batteries come in regular and large capacity types (capacity see `props/battery.gd`'s `initial_capacity` and `props/battery_large.tscn`). Each battery retains its own charge in inventory, onboard item storage, and checkpoints.
- **Standby power**. An operational battery socket and usable battery supply the standby draw (`power_parked_drain_per_second`) even with the RV parked and the engine off.
- **Operation power**. The recycler and powered crafting jobs draw electricity as work progresses and pause when the next step cannot be paid.
- **Charging dock**. A [charging dock](items.md#charging-dock) draws electricity while it refills a handheld item.
- **Vehicle Lights**: Headlights, brake lights, reverse lights, interior light strips, and engine compartment work lights consume electricity when on.
- The Energy page shows actual generation and load rates, the load of each consumer, and how long the battery takes to fill or empty at the current net rate. See the settlement order below.

### Battery Swap

- Select a battery and tap E on an operational Battery Socket. The installed battery takes the selected battery's inventory slot during a swap, including when the inventory is full.
- Hold E to move the installed battery to inventory if there is room for it.
- Swapping or removing a battery requires vehicle speed of at most 0.5 m/s.
- Removing the socket, destroying it, or losing its support drops the installed battery beside the vehicle.

### Engine Charging

- The engine charges the battery in the slot when running, whether driving or idling in place. The engine does not charge when off.
- Charging requires additional fuel consumption, and it is in addition to the engine's own fuel consumption. The upper limits for power generation and fuel consumption are `VehicleEnergy.power_generation_per_second` and `fuel_consumption_per_second`.
- The Energy page on the tablet allows three settings: whether to charge, the charge level below which to start charging (`recharge_below`), and how much fuel to reserve not to use for charging (`fuel_reserve`). New vehicles have charging enabled by default.
- Charging starts at or below the threshold and normally continues to full charge. Turning off charging, stopping the engine, or losing the usable battery clears the charging state. At the fuel reserve, generation pauses while the engine continues its normal fuel use.
- The engine can still be started even when the battery is empty. Starting the engine does not require electricity.
- Newly made batteries are empty and need to be charged by the engine when installed on a vehicle.
- Batteries placed as world loot start partly charged. `Battery.apply_found_state` seeds the roll from the spawn identity: `found_full_chance` of them are full, the rest hold a share of capacity within `found_charge_share`. The bunker jackpot keeps its full Large Capacity Battery. Starting and workshop batteries are placed outside the loot spawners and stay full.

### Materials

- The RV stores six numeric resources. Metal Parts, Electronic Scrap, Rubber & Plastic, Chemicals, Unrefined Fuel, and Unknown Material appear on the tablet's Crafting page. Unknown Material is anomalous matter from remains and is used exclusively for the Player Body. See [ItemNames](../../core/item_names.gd).
- `Chassis.material_capacity` caps ordinary deposits into the vehicle's material store.
- Recycling deposits materials, and crafting and structure construction spend them. The tablet displays material counts and queues recipes at a selected workbench.
- Returned materials (e.g., canceling crafting) can temporarily exceed the inventory capacity. The excess can still be used.

### Recycler

- **Input**. Loose items fall to the rollers before the recycler draws them in from where they land. With a large item selected, hold E while aiming at the recycler to feed it directly. The hold interaction requires two usable arms.
- **Items Not Accepted**: The recycler accepts loose props. It rejects fixed items, preview copies, held corpses, lit Road Flares, items claimed by another recycler, and itself or its scene ancestors or descendants.
- **Queueing**. The recycler reserves up to `queue_capacity` inputs, including living actors, and crushes one at a time. Waiting rigid items settle on the rollers or other items. If one falls out, its slot opens. When the previous item clears, the next item feeds from its current pose. Each input takes at least `crush_time` and must finish the feed motion. Work draws `power_draw_per_second`.
- **Output**: Each item has its own output range (each item's scene or definition's `scrap_yields`). The actual quantity is drawn once upon completion, and is not redrawn afterward. Items without declared yields give one Metal Part. Named salvage retains its material signature at the warehouse, outdoors, and in supply caches. See the [item catalog](item-catalog.md) for yield ranges.
- **Materials Full**: Processed items remain in the machine until there is inventory space. The output quantity is already determined, and the inventory is only updated when there is space.
- **Stopping**: When there is no electricity, the machine pauses and retains progress. If the disassembly machine is removed or destroyed, any unfinished items are ejected.

### Bodies and Living Entities

- Raker and player remains are large [CorpseProp](../../props/corpse.gd) items. Use E on the torso to pick them up and feed them into the recycler. Loose remains have no timed despawn.
- A powered recycler can kill a living player or monster that enters the center of its hopper. The player's limbs can be severed as the ragdoll feeds through, and the remaining torso enters the recycling queue. Material yields come from the remains.
- It will not trigger if only touching the hopper edge, the disassembly machine is out of power, stopped, or already full.
- Differences among various monsters: Raker follows the normal death process. Barrel Man still explodes. Slender Speaker is unaffected.
- After a player is crushed, the normal [death process](player.md#death-and-respawn) follows. Where a player still revives near the remains, the location avoids powered hoppers.

### Workbench

- Some recipes answer `Not authorized` until the [supervisor opens them](dispatch.md#recipes-records-and-forecasts).
- Select the workbench and recipe on the tablet's Crafting page and add to the queue. The queue can have up to `queue_capacity` items.
- **When Adding to the Queue**: The workbench checks for the full electricity cost and immediately deducts materials. Zero-power recipes can be queued without a battery.
- **In Progress**: Electricity is paid gradually according to progress. If the electricity is insufficient, the process pauses.
- **Canceling**: Materials are returned, and the electricity already spent is not refunded. If the workbench is removed or destroyed, it is equivalent to canceling all items.
- **Output**: The finished product appears at the workbench's output location and is printed layer by layer. For ordinary items, a blocked print bed can delay work before the job gets an output pose. If the chosen pose becomes blocked by delivery time, the completed job waits for clearance and delivers once.
- Finished products are loose items and inherit the RV's velocity at the output position.

### Recipes

Recipes are registered in `RecipeCatalog.all()`, and the materials, time, and electricity cost for each recipe are in their respective `equipment/*_recipe.tres`:

- Fuel and Electricity: Gas canister, battery, large capacity battery
- Vehicles: Tire, standard engine, reinforced engine, engine repair kit, rescue jack, [Winch and Ground Anchor](rv.md#winch-recovery), bed, [plant pot](items.md#plant-pot), [charging dock](items.md#charging-dock)
- Tools: Flashlight, [Road Flare](../../equipment/road_flare_recipe.tres), electronic compass, wilderness terminal, in-car dispatch speaker
- Weapons: Handgun, handgun ammunition
- Medical: [Bandage](../../equipment/bandage_recipe.tres)
- Field repairs use crafted or scavenged [Duct Tape](../../equipment/duct_tape_recipe.tres) and [Tire Patch Kit](../../equipment/tire_patch_kit_recipe.tres).
- Player Body for revival (see [player](player.md))

See the [item catalog](item-catalog.md) for exact recipe costs and durations.

### Onboard tablet

- Long-press E to open the tablet fixed on the vehicle. Opening it consumes a little electricity (`power_cost_per_open`). Even without electricity, it can still be opened, with a low battery warning displayed on the screen.
- After opening the tablet, it directly enters the `rvctl` management interface, which has five pages: Overview, Energy, Equipment, Crafting, Structure. F1–F5 switch pages, Tab and arrow keys move focus, Enter activates, and it can also be used with a mouse. Esc closes the tablet.
- **Overview** holds the engine and light switches, lists problems by severity, and shows crafting, recycling and construction progress. A problem marked with an F key opens the page and part that handles it.
- **Equipment** and **Crafting** pair a scrolling list with a detail panel that stays on screen. One click selects a line. Enter or a double-click runs its main action: switching the device, or adding the recipe to the queue.
- The recipe list keeps a fixed order. Recipes that lack materials are dimmed and name the first shortage, and unauthorized recipes read `LOCKED`. The workstation selector appears only with more than one station installed.
- **Structure** shows body panels by position, tires, and the conditions construction needs.
- Recycling and crafting continue with the tablet closed. Closing it cancels active structure construction.
- The tablet cannot be destroyed.

### Terminal commands

Press Ctrl+C or Ctrl+D in the management interface to open the command line. Use Up and Down for history and Tab for completion. Commands are registered in `terminal_commands.gd`'s `_init`:

| Commands | Function |
|---|---|
| `help` | List commands or the usage of a specific command |
| `status` | Display the status of this vehicle |
| `rvctl` | Return to the management interface |
| `clear`, `exit` | Clear the screen, close the tablet |
| `time`, `weather`, `wind` | Read the connected world's clock, weather or wind |
| `cheat` | Hidden. List states or change [RV and player switches](rv.md#tablet-and-construction) |
| `cheat time HH:MM [day]` | Set a 24-hour time, optionally on day 1 through 1000000 |
| `cheat weather <preset>` | Set current and target weather together |
| `cheat wind <tier>` | Override strength until load. `cheat wind natural` restores weather-driven wind |

Cheating rules:

- Resource cheats apply to the connected RV for the current session. Closing the tablet preserves the flags. Loading a checkpoint or starting a new run clears them.
- Resource cheats bypass deductions for the selected resources. Powered equipment still requires a usable battery, and physical items are still consumed.
- Flight affects the tablet operator. It bypasses gravity and collision and uses no stamina. Death, seating, and world transitions clear flight. Disable it before saving.
- After `cheat time` or `cheat weather`, the clock and weather continue normally. Checkpoints retain their resulting values.

### Difficulty and supplies

The [loot factor](player.md#difficulty) applies to:

- a site marker's spawn chance (`PoiLootPoint.effective_chance`). A marker stays as authored when it is `guaranteed`, or certain with its own candidates. Chances cap at 1, so easy adds less at small sites (most of their markers are already certain or near it) than in bunkers;
- the supply budget of bunkers and megashelters. Guaranteed draws, the jackpot and fixed items stay.

Barrels inside bunkers do not change. Roads hold the same number of barrels at every level, but [more of them are Barrel Men](enemies.md#difficulty-and-monsters) on harder ones. The same seed and level give the same supplies. The supervisor only asks for supplies made of materials that hard sites still yield ([test](../../tests/test_difficulty.gd)).

## Implementation contracts

### Terminal UI

The RV tablet, training terminal and [Radar](items.md#radar) share a theme and a component factory for labels, buttons, panels and scrolling pages. Each UI owns its state and actions. The tablet turns off `follow_focus` on its scroll containers and scrolls to the focused control one frame later, because a page shown for the first time has no layout yet. [Component factory](../../equipment/terminal_components.gd) · [Terminal theme](../../equipment/terminal_theme.gd)

### Energy settlement

- `Chassis` calls `VehicleEnergy.step` each physics step. It accounts for engine fuel, charging, standby draw, equipment `step_work`, and lights in that order. `load_sources` records the rate of each consumer in that step and adds up to `load_rate`. It is display data and is not saved.
- Devices are sorted by `persistent_id` and take turns working, so the settlement order is the same every time for the same state.
- `Chassis.current_power` and `max_power` read from the installed `BatteryState`.
- `Item.consume_rv_power` checks `can_operate` before calling the RV's power service. Built-in loads and some equipment operations call `Chassis.consume_power` directly.
- Outdoor RVs continue settling energy while the player visits an instanced interior.

### Transactions cannot be done halfway

- Fueling: first replace the fuel canister with an empty canister, confirm the backpack really has that empty canister, then add the fuel to the fuel tank. If any step fails, revert the backpack.
- Battery swap: first confirm the new battery is valid and the old battery has a place to go, then exchange.
- Production uses `craft_rejection_reason` for both tablet availability and queue admission, with a final service and power check at commit.
- Direct output (`spawn_item`) first verifies the scene, space, and complete cost before deducting the cost. If the electricity is deducted but the materials can't be deducted, the electricity is refunded.
- Recycling deposits the full yield, emits `recycle_committed` while the input is still valid, then queues it for deletion.

### Recycler inputs

- The hopper detects loose items before they reach the rollers. The recycler claims `processing_owner` once an admissible item's lower bounds reach the grip height. The claim prevents multiple machines or players from processing the same item.
- The recycler records the input's freeze mode, collision settings, and velocities when claiming it, then restores those settings when ejecting it.
- The rolled yield lives in the input item's `recycle_result` and survives checkpoint restoration and space retries.
- `scrapper_feed_motion.gd` moves rigid items and applies physical feed to remains. `scrapper_contact_feed.gd` uses the original meshes to deform oversized inputs at the rollers. `scrapper_crush_effect.gd` handles particles and sound. The work step advances the feed after its power payment.
- When a living entity falls into the hopper, it is only registered as reserved in the physics signal, and the death call is deferred to avoid changing collision during the signal. Reserved state is not saved.

### Corpse

`CorpseProp` is a large item with a ragdoll skeleton, shared by players and Raker. Its state (type, missing parts, skeleton posture) exists in `state.corpse`, following the general item process for entering and exiting backpack, warehouse, copies, and saves. Details see [props/corpse.gd](../../props/corpse.gd).

Raker remains yield 4–6 Unknown Material and 1–2 Unrefined Fuel. Player remains yield 10 Unknown Material, enough for one Player Body.

### Workbench queue

- Each work records the materials already paid and the electricity not yet paid, and refunds according to this record when canceled. Works added with infinite materials enabled do not refund materials when canceled.
- The front job records its first clear output pose for ordinary items or chooses the Player Body's standing or crouching posture. Later obstructions delay delivery with that choice preserved.
- The queue is saved with the device state.

### Add a new recipe

1. Add a new `RecipeDefinition` resource, add it to `RecipeCatalog.all()`.
2. Finished product scene is registered to `SaveSceneCatalog`, see [saves](saves.md#scene-whitelist).
3. The recycling output of finished products is written in the scene or definition's `scrap_yields`.
