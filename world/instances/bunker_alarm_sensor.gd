class_name BunkerAlarmSensor
extends StaticBody3D
## A wall box that watches one line across a corridor. Its head tips up to the ceiling
## and back, so the way is open for a while. The beam runs along +Z from the head.

const SETTINGS = BunkerAlarm.SETTINGS
const LAMP_ON := Color(1.0, 0.09, 0.05)
const BEAM_RADIUS := 0.005

static var _beam_material: StandardMaterial3D
static var _lamp_material: StandardMaterial3D
var alarm: BunkerAlarm
## Distance from the head to the wall across, and headroom above the head.
var reach := 2.4
var headroom := 1.7
## A beam only trips after it has run clear once, so nobody trips it by standing there.
var _armed := false
var _clock := 0.0
@onready var head: Node3D = $Head
@onready var beam: MeshInstance3D = $Head/Beam
@onready var dot: MeshInstance3D = $Head/Dot
@onready var lamp: MeshInstance3D = $Lamp
@onready var glow: OmniLight3D = $Glow


func _ready() -> void:
	if _beam_material == null:
		_beam_material = StandardMaterial3D.new()
		_beam_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_beam_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_beam_material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_beam_material.albedo_color = Color(LAMP_ON, 0.85)
		_beam_material.disable_receive_shadows = true
		_lamp_material = StandardMaterial3D.new()
		_lamp_material.albedo_color = LAMP_ON.darkened(0.5)
		_lamp_material.emission_enabled = true
		_lamp_material.emission = LAMP_ON
		_lamp_material.emission_energy_multiplier = 3.0
	beam.material_override = _beam_material
	dot.material_override = _beam_material
	glow.light_color = LAMP_ON
	_show_state()


static func lit_lens() -> StandardMaterial3D:
	return _lamp_material


## Where on its round the head starts, in seconds, so the beams of a floor do not move together.
func start_at(seconds: float) -> void:
	_clock = seconds


static func cycle_seconds() -> float:
	return SETTINGS.watch_seconds + SETTINGS.away_seconds + 2.0 * SETTINGS.turn_seconds


## How far the head has tipped up at this point of its round, in radians.
static func tilt_at(seconds: float) -> float:
	var at := fposmod(seconds, cycle_seconds())
	var up := deg_to_rad(SETTINGS.away_degrees)
	if at < SETTINGS.watch_seconds: return 0.0
	at -= SETTINGS.watch_seconds
	if at < SETTINGS.turn_seconds: return up * smoothstep(0.0, 1.0, at / SETTINGS.turn_seconds)
	at -= SETTINGS.turn_seconds
	if at < SETTINGS.away_seconds: return up
	return up * smoothstep(1.0, 0.0, (at - SETTINGS.away_seconds) / SETTINGS.turn_seconds)


func turned_away() -> bool:
	return is_equal_approx(tilt_at(_clock), deg_to_rad(SETTINGS.away_degrees))


## Floor in the middle of the corridor, under the beam.
func floor_point() -> Vector3:
	return to_global(Vector3(0, head.position.y - SETTINGS.beam_height, head.position.z + reach * 0.5))


func beam_length(tilt: float) -> float:
	return minf(reach / maxf(cos(tilt), 0.001), headroom / maxf(sin(tilt), 0.001))


func _physics_process(delta: float) -> void:
	if alarm == null: return
	if alarm.watching():
		_clock += delta
		head.rotation.x = -tilt_at(_clock)
		var broken := _broken()
		if broken and _armed:
			_armed = false
			alarm.trip(self)
		elif not broken: _armed = true
	else: _armed = false
	_show_state()


## The end of the beam now, in the head's own direction.
func beam_end() -> Vector3:
	return head.global_position + head.global_basis.z.normalized() * beam_length(-head.rotation.x)


## Bodies without a physics layer break it too, so it measures them itself.
func _broken() -> bool:
	var from := head.global_position
	var to := beam_end()
	for actor in alarm.inside.get_children() + alarm.inside.entities.get_children():
		if not actor is CharacterBody3D or actor.is_queued_for_deletion(): continue
		if actor.global_position.distance_squared_to(from) > 36.0 or actor.get("is_dead") == true: continue
		if actor is Raker and actor.bunker_behavior != null and actor.bunker_behavior.heading_home(actor): continue
		for child in actor.get_children():
			if child is CollisionShape3D and not child.disabled and _touches(child, from, to): return true
	return false


static func _touches(collider: CollisionShape3D, from: Vector3, to: Vector3) -> bool:
	if not (collider.shape is CapsuleShape3D or collider.shape is CylinderShape3D): return false
	var radius: float = collider.shape.radius
	# A cylinder counts as a capsule of its own height.
	var half := collider.global_basis.y.normalized() * maxf(0.0, collider.shape.height * 0.5 - radius)
	var centre := collider.global_position
	var near := Geometry3D.get_closest_points_between_segments(from, to, centre - half, centre + half)
	return near[0].distance_to(near[1]) <= radius


func _show_state() -> void:
	var watching := alarm != null and alarm.watching()
	var sounding := alarm != null and alarm.remaining > 0.0
	beam.visible = watching
	dot.visible = watching
	if watching:
		var length := beam_length(-head.rotation.x)
		beam.scale.z = length
		beam.position.z = length * 0.5
		dot.position.z = length - 0.004
	var on := watching or (sounding and fposmod(alarm.remaining, 0.5) > 0.25)
	lamp.material_override = _lamp_material if on else null
	glow.visible = on
	glow.light_energy = 1.6 if sounding else 0.25
	glow.omni_range = 7.0 if sounding else 1.6
