extends RefCounted
class_name SaveSceneCatalog
## Save files can only instantiate trusted gameplay scenes.
const PROPS := ["scrap", "oil_barrel", "strike_dud", "battery", "battery_large", "wheel", "gas_can", "gas_can_empty", "engine_standard", "engine_upgraded", "engine_repair_kit", "recovery_jack", "ground_anchor", "flashlight", "electronic_compass", "survey_tablet", "field_terminal", "corpse", "pistol", "pistol_ammo", "printed_player",
	"scavenge_loot/copper_wire_spool", "scavenge_loot/broken_shortwave_radio", "scavenge_loot/salvaged_motor", "scavenge_loot/medical_tin", "scavenge_loot/industrial_valve", "scavenge_loot/enamel_kettle", "scavenge_loot/field_pot", "scavenge_loot/field_ladle",
	"scavenge_loot/bent_steel_plate", "scavenge_loot/broken_pipe_elbow", "scavenge_loot/rusted_brake_drum", "scavenge_loot/old_exhaust_muffler", "scavenge_loot/dented_paint_bucket", "scavenge_loot/discarded_electric_iron",
	"scavenge_loot/corroded_car_battery", "scavenge_loot/alternator", "scavenge_loot/seat_cushion", "scavenge_loot/cracked_headlight",
	"scavenge_loot/bald_tire", "scavenge_loot/extension_cord", "scavenge_loot/cleaning_supplies_jug", "scavenge_loot/propane_tank",
	"scavenge_loot/plastic_water_drum", "scavenge_loot/field_telephone", "scavenge_loot/empty_ammo_crate", "scavenge_loot/gas_mask",
	"scavenge_loot/military_radio_pack", "scavenge_loot/circuit_board_rack", "scavenge_loot/pharmacy_bottles", "scavenge_loot/cash_register",
	"scavenge_loot/vending_machine_core",
	"medical/bandage", "medical/first_aid_kit", "medical/painkillers",
	"lighting/road_flare", "lighting/chemical_lightstick",
	"repair/duct_tape", "repair/tire_patch_kit",
	"tomato_seeds", "food/tomatoes",
	"food/canned_food", "food/energy_bar", "food/beef_jerky",
	"food/military_ration", "food/canned_peaches", "food/instant_coffee"]
const DEVICES := ["survey_antenna", "recovery_winch", "side_door_ladder", "roof_ladder", "cabin_light_strip", "dispatch_speaker", "dispatch_screen", "tablet_screen", "training_terminal", "driver_seat", "crafting_station", "fuel_port", "item_box", "scrapper", "bed", "rest_chair", "plant_pot", "charging_dock"]
const MONSTERS := ["res://enemies/raker.tscn", "res://enemies/crawler.tscn", "res://enemies/reverse_crawler.tscn", "res://enemies/barrel_man.tscn", "res://enemies/slender_speaker/slender_speaker.tscn", "res://enemies/lighthouse_giant/lighthouse_giant.tscn", BlackApparition.SCENE_PATH, Overprint.SCENE_PATH, BronzeStatue.SCENE_PATH]
static var _verified: Dictionary = {}

static func item_scene_paths() -> Array[String]:
	var paths: Array[String] = ["res://rv/battery_socket.tscn"]
	for id: String in PROPS: paths.append("res://props/%s.tscn" % id)
	for id: String in DEVICES: paths.append("res://equipment/%s.tscn" % id)
	return paths

static func resolve(path: Variant, kind: String) -> PackedScene:
	if not path is String: return null
	var allowed := false
	match kind:
		"item", "Item":
			allowed = path in item_scene_paths()
		"monster": allowed = path in MONSTERS
		"vehicle": allowed = path == "res://rv/chassis.tscn"
	if not allowed: return null
	var key: String = kind + ":" + path
	if _verified.has(key): return _verified[key]
	var scene := load(path) as PackedScene
	if scene == null: return null
	var node := scene.instantiate()
	var valid := (kind in ["item", "Item"] and node is Item) or (kind == "monster" and (node is Monster or node is BlackApparition or node is Overprint)) or (kind == "vehicle" and node is Chassis)
	node.free()
	if not valid: return null
	_verified[key] = scene
	return scene
