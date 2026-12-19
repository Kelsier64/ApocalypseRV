extends RefCounted
class_name RoutePressureSample
## XZ-only pressure input. Deviation pressure is disabled in the open world
## until its new rule is designed; this keeps the old state machine fed with
## well-formed values. Progress is the horizontal distance from the opening.
const ROUTE_CLEARANCE := 12.0

static func sample(field: WorldField, point: Vector3) -> Dictionary:
	if field == null or not point.is_finite(): return {}
	var road := field.road_query(point.x, point.z)
	var offset := maxf(0.0, float(road.distance) - float(road.width) * 0.5)
	var outward := Vector3(point.x, 0.0, point.z)
	var progress := outward.length()
	var backward_direction := -outward.normalized() if progress > 0.001 else Vector3.BACK
	var forest_direction := backward_direction
	if road.has("direction"):
		var along: Vector2 = road.direction
		forest_direction = Vector3(-along.y, 0.0, along.x)
	var result := {"progress": progress, "forest_offset": offset,
		"exempt": false, "progress_valid": offset <= RoutePressureState.FOREST_SAFE,
		"danger_direction": forest_direction if offset > RoutePressureState.FOREST_START else backward_direction,
		"forest_direction": forest_direction, "backward_direction": backward_direction,
		"reason": "forest" if offset > RoutePressureState.FOREST_START else ""}
	for site: Dictionary in field.sites_near(point, ROUTE_CLEARANCE):
		if site.plan.distance_to(Vector2(point.x, point.z)) > ROUTE_CLEARANCE: continue
		result.exempt = true
		result.progress_valid = true
		result.reason = ""
	return result
