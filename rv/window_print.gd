class_name RVWindowPrint
extends MeshInstance3D
## One handprint on the outside of a pane. It is a child of the glass, so it moves with a door
## and goes when the panel does. Session only: saves do not hold it.

const SHADER := preload("res://rv/window_print.gdshader")
## Off the outer face, clear of the crack overlay on damaged glass.
const LIFT := 0.0015
## Game seconds of light rain that clean the glass. Heavy rain takes half as long.
const WASH_SECONDS := 3600.0
const COVER_REACH := 60.0

var wash := 0.0
var _outward := Vector3.ZERO

static func leave(pane: RVWindowPanes.Pane, palm: Transform3D, stamp: Dictionary, grain: float) -> RVWindowPrint:
	var mark := RVWindowPrint.new()
	mark.name = "Handprint"
	var quad := QuadMesh.new()
	quad.size = stamp.size
	mark.mesh = quad
	var material := ShaderMaterial.new()
	material.shader = SHADER
	material.set_shader_parameter("contact", stamp.texture)
	material.set_shader_parameter("grain_offset", grain)
	mark.material_override = material
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var offset: Vector2 = stamp.offset
	mark.transform = pane.frame * palm * Transform3D(Basis.IDENTITY, Vector3(offset.x, offset.y, 0.0))
	mark.position -= pane.frame.basis.z * LIFT
	mark._outward = -pane.frame.basis.z
	pane.glass.add_child(mark)
	pane.panel.removing.connect(mark.queue_free)
	return mark

## True under open sky. Rain does not reach glass parked under a roof.
func in_the_open() -> bool:
	var glass := get_parent() as Node3D
	var from := global_position + (glass.global_basis * _outward).normalized() * 0.3
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * COVER_REACH, 1)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

## `amount` is rain strength times game seconds.
func rain(amount: float) -> void:
	wash = minf(1.0, wash + amount / WASH_SECONDS)
	(material_override as ShaderMaterial).set_shader_parameter("wash", wash)
	if wash >= 1.0: queue_free()
