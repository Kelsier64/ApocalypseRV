extends RefCounted
class_name TreeImpact
## Actual chassis contacts only; scenery never scans the world each frame.

const HIT_SOUND: SoundEvent = preload("res://assets/audio/events/rv/tree_hit.tres")
# Chassis-local front bumper, where trunk contacts happen.
const BUMPER_POSITION := Vector3(0, 0.8, -6.2)
const MIN_SPEED := 3.0
const SPEED_RETAINED := 0.85
const SHRUB_LAYER := 1 << 2
const SHRUB_ROWS := 28

static func forest_id(key: Vector2i, index: int) -> String:
	return "forest:%d:%d:%d" % [key.x, key.y, index]

static func shrub_id(key: Vector2i, index: int) -> String:
	return "shrub:%d:%d:%d" % [key.x, key.y, index]

static func roadside_id(point: Vector3) -> String:
	return "roadside:%.4f:%.4f" % [point.x, point.z]

static func valid_ledger(value: Variant) -> bool:
	if not value is Dictionary or value.size() > 20000: return false
	for key in value:
		if not key is String or key.length() > 96: return false
		var parts: PackedStringArray = key.split(":")
		if parts.is_empty(): return false
		if parts[0] == "forest" or parts[0] == "shrub":
			if parts.size() != 4: return false
			for i in range(1, 4):
				if not parts[i].is_valid_int() or str(parts[i].to_int()) != parts[i]: return false
			var limit := ForestStands.MAX_TREES if parts[0] == "forest" else SHRUB_ROWS * 6
			if absi(parts[1].to_int()) > 1000000 or absi(parts[2].to_int()) > 1000000: return false
			if parts[3].to_int() < 0 or parts[3].to_int() >= limit: return false
		elif parts[0] == "roadside":
			if parts.size() != 3: return false
			if not parts[1].is_valid_float() or not parts[2].is_valid_float(): return false
			if not is_finite(parts[1].to_float()) or not is_finite(parts[2].to_float()): return false
		else: return false
		if not value[key] is bool or not value[key]: return false
	return true

## Share of speed the RV keeps after knocking this target down. Light props
## declare their own `vehicle_speed_retained`; trunks use the default.
static func retained_for(target: Node) -> float:
	if target != null and target.get("vehicle_speed_retained") != null: return float(target.get("vehicle_speed_retained"))
	return SPEED_RETAINED

static func target_for(collider: Node) -> Node:
	var target := collider
	while target != null and not target.has_method("vehicle_tree_impact"):
		target = target.get_parent()
	return target

static func hit(rv: Chassis, collider: Node, shape_index: int, velocity: Vector3, normal: Vector3) -> bool:
	if not velocity.is_finite() or not normal.is_finite() or absf(normal.y) > 0.65: return false
	var speed := velocity.slide(Vector3.UP).length()
	# Rounded bumper/side contacts can approach a trunk obliquely. Do not let
	# the solver brake a driving RV to zero before a frontal normal appears.
	if speed < MIN_SPEED or -velocity.dot(normal.normalized()) < 0.1: return false
	var target := target_for(collider)
	if target == null or not target.vehicle_tree_impact(shape_index, velocity, rv.global_position): return false
	# Durability is settled by Chassis after its final yielding velocity, so a
	# solver's temporary hard stop cannot be mistaken for a heavy impact.
	rv.feedback(HIT_SOUND, BUMPER_POSITION)
	return true

static func topple(node: Node3D, direction: Vector3, vehicle_position: Vector3 = Vector3.INF) -> void:
	TreeFall.spawn(node, direction, vehicle_position)

static func navigation_changed(chunk: ChunkGenerator, point: Vector3, tree_id: String = "") -> void:
	chunk.request_navigation_rebuild(tree_id)
	var generator := chunk.get_parent()
	if generator.has_method("tree_navigation_changed"):
		generator.tree_navigation_changed(chunk, point, tree_id)
