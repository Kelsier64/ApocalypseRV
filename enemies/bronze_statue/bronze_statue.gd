extends Monster
class_name BronzeStatue

const SCENE_PATH := "res://enemies/bronze_statue/bronze_statue.tscn"
const PALM := Vector3(-0.23, 1.52, 0.58)
const CHEST := Vector3(0, 1.18, 0.1)
const SAMPLES := [CHEST, PALM, Vector3(-0.16, 1.72, 0.27), Vector3(0, 0.4, 0),
	Vector3(0.45, 1.22, 0), Vector3(-0.44, 1.26, 0.3), Vector3(-0.16, 2.07, 0.2)]
const Perception := preload("res://core/apparition_perception.gd")
@export var rush_speed := 4.0
@export var stop_seconds := 0.45
@onready var ladle: Node3D = $Model/Ladle
var stop_left := 0.0
var rushed := false
var stops := 0
var _memory := 0.0
var _goal := Vector3.ZERO
var _swing: Tween
var _replica := false
var _holding_visual := false
var _synced := false
var _stop_pose := Transform3D.IDENTITY

func _ready() -> void:
	current_health = max_health
	add_to_group(Groups.MONSTERS)
	add_to_group(Groups.PURSUERS)
	process_physics_priority = 20 # Read the camera and eyelids after player motion.
	set_physics_process(not _replica)
	set_process(_replica)

func take_damage(_amount: float):
	pass

func die():
	pass

func is_pursuing(player: Node3D) -> bool:
	return target_player == player and _memory > 0.0

func _clear(a: Vector3, b: Vector3, player: CharacterBody3D) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(a, b, collision_mask, [get_rid(), player.get_rid()])
	ray.hit_from_inside = true
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func watched(player: CharacterBody3D) -> bool:
	if player.eyes_closed(): return false
	var camera := Players.view_of(player)
	if camera == null or not camera.is_inside_tree(): return false
	var eye := camera.get_camera_transform().origin
	if eye.distance_to(global_position) > Perception.sight_limit(camera) + 2.2: return false
	for sample: Vector3 in SAMPLES:
		var point := to_global(sample)
		if camera.is_position_in_frustum(point) and _clear(eye, point, player): return true
	return false

func _physics_process(delta: float) -> void:
	var people := Players.here(self).filter(func(p): return p.has_method("turn_to_copper"))
	if people.is_empty():
		disengage()
		return
	var seen := people.any(watched)
	if seen and rushed: _halt()
	if _memory <= 0.0 and not seen: return
	var nearest: CharacterBody3D
	var distance := detection_range
	for player: CharacterBody3D in people:
		var d := global_position.distance_to(player.global_position)
		if d >= distance or absf(player.global_position.y - global_position.y) > 1.3: continue
		if _clear(to_global(CHEST), player.global_position + Vector3.UP, player):
			nearest = player
			distance = d
	if nearest != null:
		target_player = nearest
		_goal = nearest.global_position
		_memory = sight_memory_time
	else:
		_memory -= delta
		if _memory <= 0.0 or not target_player in people:
			disengage()
			return
	if _touch(people): return
	if stop_left > 0.0:
		stop_left = maxf(0.0, stop_left - delta)
		return
	var direction := _direction()
	if direction.is_zero_approx(): return
	var remaining := minf((move_speed if seen else rush_speed) * delta, (_goal - global_position).slide(Vector3.UP).length())
	while remaining > 0.00001:
		var step := minf(remaining, 0.075)
		var motion := direction * step
		var support := PhysicsRayQueryParameters3D.create(global_position + motion + Vector3.UP * 0.12,
			global_position + motion - Vector3.UP * 0.18, collision_mask, [get_rid()])
		if get_world_3d().direct_space_state.intersect_ray(support).is_empty(): break
		var before := global_position
		# Keep the reaching hand in front of the target on the final approach.
		var aim := 0.29 * (1.0 - smoothstep(1.0, 2.5, distance))
		global_rotation = Vector3(0, atan2(direction.x, direction.z) + aim, 0)
		var hit := move_and_collide(motion)
		if not seen and before.distance_to(global_position) > 0.0001:
			if not rushed:
				rushed = true
				if Coop.hosting(): Coop.session.state.touch(self)
			reset_physics_interpolation()
			if people.any(watched):
				_halt()
				_touch(people)
				break
		if _touch(people) or hit != null: break
		remaining -= step

func _direction() -> Vector3:
	var flat := (_goal - global_position).slide(Vector3.UP)
	if flat.length() < 0.02: return Vector3.ZERO
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		var path := NavigationServer3D.map_get_path(map, global_position, _goal, true)
		for point in path:
			var segment := (point - global_position).slide(Vector3.UP)
			if segment.length() > 0.15: return segment.normalized()
	return flat.normalized()

func _touch(people: Array) -> bool:
	var killed := false
	for player: CharacterBody3D in people:
		if player.is_player_dead or player.global_position.distance_squared_to(global_position) > 3.0: continue
		var shape: CollisionShape3D = player.get_node("CollisionShape3D")
		var capsule := shape.shape as CapsuleShape3D
		var center := shape.global_position
		var half := capsule.height * 0.5 - capsule.radius
		var palm := to_global(PALM)
		# The eye and hood extend above the rounded end of a standing capsule.
		var eye: Vector3 = player.camera.global_position
		if palm.distance_to(eye) < 0.125 and _clear(to_global(CHEST), eye, player) and _clear(palm, eye, player):
			player.turn_to_copper()
			killed = killed or player.is_player_dead
			continue
		for point: Vector3 in [palm, to_global(CHEST), to_global(Vector3(0, 0.56, 0))]:
			var axis := center + Vector3.UP * clampf(point.y - center.y, -half, half)
			var reach := 0.13 if point == palm else 0.29
			if point.distance_to(axis) > capsule.radius + reach: continue
			if _clear(to_global(CHEST), axis, player) and _clear(point, axis, player):
				player.turn_to_copper()
				killed = killed or player.is_player_dead
				break
	return killed

func _halt() -> void:
	rushed = false
	stop_left = stop_seconds
	stops += 1
	_stop_pose = transform
	play_stop()
	if Coop.hosting(): Coop.session.state.touch(self)

func disengage() -> void:
	target_player = null
	_memory = 0.0
	rushed = false
	stop_left = 0.0

func play_stop() -> void:
	$Stop.play()
	if _swing: _swing.kill()
	_swing = create_tween()
	_swing.tween_method(_swing_at, 0.0, 1.0, 0.93)

func _swing_at(t: float) -> void:
	ladle.rotation.x = -0.56 * sin(t * TAU * 2.5) * exp(-3.8 * t)

func become_replica() -> void:
	_replica = true
	set_physics_process(false)
	set_process(true)

# A guest can reopen their eyes before that pose reaches the host. Hold the
# rendered figure still while the last fast movement samples arrive.
func _process(delta: float) -> void:
	stop_left = maxf(0.0, stop_left - delta)
	var hold := stop_left > 0.0
	if rushed:
		var local := Players.local(self)
		hold = local != null and not local.is_player_dead and WorldEntities.same_world(self, local) and watched(local)
	if hold == _holding_visual: return
	_holding_visual = hold
	$Model.top_level = hold
	if not hold: $Model.transform = Transform3D.IDENTITY

func net_state() -> Dictionary:
	return {"stops": stops, "rush": rushed, "halt": _stop_pose}

func apply_net_state(state: Dictionary) -> void:
	rushed = state.get("rush", rushed)
	if state.has("halt"): _stop_pose = state.halt
	if not _synced:
		_synced = true
		stops = state.get("stops", 0)
	elif state.get("stops", stops) > stops:
		stops = state.stops
		transform = _stop_pose
		stop_left = stop_seconds
		$Model.global_transform = global_transform
		play_stop()
