extends Monster
class_name BronzeStatue

const SCENE_PATH := "res://enemies/bronze_statue/bronze_statue.tscn"
const PALM := Vector3(-0.23, 1.52, 0.58)
const CHEST := Vector3(0, 1.18, 0.1)
const SAMPLES := [CHEST, PALM, Vector3(-0.16, 1.72, 0.27), Vector3(0, 0.4, 0),
	Vector3(0.45, 1.22, 0), Vector3(-0.44, 1.26, 0.3), Vector3(-0.16, 2.07, 0.2)]
const Perception := preload("res://core/apparition_perception.gd")
const JUMP_INTERVAL := 0.3
const PIANO_DISTANCE := 0.3
const REVEAL_SAMPLES := 4
@export var phrases: Array[AudioStream]
@export var rush_speed := 4.0
@onready var ladle: Node3D = $Model/Ladle
var rushed := false
var stops := 0
var _memory := 0.0
var _goal := Vector3.ZERO
var _swing: Tween
var _replica := false
var _rush_origin := Vector3.ZERO
var _budget := 0.0
var _remaining: Array[int] = []
var _last_phrase := -1
var _piano := -1
var jump_stamp := -1.0
var _synced := false
var _stop_pose := Transform3D.IDENTITY
var _motion_test := PhysicsTestMotionParameters3D.new()

func _ready() -> void:
	current_health = max_health
	add_to_group(Groups.MONSTERS)
	add_to_group(Groups.PURSUERS)
	process_physics_priority = 20 # Read the camera and eyelids after player motion.
	set_physics_process(not _replica)
	set_process(false)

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
	return _visible_samples(player, global_transform, 1) > 0

func _visible_samples(player: CharacterBody3D, pose: Transform3D, limit: int) -> int:
	if player.eyes_closed(): return 0
	var camera := Players.view_of(player)
	if camera == null or not camera.is_inside_tree(): return 0
	var eye := camera.get_camera_transform().origin
	if eye.distance_to(pose.origin) > Perception.sight_limit(camera) + 2.2: return 0
	var count := 0
	for sample: Vector3 in SAMPLES:
		var point := pose * sample
		if camera.is_position_in_frustum(point) and _clear(eye, point, player):
			count += 1
			if count >= limit: break
	return count

func _physics_process(delta: float) -> void:
	var people := Players.here(self).filter(func(p): return p.has_method("turn_to_copper"))
	if people.is_empty():
		disengage()
		return
	# Player contact uses the copper-touch checks, including the hand's reach.
	var player_bodies: Array[RID] = []
	var seen := false
	for viewer: CharacterBody3D in people:
		player_bodies.append(viewer.get_rid())
		if not watched(viewer): continue
		seen = true
		if PlayerSurvival.simulation_active(viewer):
			viewer.drain_san(PlayerSanity.RATES.bronze_gaze_per_second * delta)
	_motion_test.exclude_bodies = player_bodies
	# Spend the last fraction of a jump when eyes reopen, even after a short blink.
	if seen and _budget > 0.0:
		if _jump(people, true): return
	if seen: _end_rush()
	if _memory <= 0.0 and not seen: return
	var nearest: CharacterBody3D
	var distance := detection_range
	for player: CharacterBody3D in people:
		var d := global_position.distance_to(player.global_position)
		if d >= distance or absf(player.global_position.y - global_position.y) > 1.3: continue
		if _clear(to_global(CHEST), player.global_position + Vector3.UP, player) or (seen and watched(player)):
			nearest = player
			distance = d
	if nearest != null:
		target_player = nearest
		_goal = nearest.global_position
		_memory = sight_memory_time
	else:
		_memory -= delta
		if _memory <= 0.0 or not is_instance_valid(target_player) or not target_player in people:
			disengage()
			return
	if _touch(people): return
	if not seen:
		_budget += rush_speed * delta
		# Resolve contact during the blackout, even before a full jump is due.
		if _budget + 0.00001 >= rush_speed * JUMP_INTERVAL or people.any(func(p):
			return global_position.distance_to(p.global_position) <= _budget + 1.2):
			_jump(people, false)
		return
	var motion := global_basis.z * (move_speed * delta)
	if not _can_move(global_transform, motion): return
	global_position += motion
	_touch(people)

func _can_move(pose: Transform3D, motion: Vector3) -> bool:
	_motion_test.from = pose
	_motion_test.motion = motion
	if PhysicsServer3D.body_test_motion(get_rid(), _motion_test): return false
	var point := pose.origin + motion
	var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.12,
		point - Vector3.UP * 0.18, collision_mask, [get_rid()])
	return not get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _route(goal: Vector3) -> PackedVector3Array:
	var route := PackedVector3Array()
	var map := get_world_3d().navigation_map
	var points := PackedVector3Array([goal])
	if NavigationServer3D.map_get_iteration_id(map) > 0:
		points = NavigationServer3D.map_get_path(map, global_position, goal, true)
		if points.is_empty() and NavigationServer3D.map_get_regions(map).is_empty():
			points.append(goal)
	var last := global_position
	for point in points:
		if absf(point.y - global_position.y) > 0.5: break
		point.y = global_position.y
		if point.distance_to(last) < 0.02: continue
		route.append(point)
		last = point
	return route

# Probe the whole route without moving the body. Only the final pose is published.
func _jump(people: Array, reopening: bool) -> bool:
	var goal := _goal
	# During pursuit memory, round the bend toward the same target on this floor.
	if is_instance_valid(target_player) and target_player in people and absf(target_player.global_position.y - global_position.y) < 1.3:
		goal = target_player.global_position
	var pose := global_transform
	var spent := 0.0
	var partial := false
	var blocked := false
	var revealed := false
	var killed := false
	# Reopening can finish the blackout's travel, but only along the current heading.
	var route := PackedVector3Array([pose.origin + pose.basis.z * _budget]) if reopening else _route(goal)
	for index in route.size():
		var point := route[index]
		var heading := (point - pose.origin).normalized()
		# Cross a nearby elbow before revealing, so the player first sees the
		# statue facing down the new hallway instead of turning in place.
		var bend := index + 1 < route.size() and heading.dot(point.direction_to(route[index + 1])) < 0.8
		if not reopening:
			pose.basis = Basis(Vector3.UP, atan2(heading.x, heading.z))
		while spent < _budget - 0.00001 and pose.origin.distance_to(point) > 0.00001:
			var motion := (point - pose.origin).limit_length(minf(0.075, _budget - spent))
			if not _can_move(pose, motion):
				blocked = true
				break
			pose.origin += motion
			spent += motion.length()
			if _touch(people, pose):
				killed = true
				break
			if reopening: continue
			for viewer in people:
				var count := _visible_samples(viewer, pose, REVEAL_SAMPLES)
				if count > 0: partial = true
				if count >= REVEAL_SAMPLES and not (bend and pose.origin.distance_to(point) < rush_speed * JUMP_INTERVAL):
					revealed = true
			if revealed: break
		if blocked or revealed or killed or spent >= _budget - 0.00001: break
	# Wait behind the corner until the torso can clear it. Bound the wait for
	# narrow openings where a majority of the silhouette can never be visible.
	if not killed and not reopening and _budget + 0.00001 < rush_speed * JUMP_INTERVAL: return false
	if not killed and partial and not revealed and not blocked and spent >= _budget - 0.00001 and _budget < 2 * rush_speed * JUMP_INTERVAL:
		return false
	_budget = 0.0
	if spent <= 0.00001: return false
	if not rushed: _rush_origin = global_position
	global_transform = pose
	reset_physics_interpolation()
	rushed = true
	_stop_pose = transform
	if Coop.hosting(): jump_stamp = Coop.session.bodies.clock
	if not killed and people.any(watched):
		_end_rush()
	elif Coop.hosting():
		Coop.session.state.touch(self)
	return killed

func _touch(people: Array, pose: Transform3D = global_transform) -> bool:
	var killed := false
	for player: CharacterBody3D in people:
		if player.is_player_dead or player.global_position.distance_squared_to(pose.origin) > 3.0: continue
		var shape: CollisionShape3D = player.get_node("CollisionShape3D")
		var capsule := shape.shape as CapsuleShape3D
		var center := shape.global_position
		var half := capsule.height * 0.5 - capsule.radius
		var palm := pose * PALM
		# The eye and hood extend above the rounded end of a standing capsule.
		var eye: Vector3 = player.camera.global_position
		if palm.distance_to(eye) < 0.125 and _clear(pose * CHEST, eye, player) and _clear(palm, eye, player):
			player.turn_to_copper()
			killed = killed or player.is_player_dead
			continue
		for point: Vector3 in [palm, pose * CHEST, pose * Vector3(0, 0.56, 0)]:
			var axis := center + Vector3.UP * clampf(point.y - center.y, -half, half)
			var reach := 0.13 if point == palm else 0.29
			if point.distance_to(axis) > capsule.radius + reach: continue
			if _clear(pose * CHEST, axis, player) and _clear(point, axis, player):
				player.turn_to_copper()
				killed = killed or player.is_player_dead
				break
	return killed

func _next_phrase() -> int:
	if _remaining.is_empty():
		_remaining.assign(range(phrases.size()))
		_remaining.shuffle()
		if _remaining.back() == _last_phrase:
			_remaining.reverse()
	_last_phrase = _remaining.pop_back()
	return _last_phrase

func _end_rush() -> void:
	if not rushed: return
	_piano = -1
	if global_position.distance_to(_rush_origin) + 0.00001 >= PIANO_DISTANCE and not $Stop.playing:
		_piano = _next_phrase()
	rushed = false
	stops += 1
	_stop_pose = transform
	play_stop()
	if Coop.hosting(): Coop.session.state.touch(self)

func disengage() -> void:
	target_player = null
	_memory = 0.0
	_budget = 0.0
	rushed = false

func play_stop() -> void:
	if _piano >= 0 and not $Stop.playing:
		$Stop.stream = phrases[_piano]
		$Stop.play()
	if _swing: _swing.kill()
	_swing = create_tween()
	_swing.tween_method(_swing_at, 0.0, 1.0, 0.93)

func _swing_at(t: float) -> void:
	ladle.rotation.x = -0.56 * sin(t * TAU * 2.5) * exp(-3.8 * t)

func become_replica() -> void:
	_replica = true
	set_physics_process(false)

func net_state() -> Dictionary:
	return {"stops": stops, "rush": rushed, "halt": _stop_pose, "stamp": jump_stamp, "piano": _piano}

func apply_net_state(state: Dictionary) -> void:
	rushed = state.get("rush", rushed)
	_piano = state.get("piano", _piano)
	jump_stamp = state.get("stamp", jump_stamp)
	if state.has("halt"):
		_stop_pose = state.halt
		if _synced:
			transform = _stop_pose
			reset_physics_interpolation()
	if not _synced:
		_synced = true
		stops = state.get("stops", 0)
	elif state.get("stops", stops) > stops:
		stops = state.stops
		play_stop()
