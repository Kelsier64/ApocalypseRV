extends MeshInstance3D
class_name MoonSky
## The moon's disc and the clouds it lights, added to the finished haze like
## LightningBolt, because the distance fog covers whatever the sky shader draws.
const SHADER := preload("res://world/moon_sky.gdshader")
## Half side of the lit patch at unit distance; its light has faded out before this.
const REACH := 1.7

var _material := ShaderMaterial.new()


func _init() -> void:
	name = "MoonSky"
	_material.shader = SHADER
	# Behind the lightning and the rain, which also draw without depth.
	_material.render_priority = -11
	_material.set_shader_parameter("cloud_field", WorldMoon.cloud_texture())
	_material.set_shader_parameter("cloud_tile", WorldMoon.CLOUD_TILE)
	_material.set_shader_parameter("plane_lift", WorldMoon.PLANE_LIFT)
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * REACH * 2.0
	quad.material = _material
	mesh = quad
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	# The adaptation reference holds lit surfaces only, like the rain.
	layers = NightVisionEffect.LIGHT_LAYER
	custom_aabb = AABB(Vector3.ONE * -100000.0, Vector3.ONE * 200000.0)
	visible = false


## Shares the haze range with the environment, so both hide the same things.
func present(moon: WorldMoon, direction: Vector3, profile: WorldAtmosphereProfile, environment: Environment) -> void:
	visible = moon.strength > 0.0
	if not visible: return
	basis = Basis.looking_at(direction, Vector3.UP)
	_material.set_shader_parameter("moon_direction", direction)
	_material.set_shader_parameter("tint", profile.moon_color)
	_material.set_shader_parameter("disc_energy", profile.moon_disc_energy * moon.strength)
	_material.set_shader_parameter("glow_energy", profile.moon_glow_energy * moon.strength)
	_material.set_shader_parameter("cover", moon.cover)
	_material.set_shader_parameter("softness", profile.moon_cloud_softness)
	_material.set_shader_parameter("drift", moon.drift)
	_material.set_shader_parameter("haze_begin", environment.fog_depth_begin)
	_material.set_shader_parameter("haze_end", environment.fog_depth_end)
	_material.set_shader_parameter("haze_curve", environment.fog_depth_curve)
