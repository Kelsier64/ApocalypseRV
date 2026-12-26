class_name BunkerDownpour
extends Node3D
## Water falling through the whole ceiling of one flooded room. It covers footsteps, so
## nothing hears anybody run in there, and it covers monsters for whoever listens inside.
## Coordinates are room-local. Nothing here is saved.

const SETTINGS: BunkerFacilitySettings = BunkerFacility.DEFAULT_SETTINGS
const DROPS := preload("res://world/poi_kit/materials/bunker/downpour.gdshader")
const SOUND := preload("res://assets/audio/bunker_hazards/downpour.wav")
## Drops in the air for each stream.
const DROPS_PER_STREAM := 3
const BEADS := 5
## How fast the sound changes in a doorway, in full changes per second.
const ENTER_SPEED := 4.0

var flood: BunkerFlood
var streams := PackedVector4Array()
var _drops := ShaderMaterial.new()
var _loop := SoundLoop.new()
var _clock := 0.0
## 1 while the listener is in the room, 0 outside.
var _within := 0.0
@onready var _sfx := get_node("/root/Sfx")


func setup(room_water: BunkerFlood, falls: PackedVector4Array, variation: int) -> void:
	flood = room_water
	streams = falls
	flood.rain(1.0)
	_drops.shader = DROPS
	var rng := RandomNumberGenerator.new()
	rng.seed = variation
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_custom_data = true
	batch.mesh = _drop_mesh()
	batch.instance_count = streams.size() * DROPS_PER_STREAM
	for i in batch.instance_count:
		var fall := streams[i / DROPS_PER_STREAM]
		batch.set_instance_transform(i, Transform3D(Basis(Vector3.UP, rng.randf() * TAU), Vector3(fall.x, fall.y, fall.z)))
		# Phase, pause between two drops, height of the fall, variation.
		batch.set_instance_custom_data(i, Color(rng.randf(), rng.randf_range(0.2, 0.75), fall.w, rng.randf()))
	var visual := MultiMeshInstance3D.new()
	visual.name = "Drops"
	visual.multimesh = batch
	visual.material_override = _drops
	visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var size := Vector3(flood.room.footprint.x, flood.room.clear_height, flood.room.footprint.y)
	visual.custom_aabb = AABB(Vector3(-size.x * 0.5, 0, -size.z * 0.5), size)
	add_child(visual)
	_loop.name = "Water"
	_loop.stream = SOUND
	_loop.bus = &"Exterior"
	_loop.base_db = SETTINGS.rain_db
	preload("res://assets/audio/attenuation/steps.tres").apply(_loop)
	add_child(_loop)


## Whether the falling water covers a step or a listener at this global point.
func covers(point: Vector3) -> bool:
	return flood.room.occupancy().has_point(flood.room.to_local(point))


func _process(delta: float) -> void:
	var camera: Camera3D = _sfx.listener_camera()
	var heard: bool = camera != null and _sfx.listening_to(self)
	visible = heard
	if not heard:
		_loop.set_level(0.0)
		return
	_clock += delta
	_drops.set_shader_parameter("clock", _clock)
	var inside := covers(camera.global_position)
	_within = move_toward(_within, 1.0 if inside else 0.0, delta * ENTER_SPEED)
	_sfx.monster_masking = _within
	# The whole room sounds, so the nearest part of it is what the listener hears.
	var half := flood.room.footprint * 0.5 - Vector2.ONE * 0.4
	var ear := to_local(camera.global_position)
	_loop.position = Vector3(clampf(ear.x, -half.x, half.x), flood.room.clear_height * 0.75, clampf(ear.z, -half.y, half.y))
	_loop.set_level(db_to_linear(lerpf(SETTINGS.rain_wall_db, 0.0, _within)))


func _exit_tree() -> void:
	if _within > 0.0: _sfx.monster_masking = 0.0


## One falling drop and the beads it breaks into. UV.x numbers the part, UV2 is the way
## a bead flies.
static func _drop_mesh() -> ArrayMesh:
	var parts := SurfaceTool.new()
	parts.begin(Mesh.PRIMITIVE_TRIANGLES)
	for part in 1 + BEADS:
		var way := Vector2.from_angle(TAU * part / BEADS) * (0.7 + 0.3 * (part % 2)) if part > 0 else Vector2.ZERO
		for side in 4:
			var corners := [Vector3.RIGHT.rotated(Vector3.UP, side * PI / 2), Vector3.RIGHT.rotated(Vector3.UP, (side + 1) * PI / 2)]
			for tip: Vector3 in [Vector3.UP, Vector3.DOWN]:
				var triangle := [tip, corners[0], corners[1]] if tip.y < 0.0 else [tip, corners[1], corners[0]]
				for corner: Vector3 in triangle:
					parts.set_normal(corner)
					parts.set_uv(Vector2(part, 0))
					parts.set_uv2(way)
					parts.add_vertex(corner * 0.5)
	return parts.commit()
