extends Node3D
class_name LighthouseBeam
## The searchlight: a spot light that lights the ground, a drawn shaft of lit haze
## and the glare of the lens. The shaft and the glare ignore the distance fog and
## are the same in both renderers, so the giant is seen long before it is heard.
const LIGHT_ENERGY := 34.0
const SPILL_ENERGY := 1.6
const LENS_RADIUS := 0.95
const REACH_SECONDS := 0.05
## Rays around the middle one, as in the shaft's shader.
const RAYS := 8
const RAY_SHARE := 0.65
## Haze the shaft lights up on a dry night, and the share rain adds at its heaviest.
const HAZE := 1.0
const RAIN_HAZE := 0.5

@export var shaft_material: ShaderMaterial
var reach := 0.0
var _reach_target := 0.0
var _rim := PackedFloat32Array()
var _rim_target := PackedFloat32Array()
var _reach_wait := 0.0
var _length := 0.0
var _clock: WorldClock
@onready var light: SpotLight3D = $Light
@onready var spill: OmniLight3D = $Spill
@onready var shaft: MeshInstance3D = $Shaft
@onready var flare: MeshInstance3D = $Flare
@onready var _flare_material: ShaderMaterial = flare.material_override

func _ready() -> void:
	# Black apparitions hunt light that falls on them. This beam is not such a light.
	for lamp: Light3D in [light, spill]: lamp.set_meta(ApparitionLightExposure.IGNORED, true)
	var ancestor := get_parent()
	while ancestor != null and _clock == null:
		_clock = ancestor.get_node_or_null("WorldClock") as WorldClock
		ancestor = ancestor.get_parent()

func _build_shaft(settings: LighthouseGiantSettings) -> void:
	_length = settings.beam_range
	var spread := tan(deg_to_rad(settings.beam_half_angle_degrees))
	var cone := CylinderMesh.new()
	cone.height = _length
	cone.bottom_radius = LENS_RADIUS
	cone.top_radius = LENS_RADIUS + spread * _length
	cone.radial_segments = 24
	cone.rings = 1
	cone.material = shaft_material
	shaft.mesh = cone
	# The mesh runs from the lens along the beam; its own axis is +Y.
	shaft.transform = Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3(0, 0, -_length * 0.5))
	shaft_material.set_shader_parameter("lens_radius", LENS_RADIUS)
	shaft_material.set_shader_parameter("spread", spread)
	shaft_material.set_shader_parameter("beam_length", _length)
	light.spot_range = _length
	light.spot_attenuation = 0.6
	light.spot_angle_attenuation = 0.35

func place(lens: Vector3, direction: Vector3, power: float, settings: LighthouseGiantSettings, giant: CollisionObject3D) -> void:
	if _length != settings.beam_range: _build_shaft(settings)
	var up := Vector3.UP if absf(direction.y) < 0.98 else Vector3.FORWARD
	global_transform = Transform3D(Basis.looking_at(direction, up), lens)
	visible = power > 0.001
	if not visible: return
	_measure_reach(direction, giant, tan(deg_to_rad(settings.beam_half_angle_degrees)))
	# A carbon arc never burns quite steady.
	var time := Time.get_ticks_msec() * 0.001
	var arc := power * power * (1.0 + 0.035 * sin(time * 23.0) + 0.03 * sin(time * 61.0 + 1.3))
	light.light_energy = LIGHT_ENERGY * arc
	# The spot starts at a point but the shaft at the whole lens: match them where the beam lands.
	var landing := maxf(reach, 4.0)
	light.spot_angle = rad_to_deg(atan(LENS_RADIUS / landing + tan(deg_to_rad(settings.beam_half_angle_degrees))))
	spill.light_energy = SPILL_ENERGY * arc
	var rain := _clock.weather.sample().y * 0.5 if _clock != null else 0.0
	shaft_material.set_shader_parameter("reach", reach)
	shaft_material.set_shader_parameter("rim", _rim)
	shaft_material.set_shader_parameter("strength", arc * HAZE * (1.0 + RAIN_HAZE * rain))
	_flare_material.set_shader_parameter("strength", arc)

## The shaft ends at the first solid thing, measured along its middle and around it, so
## a wall or a shed cuts only the part of the light it is in the way of.
func _measure_reach(direction: Vector3, giant: CollisionObject3D, spread: float) -> void:
	var delta := get_physics_process_delta_time()
	_reach_wait -= delta
	if _reach_wait <= 0.0:
		_reach_wait = REACH_SECONDS
		_rim_target.resize(RAYS)
		_reach_target = _free_length(direction, Vector3.ZERO, spread, giant)
		for index in RAYS:
			var turn := TAU * index / RAYS
			_rim_target[index] = _free_length(direction, (global_basis.x * cos(turn) + global_basis.y * sin(turn)) * RAY_SHARE, spread, giant)
	# The rest of the light still passes a post or a trunk that covers one ray, so ease.
	var ease := 1.0 if reach <= 0.0 else 1.0 - exp(-10.0 * delta)
	reach = lerpf(reach, _reach_target, ease)
	if _rim.is_empty(): _rim = _rim_target.duplicate()
	for index in RAYS: _rim[index] = lerpf(_rim[index], _rim_target[index], ease)

## Free distance along the beam for the part of it this far off its middle, in radii.
func _free_length(direction: Vector3, aside: Vector3, spread: float, giant: CollisionObject3D) -> float:
	var from := global_position + aside * LENS_RADIUS
	var query := PhysicsRayQueryParameters3D.create(from, from + (direction + aside * spread) * _length, 1, [giant.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return _length if hit.is_empty() else (hit.position - from).dot(direction)
