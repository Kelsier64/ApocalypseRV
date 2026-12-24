class_name BunkerDrip
extends Node3D
## One leak. Water gathers at this node, falls straight down and lands `drop` metres below.
## Playback only: nothing here is saved, and enemies do not hear it.

signal landed(point: Vector3, strength: float)

const SOUND := preload("res://assets/audio/events/ambience/drip.tres")
const DROP_MESH := preload("res://assets/models/bunker_facility_devices/water_drop.res")
const GRAVITY := 9.8
const GATHER_SECONDS := 0.55
const BEADS := 4
const BEAD_SECONDS := 0.2
const FALLING := 4
## A leak in the next room is heard through the wall.
const WALL_DB := -11.0

static var _wet: StandardMaterial3D
var drop := 3.0
## Average seconds between drops.
var period := 2.0
var gain_db := 0.0
var _rng := RandomNumberGenerator.new()
var _clock := 0.0
var _wait := 0.0
var _released := PackedFloat32Array()
var _splash_at := -INF
var _beads := PackedVector2Array()
var _drops := MultiMesh.new()
var _room: PoiRoom
@onready var _sfx := get_node("/root/Sfx")


## Alpha keeps tiny drops out of the depth buffer, where they would streak the
## water's screen-space reflection. They draw after the water.
static func wet_material() -> StandardMaterial3D:
	if _wet == null:
		_wet = StandardMaterial3D.new()
		_wet.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_wet.render_priority = 1
		_wet.albedo_color = Color("aab5ac99")
		_wet.roughness = 0.18
	return _wet


func _ready() -> void:
	_rng.randomize()
	_wait = _rng.randf() * period
	_drops.transform_format = MultiMesh.TRANSFORM_3D
	_drops.mesh = DROP_MESH
	_drops.instance_count = 1 + FALLING + BEADS
	_drops.visible_instance_count = 0
	var visual := MultiMeshInstance3D.new()
	visual.name = "Drops"
	visual.multimesh = _drops
	visual.material_override = wet_material()
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.custom_aabb = AABB(Vector3(-0.2, -drop - 0.1, -0.2), Vector3(0.4, drop + 0.2, 0.4))
	add_child(visual)
	var above := get_parent()
	while above != null and not above is PoiRoom: above = above.get_parent()
	_room = above as PoiRoom


func _process(delta: float) -> void:
	var camera: Camera3D = _sfx.listener_camera()
	if camera == null or not _sfx.listening_to(self) \
			or camera.global_position.distance_to(global_position) > SOUND.attenuation.max_distance + drop:
		_drops.visible_instance_count = 0
		_released.clear()
		return
	_clock += delta
	_wait -= delta
	if _wait <= 0.0:
		if _released.size() < FALLING: _released.append(_clock)
		_wait = _pause()
	while not _released.is_empty() and _clock - _released[0] >= fall_seconds():
		_released.remove_at(0)
		_land(camera)
	_draw_drops()


func fall_seconds() -> float:
	return sqrt(2.0 * drop / GRAVITY)


## Leaks stutter: mostly near the period, sometimes two drops together or a long gap.
func _pause() -> float:
	var roll := _rng.randf()
	if roll < 0.14: return _rng.randf_range(0.16, 0.32)
	if roll < 0.24: return period * _rng.randf_range(1.8, 2.8)
	return period * _rng.randf_range(0.65, 1.35)


func _land(camera: Camera3D) -> void:
	var strength := _rng.randf_range(0.7, 1.15)
	_splash_at = _clock
	_beads.clear()
	for i in BEADS: _beads.append(Vector2.from_angle(_rng.randf() * TAU) * _rng.randf_range(0.03, 0.11))
	var heard := gain_db + linear_to_db(strength)
	if _room != null and not _room.occupancy().has_point(_room.to_local(camera.global_position)): heard += WALL_DB
	_sfx.play(SOUND, self, Vector3.DOWN * drop, heard)
	landed.emit(to_global(Vector3.DOWN * drop), strength)


func _draw_drops() -> void:
	var shown := 0
	var gathered := 1.0 - _wait / GATHER_SECONDS
	if gathered > 0.0:
		_drops.set_instance_transform(shown, _drop_pose(Vector3.ZERO, Vector3.ONE * gathered * 0.55))
		shown += 1
	for start in _released:
		var age := _clock - start
		# Falling water draws out into a short streak.
		var stretch := 1.0 + minf(age * 3.0, 2.2)
		_drops.set_instance_transform(shown, _drop_pose(Vector3.DOWN * GRAVITY * 0.5 * age * age, Vector3(0.5, 0.5 * stretch, 0.5)))
		shown += 1
	var splashed := _clock - _splash_at
	if splashed < BEAD_SECONDS:
		for bead in _beads:
			var out := bead * splashed / BEAD_SECONDS
			var lift := GRAVITY * 0.5 * splashed * (BEAD_SECONDS - splashed)
			_drops.set_instance_transform(shown, _drop_pose(Vector3(out.x, lift - drop, out.y), Vector3.ONE * 0.2))
			shown += 1
	_drops.visible_instance_count = shown


static func _drop_pose(at: Vector3, size: Vector3) -> Transform3D:
	return Transform3D(Basis.from_scale(size), at)
