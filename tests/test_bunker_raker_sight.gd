extends SceneTree

const RAKER := preload("res://enemies/raker.tscn")
const TestWait := preload("res://tests/support/test_wait.gd")
const ItemDetour := preload("res://enemies/item_detour.gd")

class DamageableFixture extends StaticBody3D:
	func take_damage(_amount: float) -> void:
		pass

class QuietNoise extends RefCounted:
	signal heard(at: Vector3, loudness: float)
	var rules: BunkerEncounterRules = preload("res://world/instances/catalog/bunker/behavior.tres")
	func covers_steps(_at: Vector3) -> bool: return true

class InteriorFixture extends Node3D:
	var noise := QuietNoise.new()

var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(27)
	await _check_room(true)
	await _check_room(false)
	await _check_baked_search()
	await _check_fixed_item_detour()
	for obstacle: StringName in [&"doorway", &"cargo", &"low item", &"bench"]: await _check_obstructed_route(obstacle)
	if failures.is_empty(): print("PASS: bunker Raker sight, last-seen search with baked navigation, outdoor detection, fixed Item detours and obstructed routes")
	quit(int(not failures.is_empty()))

func _check_room(indoor: bool) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var raker := RAKER.instantiate() as Monster
	if indoor: BunkerContent.configure_monster(raker)
	var distance := raker.detection_range * 0.65
	_box(viewport, StaticBody3D.new(), Vector3.DOWN * 0.5, Vector3(distance * 4.0, 1.0, distance * 4.0))
	_box(viewport, StaticBody3D.new(), Vector3(distance * 0.25, 2.0, 0.0), Vector3(0.25, 4.0, distance * 4.0))
	var player := CharacterBody3D.new()
	var behind_wall := Vector3.RIGHT * distance
	player.position = behind_wall
	viewport.add_child(player)
	player.add_to_group(Groups.PLAYER)
	viewport.add_child(raker)
	raker.nav_agent = null
	raker.is_idle = true
	raker.idle_timer = 2.0 * raker.sight_memory_time
	await _ticks(4)
	if not indoor:
		_check(raker.ai_state == Monster.State.CHASE, "An outdoor Raker still detects through the wall")
		viewport.queue_free()
		return

	_check(raker.ai_state == Monster.State.WANDER, "A bunker Raker does not detect through the wall")
	var floor_above := _box(viewport, StaticBody3D.new(), Vector3.UP * 3.2, Vector3(distance, 0.3, distance))
	player.position = Vector3.UP * (distance * 0.65)
	await _ticks(4)
	_check(raker.ai_state == Monster.State.WANDER, "A bunker Raker does not detect through the floor above")
	floor_above.queue_free()
	player.position = behind_wall
	var structure := _box(viewport, DamageableFixture.new(), behind_wall, Vector3.ONE)
	structure.add_to_group(Groups.MONSTER_DAMAGEABLE)
	await _ticks(4)
	_check(raker.ai_state == Monster.State.WANDER, "A structure also needs sight to become a target")
	structure.queue_free()

	var last_seen := Vector3.BACK * distance
	player.position = last_seen
	var cargo := Item.new()
	cargo.freeze = true
	_box(viewport, cargo, last_seen * 0.35 + Vector3.UP, Vector3.ONE)
	var other_monster := Monster.new()
	other_monster.process_mode = Node.PROCESS_MODE_DISABLED
	_box(viewport, other_monster, last_seen * 0.65 + Vector3.UP, Vector3.ONE)
	await _ticks(4)
	_check(raker.ai_state == Monster.State.CHASE, "Clear geometry at the same distance allows detection through loose items and monsters")
	cargo.queue_free()
	other_monster.queue_free()
	var start := raker.global_position
	player.position = behind_wall
	var moved := await TestWait.until(self, func() -> bool:
		return start.distance_to(raker.global_position) > raker.nav_path_desired_distance * 0.25, 2000, true)
	_check(raker.ai_state == Monster.State.CHASE and raker.current_combat_target.is_empty(), "The hidden player is no longer the live combat target")
	var movement := raker.global_position - start
	_check(moved and movement.z > 0.0 and absf(movement.x) < movement.z,
		"The Raker moves towards the last seen point while the hidden player is to its right (movement %s)" % movement)
	var barrier := _box(viewport, StaticBody3D.new(), raker.global_position + Vector3(0, 2, 0.8), Vector3(distance, 4, 0.2))
	var recovered := await TestWait.until(self, func() -> bool: return raker.stuck_cooldown_timer > 0.0, 3000, true)
	_check(recovered and raker.contact_approach_velocity.z > 0.0,
		"A blocked last-seen approach triggers recovery toward the remembered point")
	barrier.queue_free()
	var arrived := await TestWait.until(self, func() -> bool: return raker._sight_search_remaining >= 0.0, 5000, true)
	_check(arrived and raker.global_position.distance_to(last_seen) <= raker.nav_target_desired_distance + 0.1,
		"The local search starts near the remembered point")
	var memory_ticks := ceili(raker.sight_memory_time * Engine.physics_ticks_per_second)
	var pause_ticks := floori(Raker.SNIFF_PAUSE_SECONDS * Engine.physics_ticks_per_second)
	var stopped_at := raker.global_position
	await _ticks(pause_ticks - 2)
	_check(stopped_at.distance_to(raker.global_position) < .01, "It stops to sniff at the last sighting")
	await _ticks(memory_ticks / 2 - pause_ticks + 2)
	_check(stopped_at.distance_to(raker.global_position) > raker.nav_target_desired_distance,
		"It walks the search area after the sniff")
	_check(raker.ai_state == Monster.State.CHASE, "The Raker searches before giving up")
	await _ticks(memory_ticks / 2 + 3)
	_check(raker.ai_state == Monster.State.WANDER, "The Raker returns to wandering after its search time")

	player.position = last_seen + Vector3.BACK * distance * 0.5
	await _ticks(4)
	player.position = behind_wall
	await _ticks(4)
	_check(raker.ai_state == Monster.State.CHASE and raker.current_combat_target.is_empty(), "A new chase remembers the player when sight breaks")
	player.position = last_seen + Vector3.BACK * distance * 0.5
	await _ticks(4)
	_check(raker.ai_state == Monster.State.CHASE and raker.current_combat_target.get("node") == player, "Seeing the player again resumes live pursuit")
	player.position = Vector3.RIGHT * raker.lose_interest_range * 2.0
	await _ticks(4)
	_check(raker.ai_state == Monster.State.WANDER, "Leaving the interest range ends pursuit even while hidden")
	viewport.queue_free()
	await process_frame

func _check_baked_search() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh = mesh
	viewport.add_child(region)
	_box(region, StaticBody3D.new(), Vector3.DOWN * 0.5, Vector3(12, 1, 14))
	# A low divider blocks travel but permits sight into the other room.
	# It joins a full-height wall, leaving a single L-shaped detour at its end.
	const DIVIDER_END := 2.5
	var divider_length := DIVIDER_END + 3.0
	_box(region, StaticBody3D.new(), Vector3(0, 0.35, DIVIDER_END - divider_length * 0.5), Vector3(0.4, 0.7, divider_length))
	_box(region, StaticBody3D.new(), Vector3(0, 2, -3), Vector3(12, 4, 0.35))
	region.bake_navigation_mesh(false)
	var map := region.get_navigation_map()
	var start := Vector3(-3, 0, 0)
	var last_seen := Vector3(3, 0, 0)
	var published := await TestWait.until(self, func():
		return NavigationServer3D.map_get_iteration_id(map) > 0 \
			and NavigationServer3D.map_get_closest_point_owner(map, start) == region.get_region_rid(), 5000, true)
	if not published:
		_check(false, "Baked fixture publishes its navigation region")
		viewport.queue_free()
		return
	var route := NavigationServer3D.map_get_path(map, start, last_seen, true)
	_check(route.size() > 2 and Array(route).any(func(point: Vector3): return point.z > DIVIDER_END),
		"Baked navigation has a detour around the divider: %s" % [route])
	var raker := RAKER.instantiate() as Raker
	BunkerContent.configure_monster(raker)
	raker.position = start
	var player := CharacterBody3D.new()
	player.position = last_seen
	player.add_to_group(Groups.PLAYER)
	viewport.add_child(player)
	viewport.add_child(raker)
	raker.is_idle = true
	raker.idle_timer = raker.sight_memory_time
	var sees_player := await TestWait.until(self, func(): return raker.current_combat_target.get("node") == player, 3000, true)
	_check(sees_player and is_instance_valid(raker.nav_agent), "Bunker Raker spots the player across the low divider with its real navigation agent")
	player.position = Vector3(3, 0, -5)
	await _ticks(2)
	var trace := {"crossed": false, "hidden": true, "at_pace": false, "slowest": INF}
	var reached := await TestWait.until(self, func() -> bool:
		trace.hidden = trace.hidden and raker.current_combat_target.is_empty()
		trace.crossed = trace.crossed or (raker.position.x >= 0.0 and raker.position.z > DIVIDER_END)
		var pace := Vector2(raker.velocity.x, raker.velocity.z).length()
		trace.at_pace = trace.at_pace or pace > raker.move_speed * 0.9
		if trace.at_pace and raker._sight_search_remaining < 0.0: trace.slowest = minf(trace.slowest, pace)
		return raker._sight_search_remaining >= 0.0, 5000, true)
	_check(trace.at_pace and trace.slowest > raker.move_speed * 0.6,
		"It rounds the divider without stopping to pivot (slowest %.2f m/s)" % trace.slowest)
	_check(trace.crossed and trace.hidden, "The Raker goes around the divider without reacquiring the hidden player")
	_check(reached and raker._sight_search_origin.distance_to(last_seen) <= raker.nav_target_desired_distance + 0.1,
		"Raker navigates to the last seen point and starts a local search")
	await _ticks(floori(Raker.SNIFF_PAUSE_SECONDS * Engine.physics_ticks_per_second / 2))
	_check(raker.searching_nearby() and raker.velocity.slide(Vector3.UP).is_zero_approx(), "The sniff holds still")
	player.position = last_seen + Vector3.BACK * 4.0
	# The returning player is behind it. Turning starts before forward movement.
	var toward := raker.global_position.direction_to(player.position)
	var facing := (-raker.global_basis.z).dot(toward)
	await _ticks(1)
	_check(not raker.searching_nearby() and raker.current_combat_target.get("node") == player
		and (-raker.global_basis.z).dot(toward) > facing, "A sighting interrupts the sniff on the next tick")
	await _ticks(floori(Raker.SNIFF_PAUSE_SECONDS * Engine.physics_ticks_per_second / 2) - 3)
	_check(raker.velocity.dot(toward) > 0.0, "It closes in before the original sniff would have ended")
	viewport.queue_free()
	await process_frame


## Walks to a noise past something the navigation path ignores.
func _check_obstructed_route(obstacle: StringName) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	region.navigation_mesh = mesh
	viewport.add_child(region)
	_box(region, StaticBody3D.new(), Vector3.DOWN * 0.5, Vector3(12, 1, 10))
	var raker := RAKER.instantiate() as Raker
	var radius: float = (raker.get_node("CollisionShape").shape as CapsuleShape3D).radius
	var start := Vector3(-3, 0, 0)
	var goal := Vector3(3, 0, 0)
	const DOOR := 1.6
	const WALL := 0.6
	if obstacle in [&"doorway", &"low item"]:
		for side: float in [-1.0, 1.0]:
			_box(region, StaticBody3D.new(), Vector3(0, 2, side * (DOOR + 4.0) * 0.5), Vector3(WALL, 4, 4))
	match obstacle:
		&"doorway":
			# Flush with the wall beside the opening, where the corner is within a stride.
			start = Vector3(-WALL * 0.5 - radius - 0.01, 0, DOOR * 0.5 + 0.08)
		&"cargo", &"low item":
			var item := Item.new()
			item.freeze = true
			var size := Vector3(1.2, 1.5, 1.25) if obstacle == &"cargo" else Vector3(0.4, ItemDetour.STEP_OVER * 0.6, DOOR * 0.9)
			_box(viewport, item, Vector3.UP * size.y * 0.5, size)
		&"bench":
			# The bake takes this height for a step, so the path runs over it.
			mesh.agent_max_climb = 0.5
			var size := Vector3(0.4, 0.45, 2.0)
			var bench := _box(region, StaticBody3D.new(), Vector3.UP * size.y * 0.5, size)
			var placement := preload("res://world/poi_kit/poi_furniture_placement.gd").new()
			placement.bounds = AABB(-size * 0.5, size)
			bench.set_meta(&"placement", placement)
	region.bake_navigation_mesh(false)
	var map := region.get_navigation_map()
	var published := await TestWait.until(self, func():
		return NavigationServer3D.map_get_iteration_id(map) > 0 \
			and NavigationServer3D.map_get_closest_point_owner(map, start) == region.get_region_rid(), 5000, true)
	_check(published, "The %s fixture publishes its navigation region" % obstacle)
	if obstacle == &"doorway":
		# The agent counts the corner as reached from here, with the wall still ahead.
		var at_mesh := NavigationServer3D.map_get_closest_point(map, start)
		var path := NavigationServer3D.map_get_path(map, start, goal, true)
		var heading: Vector3 = raker.path_follow.direction(map, path, 2, Vector3(start.x, at_mesh.y, start.z), raker.move_speed)
		_check(path.size() > 2 and heading.z < -0.5, "Beside a doorway it steers for the opening, not the wall (%s on %s)" % [heading, path])
	var inside := InteriorFixture.new()
	viewport.add_child(inside)
	BunkerContent.configure_monster(raker)
	raker.position = start
	viewport.add_child(raker)
	raker.configure_bunker_behavior(inside, 0, -1, false)
	raker.bunker_behavior.summon(raker, goal, INF)
	# Twice the time a straight walk takes, plus a turn on the spot.
	var allowed := (start.distance_to(goal) / raker.move_speed * 2.0 + PI / raker.ground_turn_rate) * 1000.0
	var trace := {"stalled": false}
	var arrived := await TestWait.until(self, func() -> bool:
		trace.stalled = trace.stalled or raker.stall_window_remaining > 0.0 or raker.stuck_cooldown_timer > 0.0
		return raker.global_position.distance_to(goal) < raker.nav_target_desired_distance + 0.2, int(allowed), true)
	_check(arrived and not trace.stalled, "The Raker gets past the %s without stalling (at %s)" % [obstacle, raker.global_position])
	viewport.queue_free()
	await process_frame


func _check_fixed_item_detour() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var raker := RAKER.instantiate() as Raker
	viewport.add_child(raker)
	raker.set_physics_process(false)
	var body := raker.body_collision_shape
	var bounds: AABB = body.transform * body.shape.get_debug_mesh().get_aabb()
	raker.position.y = -bounds.position.y
	var goal := raker.position + Vector3.RIGHT * 7.0
	var floor := _box(viewport, StaticBody3D.new(), Vector3(4, -0.5, 1), Vector3(12, 1, 2.5))
	var cargo := Item.new()
	cargo.is_fixed = true
	cargo.freeze = true
	_box(viewport, cargo, Vector3(3, 1, 0), Vector3(1.2, 1.5, 1.25))
	await _ticks(2)
	var bypass: Vector3 = raker.item_detour.direction(raker, goal, Vector3.RIGHT)
	_check(raker.item_detour.active and bypass.x > 0.0 and bypass.z > 0.0,
		"The first detour uses the supported side of a fixed Item")
	cargo.queue_free()
	await _ticks(2)
	for fixed_first: bool in [false, true]:
		var first := Item.new()
		first.is_fixed = fixed_first
		first.freeze = true
		_box(viewport, first, Vector3(3, 1, 0), Vector3(1.2, 1.5, 1.25))
		var second := Item.new()
		second.is_fixed = not fixed_first
		second.freeze = true
		_box(viewport, second, first.position, Vector3(1.2, 1.5, 1.25))
		await _ticks(2)
		raker.item_detour.direction(raker, goal, Vector3.RIGHT)
		_check(raker.item_detour.active, "Fixed cargo triggers a detour with overlapping loose cargo (fixed first: %s)" % fixed_first)
		first.queue_free()
		second.queue_free()
		await _ticks(2)
	_check(raker.item_detour.direction(raker, goal, Vector3.RIGHT) == Vector3.RIGHT and not raker.item_detour.active,
		"Removing the Item immediately restores the original route")
	floor.queue_free()
	viewport.queue_free()
	await process_frame

func _box(parent: Node, body: CollisionObject3D, center: Vector3, size: Vector3) -> CollisionObject3D:
	var bounds := BoxShape3D.new()
	bounds.size = size
	var collider := CollisionShape3D.new()
	collider.shape = bounds
	body.add_child(collider)
	body.position = center
	parent.add_child(body)
	return body

func _ticks(count: int) -> void:
	for _i in count:
		await physics_frame

func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)
