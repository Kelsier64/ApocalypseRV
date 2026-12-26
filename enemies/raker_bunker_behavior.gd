extends RefCounted
## Adds bunker standby and patrol to the normal Raker sight and combat loop.

const RUN_SPEED := 2.0
const STEP_SECONDS := 0.5

var interior: Node3D
var rules: BunkerEncounterRules
var home_room: int
var patrol_room: int
var dormant: bool
var _investigate_at := Vector3.ZERO
var _investigate_remaining := 0.0
var _patrol_goal := -1
var _route := PackedVector3Array()
var _route_index := 0
var _route_retry := 0.0
var _step_wait := 0.0
var _path_follow := preload("res://enemies/raker_path_follow.gd").new()

func _init(inside: Node3D, home: int, neighbor: int, asleep: bool) -> void:
	interior = inside
	rules = inside.noise.rules
	home_room = home
	patrol_room = neighbor
	dormant = asleep

func capture() -> Dictionary:
	return {"home": home_room, "patrol": patrol_room, "dormant": dormant}

func hear(actor: Raker, position: Vector3, loudness: float) -> void:
	if not dormant or actor.is_dead or not actor.can_process(): return
	var offset := position - actor.global_position
	if absf(offset.y) > rules.hearing_height or offset.length_squared() > loudness * loudness: return
	dormant = false
	_investigate_at = position
	_investigate_remaining = rules.investigate_seconds

## An alarm on its floor calls it from any distance. It learns the place, not who set it off.
func summon(actor: Raker, position: Vector3, seconds: float) -> void:
	if actor.is_dead or not actor.can_process(): return
	dormant = false
	_investigate_at = position
	_investigate_remaining = seconds

func check_wake(actor: Raker) -> void:
	if not dormant: return
	if not actor._collect_player_candidates(rules.sight_wake_distance, true).is_empty():
		dormant = false
		return
	var body := actor.body_collision_shape
	var center := body.global_position
	var spread := Vector3.UP * (body.shape as CapsuleShape3D).height * 0.27
	var points := PackedVector3Array([center - spread, center, center + spread])
	for light in actor.get_tree().get_nodes_in_group(Groups.LOCAL_LIGHTS):
		if not light is SpotLight3D or not light.get_parent() is Flashlight or light.name != &"Beam": continue
		if not interior.is_ancestor_of(light) or not light.is_visible_in_tree(): continue
		var near_points := PackedVector3Array()
		for point in points:
			if light.global_position.distance_squared_to(point) <= rules.flashlight_wake_distance ** 2:
				near_points.append(point)
		if not near_points.is_empty() and ApparitionLightExposure.is_exposed(actor, near_points, [light]):
			dormant = false
			return

## Its feet pound while it runs, close enough together to make a trail.
func sound_run(actor: Raker, delta: float) -> void:
	_step_wait -= delta
	if _step_wait > 0.0 or actor.is_dead or actor.velocity.slide(Vector3.UP).length() < RUN_SPEED: return
	_step_wait = STEP_SECONDS
	if not interior.noise.covers_steps(actor.global_position): interior.noise.emit_faint(actor.global_position, rules.raker_loudness)

func leave_idle() -> void:
	_investigate_remaining = 0.0
	_patrol_goal = -1
	_route.clear()
	_route_retry = 0.0

func move_idle(actor: Raker, delta: float) -> bool:
	if _investigate_remaining > 0.0:
		_investigate_remaining -= delta
		if actor.global_position.distance_to(_investigate_at) > actor.nav_target_desired_distance:
			return actor._process_chase(delta, _investigate_at)
		_investigate_remaining = 0.0
	actor.velocity.x = 0.0
	actor.velocity.z = 0.0
	if patrol_room >= 0:
		_move_patrol(actor, delta)
	# The generic wander recovery may steer away from the patrol route.
	return false

func _move_patrol(actor: Raker, delta: float) -> void:
	if not _inside_pair(actor.global_position): return
	_route_retry -= delta
	if _route_retry > 0.0: return
	if _route.is_empty():
		if _patrol_goal < 0:
			_patrol_goal = patrol_room if interior.room_contains(home_room, actor.global_position) else home_room
		var other := home_room if _patrol_goal == patrol_room else patrol_room
		_route = interior.patrol_route(actor.global_position, other, _patrol_goal)
		_route_index = 0
		if _route.is_empty():
			_route_retry = 1.0
			return
	while _route_index < _route.size():
		var offset := (_route[_route_index] - actor.global_position).slide(Vector3.UP)
		# Corners are swung wide, so only the last point needs a close arrival.
		if offset.length() > (0.15 if _route_index == _route.size() - 1 else actor.nav_path_desired_distance):
			var heading: Vector3 = _path_follow.direction(interior.navigation.get_navigation_map(), _route, _route_index,
				actor.global_position + Vector3.UP * actor.nav_agent.path_height_offset, rules.patrol_speed)
			var direction := (offset.normalized() if heading.is_zero_approx() else heading) * rules.patrol_speed
			actor.velocity.x = direction.x
			actor.velocity.z = direction.z
			actor._face_movement_direction()
			if not _inside_pair(actor.global_position + actor.velocity.slide(Vector3.UP) * delta):
				actor.velocity.x = 0.0
				actor.velocity.z = 0.0
				_route.clear()
			return
		_route_index += 1
	_patrol_goal = home_room if _patrol_goal == patrol_room else patrol_room
	_route.clear()

func _inside_pair(point: Vector3) -> bool:
	return interior.room_contains(home_room, point) or interior.room_contains(patrol_room, point)
