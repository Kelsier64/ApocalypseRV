extends RefCounted
class_name ScavengeLoot
## Fresh generic scrap opportunities share this pool; saved actors keep their scene.
const LEGACY := "res://props/scrap.tscn"
const CIRCUIT_BOARD_RACK := "res://props/scavenge_loot/circuit_board_rack.tscn"
const BULKY_SALVAGE := [
	CIRCUIT_BOARD_RACK,
	"res://props/scavenge_loot/plastic_water_drum.tscn",
	"res://props/scavenge_loot/vending_machine_core.tscn",
]
const SCENES := [LEGACY,
	"res://props/scavenge_loot/bent_steel_plate.tscn",
	"res://props/scavenge_loot/broken_pipe_elbow.tscn",
	"res://props/scavenge_loot/rusted_brake_drum.tscn",
	"res://props/scavenge_loot/old_exhaust_muffler.tscn",
	"res://props/scavenge_loot/dented_paint_bucket.tscn",
	"res://props/scavenge_loot/discarded_electric_iron.tscn"]
static func scene_for(source_key: String) -> String:
	# A stable opportunity key owns the variant; never consume the caller's RNG.
	return SCENES[posmod(("scavenge_loot:" + source_key).hash(), SCENES.size())]

static func item_name(scene_path: String) -> String:
	var scene := load(scene_path if scene_path in SCENES else LEGACY) as PackedScene
	if scene == null: return ""
	var node := scene.instantiate()
	var display_name := ""
	if node is Item:
		display_name = node.definition.display_name if node.definition != null else node.item_name
	node.free()
	return display_name

static func bottom_offset(item: Item, legacy_offset: float) -> float:
	if item.scene_file_path == LEGACY or item.scene_file_path not in SCENES: return legacy_offset
	return -item.get_placement_bounds().position.y

static func marker_transform(item: Item, authored: Transform3D) -> Transform3D:
	# Existing markers locate the centre of the original 0.3 m scrap cube.
	var result := authored
	result.origin += authored.basis.y * (bottom_offset(item, 0.15) - 0.15)
	return result
