extends RefCounted
## Local cargo detours supplement the static navigation mesh without changing it.
var active := false
var _path := PackedVector3Array()
var _goal := Vector3.INF
var _next_refresh := 0

## A build is synchronous, so every edge can reuse its query parameters and
## the exact overlap and support results at points it shares with other edges.
class RouteProbe:
	var space: PhysicsDirectSpaceState3D
	var shape_query: PhysicsShapeQueryParameters3D
	var ray_query: PhysicsRayQueryParameters3D
	var body_transform: Transform3D
	var actor_origin: Vector3
	var foot_offset: Vector3
	var room: Dictionary[Vector3, bool] = {}
	var support: Dictionary[Vector3, bool] = {}

	func clear(from: Vector3, to: Vector3) -> bool:
		var transform := body_transform
		transform.origin += from - actor_origin + Vector3.UP * 0.04
		shape_query.transform = transform
		if not room.has(from):
			room[from] = space.intersect_shape(shape_query, 1).is_empty()
		if not room[from]: return false
		if from == to: return true
		shape_query.motion = to - from
		return space.cast_motion(shape_query)[0] >= 0.999

	func supported(point: Vector3) -> bool:
		if not support.has(point):
			var feet := point + foot_offset
			ray_query.from = feet + Vector3.UP * 0.5
			ray_query.to = feet - Vector3.UP * 0.5
			var hit := space.intersect_ray(ray_query)
			support[point] = not hit.is_empty() and not hit.collider is Item and hit.normal.dot(Vector3.UP) > 0.7
		return support[point]

	func walkable_edge(from: Vector3, to: Vector3) -> bool:
		if not clear(from, to): return false
		# A clear capsule sweep alone does not detect missing ground below a route.
		var samples := maxi(1, ceili(from.distance_to(to) / 0.75))
		for index in range(samples + 1):
			if not supported(from.lerp(to, float(index) / samples)): return false
		return true

func direction(actor, destination: Vector3, preferred: Vector3) -> Vector3:
	active = false
	if not actor.is_inside_tree() or actor.body_collision_shape == null or preferred.is_zero_approx(): return preferred
	var origin: Vector3 = actor.global_position
	var offset := destination - origin
	offset.y = 0.0
	var goal := origin + preferred.normalized() * minf(offset.length(), 8.0)
	goal.y = origin.y
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var query := _query(actor, origin)
	var motion := goal - origin
	var overlap := not space.intersect_shape(query, 1).is_empty()
	query.motion = motion
	var fraction: float = space.cast_motion(query)[0]
	if not overlap and fraction >= 0.999:
		_path.clear()
		return preferred
	if not _hits_fixed_item(space, query, motion * minf(1.0, fraction + 0.025)): return preferred
	active = true
	while not _path.is_empty() and origin.distance_to(_path[0]) < 0.22: _path.remove_at(0)
	if _goal.distance_to(goal) > 0.6 or Time.get_ticks_msec() >= _next_refresh or (not _path.is_empty() and not _clear(actor, origin, _path[0])):
		_goal = goal
		_next_refresh = Time.get_ticks_msec() + 500
		_path = _build_blocked_path(actor, origin, goal)
	if _path.is_empty(): return Vector3.ZERO
	return (Vector3(_path[0].x, origin.y, _path[0].z) - origin).normalized()

func _query(actor, origin: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = actor.body_collision_shape.shape
	query.transform = actor.body_collision_shape.global_transform
	query.transform.origin += origin - actor.global_position + Vector3.UP * 0.04
	query.collision_mask = actor.collision_mask
	var excluded: Array[RID] = [actor.get_rid()]
	if is_instance_valid(actor.target_player): excluded.append(actor.target_player.get_rid())
	query.exclude = excluded
	return query

func _clear(actor, from: Vector3, to: Vector3) -> bool:
	var query := _query(actor, from)
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	if not space.intersect_shape(query, 1).is_empty(): return false
	query.motion = to - from
	return space.cast_motion(query)[0] >= 0.999

func _hits_fixed_item(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, offset: Vector3) -> bool:
	query.transform.origin += offset
	query.motion = Vector3.ZERO
	for hit in space.intersect_shape(query, 8):
		var owner := hit.collider as Node
		while owner != null:
			if owner is Item:
				if owner.is_fixed and not owner.presentation_only and owner.get_connected_rv() == null: return true
				break
			owner = owner.get_parent()
	return false

func _build_blocked_path(actor, origin: Vector3, goal: Vector3) -> PackedVector3Array:
	var graph := AStar3D.new()
	graph.add_point(0, origin)
	graph.add_point(1, goal)
	var shape_bounds: AABB = actor.body_collision_shape.transform * actor.body_collision_shape.shape.get_debug_mesh().get_aabb()
	var margin := maxf(shape_bounds.size.x, shape_bounds.size.z) * 0.5 + 0.22
	var min_item_top: float = actor.body_collision_shape.global_position.y - shape_bounds.size.y * 0.5
	var probe := RouteProbe.new()
	probe.space = actor.get_world_3d().direct_space_state
	probe.shape_query = _query(actor, origin)
	probe.ray_query = PhysicsRayQueryParameters3D.new()
	probe.ray_query.collision_mask = actor.collision_mask
	probe.ray_query.exclude = [actor.get_rid()]
	probe.body_transform = actor.body_collision_shape.global_transform
	probe.actor_origin = origin
	probe.foot_offset = Vector3.UP * shape_bounds.position.y
	var item_count := 0
	for item in actor.get_tree().get_nodes_in_group(Groups.ITEMS):
		if not item is Item or not item.is_fixed or item.presentation_only or not WorldEntities.same_world(actor, item) or item.get_connected_rv() != null: continue
		var bounds: AABB = item.global_transform * item.get_placement_bounds()
		if bounds.end.y < min_item_top: continue
		var center := bounds.get_center()
		if Vector2(center.x - origin.x, center.z - origin.z).length() > 10.0: continue
		for x in [bounds.position.x - margin, bounds.end.x + margin]:
			for z in [bounds.position.z - margin, bounds.end.z + margin]:
				var point := Vector3(x, origin.y, z)
				if probe.clear(point, point) and probe.supported(point): graph.add_point(graph.get_available_point_id(), point)
		item_count += 1
		if item_count >= 12: break
	var ids := graph.get_point_ids()
	for index in ids.size():
		var from := graph.get_point_position(ids[index])
		for next in range(index + 1, ids.size()):
			# direction() has already checked the direct edge against this space.
			if (ids[index] == 0 and ids[next] == 1) or (ids[index] == 1 and ids[next] == 0): continue
			if probe.walkable_edge(from, graph.get_point_position(ids[next])):
				graph.connect_points(ids[index], ids[next])
	var route := graph.get_point_path(0, 1)
	if not route.is_empty(): route.remove_at(0)
	return route
