extends RefCounted
class_name InteriorProfiles
## Resolve only registered profiles; saved data cannot select arbitrary resources.
const BUNKER: InteriorProfile = preload("res://world/instances/catalog/bunker.tres")
const PASSIVE_CONTENT_VERSION := 2
const STAIR_DESTINATIONS := {
	&"bunker": {"weight": 75, "suffix": ":bunker", "title": "BUNKER"},
	&"bunker_dark_column_hall": {"weight": 25, "suffix": ":column-hall", "title": "COLUMN HALL"},
}

static func get_profile(id: StringName) -> InteriorProfile:
	if id == &"bunker": return BUNKER
	var path := profile_path(id)
	return load(path) as InteriorProfile if not path.is_empty() else null

static func profile_path(id: StringName) -> String:
	match id:
		&"bunker": return BUNKER.resource_path
		&"megashelter": return "res://world/instances/catalog/megashelter.tres"
		&"megashelter_stairwell": return "res://world/instances/catalog/megashelter_stairwell.tres"
		&"bunker_stairwell": return "res://world/instances/catalog/bunker_stairwell.tres"
		&"bunker_dark_column_hall": return "res://world/instances/catalog/bunker_dark_column_hall.tres"
	return ""

static func is_passive(id: StringName) -> bool:
	return is_stairwell(id) or id == &"bunker_dark_column_hall"

static func content_version(id: StringName) -> int:
	match id:
		&"bunker": return BunkerContent.VERSION
		&"megashelter": return MegashelterInteriorContent.VERSION
	return PASSIVE_CONTENT_VERSION

static func is_stairwell(id: StringName) -> bool:
	return id in [&"megashelter_stairwell", &"bunker_stairwell"]

static func roll_stair_destination(seed_value: int) -> StringName:
	var total := 0
	for entry: Dictionary in STAIR_DESTINATIONS.values():
		total += entry.weight
	var roll := ("stair-destination:v1:%d" % seed_value).sha256_text().substr(0, 15).hex_to_int() % total
	for destination: StringName in STAIR_DESTINATIONS:
		roll -= STAIR_DESTINATIONS[destination].weight
		if roll < 0: return destination
	return &""
