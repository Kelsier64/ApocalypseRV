extends SceneTree

const RAKER := preload("res://enemies/raker.tscn")
const TestWait := preload("res://tests/support/test_wait.gd")

class DamageableFixture extends StaticBody3D:
	func take_damage(_amount: float) -> void:
		pass

var failures: Array[String] = []

func _init() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(27)
	await _check_room(true)
	await _check_room(false)
	await _check_fixed_item_detour()
	if failures.is_empty(): print("PASS: bunker Raker sight, last-seen search, outdoor detection and fixed Item detours")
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
	await _ticks(memory_ticks / 2)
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

func _box(viewport: SubViewport, body: CollisionObject3D, center: Vector3, size: Vector3) -> CollisionObject3D:
	var bounds := BoxShape3D.new()
	bounds.size = size
	var collider := CollisionShape3D.new()
	collider.shape = bounds
	body.add_child(collider)
	body.position = center
	viewport.add_child(body)
	return body

func _ticks(count: int) -> void:
	for _i in count:
		await physics_frame

func _check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)
