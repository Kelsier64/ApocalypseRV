extends RefCounted
class_name SaveSceneCatalog
## Save files can only instantiate trusted gameplay scenes.
const PROPS := ["scrap", "oil_barrel", "battery", "battery_large", "wheel", "gas_can", "gas_can_empty", "engine_standard", "engine_upgraded", "engine_repair_kit", "recovery_jack", "flashlight", "electronic_compass", "field_terminal", "shortwave_radio", "corpse", "pistol", "pistol_ammo", "printed_player",
	"scavenge_loot/copper_wire_spool", "scavenge_loot/broken_shortwave_radio", "scavenge_loot/salvaged_motor", "scavenge_loot/medical_tin", "scavenge_loot/industrial_valve", "scavenge_loot/enamel_kettle",
	"scavenge_loot/bent_steel_plate", "scavenge_loot/broken_pipe_elbow", "scavenge_loot/rusted_brake_drum", "scavenge_loot/old_exhaust_muffler", "scavenge_loot/dented_paint_bucket", "scavenge_loot/discarded_electric_iron",
	"medical/bandage", "medical/first_aid_kit", "medical/painkillers",
	"lighting/road_flare", "lighting/chemical_lightstick",
	"repair/duct_tape", "repair/tire_patch_kit",
	"food/canned_food", "food/energy_bar", "food/beef_jerky",
	"food/military_ration", "food/canned_peaches", "food/instant_coffee"]
const DEVICES := ["side_door_ladder", "roof_ladder", "cabin_light_strip", "dispatch_speaker", "tablet_screen", "training_terminal", "driver_seat", "crafting_station", "fuel_port", "item_box", "scrapper", "bed"]
static var _verified: Dictionary = {}

static func resolve(path: Variant, kind: String) -> PackedScene:
	if not path is String: return null
	var allowed := false
	match kind:
		"item", "Item":
			allowed = path == "res://rv/battery_socket.tscn" or path in PROPS.map(func(id): return "res://props/" + id + ".tscn") or path in DEVICES.map(func(id): return "res://equipment/" + id + ".tscn")
		"monster": allowed = path in ["res://enemies/raker.tscn", "res://enemies/crawler.tscn", "res://enemies/reverse_crawler.tscn", "res://enemies/barrel_man.tscn", "res://enemies/slender_speaker/slender_speaker.tscn"]
		"vehicle": allowed = path == "res://rv/chassis.tscn"
	if not allowed: return null
	var key: String = kind + ":" + path
	if _verified.has(key): return _verified[key]
	var scene := load(path) as PackedScene
	if scene == null: return null
	var node := scene.instantiate()
	var valid := (kind in ["item", "Item"] and node is Item) or (kind == "monster" and node is Monster) or (kind == "vehicle" and node is Chassis)
	node.free()
	if not valid: return null
	_verified[key] = scene
	return scene
