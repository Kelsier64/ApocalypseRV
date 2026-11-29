extends RefCounted
class_name InventoryItemIcons
## Presentation catalog keyed by scene identity, independent of localized names/save data.

const FALLBACK: Texture2D = preload("res://assets/inventory/unknown.svg")
const ICONS := {
	"res://props/medical/bandage.tscn": preload("res://assets/inventory/bandage.png"),
	"res://props/medical/first_aid_kit.tscn": preload("res://assets/inventory/first_aid_kit.png"),
	"res://props/medical/painkillers.tscn": preload("res://assets/inventory/painkillers.png"),
	"res://props/lighting/road_flare.tscn": preload("res://assets/inventory/road_flare.png"),
	"res://props/lighting/chemical_lightstick.tscn": preload("res://assets/inventory/chemical_lightstick.png"),
	"res://props/repair/duct_tape.tscn": preload("res://assets/inventory/duct_tape.png"),
	"res://props/repair/tire_patch_kit.tscn": preload("res://assets/inventory/tire_patch_kit.png"),
	"res://props/food/military_ration.tscn": preload("res://assets/inventory/military_ration.png"),
	"res://props/food/canned_peaches.tscn": preload("res://assets/inventory/canned_peaches.png"),
	"res://props/food/instant_coffee.tscn": preload("res://assets/inventory/instant_coffee.png"),
	"res://props/food/canned_food.tscn": preload("res://assets/inventory/food_canned_food.png"),
	"res://props/food/energy_bar.tscn": preload("res://assets/inventory/food_energy_bar.png"),
	"res://props/food/beef_jerky.tscn": preload("res://assets/inventory/food_beef_jerky.png"),
	"res://props/pistol.tscn": preload("res://assets/inventory/pistol.png"),
	"res://props/pistol_ammo.tscn": preload("res://assets/inventory/pistol_ammo.png"),
	"res://props/scrap.tscn": preload("res://assets/inventory/scrap.png"),
	"res://props/scavenge_loot/copper_wire_spool.tscn": preload("res://assets/inventory/loot_copper_wire_spool.png"),
	"res://props/scavenge_loot/broken_shortwave_radio.tscn": preload("res://assets/inventory/loot_broken_shortwave_radio.png"),
	"res://props/scavenge_loot/salvaged_motor.tscn": preload("res://assets/inventory/loot_salvaged_motor.png"),
	"res://props/scavenge_loot/medical_tin.tscn": preload("res://assets/inventory/loot_medical_tin.png"),
	"res://props/scavenge_loot/industrial_valve.tscn": preload("res://assets/inventory/loot_industrial_valve.png"),
	"res://props/scavenge_loot/enamel_kettle.tscn": preload("res://assets/inventory/loot_enamel_kettle.png"),
	"res://props/scavenge_loot/bent_steel_plate.tscn": preload("res://assets/inventory/loot_bent_steel_plate.png"),
	"res://props/scavenge_loot/broken_pipe_elbow.tscn": preload("res://assets/inventory/loot_broken_pipe_elbow.png"),
	"res://props/scavenge_loot/rusted_brake_drum.tscn": preload("res://assets/inventory/loot_rusted_brake_drum.png"),
	"res://props/scavenge_loot/old_exhaust_muffler.tscn": preload("res://assets/inventory/loot_old_exhaust_muffler.png"),
	"res://props/scavenge_loot/dented_paint_bucket.tscn": preload("res://assets/inventory/loot_dented_paint_bucket.png"),
	"res://props/scavenge_loot/discarded_electric_iron.tscn": preload("res://assets/inventory/loot_discarded_electric_iron.png"),
	"res://props/oil_barrel.tscn": preload("res://assets/inventory/oil_barrel.png"),
	"res://props/battery.tscn": preload("res://assets/inventory/battery.png"),
	"res://props/battery_large.tscn": preload("res://assets/inventory/battery_large.png"),
	"res://props/wheel.tscn": preload("res://assets/inventory/wheel.png"),
	"res://props/gas_can.tscn": preload("res://assets/inventory/gas_can.png"),
	"res://props/gas_can_empty.tscn": preload("res://assets/inventory/gas_can_empty.png"),
	"res://props/engine_standard.tscn": preload("res://assets/inventory/engine_standard.png"),
	"res://props/engine_upgraded.tscn": preload("res://assets/inventory/engine_upgraded.png"),
	"res://props/engine_repair_kit.tscn": preload("res://assets/inventory/engine_repair_kit.png"),
	"res://props/recovery_jack.tscn": preload("res://assets/inventory/recovery_jack.png"),
	"res://props/flashlight.tscn": preload("res://assets/inventory/flashlight.png"),
	"res://props/electronic_compass.tscn": preload("res://assets/inventory/electronic_compass.png"),
	"res://props/field_terminal.tscn": preload("res://assets/inventory/field_terminal.png"),
	"res://props/shortwave_radio.tscn": preload("res://assets/inventory/shortwave_radio.png"),
	"res://props/corpse.tscn": preload("res://assets/inventory/corpse.png"),
	"res://props/printed_player.tscn": preload("res://assets/inventory/corpse_player.png"),
	"res://equipment/side_door_ladder.tscn": preload("res://assets/inventory/side_door_ladder.png"),
	"res://equipment/roof_ladder.tscn": preload("res://assets/inventory/roof_ladder.png"),
	"res://equipment/dispatch_speaker.tscn": preload("res://assets/inventory/dispatch_speaker.png"),
	"res://equipment/cabin_light_strip.tscn": preload("res://assets/inventory/cabin_light_strip.png"),
	"res://equipment/tablet_screen.tscn": preload("res://assets/inventory/tablet_screen.png"),
	"res://equipment/training_terminal.tscn": preload("res://assets/inventory/tablet_screen.png"),
	"res://equipment/driver_seat.tscn": preload("res://assets/inventory/driver_seat.png"),
	"res://equipment/bed.tscn": preload("res://assets/inventory/bed.png"),
	"res://equipment/crafting_station.tscn": preload("res://assets/inventory/crafting_station.png"),
	"res://equipment/fuel_port.tscn": preload("res://assets/inventory/fuel_port.png"),
	"res://equipment/item_box.tscn": preload("res://assets/inventory/item_box.png"),
	"res://equipment/scrapper.tscn": preload("res://assets/inventory/scrapper.png"),
	"res://rv/battery_socket.tscn": preload("res://assets/inventory/battery_socket.png"),
}

const PLAYER_CORPSE: Texture2D = preload("res://assets/inventory/corpse_player.png")

static func texture_for(scene_path: String, state: Dictionary = {}) -> Texture2D:
	if scene_path == "res://props/corpse.tscn" and state.get("corpse", {}).get("kind", "") == "player":
		return PLAYER_CORPSE
	return ICONS.get(scene_path, FALLBACK)
