extends "res://world/world_generator.gd"
## One guaranteed encounter after a short drive, using the production giant AI.
## The giant waits on the shoulder of the road ahead of the departing RV.
const DEPARTURE_RADIUS := 110.0
const ENCOUNTER_LEAD := 400.0
const MIN_PLAYER_DISTANCE := 295.0
const SHOULDER_OFFSET := 2.0
var _demo_spawned := false
var _next_spawn_attempt_ms := 0

func _preview_keys(_anchor: Vector3, _current: Vector2i) -> Array[Vector2i]:
	return []

## The demo stages its one giant itself.
func _spawn_lighthouse(_anchor: Vector3) -> void: pass

func _spawn_giant_segments(anchor: Vector3) -> void:
	# This demo owns its single encounter instead of the production random rolls.
	if _demo_spawned or not get_parent().get("play_ready"): return
	var now := Time.get_ticks_msec()
	if now < _next_spawn_attempt_ms: return
	_next_spawn_attempt_ms = now + 250
	var run: StartRun = get_parent().get_node("StartRun")
	if run.phase not in ["started", "closing", "sealed"]: return
	var vehicle: Chassis = get_parent().get_node("NewRv/Chassis")
	var position := vehicle.global_position
	if Vector2(position.x, position.z).length() < DEPARTURE_RADIUS: return
	var road := field.road_query(position.x, position.z)
	if not road.has("id") or float(road.distance) > float(road.width) * 0.5 + 5.0: return
	var link := _road(road.id, position)
	if link == null: return
	if not _giant_weather_allows_spawn() or not giant_navigation_map.is_valid(): return
	if NavigationServer3D.map_get_iteration_id(giant_navigation_map) == 0: return
	if PressureSpawns.giant_present(self):
		_demo_spawned = true
		return
	var container := WorldEntities.get_container(self)
	if container == null: return
	# Trees begin beyond the graded road edge. Keep the entire 1.1 m body inside
	# that clear strip, and require a complete route back to the departure road.
	var here := link.pose_at(float(road.station))
	var destination := NavigationServer3D.map_get_closest_point(giant_navigation_map, here.origin)
	if destination.slide(Vector3.UP).distance_to(here.origin.slide(Vector3.UP)) > 1.0: return
	var tangent: Vector2 = road.direction
	var heading := signf(tangent.dot(Vector2(vehicle.linear_velocity.x, vehicle.linear_velocity.z)))
	if heading == 0.0: heading = 1.0 if float(road.station) < link.along[-1] * 0.5 else -1.0
	# The furthest shoulders can still be baking when the RV first leaves.
	for lead in [ENCOUNTER_LEAD, ENCOUNTER_LEAD + 15.0, ENCOUNTER_LEAD + 30.0, 325.0, 300.0]:
		var station := float(road.station) + heading * float(lead)
		if station < 0.0 or station > link.along[-1]: continue
		var frame := link.pose_at(station)
		for side in [-1.0, 1.0]:
			var point: Vector3 = frame.origin + frame.basis.x * float(side) * (OpenRoad.WIDTH[link.kind] * 0.5 + SHOULDER_OFFSET)
			point.y = field.height_at(point.x, point.z)
			if not _demo_corridor_ready(layout.at(point, profile), layout.at(destination, profile)): continue
			var nav_point := NavigationServer3D.map_get_closest_point(giant_navigation_map, point)
			if nav_point.slide(Vector3.UP).distance_to(point.slide(Vector3.UP)) > 0.5: continue
			var route := NavigationServer3D.map_get_path(giant_navigation_map, nav_point, destination, true)
			if route.is_empty() or route[route.size() - 1].distance_to(destination) > 0.5: continue
			# Navigation height is simplified. Place the real feet on the physical
			# floor instead of spawning above/below it using the polygon's height.
			var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 4.0, point - Vector3.UP * 4.0, 1)
			var floor_hit := get_world_3d().direct_space_state.intersect_ray(ray)
			if floor_hit.is_empty() or floor_hit.normal.y < cos(deg_to_rad(35.0)): continue
			var spawn_point: Vector3 = floor_hit.position + Vector3.UP * 0.1
			if not _demo_location_clear(spawn_point, anchor): continue
			var giant: SlenderSpeaker = load(SlenderSpeakerSpawns.SCENE).instantiate()
			giant.transform = container.global_transform.affine_inverse() * Transform3D(Basis.looking_at((vehicle.global_position - spawn_point).slide(Vector3.UP).normalized()), spawn_point)
			giant.set_giant_navigation_map(giant_navigation_map)
			_demo_spawned = true
			container.add_child(giant)
			run.register_actor(giant)
			print("DEMO_SLENDER_SPAWN tile=%s distance=%.1fm point=%s" % [layout.at(spawn_point, profile), sqrt(SlenderSpeakerSpawns.horizontal_distance_squared(spawn_point, anchor)), giant.global_position])
			return

func _road(id: String, near: Vector3) -> OpenRoad:
	for link in field.locations.roads_in(Rect2(Vector2(near.x, near.z), Vector2.ZERO).grow(30.0)):
		if link.id == id: return link
	return null

func _demo_corridor_ready(first: Vector2i, last: Vector2i) -> bool:
	for key in [first] + layout.corridor(first, last):
		if not active_chunks.any(func(entry): return entry.key == key and entry.node.giant_navigation_ready): return false
	return true

func _demo_location_clear(point: Vector3, anchor: Vector3) -> bool:
	if not point.is_finite() or SlenderSpeakerSpawns.horizontal_distance_squared(point, anchor) < MIN_PLAYER_DISTANCE ** 2: return false
	var road := field.road_query(point.x, point.z)
	if float(road.distance) > float(road.width) * 0.5 + 5.0 - SlenderSpeakerSpawns.RADIUS: return false
	if field.normal_at(point.x, point.z).y < cos(deg_to_rad(35.0)): return false
	for site in field.sites_near(point, 20.0 + SlenderSpeakerSpawns.RADIUS):
		if field.court_distance(point.x, point.z, site) < 20.0: return false
		if site.has("bounds") and site.bounds.grow(SlenderSpeakerSpawns.RADIUS + 3.0).has_point(point): return false
	var shape := CapsuleShape3D.new()
	shape.height = SlenderSpeakerSpawns.HEIGHT
	shape.radius = SlenderSpeakerSpawns.RADIUS
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform.origin = point + Vector3.UP * (SlenderSpeakerSpawns.HEIGHT * 0.5)
	query.collision_mask = 1
	return get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
