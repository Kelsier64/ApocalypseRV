extends RefCounted
## Runs the production giant on a small baked giant map and proves that each
## situation either makes progress or ends. Budgets come from its own settings.
const GIANT := preload("res://enemies/slender_speaker/slender_speaker.tscn")
const PLAYER := preload("res://player/player.tscn")
const VEHICLE := preload("res://rv/new_rv.tscn")
## Far from every other fixture, beyond the giant's sight range.
const ORIGIN := Vector3(3000, 0, 3000)
const HALF := 35.0

var tree: SceneTree
var check: Callable
var stage: Node3D
var map: RID
var floor_mesh: NavigationMesh
var giant: SlenderSpeaker
var player: CharacterBody3D

func run(scene_tree: SceneTree, world: Node3D, checker: Callable) -> void:
	tree = scene_tree
	check = checker
	stage = Node3D.new()
	world.add_child(stage)
	stage.global_position = ORIGIN
	if not await _build_navigation():
		check.call(false, "Liveness fixture bakes its giant navigation floor")
		stage.queue_free()
		return
	player = PLAYER.instantiate()
	stage.add_child(player)
	player.set_physics_process(false)
	giant = GIANT.instantiate()
	stage.add_child(giant)
	giant.set_giant_navigation_map(map)
	giant.set_physics_process(false)
	await tree.physics_frame
	await _patrol_past_unreachable_points()
	await _patrol_rehomes_from_unreachable_territory()
	await _reachable_survivor_is_attacked()
	await _fallen_timber_does_not_hold_it()
	await _hunting_giant_runs_trees_down()
	await _route_ignores_surface_height()
	await _unreachable_survivor_ends_in_disengage()
	await _unreachable_vehicle_ends_in_disengage()
	await _relay_coverage_stops_it()
	giant.set_physics_process(false)
	stage.queue_free()
	await tree.physics_frame
	NavigationServer3D.free_rid(map)

func _build_navigation() -> bool:
	map = NavigationServer3D.map_create()
	NavigationServer3D.map_set_up(map, Vector3.UP)
	NavigationServer3D.map_set_cell_size(map, .275)
	NavigationServer3D.map_set_active(map, true)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.agent_height = 15.0
	mesh.agent_radius = 1.1
	mesh.agent_max_climb = .5
	mesh.cell_size = .275
	mesh.cell_height = .25
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh = mesh
	stage.add_child(region)
	region.set_navigation_map(map)
	# Only this slab is navigable. The surrounding ground stays physical and
	# visible, so anything standing beyond its edge can be seen but not reached.
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(HALF * 2.0, .3, HALF * 2.0)
	collision.shape = shape
	floor_body.add_child(collision)
	region.add_child(floor_body)
	floor_body.position = Vector3(0, -.15, 0)
	region.bake_navigation_mesh(false)
	floor_mesh = mesh
	for frame in 120:
		await tree.physics_frame
		if NavigationServer3D.map_get_iteration_id(map) > 0: return true
	return false

func _place_giant(offset: Vector3, yaw := 0.0) -> void:
	giant.set_physics_process(false)
	giant.grab.cancel(giant, "fixture_reset")
	giant.global_position = ORIGIN + offset + Vector3.UP * .02
	giant.rotation = Vector3(0, yaw, 0)
	giant.velocity = Vector3.ZERO
	giant.reset_after_restore()
	giant.set_physics_process(true)

func _hide_player() -> void:
	player.global_position = ORIGIN + Vector3(0, 0, giant.settings.sight_range * 3.0)

func _inside_floor(point: Vector3) -> bool:
	var local := point - ORIGIN
	return absf(local.x) <= HALF and absf(local.z) <= HALF

## Steps real physics frames. "Idle" is a tick with neither travel nor turning.
func _simulate(seconds: float, stop := Callable()) -> Dictionary:
	var step := 1.0 / float(Engine.physics_ticks_per_second)
	var previous := giant.global_position
	var previous_yaw := giant.rotation.y
	var idle := 0.0
	var result := {"elapsed": 0.0, "travel": 0.0, "longest_idle": 0.0, "stopped": false}
	for tick in int(ceil(seconds / step)):
		await tree.physics_frame
		var moved := (giant.global_position - previous).slide(Vector3.UP).length()
		var turned := absf(angle_difference(previous_yaw, giant.rotation.y))
		previous = giant.global_position
		previous_yaw = giant.rotation.y
		result.travel += moved
		result.elapsed += step
		idle = idle + step if moved < .05 * step and turned < deg_to_rad(1.0) * step else 0.0
		result.longest_idle = maxf(result.longest_idle, idle)
		if stop.is_valid() and stop.call():
			result.stopped = true
			break
	return result

func _engagement_budget() -> float:
	var settings := giant.settings
	var attempts := int(settings.get("liveness_attempts")) if settings.get("liveness_attempts") != null else 2
	var stall := float(settings.get("liveness_stall_seconds")) if settings.get("liveness_stall_seconds") != null else 3.0
	var reposition := float(settings.get("liveness_reposition_seconds")) if settings.get("liveness_reposition_seconds") != null else 6.0
	var drought := float(settings.get("liveness_drought_seconds")) if settings.get("liveness_drought_seconds") != null else 25.0
	# Approach, every recovery attempt with its walk, then the final stall.
	return 15.0 + maxf(drought, float(attempts + 1) * stall + float(attempts) * reposition)

func _idle_limit() -> float:
	var stall = giant.settings.get("liveness_stall_seconds")
	return (float(stall) if stall != null else 3.0) + 1.0

func _patrol_past_unreachable_points() -> void:
	_hide_player()
	_place_giant(Vector3(HALF - 10.0, 0, 0))
	# Centre the patrol ring on the navigation edge: about half its points lie
	# beyond the slab whatever the ring's radius is.
	giant.home_position = ORIGIN + Vector3(HALF, 0, 0)
	var start_index := giant._patrol_index
	var stats := await _simulate(40.0)
	check.call(giant.phase == SlenderSpeaker.Phase.PATROL, "Unobserved giant stays on patrol")
	check.call(giant._patrol_index - start_index >= 3, "Patrol moves on past destinations beyond its navigation instead of waiting at the edge (advanced %d)" % (giant._patrol_index - start_index))
	check.call(stats.longest_idle <= _idle_limit(), "Patrol near unreachable destinations never stands idle (%.1fs)" % stats.longest_idle)
	check.call(stats.travel >= giant.settings.patrol_speed * stats.elapsed * .3, "Patrol near unreachable destinations keeps walking (%.1fm)" % stats.travel)

func _patrol_rehomes_from_unreachable_territory() -> void:
	_hide_player()
	_place_giant(Vector3.ZERO)
	# A chase can end far from a home whose navigation is no longer loaded.
	giant.home_position = ORIGIN + Vector3(HALF * 12.0, 0, 0)
	# It first walks the edge nearest that home, one unreachable point at a time.
	var stats := await _simulate(60.0, func() -> bool: return _inside_floor(giant.home_position))
	check.call(stats.stopped, "Patrol adopts reachable territory when its old home has no navigation")
	check.call(stats.longest_idle <= _idle_limit(), "Returning toward a lost home never stands idle (%.1fs)" % stats.longest_idle)
	stats = await _simulate(15.0)
	check.call(stats.travel >= giant.settings.patrol_speed * stats.elapsed * .3, "Re-homed patrol keeps walking (%.1fm)" % stats.travel)

func _reachable_survivor_is_attacked() -> void:
	player.global_position = ORIGIN + Vector3(0, 0, -20)
	_place_giant(Vector3.ZERO)
	var stats := await _simulate(20.0, func() -> bool: return giant.phase == SlenderSpeaker.Phase.GRAB)
	check.call(stats.stopped, "Visible reachable survivor is approached and grabbed")
	check.call(giant.get("_liveness_escalations") == 0, "An ordinary chase needs no stall recovery")
	_hide_player()
	_place_giant(Vector3.ZERO)

## Logs from trees it broke are solid to other bodies and absent from navigation.
func _fallen_timber_does_not_hold_it() -> void:
	var timber := TreeFall.new()
	stage.add_child(timber)
	timber.set_process(false)
	timber.set_physics_process(false)
	var trunk := RigidBody3D.new()
	trunk.freeze = true
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(HALF, 1.2, 1.2)
	collision.shape = shape
	trunk.add_child(collision)
	timber.add_child(trunk)
	trunk.position = Vector3(0, shape.size.y * .5, -10)
	player.global_position = ORIGIN + Vector3(0, 0, -20)
	_place_giant(Vector3.ZERO)
	var stats := await _simulate(20.0, func() -> bool: return giant.phase == SlenderSpeaker.Phase.GRAB)
	check.call(stats.stopped, "Fallen timber between them does not stop the pursuit")
	_hide_player()
	_place_giant(Vector3.ZERO)
	timber.queue_free()
	await tree.physics_frame

## Hunting switches to the map without trunks; each tree it breaks costs a share of speed.
func _hunting_giant_runs_trees_down() -> void:
	var chunk := ChunkGenerator.new()
	chunk.field = WorldField.new(42)
	stage.add_child(chunk)
	var planned: Array[Dictionary] = [ForestStands.simple(Vector3(0, 0, -5), 14.0)]
	await ForestScenery.build_trees(chunk, planned, false)
	var charge := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(charge, .275)
	NavigationServer3D.map_set_active(charge, true)
	var region := NavigationServer3D.region_create()
	NavigationServer3D.region_set_navigation_mesh(region, floor_mesh)
	NavigationServer3D.region_set_transform(region, Transform3D(Basis.IDENTITY, ORIGIN))
	NavigationServer3D.region_set_map(region, charge)
	giant.set_charge_navigation_map(charge)
	_hide_player()
	_place_giant(Vector3(0, 0, 30))
	await _simulate(1.0)
	check.call(giant.phase == SlenderSpeaker.Phase.PATROL and giant._route_map == map, "A patrol keeps to the map with the trunks in it")
	player.global_position = ORIGIN + Vector3(0, 0, -30)
	_place_giant(Vector3(0, 0, 30))
	var seen := {"speed": 0.0, "top": 0.0, "before": 0.0, "after": -1.0, "charged": false}
	var stats := await _simulate(20.0, func() -> bool:
		if giant.phase == SlenderSpeaker.Phase.CHASE and giant._route_map == charge: seen.charged = true
		var speed := giant.velocity.slide(Vector3.UP).length()
		if seen.after < 0.0 and not chunk.field.destroyed_trees.is_empty():
			seen.before = seen.speed
			seen.after = speed
		seen.speed = speed
		seen.top = maxf(seen.top, speed)
		return giant.phase == SlenderSpeaker.Phase.GRAB)
	check.call(seen.top <= giant.settings.walk_chase_speed + .01 and giant._gait_blend <= 1.0, "It walks after someone on foot (%.1f m/s)" % seen.top)
	check.call(seen.charged, "A hunting giant plans on the map without trunks")
	check.call(chunk.field.destroyed_trees.size() == 1, "A tree in its way falls")
	var expected: float = seen.before * giant.settings.tree_speed_retained
	check.call(seen.before > giant.settings.patrol_speed and absf(seen.after - expected) < .5, "The tree costs its share of speed (%.1f to %.1f, expected %.1f)" % [seen.before, seen.after, expected])
	check.call(stats.stopped, "A tree between them does not stop the pursuit")
	giant.set_charge_navigation_map(RID())
	_hide_player()
	_place_giant(Vector3.ZERO)
	chunk.queue_free()
	await tree.physics_frame
	NavigationServer3D.free_rid(region)
	NavigationServer3D.free_rid(charge)

## Terrain navigation can hang metres off the real floor on a slope. Its nearest
## place in 3D is then somewhere else on the ground plan.
func _route_ignores_surface_height() -> void:
	var slope := NavigationServer3D.map_create()
	NavigationServer3D.map_set_cell_size(slope, .275)
	NavigationServer3D.map_set_active(slope, true)
	var region := NavigationServer3D.region_create()
	var mesh := NavigationMesh.new()
	mesh.cell_size = .275
	# Rises toward +X, five metres above the floor the body stands on.
	mesh.vertices = PackedVector3Array([Vector3(-30, -15, -30), Vector3(30, 15, -30), Vector3(30, 15, 30), Vector3(-30, -15, 30)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	NavigationServer3D.region_set_navigation_mesh(region, mesh)
	NavigationServer3D.region_set_transform(region, Transform3D(Basis.IDENTITY, Vector3.UP * 5.0))
	NavigationServer3D.region_set_map(region, slope)
	for frame in 120:
		await tree.physics_frame
		if NavigationServer3D.map_get_iteration_id(slope) > 1: break
	var from := Vector3(-10, -5, 4)
	var to := Vector3(12, 6, -8)
	var route := SlenderSpeaker.Route.new()
	route.plan(slope, from, to)
	check.call(route.path.size() > 1 and (route.path[0] - from).slide(Vector3.UP).length() < .1 and (route.path[-1] - to).slide(Vector3.UP).length() < .1,
		"A route starts and ends straight above the body and its goal")
	check.call((route.advance(from) - to).slide(Vector3.UP).length() < .1, "It heads for the goal, not back to its own start")
	NavigationServer3D.free_rid(region)
	NavigationServer3D.free_rid(slope)

func _unreachable_survivor_ends_in_disengage() -> void:
	# Beyond every arm's reach of the navigable edge, in plain sight.
	player.global_position = ORIGIN + Vector3(0, 0, -(HALF + 12.0))
	_place_giant(Vector3(0, 0, -10))
	var seen := {"chase": false}
	var stats := await _simulate(_engagement_budget(), func() -> bool:
		if giant.phase == SlenderSpeaker.Phase.CHASE: seen.chase = true
		return seen.chase and giant.phase == SlenderSpeaker.Phase.PATROL and giant._encounter_decision.get("mode", "none") == "none")
	check.call(seen.chase, "Visible unreachable survivor is pursued first")
	check.call(stats.stopped, "Pursuit of a visible unreachable survivor ends instead of standing at the navigation edge")
	check.call(stats.longest_idle <= _idle_limit(), "Unreachable pursuit never stands idle beyond its stall window (%.1fs)" % stats.longest_idle)
	check.call(not player.is_player_dead and not player.is_executing(), "Unreachable survivor is never captured by proximity")
	var reason = giant.get("_liveness_reason")
	check.call(reason is String and not String(reason).is_empty() and String(reason) in giant.encounter_debug_text(), "Disengagement names its cause in the debug text")
	stats = await _simulate(6.0, func() -> bool: return giant.phase != SlenderSpeaker.Phase.PATROL)
	check.call(not stats.stopped, "Disengaged giant does not reacquire the same stationary survivor at once")
	check.call(stats.travel >= giant.settings.patrol_speed * stats.elapsed * .3, "Disengaged giant walks away on patrol (%.1fm)" % stats.travel)
	_hide_player()

func _unreachable_vehicle_ends_in_disengage() -> void:
	_hide_player()
	var vehicle: Node3D = VEHICLE.instantiate()
	stage.add_child(vehicle)
	vehicle.position = Vector3(HALF + 10.0, 0, 0)
	var chassis: Chassis = vehicle.get_node("Chassis")
	chassis.freeze = true
	for frame in 5: await tree.physics_frame
	_place_giant(Vector3(10, 0, 0), -PI * .5)
	var panels_before := 0
	for panel in chassis.find_children("*", "RigidBody3D", true, false):
		if panel is RVStructurePanel and not panel.is_destroyed: panels_before += 1
	var seen := {"chase": false}
	var stats := await _simulate(_engagement_budget(), func() -> bool:
		if giant.phase == SlenderSpeaker.Phase.CHASE: seen.chase = true
		return seen.chase and giant.phase == SlenderSpeaker.Phase.PATROL and giant._encounter_decision.get("mode", "none") == "none")
	check.call(seen.chase, "Visible parked RV beyond navigation is approached first")
	check.call(stats.stopped, "Approach to an unreachable parked RV ends instead of looping beside it")
	var panels_after := 0
	for panel in chassis.find_children("*", "RigidBody3D", true, false):
		if panel is RVStructurePanel and not panel.is_destroyed: panels_after += 1
	check.call(panels_after == panels_before, "Unreachable RV takes no proximity damage")
	stats = await _simulate(6.0, func() -> bool: return giant.phase != SlenderSpeaker.Phase.PATROL)
	check.call(not stats.stopped, "Disengaged giant does not reacquire the same parked RV at once")
	vehicle.queue_free()
	await tree.physics_frame

## Covers everything beyond this offset toward -Z.
func _cover(network: DispatchNetwork, edge: float) -> void:
	network.coverage = PackedVector2Array([Vector2(ORIGIN.x, ORIGIN.z + edge - DispatchNetwork.rules().coverage_radius)])

func _relay_coverage_stops_it() -> void:
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	stage.add_child(network)
	var nearest := {"gap": INF}
	var track := func() -> void: nearest.gap = minf(nearest.gap, network.coverage_gap(giant.global_position))

	# A patrol whose ring crosses the edge.
	_cover(network, 0.0)
	_hide_player()
	_place_giant(Vector3(0, 0, 10))
	giant.home_position = ORIGIN + Vector3(0, 0, -60)
	var stats := await _simulate(40.0, func() -> bool:
		track.call()
		return false)
	check.call(nearest.gap > 0.0 and giant.phase == SlenderSpeaker.Phase.PATROL, "A patrol turns away at the edge of relay coverage (%.1f m)" % nearest.gap)
	check.call(stats.travel >= giant.settings.patrol_speed * stats.elapsed * .3, "A patrol at the edge keeps walking (%.1fm)" % stats.travel)

	# A survivor in plain sight just inside.
	nearest.gap = INF
	player.global_position = ORIGIN + Vector3(0, 0, -15)
	_place_giant(Vector3(0, 0, 30))
	stats = await _simulate(20.0, func() -> bool:
		track.call()
		return giant.phase == SlenderSpeaker.Phase.WATCH)
	check.call(stats.stopped and nearest.gap > 0.0, "A chase stops at the edge of relay coverage (%.1f m)" % nearest.gap)
	stats = await _simulate(giant.settings.edge_watch_seconds * .5, func() -> bool:
		track.call()
		return giant.phase != SlenderSpeaker.Phase.WATCH)
	check.call(not stats.stopped and giant._facing_dot(player.global_position) > .9 and giant.patrol_music.playing, "It stands there watching with its melody on")
	stats = await _simulate(giant.settings.edge_watch_seconds, func() -> bool:
		track.call()
		return giant.phase == SlenderSpeaker.Phase.LEAVE)
	check.call(stats.stopped, "It gives up after a while")
	stats = await _simulate(12.0, func() -> bool:
		track.call()
		return network.coverage_gap(giant.global_position) > 20.0)
	check.call(stats.stopped and nearest.gap > 0.0, "It walks away from the edge with the survivor still in sight (%.1f m)" % network.coverage_gap(giant.global_position))
	check.call(not player.is_executing() and not player.is_player_dead, "Coverage keeps the survivor out of its hands")

	# Stepping back out ends the truce.
	_place_giant(Vector3(0, 0, 15))
	stats = await _simulate(20.0, func() -> bool: return giant.phase == SlenderSpeaker.Phase.WATCH)
	player.global_position = ORIGIN + Vector3(20, 0, -8)
	await _simulate(3.0)
	check.call(giant.phase == SlenderSpeaker.Phase.WATCH and giant._facing_dot(player.global_position) > cos(deg_to_rad(SlenderSpeaker.WATCH_TURN_DEGREES.y)), "Its body follows a survivor walking along inside the edge")
	player.global_position = ORIGIN + Vector3(20, 0, 3)
	stats = await _simulate(15.0, func() -> bool: return giant.phase == SlenderSpeaker.Phase.GRAB)
	check.call(stats.stopped, "A survivor who steps out again is hunted")

	# The station comes up around a hunting giant.
	network.coverage.clear()
	player.global_position = ORIGIN + Vector3(0, 0, -30)
	_place_giant(Vector3(0, 0, 20))
	stats = await _simulate(5.0, func() -> bool: return giant.phase == SlenderSpeaker.Phase.CHASE)
	check.call(stats.stopped, "Without coverage it hunts as before")
	_cover(network, 25.0)
	stats = await _simulate(20.0, func() -> bool: return network.coverage_gap(giant.global_position) > 0.0)
	check.call(stats.stopped and giant.phase == SlenderSpeaker.Phase.LEAVE and not player.is_executing(), "A repair ends the hunt and sends it out of the new coverage")
	_hide_player()
	network.free()
	_place_giant(Vector3.ZERO)
