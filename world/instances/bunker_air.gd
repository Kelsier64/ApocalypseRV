extends Node3D
## Thin haze and drifting dust inside a bunker. Both only catch light, so unlit
## rooms stay black. The haze follows the player's volumetric fog setting.

const HAZE_DENSITY := 0.009
const HAZE_LENGTH := 28.0
const MOTES := 1500

var environment: Environment
@onready var _settings: Node = get_node("/root/GameSettings")


func _ready() -> void:
	# Dark adaptation reads the same extinction with black scattering.
	environment.volumetric_fog_density = HAZE_DENSITY
	environment.volumetric_fog_length = HAZE_LENGTH
	environment.volumetric_fog_albedo = Color(0.86, 0.90, 0.88)
	environment.volumetric_fog_ambient_inject = 0.0
	environment.volumetric_fog_gi_inject = 0.0
	environment.volumetric_fog_anisotropy = 0.35
	environment.volumetric_fog_temporal_reprojection_enabled = false
	_settings.setting_changed.connect(func(_key: StringName, _value: Variant): _refresh())
	_refresh()
	var grain := QuadMesh.new()
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/instances/dust_motes.gdshader")
	grain.material = material
	var motes := MultiMeshInstance3D.new()
	motes.name = "DustMotes"
	motes.layers = NightVisionEffect.LIGHT_LAYER
	motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	motes.multimesh = MultiMesh.new()
	motes.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	motes.multimesh.mesh = grain
	motes.multimesh.instance_count = MOTES
	for i in MOTES: motes.multimesh.set_instance_transform(i, Transform3D.IDENTITY)
	# The shader seats every grain around the camera.
	motes.custom_aabb = AABB(Vector3.ONE * -500, Vector3.ONE * 1000)
	add_child(motes)


func _refresh() -> void:
	environment.volumetric_fog_enabled = _settings.volumetric_fog_enabled()
