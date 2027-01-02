extends Node3D
class_name CrawlerEncounter
## Stages one outdoor crossing in one player's view and owns any pursuit, of whoever comes near it.

const Perception := preload("res://core/apparition_perception.gd")
const REVERSE_CRAWLER := preload("res://enemies/reverse_crawler.tscn")
const GROWL: SoundEvent = preload("res://assets/audio/events/raker/growl.tres")
const CLICK: SoundEvent = preload("res://assets/audio/events/raker/click.tres")
const DARK_DAYLIGHT := 0.24
const NIGHTS_PER_ENCOUNTER := 3
const EVENING_START_HOUR := 17.0
const FOG_DISTANCE_MAX := 36.0
const FIRST_DELAY := Vector2(45.0, 85.0)
const FLASHLIGHT_FIRST_DELAY_RATE := 4.0
const RETRY_DELAY := Vector2(12.0, 22.0)
const MISSED_DELAY := Vector2(2.0, 4.0)
const SPEED := 4.4
const MIN_WALK_SPEED := 0.5
const REVEAL_LEAD := 1.25
const CUE_LEAD := 0.25
const VISIBLE_SECONDS := 0.22
const PURSUIT_DISTANCE := 8.0
const LOST_SECONDS := 8.0
const MAX_PLAYER_DISTANCE := 72.0
const SAMPLE_STEP := 1.2
const CLEAR_STEPS := 2
const MAX_SIDE_STEPS := 22
const MAX_RISE := 0.75
const SIGHT_HEIGHT := Vector3(0.0, 0.58, 0.0)
const SCENERY_MASK := 3
const SAFE_FRAME := Rect2(-0.05, -0.08, 1.1, 1.16)
const REVEAL_FRAME := Rect2(0.18, 0.1, 0.64, 0.87)

@onready var _world := get_parent() as Node3D
@onready var _clock := _world.get_node("WorldClock") as WorldClock
@onready var _start := _world.get_node_or_null("StartRun") as StartRun
@onready var _generator := _world.get_node_or_null("WorldGenerator")
@onready var _sfx := get_node("/root/Sfx")

var crawler: Crawler
var _player: CharacterBody3D
var rng := RandomNumberGenerator.new()
var _field: WorldField
var _route := PackedVector3Array()
var _clearance := SphereShape3D.new()
var _ground_offset := Vector3.ZERO
var _segment := 0
var _along := 0.0
var _night_pass := false
var _midpoint := 0
var _cue_in := 0.0
var _visible_for := 0.0
var _witnessed := false
var _delay := 0.0
var _exit_blocked := false
var _last_seen := Vector3.ZERO
var _lost_for := 0.0
var _first_attempt := true
var _night := -2
var _night_open := false
var _preview_queued := false


func _ready() -> void:
	_field = _generator.field if _generator != null else WorldField.new()
	rng.seed = _field.seed_for(0, "reverse_crawler_preview")


## Preview one pass using production placement and weather, independent of the calendar.
func queue_pass() -> void:
	_clear()
	_preview_queued = true
	_delay = 0.0


static func night_index_at(elapsed_seconds: float) -> int:
	return floori((elapsed_seconds - EVENING_START_HOUR * 3600.0) / WorldClock.DAY_SECONDS)


static func scheduled_night(world_seed: int, night: int) -> bool:
	if night < 0: return false
	var length := maxi(2, roundi(Difficulty.monster_wait(NIGHTS_PER_ENCOUNTER)))
	var shifted_night := night + posmod(world_seed, length)
	var block := floori(shifted_night / float(length))
	var calendar_rng := RandomNumberGenerator.new()
	calendar_rng.seed = ("reverse-crawler:%d:%d" % [world_seed, block]).hash()
	# Jitter within each block, never onto its last night, so two chances are never on consecutive nights.
	return posmod(shifted_night, length) == calendar_rng.randi_range(0, length - 2)


func _night_available() -> bool:
	if _preview_queued: return true
	var current_night := night_index_at(_clock.elapsed_seconds)
	if current_night != _night:
		_night = current_night
		_night_open = scheduled_night(_field.world_seed, _night)
		if _night_open:
			rng.seed = _field.seed_for(_night, "reverse_crawler")
			_first_attempt = true
			_delay = rng.randf_range(FIRST_DELAY.x, FIRST_DELAY.y)
	return _night_open


func _spend_opportunity() -> void:
	if _preview_queued:
		_preview_queued = false
	else:
		_night_open = false


func _physics_process(delta: float) -> void:
	if is_instance_valid(crawler):
		if not is_instance_valid(_player) or not _outdoors_available(_player):
			_clear()
			return
		var eyes := Perception.subject_camera(self, _player)
		if eyes == null: crawler.velocity = Vector3.ZERO
		else: _move_crawler(eyes, _player, delta)
		return

	_player = Perception.subject(self, _player, _walking_outdoors) as CharacterBody3D
	if _player == null or not _night_available(): return
	var beam: SpotLight3D
	if _clock.daylight() <= DARK_DAYLIGHT:
		_player = Perception.subject(self, _player, func(other: Node3D) -> bool: return _walking_outdoors(other) and _active_flashlight_beam(other) != null) as CharacterBody3D
		if _player == null: return
		beam = _active_flashlight_beam(_player)
	elif _clock.hour_of_day() >= EVENING_START_HOUR or _clock.effective_visual_weather().z < WorldWeather.FOG_LIGHT:
		return
	_delay = maxf(0.0, _delay - delta * (FLASHLIGHT_FIRST_DELAY_RATE if beam != null and _first_attempt else 1.0))
	if _delay > 0.0: return
	var camera := Perception.player_camera(self, _player)
	var motion := _player.get_real_velocity().slide(Vector3.UP)
	var view := -camera.get_camera_transform().basis.z
	if absf(view.y) > 0.5 or view.dot(motion.normalized()) < 0.70: return
	_first_attempt = false
	if not _try_crossing(camera, _player, motion, beam):
		_delay = rng.randf_range(RETRY_DELAY.x, RETRY_DELAY.y)


func _outdoors_available(player: CharacterBody3D) -> bool:
	if _start != null and _start.phase not in ["started", "closing", "sealed"]: return false
	if _generator != null and _generator.restoring_entities: return false
	if StationFloors.enclosing(player) != null: return false
	return WorldEntities.same_world(self, player) and not player.is_queued_for_deletion() \
		and PlayerSurvival.simulation_active(player)


func _walking_outdoors(player: Node3D) -> bool:
	if not player is CharacterBody3D or not _outdoors_available(player) or Perception.player_camera(self, player) == null: return false
	if player.get("seated_in") != null or not player.grounded(): return false
	return player.get_real_velocity().slide(Vector3.UP).length_squared() >= MIN_WALK_SPEED * MIN_WALK_SPEED


func _active_flashlight_beam(player: CharacterBody3D) -> SpotLight3D:
	var held := player.get("held_item_node") as Flashlight
	if not is_instance_valid(held): return null
	var beam := held.get_node("Beam") as SpotLight3D
	return beam if beam.is_visible_in_tree() and beam.light_energy > 0.0 else null


func _try_crossing(camera: Camera3D, player: Node3D, motion: Vector3, beam: SpotLight3D) -> bool:
	var eye := camera.get_camera_transform()
	var viewing := -beam.global_basis.z if beam != null else -eye.basis.z
	var forward := viewing.slide(Vector3.UP).normalized()
	if forward.dot(motion.normalized()) < 0.70: return false
	var fog_end := _fog_end()
	var distance := minf(FOG_DISTANCE_MAX, fog_end * 0.74)
	if beam != null:
		distance = minf(distance, beam.spot_range * 0.72)
	if distance < 11.0: return false

	# Allow for the walk during the sound cue and entry into the beam.
	var advance := motion * REVEAL_LEAD
	if not Perception.clear_sight(camera, player, eye.origin + advance): return false
	var space := get_world_3d().direct_space_state
	var side := forward.cross(Vector3.UP)
	for attempt in range(12):
		var direction := side if rng.randf() < 0.5 else -side
		direction = direction.rotated(Vector3.UP, rng.randf_range(-0.40, 0.40))
		var midpoint := eye.origin + advance + forward * (distance * rng.randf_range(0.89, 1.08)) \
			+ side * rng.randf_range(-2.6, 2.6)
		var ground := _sample_ground(space, midpoint, 4.2)
		if ground == Vector3.INF or not _can_reveal(camera, player, ground, beam, advance): continue
		var entry := _trace_side(camera, player, ground, -direction, forward, advance, beam)
		if entry.is_empty(): continue
		var entry_heading := (entry[-1] - entry[-2]).slide(Vector3.UP).normalized()
		if not _concealed(camera, player, entry[-1], entry_heading, fog_end, beam): continue
		if Perception.near_others(self, player, entry[-1], PURSUIT_DISTANCE) or not _hidden_from_others(player, entry[-1], entry_heading, beam): continue
		var exit := _trace_side(camera, player, ground, direction, forward, advance, beam)
		if exit.is_empty(): continue
		entry.reverse()
		var midpoint_index := entry.size()
		entry.append(ground)
		entry.append_array(exit)
		_player = player as CharacterBody3D
		_begin(entry, midpoint_index, beam != null)
		return true
	return false


func _trace_side(camera: Camera3D, player: Node3D, midpoint: Vector3,
		direction: Vector3, forward: Vector3, advance: Vector3, beam: SpotLight3D) -> PackedVector3Array:
	var result := PackedVector3Array()
	var previous := midpoint
	var space := get_world_3d().direct_space_state
	var fog_end := _fog_end()
	for sample in range(MAX_SIDE_STEPS):
		# In open fog the outer route curls away into the haze.
		var heading := (direction + forward * 1.45).normalized() if beam == null and sample >= CLEAR_STEPS else direction
		var point := _route_step(space, previous, heading)
		if point == Vector3.INF and sample >= CLEAR_STEPS:
			for turn in [0.55, -0.55, 1.05, -1.05]:
				point = _route_step(space, previous, heading.rotated(Vector3.UP, turn))
				if point != Vector3.INF: break
		if point == Vector3.INF: return PackedVector3Array()
		result.append(point)
		if sample < CLEAR_STEPS:
			if not _can_reveal(camera, player, point, beam, advance): return PackedVector3Array()
		elif _concealed(camera, player, point, (point - previous).slide(Vector3.UP).normalized(), fog_end, beam, advance):
			return result
		previous = point
	return PackedVector3Array()


func _route_step(space: PhysicsDirectSpaceState3D, from: Vector3, direction: Vector3) -> Vector3:
	var point := _sample_ground(space, from + direction * SAMPLE_STEP, MAX_RISE)
	if point == Vector3.INF: return point
	var obstruction := PhysicsRayQueryParameters3D.create(from + SIGHT_HEIGHT, point + SIGHT_HEIGHT, SCENERY_MASK)
	return point if space.intersect_ray(obstruction).is_empty() else Vector3.INF


func _sample_ground(space: PhysicsDirectSpaceState3D, point: Vector3, reach: float) -> Vector3:
	var floor_query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * reach,
		point - Vector3.UP * reach, SCENERY_MASK)
	var floor_hit := space.intersect_ray(floor_query)
	if floor_hit.is_empty() or not floor_hit.collider is StaticBody3D or floor_hit.normal.y < 0.70:
		return Vector3.INF
	var floor_point: Vector3 = floor_hit.position
	var body_query := PhysicsShapeQueryParameters3D.new()
	body_query.shape = _clearance
	body_query.transform.origin = floor_point + Vector3.UP * 0.68
	body_query.collision_mask = SCENERY_MASK
	return floor_point if space.intersect_shape(body_query, 1).is_empty() else Vector3.INF


func _fog_end() -> float:
	return _clock.environment.fog_depth_end if _clock.environment != null else INF


func _can_reveal(camera: Camera3D, player: Node3D, ground: Vector3,
		beam: SpotLight3D, advance := Vector3.ZERO) -> bool:
	var point := ground + SIGHT_HEIGHT
	if not Perception.point_in_frame(camera, point - advance, REVEAL_FRAME): return false
	if (camera.get_camera_transform().origin + advance).distance_to(point) >= _fog_end() * 0.87: return false
	if not Perception.clear_sight(camera, player, point, advance): return false
	return beam == null or ApparitionLightExposure.is_exposed(self, [point], [beam], advance)


func _concealed(camera: Camera3D, player: Node3D, point: Vector3, direction: Vector3,
		fog_end: float, beam: SpotLight3D = null, advance := Vector3.ZERO) -> bool:
	var viewport_size := camera.get_viewport().get_visible_rect().size
	if viewport_size.x <= 0.0 or viewport_size.y <= 0.0: return false
	var eye := camera.get_camera_transform().origin + advance
	for offset in [-0.95, 0.0, 0.95]:
		var silhouette := point + SIGHT_HEIGHT + direction * float(offset)
		if eye.distance_to(silhouette) > fog_end + 1.0: continue
		if camera.is_position_behind(silhouette - advance): continue
		if not SAFE_FRAME.has_point(camera.unproject_position(silhouette - advance) / viewport_size): continue
		if not Perception.clear_sight(camera, player, silhouette, advance): continue
		if beam == null or ApparitionLightExposure.is_exposed(self, [silhouette], [beam], advance):
			return false
	return true


## At night only what a beam lights can be seen, the subject's or their own.
func _hidden_from_others(player: Node3D, point: Vector3, direction: Vector3, beam: SpotLight3D = null) -> bool:
	for other in Perception.others(self, player):
		var view := Players.view_of(other)
		if view == null: continue
		if not _concealed(view, other, point, direction, _fog_end(), beam): return false
		var own := _active_flashlight_beam(other) if beam != null else null
		if own != null and not _concealed(view, other, point, direction, _fog_end(), own): return false
	return true


func _begin(route: PackedVector3Array, midpoint_index: int, at_night: bool) -> void:
	_route = route
	_segment = 0
	_along = 0.0
	_exit_blocked = false
	_night_pass = at_night
	_midpoint = midpoint_index
	_cue_in = CUE_LEAD
	_visible_for = 0.0
	_witnessed = false
	crawler = REVERSE_CRAWLER.instantiate()
	_ground_offset = Vector3.UP * crawler.get_node("BodyMesh").position.y
	crawler.position = to_local(route[0] - _ground_offset)
	add_child(crawler)
	_face(route[1] - route[0])
	crawler.velocity = Vector3.ZERO
	_sfx.play(CLICK, crawler, Vector3(0, 0.62, -0.85))


func _move_crawler(camera: Camera3D, player: CharacterBody3D, delta: float) -> void:
	var company := Perception.company(self, player)
	if Players.nearest(company, crawler.global_position).global_position.distance_to(crawler.global_position) > MAX_PLAYER_DISTANCE:
		_clear()
		return
	var silhouette := crawler.global_position + _ground_offset + SIGHT_HEIGHT
	if crawler.pursuing:
		_pursue_player(camera, player, Perception.clear_sight(camera, player, silhouette), delta)
		return
	for other in company:
		if not other is CharacterBody3D or other.global_position.distance_to(crawler.global_position) > PURSUIT_DISTANCE: continue
		var view := camera if other == player else Players.view_of(other)
		if view == null or not Perception.clear_sight(view, other, silhouette): continue
		_player = other
		_pursue_player(view, _player, true, delta)
		return
	var beam := _active_flashlight_beam(player) if _night_pass else null
	if _cue_in > 0.0:
		_cue_in -= delta
		if _cue_in > 0.0: return
		var advance := player.get_real_velocity().slide(Vector3.UP) * (REVEAL_LEAD - CUE_LEAD)
		var reveal_possible := (not _night_pass or beam != null) and _can_reveal(camera, player, _route[_midpoint], beam, advance)
		var heading := (_route[1] - _route[0]).slide(Vector3.UP).normalized()
		if not reveal_possible and _concealed(camera, player, _route[0], heading, _fog_end(), beam) and _hidden_from_others(player, _route[0], heading, beam):
			_retry_missed()
			return
	_watch_reveal(camera, player, beam, delta)
	_along += SPEED * delta
	while _segment < _route.size() - 1:
		var start := _route[_segment]
		var span := _route[_segment + 1] - start
		var length := span.length()
		if _along < length:
			crawler.global_position = start + span * (_along / length) - _ground_offset
			_face(span)
			break
		_along -= length
		_segment += 1
	if _segment == _route.size() - 1:
		_finish_crossing(camera, player, beam)


func _watch_reveal(camera: Camera3D, player: Node3D, beam: SpotLight3D, delta: float) -> void:
	if _witnessed: return
	var lit := (not _night_pass or beam != null) and _can_reveal(camera, player, crawler.global_position + _ground_offset, beam)
	_visible_for = _visible_for + delta if lit else 0.0
	if _visible_for >= VISIBLE_SECONDS:
		_witnessed = true
		_spend_opportunity()


func _finish_crossing(camera: Camera3D, player: Node3D, beam: SpotLight3D) -> void:
	var end := _route[-1]
	crawler.global_position = end - _ground_offset
	var heading := (end - _route[-2]).slide(Vector3.UP).normalized()
	if _concealed(camera, player, end, heading, _fog_end(), beam) and _hidden_from_others(player, end, heading, beam):
		if _witnessed: _clear()
		else: _retry_missed()
		return
	_along = 0.0
	if not _exit_blocked:
		var next := _route_step(get_world_3d().direct_space_state, end, heading)
		if next != Vector3.INF:
			_route.append(next)
			return
		_exit_blocked = true
	crawler.velocity = Vector3.ZERO


func _pursue_player(camera: Camera3D, player: CharacterBody3D, sees_player: bool, delta: float) -> void:
	if not crawler.pursuing:
		crawler.begin_pursuit()
		if PlayerControls.of(player).is_local(): _sfx.accent(&"chase", crawler)
		if not _witnessed: _spend_opportunity()
		_sfx.play(GROWL, crawler, Vector3(0, 0.62, -0.85))
	if sees_player:
		_last_seen = player.global_position
		_lost_for = 0.0
	else:
		_lost_for += delta
		var forward := -crawler.global_basis.z
		var at := crawler.global_position + _ground_offset
		if _lost_for >= LOST_SECONDS and _concealed(camera, player, at, forward, _fog_end()) and _hidden_from_others(player, at, forward):
			_clear()
			return
	var victim := player if crawler.pursue(player, _last_seen, sees_player, delta) else _run_into(player)
	if victim == null: return
	victim.blame("crawler")
	victim.kill()
	_clear()


## Anyone else in its way.
func _run_into(prey: Node3D) -> CharacterBody3D:
	var others := Perception.others(self, prey)
	for index in crawler.get_slide_collision_count():
		for other in others:
			if crawler.get_slide_collision(index).get_collider() == other: return other as CharacterBody3D
	return null


func _face(span: Vector3) -> void:
	var heading := Vector3(span.x, 0.0, span.z).normalized()
	crawler.velocity = heading * SPEED
	if not heading.is_zero_approx():
		crawler.global_rotation.y = atan2(-heading.x, -heading.z)


func _retry_missed() -> void:
	_delay = rng.randf_range(MISSED_DELAY.x, MISSED_DELAY.y)
	_clear()


func _clear() -> void:
	if is_instance_valid(crawler):
		_sfx.stop_from(crawler)
		crawler.queue_free()
	crawler = null
