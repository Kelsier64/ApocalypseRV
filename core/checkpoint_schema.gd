extends RefCounted
class_name CheckpointSchema
## Limits bound decoding and traversal, not inventory capacity.
const MAX_BYTES := 256 * 1024 * 1024
const MAX_ENTRIES := 1000000

static func valid_transform(value: Variant) -> bool:
	return value is Transform3D and value.is_finite() and is_finite(value.basis.determinant()) and absf(value.basis.determinant()) > 0.000001

static func vector(value: Variant) -> bool:
	return value is Vector3 and value.is_finite()

static func player_body_error(player: Dictionary) -> String:
	if not PlayerBodyState.valid_state(player.get("body")): return "player.body"
	if player.get("health", 0.0) > 0.0 and not player.body.present[&"head"]:
		return "player.body.head"
	return ""

static func physics(value: Variant, require_freeze := false) -> bool:
	if not value is Dictionary or not value.has_all(["mode", "layer", "mask", "linear", "angular"]): return false
	return value.mode is int and value.mode in [0, 1] and value.layer is int and value.layer >= 0 and value.layer <= 0xffffffff and value.mask is int and value.mask >= 0 and value.mask <= 0xffffffff and vector(value.linear) and vector(value.angular) and (not require_freeze or value.get("freeze") is bool)

static func bounded(value: Variant, depth := 0, budget: Array = [MAX_ENTRIES]) -> bool:
	budget[0] -= 1
	if budget[0] < 0 or depth > 32: return false
	if value is Object: return false
	if value is Array or value is Dictionary:
		if value.size() > MAX_ENTRIES: return false
		for key in value:
			if value is Dictionary:
				# GDScript dot assignment also creates StringName keys.
				if not key is String and not key is StringName and not key is int and not key is Vector2i: return false
				if not bounded(value[key], depth + 1, budget): return false
			elif not bounded(key, depth + 1, budget): return false
	return true

static func profile_error(data: Dictionary) -> String:
	var defaults := WorldProfile.new()
	var constants := ["chunk_length", "terrain_step"]
	var integers := ["generation_version", "stream_radius", "region_size", "relay_group_side"]
	var numbers := ["wilderness_share", "trunk_share", "connected_density", "wild_density", "decoration_density"]
	var strings := ["biome_tag", "opening_shelter"]
	var fields: Array = constants + integers + numbers + strings
	if data.size() != fields.size() or not data.has_all(fields): return "profile.fields"
	for key in constants:
		if data[key] != defaults.get(key): return "profile." + key
	for key in integers:
		if not data[key] is int: return "profile." + key
	for key in numbers:
		if not VehicleSnapshot._number(data[key]): return "profile." + key
	for key in strings:
		if not data[key] is String: return "profile." + key
	if data.generation_version != WorldProfile.CURRENT_GENERATION: return "profile.generation_version"
	# F6 saves only the production opening; other scenes start elsewhere.
	if data.opening_shelter != defaults.opening_shelter_id(): return "profile.opening_shelter"
	var profile := WorldProfile.new()
	for key in data: profile.set(key, data[key])
	var geometry_error := profile.validation_error()
	return "" if geometry_error.is_empty() else "profile." + geometry_error

static func tutorial_error(value: Variant) -> String:
	return preload("res://world/tutorial_shelter/orientation_controller.gd").validation_error(value)

static func orientation_phase_error(start_state: Dictionary) -> String:
	var tutorial: Dictionary = start_state.tutorial
	var phase: String = start_state.phase
	if tutorial.status == "completed" and phase not in ["started", "sealed"]: return "status.phase"
	if phase in ["started", "sealed"] and not tutorial.departure_started: return "departure_started.phase"
	if tutorial.status == "active" and phase in ["started", "sealed"]: return "status.phase"
	return ""

static func poi_error(value: Variant, path := "poi") -> String:
	if not value is Dictionary: return path
	for id in value:
		var entry: Variant = value[id]
		var prefix: String = path + "." + str(id)
		if not id is String or not entry is Dictionary or not entry.get("actors") is Array: return prefix
		if entry.has("layout"):
			if not entry.layout is Dictionary or not entry.layout.get("profile") is String: return prefix + ".layout.profile"
			var profile := InteriorProfiles.get_profile(StringName(entry.layout.profile))
			if profile == null: return prefix + ".layout.profile"
			var layout_error := InteriorLayout.validate(entry.layout, profile)
			if not layout_error.is_empty(): return prefix + "." + layout_error
			if not entry.get("explored") is Array: return prefix + ".progress"
			var seen: Array[String] = []
			for room_id in entry.explored:
				if not room_id is String or room_id in seen: return prefix + ".explored"
				var found := false
				for room: Dictionary in entry.layout.rooms:
					if room.id == room_id: found = true
				if not found: return prefix + ".explored"
				seen.append(room_id)
		else:
			return prefix + ".missing_layout"
		var profile_id := StringName(entry.layout.profile)
		var content_error := MegashelterInteriorContent.validate_content(entry) if profile_id == &"megashelter" \
			else _bunker_content_error(entry, InteriorProfiles.content_version(profile_id))
		if not content_error.is_empty(): return prefix + "." + content_error
		if InteriorProfiles.is_passive(profile_id):
			if not entry.content.cargo_id.is_empty() or not entry.content.cargo_room.is_empty(): return prefix + ".content.cargo"
			for actor in entry.actors:
				if actor is Dictionary and actor.get("kind") == "monster": return prefix + ".actors.monster"
		for i in range(entry.actors.size()):
			var actor: Variant = entry.actors[i]
			var actor_path := prefix + ".actors[%d]" % i
			var actor_error := WorldActorSnapshot.validation_error(actor, actor_path)
			if not actor_error.is_empty(): return actor_error
			var bunker_raker: bool = entry.layout.profile == "bunker" and actor.scene == "res://enemies/raker.tscn" and actor.has("id")
			if bunker_raker and not BunkerContent.valid_raker_behavior(actor.get("raker_behavior"), entry.layout):
				return actor_path + ".raker_behavior"
			if actor.has("raker_behavior") and not bunker_raker: return actor_path + ".raker_behavior"
		var graph_error := WorldActorSnapshot.graph_error(entry.actors)
		if not graph_error.is_empty(): return prefix + "." + graph_error
		if not ItemState.unique_ids(entry, {}): return prefix + ".duplicate_id"
	return ""

static func _bunker_content_error(entry: Dictionary, version: int) -> String:
	if not entry.has("content"): return "missing_content"
	var content: Variant = entry.content
	if not content is Dictionary or content.get("version") != version or not content.get("version") is int: return "content.version"
	if not content.get("cargo_id") is String or not content.get("cargo_room") is String: return "content.cargo"
	if entry.layout.profile == "bunker":
		var powered: Variant = content.get("powered_floors")
		if not powered is Array: return "content.powered_floors"
		var floor_limit := mini(2, InteriorLayout.floor_count(entry.layout))
		for level in powered:
			if not level is int or level < 0 or level >= floor_limit or powered.count(level) != 1:
				return "content.powered_floors"
	var room_exists := false
	for room: Dictionary in entry.layout.rooms:
		if room.id == content.cargo_room: room_exists = true
	if content.cargo_id.is_empty() != content.cargo_room.is_empty() or (not content.cargo_id.is_empty() and not room_exists): return "content.room"
	var barrel_rooms: Variant = content.get("barrel_rooms")
	if not barrel_rooms is Array: return "content.barrel_rooms"
	var seen: Array[String] = []
	for id in barrel_rooms:
		if not id is String or id in seen or entry.layout.profile != "bunker": return "content.barrel_rooms"
		var index: int = entry.layout.rooms.find_custom(func(room): return room.id == id)
		if index < 1 or entry.layout.rooms[index].definition not in ["hall_02", "large_01"]: return "content.barrel_rooms"
		seen.append(id)
	return ""

static func yields_valid(value: Variant) -> bool:
	if not value is Dictionary: return false
	for key in value:
		if not key is String or not value[key] is Vector2 or not value[key].is_finite() or value[key].x < 0 or value[key].y < value[key].x: return false
	return true
