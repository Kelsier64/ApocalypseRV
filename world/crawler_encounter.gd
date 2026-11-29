extends Node3D
class_name CrawlerEncounter
## Owns one short, non-interactive crossing in the outdoor world.

const Perception := preload("res://core/apparition_perception.gd")
const VARIANTS := [
	preload("res://enemies/crawler.tscn"),
	preload("res://enemies/reverse_crawler.tscn"),
]
const GROWL: SoundEvent = preload("res://assets/audio/events/raker/growl.tres")
const CLICK: SoundEvent = preload("res://assets/audio/events/raker/click.tres")
const DARK_DAYLIGHT := 0.24
const DARK_DISTANCE := Vector2(17.0, 24.0)
const FOG_DISTANCE_MAX := 36.0
const FIRST_DELAY := Vector2(45.0, 85.0)
const FLASHLIGHT_FIRST_DELAY_RATE := 4.0
const COOLDOWN := Vector2(110.0, 190.0)
const RETRY_DELAY := Vector2(12.0, 22.0)
const SPEED := 4.4
const MIN_PLAYER_DISTANCE := 13.0
const MAX_PLAYER_DISTANCE := 72.0
const SAMPLE_STEP := 1.2
const MAX_RISE := 0.65
const SIGHT_HEIGHT := Vector3(0.0, 0.58, 0.0)
const SCENERY_MASK := 1
const SAFE_FRAME := Rect2(-0.05, -0.08, 1.1, 1.16)

@onready var _world := get_parent() as Node3D
@onready var _clock := _world.get_node("WorldClock") as WorldClock
@onready var _start := _world.get_node_or_null("StartRun") as StartRun
@onready var _instances := _world.get_node_or_null("PoiInstances") as PoiInstanceManager
@onready var _generator := _world.get_node_or_null("WorldGenerator")
@onready var _sfx := get_node("/root/Sfx")

var crawler: Crawler
var rng := RandomNumberGenerator.new()
var _route := PackedVector3Array()
var _clearance := SphereShape3D.new()
var _ground_offset := Vector3.ZERO
var _segment := 0
var _along := 0.0
var _cue_in := 0.0
var _delay := 0.0
var _first_attempt := true
var _queued_variant := -1


func _ready() -> void:
	rng.randomize()
	_delay = rng.randf_range(FIRST_DELAY.x, FIRST_DELAY.y)


## Preview the next eligible pass using the production placement and weather rules.
func queue_pass(variant: int) -> void:
	_clear()
	_queued_variant = variant
	_delay = 0.0


func _physics_process(delta: float) -> void:
	var player := _world.get_node_or_null("Player") as CharacterBody3D
	if not _outdoors_available(player):
		_clear()
		return
	var camera := Perception.player_camera(self, player)
	if camera == null:
		if is_instance_valid(crawler): crawler.velocity = Vector3.ZERO
		return
	if is_instance_valid(crawler):
		_move_crawler(camera, delta)
		return

	var daylight := _clock.daylight()
	var beam: SpotLight3D
	if daylight <= DARK_DAYLIGHT:
		beam = _active_flashlight_beam(player)
		if beam == null: return
	elif _clock.effective_visual_weather().z < WorldWeather.FOG_LIGHT:
		return
	_delay -= delta * (FLASHLIGHT_FIRST_DELAY_RATE if beam != null and _first_attempt else 1.0)
	if _delay > 0.0: return
	_first_attempt = false
	if _try_crossing(camera, player, daylight, beam):
		_delay = rng.randf_range(COOLDOWN.x, COOLDOWN.y)
	else:
		_delay = rng.randf_range(RETRY_DELAY.x, RETRY_DELAY.y)


func _outdoors_available(player: CharacterBody3D) -> bool:
	if _instances != null and (_instances.busy or not _instances.active_id.is_empty()): return false
	if _start != null and _start.phase not in ["started", "closing", "sealed"]: return false
	if _generator != null and _generator.restoring_entities: return false
	return WorldEntities.same_world(self, player) and not player.is_queued_for_deletion() \
		and PlayerSurvival.simulation_active(player)


func _active_flashlight_beam(player: CharacterBody3D) -> SpotLight3D:
	var held := player.held_item_node as Flashlight
	if not is_instance_valid(held): return null
	var beam := held.get_node("Beam") as SpotLight3D
	return beam if beam.is_visible_in_tree() and beam.light_energy > 0.0 else null


func _try_crossing(camera: Camera3D, player: Node3D, daylight: float, beam: SpotLight3D) -> bool:
	var eye := camera.get_camera_transform()
	var forward := -beam.global_basis.z if beam != null else -eye.basis.z
	forward.y = 0.0
	if forward.length_squared() < 0.1: return false
	var environment := _clock.environment
	var fog_end := environment.fog_depth_end if environment != null else INF
	var distance := minf(FOG_DISTANCE_MAX, fog_end * 0.73)
	if beam != null:
		var dark_distance := lerpf(DARK_DISTANCE.x, DARK_DISTANCE.y, daylight / DARK_DAYLIGHT)
		distance = minf(distance, minf(dark_distance, beam.spot_range * 0.80))
	if distance < MIN_PLAYER_DISTANCE + 3.0 or distance + 2.0 >= fog_end: return false

	var space := get_world_3d().direct_space_state
	for attempt in range(6):
		var heading := forward.normalized().rotated(Vector3.UP, rng.randf_range(-0.34, 0.34))
		var side := heading.cross(Vector3.UP) * (-1.0 if rng.randf() < 0.5 else 1.0)
		var midpoint := eye.origin + heading * (distance * rng.randf_range(0.91, 1.05))
		var ground := _sample_ground(space, midpoint, 4.2)
		if ground == Vector3.INF: continue
		var silhouette := ground + SIGHT_HEIGHT
		if not Perception.point_in_frame(camera, silhouette, Rect2(0.08, 0.12, 0.84, 0.82)): continue
		if not Perception.clear_sight(camera, player, silhouette): continue
		if beam != null and not ApparitionLightExposure.is_exposed(self, [silhouette], [beam]): continue

		var entry := _trace_side(space, camera, player, ground, -side, distance, fog_end)
		if entry.is_empty(): continue
		var exit := _trace_side(space, camera, player, ground, side, distance, fog_end)
		if exit.is_empty(): continue
		entry.reverse()
		var midpoint_index := entry.size()
		entry.append(ground)
		entry.append_array(exit)
		_begin(entry, midpoint_index)
		return true
	return false


func _trace_side(space: PhysicsDirectSpaceState3D, camera: Camera3D, player: Node3D,
		midpoint: Vector3, direction: Vector3, distance: float, fog_end: float) -> PackedVector3Array:
	var result := PackedVector3Array()
	var previous := midpoint
	var eye := camera.get_camera_transform().origin
	for sample in range(1, ceili(distance * 2.15 / SAMPLE_STEP) + 1):
		var point := _sample_ground(space, previous + direction * SAMPLE_STEP, MAX_RISE)
		if point == Vector3.INF or eye.distance_to(point) >= MAX_PLAYER_DISTANCE - 1.0: break
		var obstruction := PhysicsRayQueryParameters3D.create(previous + SIGHT_HEIGHT, point + SIGHT_HEIGHT, SCENERY_MASK)
		if not space.intersect_ray(obstruction).is_empty(): break
		result.append(point)
		if sample >= 5 and _concealed(camera, player, point, direction, fog_end): return result
		previous = point
	return PackedVector3Array()


func _sample_ground(space: PhysicsDirectSpaceState3D, point: Vector3, reach: float) -> Vector3:
	var floor_query := PhysicsRayQueryParameters3D.create(point + Vector3.UP * reach,
		point - Vector3.UP * reach, SCENERY_MASK)
	var floor_hit := space.intersect_ray(floor_query)
	if floor_hit.is_empty() or not floor_hit.collider is StaticBody3D or floor_hit.normal.y < 0.78:
		return Vector3.INF
	var floor_point: Vector3 = floor_hit.position
	var body_query := PhysicsShapeQueryParameters3D.new()
	body_query.shape = _clearance
	body_query.transform.origin = floor_point + Vector3.UP * 0.68
	body_query.collision_mask = SCENERY_MASK
	return floor_point if space.intersect_shape(body_query, 1).is_empty() else Vector3.INF


func _concealed(camera: Camera3D, player: Node3D, point: Vector3, direction: Vector3, fog_end: float) -> bool:
	var viewport_size := camera.get_viewport().get_visible_rect().size
	var eye := camera.get_camera_transform().origin
	for offset in [-0.95, 0.0, 0.95]:
		var silhouette := point + SIGHT_HEIGHT + direction * float(offset)
		if eye.distance_to(silhouette) > fog_end + 1.0: continue
		if camera.is_position_behind(silhouette): continue
		if not SAFE_FRAME.has_point(camera.unproject_position(silhouette) / viewport_size): continue
		if Perception.clear_sight(camera, player, silhouette): return false
	return true


func _begin(route: PackedVector3Array, midpoint_index: int) -> void:
	_route = route
	_segment = 0
	_along = 0.0
	_cue_in = maxf(0.0, (midpoint_index * SAMPLE_STEP - 5.0) / SPEED)
	var variant := _queued_variant if _queued_variant in [0, 1] else rng.randi_range(0, VARIANTS.size() - 1)
	_queued_variant = -1
	crawler = VARIANTS[variant].instantiate()
	_ground_offset = Vector3.UP * crawler.get_node("BodyMesh").position.y
	crawler.position = to_local(route[0] - _ground_offset)
	add_child(crawler)
	_face(route[1] - route[0])


func _move_crawler(camera: Camera3D, delta: float) -> void:
	var eye := camera.get_camera_transform().origin
	var distance := eye.distance_to(crawler.global_position)
	if distance < MIN_PLAYER_DISTANCE or distance > MAX_PLAYER_DISTANCE:
		_clear()
		return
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
		_clear()
		return
	if _cue_in >= 0.0:
		_cue_in -= delta
		if _cue_in <= 0.0:
			_sfx.play(GROWL if rng.randf() < 0.6 else CLICK, crawler, Vector3(0, 0.62, -0.85))
			_cue_in = -1.0


func _face(span: Vector3) -> void:
	var heading := Vector3(span.x, 0.0, span.z).normalized()
	crawler.velocity = heading * SPEED
	crawler.global_rotation.y = atan2(-heading.x, -heading.z)


func _clear() -> void:
	if is_instance_valid(crawler):
		_sfx.stop_from(crawler)
		crawler.queue_free()
	crawler = null
