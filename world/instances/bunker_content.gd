extends RefCounted
class_name BunkerContent
## Persistent content state and Raker tuning for an isolated bunker.
const VERSION := 4
const BEHAVIOR: BunkerEncounterRules = preload("res://world/instances/catalog/bunker/behavior.tres")


static func empty(profile_id: StringName = &"bunker") -> Dictionary:
	var content := {"version": InteriorProfiles.content_version(profile_id), "cargo_id": "", "cargo_room": "", "barrel_rooms": []}
	if profile_id == &"bunker": content["powered_floors"] = []
	return content


static func configure_monster(enemy: Monster) -> void:
	if not enemy is Raker: return
	enemy.requires_sight = true
	enemy.detection_range = 10.0
	enemy.lose_interest_range = 16.0
	enemy.wander_min_distance = 2.0
	enemy.wander_max_distance = 4.0


static func patrol_neighbors(layout: Dictionary, index: int) -> Array[int]:
	var neighbors: Array[int] = []
	var floor_height: float = layout.rooms[index].transform.origin.y
	for edge: Vector2i in layout.edges:
		var other := edge.y if edge.x == index else edge.x if edge.y == index else -1
		if other <= 0 or not is_equal_approx(layout.rooms[other].transform.origin.y, floor_height): continue
		if InteriorLayout.definition(layout, other).role == &"stairs": continue
		neighbors.append(other)
	return neighbors


static func valid_raker_behavior(state: Variant, layout: Dictionary) -> bool:
	if not state is Dictionary or not state.get("home") is int or not state.get("patrol") is int or not state.get("dormant") is bool:
		return false
	if state.home <= 0 or state.home >= layout.rooms.size(): return false
	return state.patrol == -1 or (not state.dormant and state.patrol in patrol_neighbors(layout, state.home))
