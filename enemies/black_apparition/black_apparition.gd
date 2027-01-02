extends CharacterBody3D
class_name BlackApparition

const Perception := preload("res://core/apparition_perception.gd")
const Exposure := preload("res://core/apparition_light_exposure.gd")
const SCENE_PATH := "res://enemies/black_apparition/black_apparition.tscn"
const CENTER := Rect2(0.30, 0.30, 0.40, 0.40)
const GAZE_SECONDS := 2.0
const CHASE_SPEED := 6.5
const LOST_SECONDS := 10.0
const LIGHT_INTERVAL := 0.1
const REPATH_INTERVAL := 0.25
const SPAWN_ATTEMPTS := 24

enum Phase { HIDDEN, OBSERVING, FRENZIED }

@onready var _visual = $Visual
@onready var _body: CollisionShape3D = $CollisionShape3D
@onready var _capsule: CapsuleShape3D = _body.shape
var phase := Phase.HIDDEN
var placed_in_bunker := false
var _player: CharacterBody3D
var _bunker: Node3D
var _indoors := false
var _rng := RandomNumberGenerator.new()
var _gazes := {} # Seconds of unbroken stare, by camera.
var _relocation_time := 0.0
var _light_time := 0.0
var _lost_time := 0.0
var _last_seen := Vector3.ZERO
var _path := PackedVector3Array()
var _path_index := 0
var _repath_time := 0.0
var _daylight := false

func _ready() -> void:
	add_to_group(Groups.PURSUERS)
	var audio := preload("res://enemies/black_apparition/black_apparition_audio.gd").new()
	audio.name = "Audio"
	add_child(audio)

func configure(player: CharacterBody3D, indoors: bool, encounter_rng: RandomNumberGenerator = null) -> void:
	_player = player
	_indoors = indoors
	if encounter_rng != null: _rng = encounter_rng
	# Some interior doorways are lower than the outdoor model.
	var factor := 0.88 if indoors else 1.0
	_capsule = _capsule.duplicate() as CapsuleShape3D
	_capsule.height *= factor
	_capsule.radius *= factor
	_body.shape = _capsule
	_body.position.y = _capsule.height * 0.5
	_visual.scale = Vector3.ONE * factor

func is_pursuing(player: Node3D) -> bool:
	return phase == Phase.FRENZIED and player == _player

func prepare_bunker_spawn() -> void:
	placed_in_bunker = true
	configure(null, true)
	phase = Phase.OBSERVING
	_visual.begin_appearance()
	show()

func bind_bunker_player(player: CharacterBody3D, interior: Node3D) -> void:
	_player = player
	_bunker = interior
	process_mode = Node.PROCESS_MODE_INHERIT
	# The player got out while it gave chase. It is not left waiting at the door.
	if phase == Phase.FRENZIED: _return_to_bunker_darkness()

func refresh_bunker_darkness() -> void:
	if phase == Phase.HIDDEN or not is_instance_valid(_bunker): return
	var dark_rooms: Array[int] = _bunker.dark_room_indices(_bunker.floor_at(global_position))
	if phase == Phase.OBSERVING:
		for index in dark_rooms:
			if _bunker.room_contains(index, global_position): return
	_return_to_bunker_darkness()

func _return_to_bunker_darkness() -> void:
	var bounds := _body.transform * _capsule.get_debug_mesh().get_aabb()
	var player_position := _player.global_position if is_instance_valid(_player) else Vector3.INF
	var refuge: Variant = _bunker.bunker_refuge(global_position, bounds, player_position)
	if refuge == null:
		_retire()
		return
	global_transform = refuge
	reset_physics_interpolation()
	velocity = Vector3.ZERO
	phase = Phase.OBSERVING
	_visual.running = false
	_visual.begin_appearance()
	_gazes.clear()
	_light_time = 0.0
	_lost_time = 0.0
	_last_seen = Vector3.ZERO
	_path.clear()

func capture_bunker_state() -> Dictionary:
	return {"phase": phase, "last_seen": _last_seen, "lost_time": _lost_time, "velocity": velocity}

func restore_bunker_state(state: Dictionary) -> void:
	prepare_bunker_spawn()
	phase = state.phase
	_last_seen = state.last_seen
	_lost_time = state.lost_time
	velocity = state.velocity
	_visual.running = phase == Phase.FRENZIED

static func valid_bunker_state(state: Variant) -> bool:
	return state is Dictionary and state.get("phase") is int and state.phase in [Phase.OBSERVING, Phase.FRENZIED] \
		and CheckpointSchema.vector(state.get("last_seen")) and CheckpointSchema.vector(state.get("velocity")) \
		and VehicleSnapshot._number(state.get("lost_time")) and state.lost_time >= 0.0

func set_daylight(daylight: bool) -> void:
	_daylight = daylight and not _indoors

func try_emerge() -> bool:
	var camera := Perception.subject_camera(self, _player)
	if camera == null: return false
	var point := _find_dark_spot(camera)
	if not point.is_finite(): return false
	emerge(point, camera)
	return true

func emerge(at: Vector3, camera: Camera3D) -> void:
	global_position = at
	var facing := (camera.global_position - at).slide(Vector3.UP)
	if not facing.is_zero_approx(): look_at(at + facing)
	velocity = Vector3.ZERO
	reset_physics_interpolation()
	_visual.begin_appearance()
	_visual.focus = camera.global_position
	phase = Phase.OBSERVING
	_gazes.clear()
	_light_time = 0.0
	_relocation_time = _rng.randf_range(12.0, 24.0)
	show()

func _physics_process(delta: float) -> void:
	# One placed in a bunker outlives its prey and turns to whoever is nearest.
	if is_instance_valid(_bunker) and not (is_instance_valid(_player) and _player in Players.here(self)):
		var nearest := Players.nearest(Players.here(self), global_position)
		if nearest != null: _player = nearest
	if phase == Phase.HIDDEN or not is_instance_valid(_player) or not WorldEntities.same_world(self, _player) or not PlayerSurvival.simulation_active(_player):
		_gazes.clear()
		return
	var camera := Perception.subject_camera(self, _player)
	if camera == null:
		_gazes.clear()
		return
	if _take_touched(): return
	if phase == Phase.FRENZIED:
		_chase(camera, delta)
	else:
		_observe(camera, delta)

func _observe(camera: Camera3D, delta: float) -> void:
	_visual.focus = camera.global_position
	if _daylight and _outside_view(camera, global_position) and _witness(global_position) == null:
		_retire()
		return
	var points: PackedVector3Array = _visual.gaze_points()
	if points.size() != 2: points = _body_points(global_position)
	var gazes := {}
	for player in Perception.company(self, _player):
		var view := Perception.player_camera(self, player)
		if view == null or not _watched(view, player, points): continue
		gazes[view] = _gazes.get(view, 0.0) + delta
		if gazes[view] >= GAZE_SECONDS:
			_frenzy(player)
			return
	_gazes = gazes
	_light_time -= delta
	if _light_time <= 0.0:
		_light_time = LIGHT_INTERVAL
		points.append(global_position + Vector3.UP * (_capsule.height * 0.29))
		if Exposure.is_exposed(self, points, Exposure.active_lights(self)):
			_frenzy(Players.nearest(Perception.company(self, _player), global_position))
			return
	_relocation_time -= delta
	if not placed_in_bunker and _relocation_time <= 0.0 and _outside_view(camera, global_position) and _witness(global_position) == null:
		_relocation_time = _rng.randf_range(12.0, 24.0)
		var point := _find_dark_spot(camera)
		if point.is_finite(): emerge(point, camera)

func _watched(camera: Camera3D, player: Node3D, points: PackedVector3Array) -> bool:
	return (Perception.point_in_frame(camera, points[0], CENTER) or Perception.point_in_frame(camera, points[1], CENTER)) \
		and camera.is_position_in_frustum(points[1]) and Perception.clear_sight(camera, player, points[0]) \
		and Perception.clear_sight(camera, player, points[1])

func _frenzy(prey: Node3D = null) -> void:
	if prey != null: _player = prey
	if PlayerControls.of(_player).is_local(): get_node("/root/Sfx").accent(&"chase", self)
	phase = Phase.FRENZIED
	_visual.running = true
	_last_seen = _player.global_position
	_lost_time = 0.0
	_repath_time = 0.0
	_path.clear()

func _chase(camera: Camera3D, delta: float) -> void:
	var head := global_position + Vector3.UP * (_capsule.height * 0.89)
	var sees_player := Perception.clear_sight(camera, _player, head)
	if sees_player:
		_last_seen = _player.global_position
		_lost_time = 0.0
	else:
		_lost_time += delta
		var witness := _witness(global_position) if _lost_time >= LOST_SECONDS else null
		if witness != null:
			_frenzy(witness)
			return
		if _lost_time >= LOST_SECONDS and (placed_in_bunker or _outside_view(camera, global_position)):
			if placed_in_bunker and is_instance_valid(_bunker): _return_to_bunker_darkness()
			else: _retire()
			return
	var toward := _chase_direction(sees_player, delta)
	if not toward.is_zero_approx(): look_at(global_position + toward)
	velocity.x = toward.x * CHASE_SPEED
	velocity.z = toward.z * CHASE_SPEED
	velocity.y = -0.5 if is_on_floor() else maxf(-24.0, velocity.y - 18.0 * delta)
	var before := global_position
	move_and_slide()
	_visual.advance_stride((global_position - before).slide(Vector3.UP).length(), delta)
	for index in get_slide_collision_count():
		for player in Perception.company(self, _player):
			if get_slide_collision(index).get_collider() != player: continue
			_take(player)
			return
	_take_touched()

func _take_touched() -> bool:
	for player in Perception.company(self, _player):
		if not _touches(player): continue
		_take(player)
		return true
	return false

func _take(player: Node3D) -> void:
	player.blame("unknown") # The network has no word for it.
	player.kill()
	_retire()

func _chase_direction(sees_player: bool, delta: float) -> Vector3:
	# The same world's navmesh routes around walls and other solid obstacles.
	_repath_time -= delta
	if _repath_time <= 0.0:
		_repath_time = REPATH_INTERVAL
		var map := get_world_3d().navigation_map
		_path.clear()
		if NavigationServer3D.map_get_iteration_id(map) > 0:
			_path = NavigationServer3D.map_get_path(map, global_position, _last_seen, true)
		_path_index = 0
	while _path_index < _path.size():
		var offset := _path[_path_index] - global_position
		var flat := offset.slide(Vector3.UP)
		if flat.length_squared() > 0.16: return flat.normalized()
		_path_index += 1
	if sees_player and absf(_last_seen.y - global_position.y) < 0.8:
		return (_last_seen - global_position).slide(Vector3.UP).normalized()
	return Vector3.ZERO

func _touches(player: Node3D) -> bool:
	if Perception.touching_seated_player(self, player, _capsule): return true
	if not player is CollisionObject3D or player.global_position.distance_squared_to(global_position) > 9.0: return false
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = _capsule
	query.transform = _body.global_transform
	query.collision_mask = player.collision_layer
	query.margin = 0.015
	for hit in get_world_3d().direct_space_state.intersect_shape(query, 12):
		if hit.collider == player: return true
	return false

func _retire() -> void:
	phase = Phase.HIDDEN
	velocity = Vector3.ZERO
	hide()
	if placed_in_bunker: queue_free()

func _outside_view(camera: Camera3D, point: Vector3) -> bool:
	var radius := _view_radius()
	var center := point + Vector3.UP * (_capsule.height * 0.5)
	for plane in camera.get_frustum():
		if plane.distance_to(center) > radius: return true
	return false

func _view_radius() -> float:
	return 2.4 if phase == Phase.FRENZIED else 1.45

## Another player who could see it standing there.
func _witness(point: Vector3) -> Node3D:
	var points := _body_points(point)
	points.insert(0, point + Vector3.UP * (_capsule.height * 0.5))
	return Perception.witness(self, _player, points, _view_radius())

func _body_points(point: Vector3) -> PackedVector3Array:
	return PackedVector3Array([
		point + Vector3.UP * (_capsule.height * 0.72),
		point + Vector3.UP * (_capsule.height * 0.89)])

func _find_dark_spot(camera: Camera3D) -> Vector3:
	var space := get_world_3d().direct_space_state
	var map := get_world_3d().navigation_map
	var player_floor := _player.global_position
	if _indoors:
		if NavigationServer3D.map_get_iteration_id(map) == 0: return Vector3.INF
		player_floor = NavigationServer3D.map_get_closest_point(map, player_floor)
	var view_forward := -camera.global_basis.z.slide(Vector3.UP).normalized()
	if view_forward.is_zero_approx(): view_forward = Vector3.FORWARD
	var min_distance := 5.0 if _indoors else 20.0
	var max_distance := 17.0 if _indoors else 39.0
	var frustum_distance := minf(max_distance, Perception.sight_limit(camera))
	if frustum_distance <= min_distance: return Vector3.INF
	var lights := Exposure.active_lights(self)
	var station := StationFloors.enclosing(_player) if _indoors else null
	for _attempt in SPAWN_ATTEMPTS:
		var angle := deg_to_rad(_rng.randf_range(55.0, 178.0))
		if _rng.randf() < 0.5: angle = -angle
		var sample := player_floor + view_forward.rotated(Vector3.UP, angle) * _rng.randf_range(min_distance, frustum_distance)
		var point := _spawn_floor(space, map, sample)
		if not point.is_finite() or not _outside_view(camera, point): continue
		# The yard shares the station's navigation, but not its dark.
		if station != null and not station.contains(point): continue
		# A working dispatch room is the one place that stays safe however dim it is.
		if get_tree().get_nodes_in_group(DispatchRoom.REFUGE).any(func(refuge: DispatchRoom) -> bool: return refuge.shelters(point)): continue
		var distance := (point - player_floor).slide(Vector3.UP).length()
		if distance < min_distance or distance > frustum_distance: continue
		if phase != Phase.HIDDEN and point.distance_squared_to(global_position) < 16.0: continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _capsule
		query.transform = Transform3D(Basis.IDENTITY, point + _body.position)
		query.collision_mask = collision_mask
		if not space.intersect_shape(query, 1).is_empty(): continue
		if _indoors:
			var path := NavigationServer3D.map_get_path(map, point, player_floor, true)
			if path.size() < 2 or path[-1].distance_to(player_floor) > 1.1: continue
		else:
			var points := _body_points(point)
			if not Perception.clear_sight(camera, _player, points[1]): continue
		var light_points := _body_points(point)
		light_points.append(point + Vector3.UP * (_capsule.height * 0.29))
		if Exposure.is_exposed(self, light_points, lights): continue
		if not Perception.near_others(self, _player, point, min_distance) and _witness(point) == null: return point
	return Vector3.INF

func _spawn_floor(space: PhysicsDirectSpaceState3D, map: RID, sample: Vector3) -> Vector3:
	var height := 10.0
	if _indoors:
		var projected := NavigationServer3D.map_get_closest_point(map, sample)
		if absf(projected.y - sample.y) > 0.9 or projected.distance_to(sample) > 3.0: return Vector3.INF
		sample = projected
		height = 0.7
	var ray := PhysicsRayQueryParameters3D.create(sample + Vector3.UP * height, sample - Vector3.UP * height, 1)
	var hit := space.intersect_ray(ray)
	if hit.is_empty() or hit.normal.y < 0.82: return Vector3.INF
	if not _indoors:
		var surface: Node = hit.collider.get_parent()
		if not surface is MeshInstance3D or not surface.get_parent() is ChunkGenerator or surface.name not in [&"Ground", &"Road"]: return Vector3.INF
	return hit.position + Vector3.UP * (_capsule.radius * (1.0 / hit.normal.y - 1.0) + 0.025)
