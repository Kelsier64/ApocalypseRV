# Items and inventory

Portable inventory objects share the `Item` contract, including scrap, barrels, batteries, wheels, engines, recyclers, and workbenches. This document covers common item rules, inventory, fixed placement and support, onboard storage, and handheld items such as the flashlight, compass, and pistol. See [rv](rv.md) and [economy](economy.md) for equipment functions and [player](player.md) for food and player state.

## Features

See the [item catalog](item-catalog.md) for current item sizes, weights, durability, automatic RV mounting flags, recipes, salvage yields, save registrations, and icons.

| Feature | Scope | Source | Playground |
|---|---|---|---|
| Items | Shared pickup, throwing, durability, mounting, and release behavior | [Item](../../props/item.gd), [ItemDefinition](../../core/item_definition.gd), [ItemState](../../core/item_state.gd) | [item](../../tests/playgrounds/item_playground.tscn) |
| Inventory | Six slots, one item per slot, no stacking | [PlayerInventory](../../player/player_inventory.gd), [inventory_ui.gd](../../player/inventory_ui.gd) | |
| Fixed placement | Preview, rotation, fine adjustment, confirmation, and removal | [equipment_placement.gd](../../player/equipment_placement.gd), [PlacementRules](../../core/placement_rules.gd) | |
| Support and falling | Items track their mounting support and fall when it is lost | [ItemMount](../../core/item_mount.gd) | |
| Onboard storage | One item store per vehicle, accessed through item boxes | [item_box.gd](../../equipment/item_box.gd), `Chassis.stored_items` | |
| Scavenge loot | Named salvage with its own recycling yields and weighted site availability | [ScavengeLoot](../../core/scavenge_loot.gd), `props/scavenge_loot/` | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Consumables | Hold right mouse to eat, drink, or treat wounds | [PlayerConsumables](../../player/player_consumables.gd), [FoodDefinition](../../core/food_definition.gd), [MedicalDefinition](../../core/medical_definition.gd) | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Field repair supplies | Hold H with Duct Tape or a Tire Patch Kit on the matching damaged part | [RepairOperation](../../core/repair_operation.gd), [RV repair rules](rv.md#damage-repair-and-tire-blowout) | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Plant pot | Grows one tomato plant in the RV from Tomato Seeds | [PlantPot](../../equipment/plant_pot.gd), [PlantPotDefinition](../../equipment/plant_pot_definition.gd) | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Charging dock | Charges one small handheld item from the RV battery | [ChargingDock](../../equipment/charging_dock.gd) | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Flashlight | Handheld light with limited battery life | [Flashlight](../../props/flashlight.gd) | [bunker](../../tests/playgrounds/bunker_playground.tscn) |
| Disposable lights | Road Flare and Chemical Lightstick illuminate from the hand or where they land | [DisposableLight](../../props/disposable_light.gd) | [loot expansion](../../tests/playgrounds/loot_expansion_playground.tscn) |
| Radar | Preinstalled beside the tachometer in both RV prefabs. Paired portable display and map for the [roof receiver](rv.md#survey-antenna) | [SurveyTablet](../../props/survey_tablet.gd) | [Open](../../tests/playgrounds/grid_streaming_playground.tscn) |
| Electronic compass | Points toward the nearest Megashelter | [electronic_compass.gd](../../props/electronic_compass.gd), [BuildingLocator](../../core/building_locator.gd) | |
| Field terminal | Handheld map back to the RV, with the time and the manual | [field_terminal.gd](../../props/field_terminal.gd) | |
| Pistol and ammunition | Single shots, aiming, and reloading | [player_weapon.gd](../../player/player_weapon.gd), [PistolRules](../../core/pistol_rules.gd) | [pistol](../../tests/playgrounds/pistol_playground.tscn) |

[test_item_player.gd](../../tests/test_item_player.gd) covers pickup, placement, support, and held items. [test_item_persistence.gd](../../tests/test_item_persistence.gd) covers item persistence, [test_pistol.gd](../../tests/test_pistol.gd) covers the pistol, [test_plant_pot.gd](../../tests/test_plant_pot.gd) covers the plant pot, and [test_charging_dock.gd](../../tests/test_charging_dock.gd) covers the charging dock.

## Rules and values

### Inventory

- The inventory has `PlayerInventory.MAX_SLOTS` slots. Each item takes one slot and items cannot stack.
- Dropping with G leaves the same slot selected and the player empty-handed. Other items keep their slots, and pickups fill the first free slot.
- Items are small or large. Large items take both hands, and the inventory can hold at most one. Picking it up selects it automatically and locks slot changes until it is thrown, used, or stored.
- Holding a large item prevents climbing and driving. Receiving one during a climb safely detaches the player and returns them to normal movement.
- Size comes from `ItemDefinition.is_large` or the scene's exported `is_large` when no definition is supplied. Oil barrels, Strike Duds, engines, bodies, the large-capacity battery, and most equipment are large. Tires, standard batteries, and the Training Terminal are small.
- [Strike Duds](dispatch.md#overdue-strike) take two usable hands and a free large-item slot. Hold E for `PlantedStrikeDud.PULL_TIME` to equip the rocket. Its recovered size is about 1.9 m by 0.75 m across the fins and stays the same in inventory or in the world. The recycler takes the rocket lengthwise through its normal large-item feed and yields 4–6 Chemicals and 6–10 Metal Parts.
- The inventory bar is hidden while driving.

### Pickup and throwing

- Press E to pick up a loose item and G to throw the selected held item. Aimed at a relay station's open [delivery port](dispatch.md#relay-stations-in-play), G puts the item in instead.
- Pickup, release, slot changes and storage transfers sound on success. Thrown items and props released from mounts [track contacts](../../props/item_contact_audio.gd) for soft, hard or metal impacts. Motion relative to the touched surface drives rolling and scraping.
- Eating, drinking, applying a bandage, using the first aid kit and taking pills each play a distinct cue after [consumption](../../player/player_consumables.gd) succeeds. Interrupted holds stay silent.
- Flashlights click, lightsticks snap and lit flares hiss while held or dropped.
- Pickup requires normal gameplay control, a free slot, and one usable arm for a small item or two for a large item. A second large item or an item already claimed for processing cannot be picked up.
- Aim at a fixed item and hold F for two seconds to detach and pick it up. The same pickup checks apply.

### Fixed placement

- Tap F while holding an item to preview placement. The item stays in inventory. Its held model hides temporarily and the outline appears at the target position.
- In preview, Q/E rotate, the arrow keys move in small steps, and R switches between surface alignment and upright placement. Left-click confirms, and right-click or Esc cancels. Pressing G cancels the preview before throwing the item.
- The item leaves inventory only after successful confirmation. Canceling keeps it in inventory and restores the held model.
- Items can mount on terrain, static buildings, fixed parts of the vehicle body, and other fixed items.
- Loose items, characters, moving door leaves, ramps, and designated service areas cannot support fixed placement. Placement checks for collisions. Some equipment must stay upright or have operating clearance (`ItemDefinition.requires_upright` and `placement_clearance`).
- Mounted RV services gated by `Item.can_operate` require a live RV connection, an intact support, positive health, and the enabled state. Handheld devices use their own operating rules.

### Support and falling

- A fixed item remembers its support, such as a body panel, the ground, or another item underneath it.
- If the support is removed or destroyed, the item stops operating and falls with the velocity of its support point at that moment. Items stacked on it fall separately.
- Fallen items retain their identity, durability, charge, and contents, and can be picked up or fixed in place again. Falling itself does no damage.
- Equipment runs its shutdown once when removed or dropped. The workbench refunds materials for unfinished work, and the recycler ejects unprocessed items.

### Durability and damage

- Each item has its own maximum health. RV equipment requires positive health to operate. Destructible items with `destroy_on_zero_health` enabled are removed at zero health.
- Ordinary monster attacks leave items unharmed. See [enemies](enemies.md) for the Slender Speaker smash exception.

### Onboard storage

- Each vehicle has one item store with `Chassis.item_capacity` slots. An item takes one slot and retains its identity, durability, and charge on transfer. A lit Road Flare burns away when deposited.
- The vehicle owns storage. All item boxes on that vehicle open the same store. Removing or breaking a box leaves the items in storage but temporarily prevents access through that box.
- The [storage panel](../../equipment/item_storage_ui.gd) shows inventory and RV storage side by side as icon grids. Clicking a cell, or pressing Enter on the focused one, moves that item to the other side. The footer names the item under the pointer with its charge, rounds and durability. An item that cannot move is dimmed, and the footer says why.
- Opening the box costs no power. A full destination blocks ordinary transfers. Retrieving a large item also requires room for a large item in the inventory.
- Materials such as metal and electronic scrap are vehicle resource counts that take no item slots. See [economy](economy.md).

### Scavenge loot

The [Field Pot](../../props/scavenge_loot/field_pot.tscn) and [Field Ladle](../../props/scavenge_loot/field_ladle.tscn) are separate one-handed metal salvage items. Both use the same [Blender build script](../../art_source/field_cookware/build.py) for their models and inventory icons.

Each piece of named salvage yields materials based on what it is. Wire and radios supply Electronic Scrap, medical tins supply Chemicals, and paint buckets supply Chemicals and Rubber & Plastic. Sites select scenes from [weighted loot tables](poi.md#site-loot-tables). Generic roadside scrap still uses a variant keyed by its spawn location. The [item catalog](item-catalog.md) lists recycling ranges. The [opening station](opening.md) adds repair supplies.

- The Corroded Car Battery and Bald Tire are recyclable props. The Gas Mask is salvage. The Empty Ammo Crate has no ammunition.
- Circuit Board Rack and Vending Machine Core take two hands: both are about waist height or taller and are candidates for a Blender remodel with a grip. Every other salvage prop, including the Plastic Water Drum and Salvaged Motor, takes one hand. The drum hangs lower through its `carry_offset` so it stays clear of the view. A Propane Tank takes one hand and follows the [explosive cargo rules](enemies.md#barrels-and-barrel-man).

### Flashlight

- Right-click to toggle it while selected and held. The beam originates at the head of the flashlight and follows the player's view as they look up or down. Walls block it, and the spill also lights the fog.
- The flashlight drains only while held and emitting light. A full battery lasts `Flashlight.DRAIN_SECONDS` seconds. It turns off when empty. Only a [charging dock](#charging-dock) refills it.
- Switching items, putting it away, throwing it, or storing it turns it off. There is no illumination or drain while using an interface, transitioning, seated, or dead.
- If grabbed by a monster with the flashlight on, it stays lit and points at the monster. A flashlight that was off stays off.
- The flashlight is unavailable while the player holds a large item.
- Craft it at the workbench, find one among the single-room garage starting supplies, or look in camps and deep bunkers.

### Charging dock

- Both [preset RVs](opening.md#repair-and-departure) carry an empty one on the right rear wall beside the item box. More can be crafted and mounted in the RV, on a wall or lying on a floor or table. It cannot hang upside down. On a wall it lies flat with the supply at the bottom, and the item stands on the supply. E with a rechargeable item in hand lays that item in the dock, and E again takes it back at any charge, which needs a free slot. It holds one item. Only the flashlight is rechargeable so far.
- It draws `output_per_second` from the RV battery, with the engine running or not. The item's `recharge_cost()` is the RV charge for a full refill, so cost over output is the full charging time. Charging pauses without vehicle power and stops when full.
- The amber lamp is lit only while charging. Aiming at the dock shows the item, its charge and `CHARGING`, `FULL` or `NO POWER` in the HUD. The tablet's Energy page lists the draw.
- Detaching, destroying or losing the support of the dock drops the item with its charge. Nothing else can be placed on the dock.

### Disposable lights

- Right-click a held Road Flare to ignite it. It gives strong red light within about 10 m for 90 seconds, then disappears. Dropping it with G keeps it lit. Putting it away, placing it in RV storage, or picking it up once lit burns it away immediately. Only an unlit flare can be recycled.
- Right-click a held Chemical Lightstick to snap it. It gives weak green light within about 3 m for 10 minutes of play and can be dropped or placed. Stowing it hides the light while its timer continues. When it runs out, the spent stick can be recycled.
- Both lights work independently of the flashlight and keep burning in the player's hand during a Raker grab. Their direct light can trigger [black apparition frenzy](enemies.md#white-apparition-and-black-apparition).

### Plant pot

- Craft a Plant Pot, mount it upright anywhere on the RV and press E with Tomato Seeds in hand. The seeds are used up and the soil starts watered. A pot mounted off the RV does not grow anything.
- The plant grows only while it has both light and water. The [definition](../../equipment/plant_pot_definition.tres) sets the growing hours, how long watered soil lasts and the light distances, in game hours and metres. By a window alone a harvest takes about a day and a half.
- By day it has light within reach of a window or a missing body panel, or with nothing overhead. At any hour a lit cabin light strip nearby also counts.
- Press E with an Enamel Kettle or Plastic Water Drum in hand to water it. The container is not used up. Rain waters a pot with nothing overhead, for example on the roof or under an open hatch.
- Without light or water growth only pauses. The plant never dies and goes on from the same point. It droops while the soil is dry, and wet soil is darker.
- E on a ripe plant puts one Tomatoes and one Tomato Seeds in the inventory and needs two free slots. Otherwise E on a growing plant says what it lacks.
- A planted pot can be detached, carried and mounted again. It pauses while it is off the RV. Destroying the pot destroys the plant.

### Radar

Every world starts with a tablet beside the tachometer, preinstalled in both [RV prefabs](rv.md#survey-antenna). Open also puts a portable one in slot 1. Both are paired to the same roof receiver. They share tuning, pins, drawn lines and fixes, but each retains its own pairing and last frame. Neither uses a battery.

Aiming at a fixed Radar or Vehicle Terminal shows its name in the HUD. E opens the Radar and holding E opens the Vehicle Terminal. The demo opens the Vehicle Terminal to Crafting with the battery selected during the fabrication order. Enter queues the battery.

The demo uses the same full Radar controls as the main game. It starts with one bearing on file, tuned to the station's exact frequency and aimed west from the previous survey. From the yard, turn south with the arrow keys or drag the dial. When the signal locks, press Enter or click Log to record the second bearing and locate the station. Press Esc to close.

The 4:3 glass on either tablet shows observed terrain, the RV arrow, trail, pins, drawn lines, the selected frequency's logged search area and anonymous fixes. The top of the map follows the RV's heading even on the portable. The map spans 320 m across and leaves more room ahead of the RV. Pins and drawn lines are thicker there, with dark edges over dimmed ground, so they stay readable from the driver's seat at the default render scale. Open ground changes colour every 10 m, from grey-purple below zero through brown, ochre and light brown to pale grey above 30 m. Within each tier every metre brightens it one step, from 20% darker to 25% lighter, so 1–2 m banks show as separate shades. Woods stay green with the same steps over a narrower range. A thin contour line marks each 10 m tier edge. Roads and water keep their own colours. Unknown terrain stays dark. The link light goes out and the last map dims when disconnected. Open the terminal to check the timestamp, north, scale, live bearings and receiver controls. The moulded side keys are cosmetic.

- In the driver's seat, stop the RV. Right-click sets the handbrake and opens the mounted display unless you are holding a survey tablet, which takes priority. Select an empty slot to put the portable away. The dashboard stays visible while driving.
- On foot, right-click a held tablet or press E on a fixed one. In placement preview the back rests against the surface, with the screen facing up on a table and out on a wall. Press R to stand it upright on a table.
- Close with Esc, or right-click outside the map. Either one finishes a line in progress first. Driving inputs are locked while the panel is open.
- Press P or select Pair nearest to pair with a roof receiver within 8 m. The link follows that RV up to 150 m from its receiver. A different RV cannot take over automatically. R toggles standby. Standby, power loss and leaving range freeze the last frame. The terminal shows the reason and the last game day and time.
- Press B for the receiver. Use ↑/↓ to select Bearing, Sector or Gain and ←/→ to adjust, or click the row arrows. Narrow the sector for precision. Raise gain for weak signals and reduce it on overload.
- The 101–113 MHz spectrum shows all returns in the geographic sector. Click or drag on it to tune in 0.1 MHz steps. The wheel over it steps the selected digit. The amber cursor shows the current frequency. Click a digit or press T and use ←/→ to select one. Use ↑/↓, the wheel over a digit to select and step it, the adjacent minus and plus controls or number keys to tune down to 0.01 MHz. The waveform settles as reception improves. Audio plays static and a tuning tone from the tablet itself, and the [programme](dispatch.md#programmes-on-the-bands) of the tuned signal, joined wherever it is by then. It keeps playing after the panel closes. Losing the link or standby silences it until reception returns. Only one tablet plays a receiver at a time, and it is silent while the supervisor speaks within 8 m of it in the same RV. The programme runs on meanwhile.
- The celadon sector shows the receiver's aim. Only an isolated lock reveals a new bearing and its narrow uncertainty wedge. If signals overlap, steer or narrow the sector. Press Enter or click Log to record. The amber search area follows the recorded frequency. Drive across the bearing and log again from another position. Passive reception never logs a reading.
- Bearing Log shows two rows, most recently measured first. Click a row to recall its frequency. Each source retains its latest bearing, uncertainty and reading count or fix. Range stays blank until a fix, then shows distance rounded to 10 m. Scroll one row with the wheel or arrow buttons, or use Page Up and Page Down. The header shows the visible rows and scroll directions when more readings are available.
- North is up. The white arrow follows the RV. A small enough overlap produces an anonymous dot with an amber uncertainty circle. Change viewpoint and log again to refine it. A hollow marker retains an earlier fix. Hover for its radius and last measurement time. An underline records a visit by the RV. The recent track is thicker on roads. Click open ground to add a pin. Click a pin, a line end or the RV to start a line, then click to add each bend. Bends snap to nearby pins and line ends. Click the last point again, right-click or press Esc to finish the line. Right-click a pin or line to delete it, or right-drag to erase part of the track. Ctrl+Z undoes up to 32 map edits without removing newer travel. While drawing, it removes the last segment. A label beside the cursor shows the previewed segment and, once the line has earlier segments, the length of the whole line. Hovering a finished line shows its total length below the plot. The wheel over the plot and the +/− controls zoom by a factor of 1.25 without changing reception.

- The expanded [dial](../../props/survey_display.gd) overlays the [terrain grid](../../props/survey_map.gd), track and pins in one view. Drag with the left button to aim in the same 5° steps as the arrows. Each step immediately updates the sector, spectrum and readings. Middle-drag to pan. Drag the RV into the central 12-pixel radius from outside to highlight Center RV. Release the middle button there to recenter, or press H at any time. Both preserve zoom. Dragging past the center or zooming cancels the highlight. Small drags starting and ending inside the radius stay free. Hover over surveyed ground for elevation. Blank ground is unknown. The first movement extends the aiming sector and unresolved bearings to the viewport edges until recentered, even when dragging back across the RV. The compass rim fades with cumulative drag distance. Zooming preserves the fade, and only recentering restores the rim. Reception range stays unchanged. Distance rings follow the RV and use the scale bar interval. TO RV gives the direction from the map center back to the RV.
- Press S for a [parked terrain scan](rv.md#survey-antenna). The scanner shows range, duration and cost separately from the dial scale. The RV pays at startup. A single dotted wave travels outward from the scan position, revealing visible ground and elevation as it passes. The wave follows the terrain when zooming or panning. Enter only records a bearing. The map stays readable offline, but new scans, tuning, pins and lines need a live link.

- Dim diamonds with a kind come from the [old survey record](dispatch.md#recipes-records-and-forecasts) of a repaired station. The physical screen shows the diamond without its name. Hover for the kind and distance.

### Electronic compass

- Selecting and holding it starts a search automatically. It displays bearing and horizontal distance to the nearest Megashelter, including those yet to stream in. The held compass uses `ElectronicCompass.SIGNAL_RANGE`.
- The [LCD and bezel](../../props/electronic_compass.tscn) share a transform. The quad's mesh offset keeps the display in front of the bezel.
- It displays `SCANNING` during a search. It displays `NO SIGNAL` if there is no target in range or the player is in an indoor instance.
- It uses no power. Craft it at the workbench, or search deep bunkers.

### Field terminal

Hold it to see the on-foot map. Find one in the RV's item box at the start, craft it at the workbench, or look in a megashelter or deep bunker. It uses no power. Press RMB to search the [manual](opening.md).

- The player stays in the middle of the glass, facing up. `VIEW_M` in the [screen](../../props/field_terminal_screen.gd) is the width it covers, and N marks north. The header shows the outdoor world's time and the distance to the RV.
- Within `PlayerNavigation.LINK` of the RV, the terminal takes its position, heading and the ground its [roof receiver](rv.md#survey-antenna) has observed. The position needs neither the receiver nor power. Farther out, the marker turns hollow, the header reads LAST RV, and both stay at the last report even if the RV moves. Off the map, the marker becomes an arrow at the edge.
- Walking leaves a trail but reveals no ground. The trail grows while the terminal is stowed. Boarding keeps it, and driving away clears it.
- Indoors the header reads NO SIGNAL and the map waits at the entrance. On the ground or a wall the display is on standby.

[PlayerNavigation](../../player/player_navigation.gd) keeps one record per terminal identity on the player, for the session only. Loading a checkpoint clears the records, and item state does not hold them.

### Pistol

- Craft a Pistol, take one from the single-room garage starting supplies, or look for a rare drop at a roadside checkpoint or in a deep bunker. The checkpoint, mid-bunker, and deep-bunker loot tables also include ammunition.
- Left-click fires a single shot, holding right-click aims, and R reloads. During placement preview, R still switches the placement mode.
- `PistolRules` defines magazine capacity, rounds per box, damage, shot interval, range, and reload time. Shots have no penetration or headshot bonus.
- A direct hit detonates a loose or placed Oil Barrel, Propane Tank, or Strike Dud. Planted Strike Duds can also detonate.
- Each ammo box takes one slot. When reloading finishes, it fills the magazine from boxes in inventory order and removes any empty boxes automatically.
- Firing takes at least one usable arm. Reloading takes two.
- Firing is blocked while sprinting, climbing, moving prone, seated, using an interface, in placement preview, or grabbed. These states also interrupt a reload without spending ammunition. The player can fire while prone and stationary.
- Gunfire does not attract enemies. Outdoor shots have an echo that becomes more apparent at a distance. Shots in the RV cabin or indoors have no echo.
- See [enemies](enemies.md) for each monster's reaction to being shot.

### Hotbar

Six slots at the bottom of the screen show the inventory. The selected icon has an amber underline. Other icons use 76% opacity, dropping to 34% while locked by a large item. A thin charge line turns amber below 20% and red at zero. [Item readouts](../../core/item_readout.gd) derive a single line from the selected record, weapon state and use progress. It shows the name, charge, rounds, reload, consumption progress or `2H` as applicable. The J guide owns action keys. Carrying a large item shows only Drop without a target. Placement still works with F. Driving hides the hotbar.

## Implementation contracts

### Item identity and state

- Every item has a `persistent_id`. Its ID survives moving through inventory and onboard storage, and saving and loading.
- `capture_item_state` and `restore_item_state` define the sole item-state format for inventory, storage, and checkpoints. Subclasses use their own fields, such as `flashlight`, `battery`, and `training_terminal`. `ItemState` validates allowed fields.
- An item in inventory is a record of name, size, scene path, and state. The held model and placement preview are `presentation_only` copies with no collision, item-group membership, or services.
- The inventory record owns flashlight charge. The held model only displays it, and `player/player.gd` calculates the drain.

### Held grip authoring

- `Item.grip_style` is a scene setting. AUTO classifies the visible meshes in item-local coordinates when equipped. A long axis with a compact, nearly round cross-section selects WRAP. Small or flat items can classify as PINCH, and the remaining shapes classify as PALM. AUTO sees only the bounding box, so a small box with a nearly square end also classifies as WRAP and needs an explicit style. AUTO-classified PINCH and PALM items use the ordinary small-item pose.
- For a flat packet with its front along local +Y, explicitly set PINCH to grip one end between thumb and fingertips. The on-foot pose turns the long dimension upward and samples both visible faces for the active hand. The painkiller blister and tomato seeds use it.
- For a box, packet, pouch or roll that the fingers can reach around, explicitly set GRASP to hold it upright from its side without clipping. The front faces the player: local +Z for an item thinnest along Z, otherwise local +Y. An item whose local X is longer than its Z and shorter than the hand stands with local X upward.
- For a loose group or a case too thick to reach around, explicitly set CRADLE to lay it on the open palm without clipping. An item up to hand length points its long side along the fingers. A longer case lies across the hand with local +Z toward the player. An upright pouch thinnest along local Z is laid on its back. The fit uses the bounding box, so the item needs a mostly flat underside. AUTO never selects CRADLE or GRASP, and an explicit PALM keeps the ordinary small-item pose.
- On a large item, CRADLE carries a long load across the body on both open palms, elbows down. Place `GripRight` and `GripLeft` on its underside: each palm turns toward the load's long axis. Other large items keep the grip from both sides. The Strike Dud uses it.
- For a two-finger pinch, place a `PinchContact` marker on a clear sealing margin. It locates both pads in the plane of the packet, mirrored across its long axis for the left hand. The visible front and back surfaces determine their depth.
- `hold_rotation` sets the shaft's tilt and which end points up or away. WRAP uses the longest mesh axis and fits the hand around the shaft. `GripRight` and `GripLeft` Marker3D positions take priority over the computed palm contact.
- The flashlight's barrel follows the view instead of `hold_rotation`. It needs both markers, mirrored across the barrel, and reuses the WRAP fingers on the bounds of `Model/Barrel`: fingers under the barrel, thumb on top toward the switch.
- The [carry overlay](../../player/player_carry_visual.gd) owns the presentation pose. Pistols, large items, articulated supports, RV-connected machines, and driving or grab poses retain their specialized paths.
- The [first-person camera](../../player/player_first_person_carry.gd) draws after the held item's `Display` subviewport so the first frame shows its readout. When the overlay releases the item, the display resumes drawing for the item's world viewport.
- Disposable lights use the existing item fields for activation and remaining burn. The active owner advances the burn, whether it is the physical prop, player inventory, or onboard storage. Held meshes display the record, and placement previews stay dark.

### Mounting and support

- Parenting and support are separate. RV-mounted items are parented to and registered with the vehicle. Other mounted items are parented to the world's item container so the supporting chunk does not own them.
- `ItemMount.attach` is the sole entry point for mounting, and `ItemMount.release` is the sole entry point for release.
- When a support emits `removing` or exits the scene tree, the item stops its service and records its velocity, then releases its mount at the next opportunity.
- `_stop_service_once` guarantees one shutdown. Subclasses implement refunds, ejection, and similar actions in `_on_service_stopped`.
- Call `begin_world_transfer` before moving items between worlds during a load, instance transition, or site unload. This prevents scene-tree exit from being interpreted as support loss and triggering shutdown.

### Placement rules

- Preview and confirmation both call `PlacementRules.rejection_reason`. The preview also checks the adjusted contact point, and confirmation rechecks the inventory selection, reach, and usable arms.
- Checks cover eligible support, contact in a mountable area, ladder alignment where applicable, upright requirements, overlaps across all collision layers, and operating clearance.
- Follow the support chain to the bottom. Reject the entire chain if an item in it is being picked up, falling, being destroyed, or a preview, or if the chain loops back to itself.
- An RV ladder must also have its back in contact with and parallel to the wall.
- Confirmation rechecks the location, distance, arms, and inventory slot before creating the physical item and removing it from inventory.

### Rechargeable items

- An `Item` is rechargeable when it overrides `recharge_cost`, `charge_share` and `add_charge_share`. [ChargingDock](../../equipment/charging_dock.gd) uses only these, so a new small item needs no change to the dock. `seat_pose` lays any item on the mat from its placement bounds: centred when the dock is level, against the lowest rim (`TRAY_REACH`) when it is on a wall.
- The charging item is an ordinary fixed Item whose `mount_support` is the dock. Support loss, item state and checkpoints follow the existing rules, and the dock stores nothing. `ChargingDock.control_for` makes aiming at the item act on the dock.

### Plant growth

- [PlantPot](../../equipment/plant_pot.gd) settles the elapsed game time on each `WorldClock.minute_changed`, so growth does not depend on frame rate, sleeping or where the player is. Light and rain are sampled once per settlement: one upward ray, distances to the RV's glass panes, and `Chassis.interior_powered`. The pane list is rebuilt after `structure_changed`.
- The plant record lives in the entity domain under `plants`, keyed by `persistent_id`, so pickup and placement keep it. It is session-only and not in the checkpoint: a pot loaded into a new world is empty.

### Survey links

The [survey terminal](../../props/survey_panel.gd), its [spectrum](../../props/survey_spectrum.gd) and the [physical display](../../props/survey_display.gd) read the same receiver snapshot. [SurveyMonitor](../../props/survey_monitor.gd), a child of the tablet, plays it; the receiver's `listener` names the tablet that does. The preset dash tablet takes that place when it first pairs; a portable starts with Audio off. Static and the tuning tone sound only while the tablet's terminal is open, so a tablet put away plays programmes and is silent in the gaps between them. A segment heard from its start fades in over `FADE`. Station reports use the `Station` bus and ordinary signals the narrower `Band` bus. On a lock the steady tone holds for `SurveyMonitor.TONE_HOLD` and fades over `TONE_FADE`; turning frequency, bearing, sector or gain brings it back. The terminal uses the [shared terminal components](economy.md#terminal-ui) and handles tuning keys before driving input. The entity domain holds the paired RV ID and last frame by tablet item ID, so changing slots, dropping or mounting a tablet can replace its presentation node. Pairing, frequency settings and trip history are session-only.

### Compass search

- The compass gives its `BuildingLocator` a separate `WorldField` for background searches. It publishes completed results on the main thread.
- While held, it requests another scan when `SCAN_INTERVAL` elapses or the player moves more than 20 m from the last scan origin. The arrow and horizontal distance update each frame while a target is available.
- It queries only the generator in the player's current world and discards old results when the world changes.
- A dropped compass or a preview copy does not scan.

### Adding items

- In `props/` or `equipment/`, create a scene whose root inherits [Item](../../props/item.gd). Use [ItemDefinition](../../core/item_definition.gd) for a new item's name, size, weight, durability, RV connection, and salvage output. Older scenes can keep the node's exported fields. Use a unique English name.
- Add the scene to `PROPS` or `DEVICES` in [SaveSceneCatalog](../../core/save_scene_catalog.gd). `rv/battery_socket.tscn` has its own registration. Checkpoints use this [whitelist](saves.md#scene-whitelist). Body panels are `RVStructurePanel` instances, saved by body slot.
- Make a transparent inventory PNG and register it by scene path in `ICONS` in [InventoryItemIcons](../../core/inventory_item_icons.gd).
- If code checks item identity by name, define a constant in [ItemNames](../../core/item_names.gd). Its value must match the name in the scene.
- For a craftable item, create a `*_recipe.tres` in `equipment/` and add it to [RecipeCatalog.all()](../../equipment/recipe_catalog.gd). Use a unique recipe ID, a matching output scene and name, and existing material names for costs.
- For an edible item, use [FoodDefinition](../../core/food_definition.gd) in the scene, then add the scene and the same definition to [FoodCatalog](../../core/food_catalog.gd).
- Add a scene to the site's [loot table](../../world/poi_kit/loot_table.gd) to give it a thematic source. The loot name, size, and recycling signature come from the scene or its ItemDefinition.
- Regenerate the [item catalog](item-catalog.md) after importing the updated resources. Run `uv run scripts/agent/item-index.py --write`.

[test_item_catalog](../../tests/test_item_catalog.gd) checks registrations against their scenes and compares the generated table with the committed catalog. [item-index.py](../../scripts/agent/item-index.py) also prints the table to stdout. Use `uv run scripts/agent/item-index.py battery` to filter by name or path.
