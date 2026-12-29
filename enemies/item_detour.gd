extends RefCounted
## Local cargo detours supplement the static navigation mesh without changing it.

## How far along a navigation route to look for items in the way.
const ROUTE_LOOK := 3.0
## How far past an item to look for a free place to rejoin the route.
const ROUTE_REJOIN := 5.0
const REJOIN_STEP := 0.3
## Items this close to the one in the way take part in the same detour.
const CLUSTER_REACH := 3.0
const CLUSTER_SIZE := 6
## A loose item no higher than this above the feet is stepped over.
const STEP_OVER := 0.5
## A detour is planned again after this long, or when the target moves this far.
const DETOUR_MSEC := 3000
const DESTINATION_SHIFT := 1.5

var active := false
var _path := PackedVector3Array()
var _goal := Vector3.INF
var _next_refresh := 0
var _expires := 0
var _destination := Vector3.INF
var _blocker: Node3D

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

## route holds the coming points of a navigation path, at the height of the
## actor's origin. With it, any item on the route is walked around and the detour
## ends back on the route. So is furniture, because the mesh takes a bench for a
## step. Without it, only fixed items on the straight line count.
func direction(actor, destination: Vector3, preferred: Vector3, route := PackedVector3Array()) -> Vector3:
	active = false
	if not actor.is_inside_tree() or actor.body_collision_shape == null or preferred.is_zero_approx(): return preferred
	var origin: Vector3 = actor.global_position
	if not route.is_empty(): return _along_route(actor, origin, destination, preferred, route)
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
		_blocker = null
		_goal = goal
		_next_refresh = Time.get_ticks_msec() + 500
		_path = _build_blocked_path(actor, origin, goal)
	if _path.is_empty(): return Vector3.ZERO
	return (Vector3(_path[0].x, origin.y, _path[0].z) - origin).normalized()

func is_following() -> bool:
	return not _path.is_empty()

## A detour is followed to its end. The navigation path still leads through the
## item, so judging it again halfway round would turn the actor back.
func _along_route(actor, origin: Vector3, destination: Vector3, preferred: Vector3, route: PackedVector3Array) -> Vector3:
	var now := Time.get_ticks_msec()
	if not _path.is_empty():
		while not _path.is_empty() and _flat_distance(origin, _path[0]) < 0.22: _path.remove_at(0)
		if _path.is_empty():
			actor.nav_has_target = false
			return preferred
		if now >= _expires or _destination.distance_to(destination) > DESTINATION_SHIFT \
			or not _clear(actor, _free_start(actor, origin, _path[0]), _path[0]): _path.clear()
	if _path.is_empty():
		var goal := _rejoin_point(actor, origin, route)
		if goal == Vector3.INF: return preferred
		active = true
		# Standing still would hide a sealed way from the stuck recovery.
		if _goal.distance_to(goal) < 0.6 and now < _next_refresh: return preferred
		_goal = goal
		_destination = destination
		_next_refresh = now + 500
		_expires = now + DETOUR_MSEC
		_path = _build_blocked_path(actor, _free_start(actor, origin, goal), goal, true)
		if _path.is_empty(): return preferred
	active = true
	if _path.size() > 1 and _clear(actor, origin, _path[1]): _path.remove_at(0)
	return (_path[0] - origin).slide(Vector3.UP).normalized()

## The first free point of the route behind an item that blocks it, or INF when
## no item is in the way.
func _rejoin_point(actor, origin: Vector3, route: PackedVector3Array) -> Vector3:
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	var from := origin
	var left := ROUTE_LOOK
	for index in route.size():
		var to := from.move_toward(route[index], left)
		var query := _query(actor, from)
		query.motion = to - from
		var fraction: float = space.cast_motion(query)[0]
		_blocker = _route_blocker(actor, space, query, query.motion * minf(1.0, fraction + 0.025)) if fraction < 0.999 else null
		if _blocker != null:
			return _free_point(actor, space, from.lerp(to, fraction), index, route)
		left -= from.distance_to(to)
		if left <= 0.01: break
		from = route[index]
	return Vector3.INF

func _free_point(actor, space: PhysicsDirectSpaceState3D, from: Vector3, index: int, route: PackedVector3Array) -> Vector3:
	var left := ROUTE_REJOIN
	var point := from
	while left > 0.0 and index < route.size():
		if from.distance_to(route[index]) < 0.01:
			index += 1
			continue
		var next := from.move_toward(route[index], REJOIN_STEP)
		left -= from.distance_to(next)
		from = next
		point = from
		# The mesh runs over benches and tabletops. Rejoin beside them.
		if not _blocker is Item: point.y = actor.global_position.y
		if space.intersect_shape(_query(actor, point), 1).is_empty(): return point
	return point

## A body pressed against an obstacle overlaps it. Plan from the free spot beside
## it that lies closest to the goal.
func _free_start(actor, origin: Vector3, goal: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = actor.get_world_3d().direct_space_state
	if space.intersect_shape(_query(actor, origin), 1).is_empty(): return origin
	for reach: float in [0.08, 0.16, 0.3]:
		var best := Vector3.INF
		for index in 8:
			var point := origin + Vector3.RIGHT.rotated(Vector3.UP, TAU * index / 8.0) * reach
			if point.distance_squared_to(goal) < best.distance_squared_to(goal) and space.intersect_shape(_query(actor, point), 1).is_empty(): best = point
		if best != Vector3.INF: return best
	return origin

## Loose items too low to matter are stepped over from then on.
func _route_blocker(actor, space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D, offset: Vector3) -> Node3D:
	var shape: CollisionShape3D = actor.body_collision_shape
	var feet := query.transform.origin.y + offset.y + (shape.transform * shape.shape.get_debug_mesh().get_aabb()).position.y - shape.position.y
	query.transform.origin += offset
	query.motion = Vector3.ZERO
	for hit in space.intersect_shape(query, 8):
		var owner := hit.collider as Node
		while owner != null:
			if owner is Item:
				if owner.presentation_only or owner.get_connected_rv() != null: break
				if owner.is_fixed or _bounds(owner).end.y - feet > STEP_OVER: return owner
				actor.add_collision_exception_with(owner)
				break
			if owner.has_meta(&"placement"): return owner
			owner = owner.get_parent()
	return null

func _flat_distance(from: Vector3, to: Vector3) -> float:
	return (to - from).slide(Vector3.UP).length()

func _query(actor, origin: Vector3) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = actor.body_collision_shape.shape
	query.transform = actor.body_collision_shape.global_transform
	query.transform.origin += origin - actor.global_position + Vector3.UP * 0.04
	query.collision_mask = actor.collision_mask
	var excluded: Array[RID] = [actor.get_rid()]
	if is_instance_valid(actor.target_player): excluded.append(actor.target_player.get_rid())
	for body in actor.get_collision_exceptions():
		if is_instance_valid(body): excluded.append(body.get_rid())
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

static func _bounds(obstacle: Node3D) -> AABB:
	return obstacle.global_transform * (obstacle.get_placement_bounds() if obstacle is Item else obstacle.get_meta(&"placement").bounds)

func _build_blocked_path(actor, origin: Vector3, goal: Vector3, on_route := false) -> PackedVector3Array:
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
	probe.actor_origin = actor.global_position
	probe.foot_offset = Vector3.UP * shape_bounds.position.y
	var obstacles: Array[AABB] = []
	if on_route: obstacles.append(_bounds(_blocker))
	var center := obstacles[0].get_center() if on_route else origin
	var reach := CLUSTER_REACH if on_route else 10.0
	for item in actor.get_tree().get_nodes_in_group(Groups.ITEMS):
		if obstacles.size() >= (CLUSTER_SIZE if on_route else 12): break
		if not item is Item or item == _blocker or not (item.is_fixed or on_route) or item.presentation_only or not WorldEntities.same_world(actor, item) or item.get_connected_rv() != null: continue
		var bounds := _bounds(item)
		if bounds.end.y < min_item_top or (on_route and bounds.position.y > min_item_top + shape_bounds.size.y): continue
		if (bounds.get_center() - center).slide(Vector3.UP).length() <= reach: obstacles.append(bounds)
	for bounds in obstacles:
		for x in [bounds.position.x - margin, bounds.end.x + margin]:
			for z in [bounds.position.z - margin, bounds.end.z + margin]:
				var point := Vector3(x, origin.y, z)
				if probe.clear(point, point) and probe.supported(point): graph.add_point(graph.get_available_point_id(), point)
	var ids := graph.get_point_ids()
	for index in ids.size():
		var from := graph.get_point_position(ids[index])
		for next in range(index + 1, ids.size()):
			# direction() has already checked the direct edge against this space,
			# but a route can bend around the item.
			if not on_route and mini(ids[index], ids[next]) == 0 and maxi(ids[index], ids[next]) == 1: continue
			if probe.walkable_edge(from, graph.get_point_position(ids[next])):
				graph.connect_points(ids[index], ids[next])
	var route := graph.get_point_path(0, 1)
	if not route.is_empty(): route.remove_at(0)
	return route
