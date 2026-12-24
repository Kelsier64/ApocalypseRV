class_name BunkerPuddle
extends MeshInstance3D
## Leaked water that ripples where drops land. Coordinates are mesh-local.

const WATER := preload("res://world/poi_kit/materials/bunker/leak_water.gdshader")
## Rings a drop starts are gone after this long.
const RING_SECONDS := 2.6
const SLOTS := 4

## Half size of the wet patch. Zero ripples the mesh this node already has.
@export var reach := Vector2.ZERO
@export var ceiling_stain := false
var variation := 0.0
var _water := ShaderMaterial.new()
var _drips := PackedVector4Array()
var _next := 0
var _clock := 0.0


func _ready() -> void:
	_drips.resize(SLOTS)
	_water.shader = WATER
	_water.set_shader_parameter("extent", reach)
	_water.set_shader_parameter("ceiling_stain", ceiling_stain)
	_water.set_shader_parameter("variation", variation)
	_water.set_shader_parameter("drips", _drips)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if reach != Vector2.ZERO:
		var sheet := PlaneMesh.new()
		sheet.size = reach * 3.0
		mesh = sheet
	else:
		# The authored pools model still rings as a second surface. Real ones replace them.
		var pool := ArrayMesh.new()
		pool.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, mesh.surface_get_arrays(0))
		mesh = pool
	set_surface_override_material(0, _water)
	set_process(false)


## A drop landed at this global point.
func drip(point: Vector3, strength: float) -> void:
	var at := to_local(point)
	_drips[_next] = Vector4(at.x, at.z, _clock, strength)
	_next = (_next + 1) % SLOTS
	_water.set_shader_parameter("drips", _drips)
	set_process(true)


func _process(delta: float) -> void:
	_clock += delta
	_water.set_shader_parameter("clock", _clock)
	for landed in _drips:
		if landed.w > 0.0 and _clock - landed.z < RING_SECONDS: return
	set_process(false)
