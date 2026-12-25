extends Node3D
class_name OverprintVisual
## The mass of printed dispatchers: its modules, materials and clips. Faces -Z.

const ATLAS := preload("res://assets/models/player_test_v020/player_export_test_v020_PLAYER_BaseColor_512.png")
const SHADER := preload("res://enemies/overprint/overprint.gdshader")
const KINDS := {"OVERPRINT_Body": 0, "OVERPRINT_Mask": 1, "OVERPRINT_Core": 2}
const SHELLS := 5
const JOINED := 3
## Shell groups that have melted into the mass. The rest keep their bodies.
const MIN_MELTED := 1
const MAX_MELTED := 3
## Speeds the travelling clips were authored for, in metres per second.
const CLIP_SPEEDS := {&"crawl": 1.6, &"charge": 8.8, &"squeeze": 0.9}

## Share of the strike clip spent coiling, as authored in animate.py.
const STRIKE_WIND_UP := 0.26

@onready var animation: AnimationPlayer = $Model/AnimationPlayer
var _parts := {}
var _materials := {}
var _spine: OverprintSpine

func _ready() -> void:
	for mesh: MeshInstance3D in $Model.find_children("OVERPRINT_*", "MeshInstance3D"):
		_parts[mesh.name.trim_prefix("OVERPRINT_")] = mesh
		for surface in mesh.mesh.get_surface_count():
			mesh.set_surface_override_material(surface, _material(mesh.mesh.surface_get_material(surface).resource_name))
	set_joined(0)

## Picks which bodies are still whole. The same seed always gives the same mass.
func configure(layout_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	var whole := range(SHELLS)
	for _melted in rng.randi_range(MIN_MELTED, MAX_MELTED):
		whole.remove_at(rng.randi_range(0, whole.size() - 1))
	for i in SHELLS: _parts["Shell%d" % i].visible = i in whole

## Shows how many of the player's own bodies the mass has taken. New ones push out
## of it over the given time.
func set_joined(count: int, seconds := 0.0) -> void:
	for i in JOINED:
		var part: MeshInstance3D = _parts["Joined%d" % i]
		var emerging := seconds > 0.0 and i < count and not part.visible
		part.visible = i < count
		part.set_instance_shader_parameter("risen", 0.0 if emerging else 1.0)
		if emerging:
			create_tween().tween_method(func(risen: float): part.set_instance_shader_parameter("risen", risen), 0.0, 1.0, seconds) \
				.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## Plays a clip. A travelling clip keeps its hands planted at the given ground speed.
func play(clip: StringName, speed := 0.0, blend := 0.25) -> void:
	var rate := 1.0
	if speed > 0.0 and CLIP_SPEEDS.has(clip): rate = speed / CLIP_SPEEDS[clip]
	animation.play(clip, blend, rate)

## Strikes at once, for a victim already within reach: the clip without its wind-up.
func lunge() -> void:
	animation.play(&"strike", 0.05)
	animation.seek(clip_length(&"strike") * STRIKE_WIND_UP, true)

func clip_length(clip: StringName) -> float:
	return animation.get_animation(clip).length

## Lays the model along a spine from now on. Its bend is drawn, never simulated.
func follow(spine: OverprintSpine) -> void:
	_spine = spine
	for mesh: MeshInstance3D in _parts.values():
		mesh.extra_cull_margin = 4.0
		for surface in mesh.mesh.get_surface_count():
			mesh.get_surface_override_material(surface).set_shader_parameter("to_body", global_transform.affine_inverse() * mesh.global_transform)

func _process(_delta: float) -> void:
	if _spine == null: return
	var rows := _spine.rows(Engine.get_physics_interpolation_fraction() if get_tree().physics_interpolation else 1.0)
	for material: ShaderMaterial in _materials.values():
		material.set_shader_parameter("spine", rows[0])
		material.set_shader_parameter("flank", rows[1])
		material.set_shader_parameter("bent", true)

func _material(kind: String) -> ShaderMaterial:
	if not _materials.has(kind):
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("surface_kind", KINDS[kind])
		material.set_shader_parameter("atlas", ATLAS)
		_materials[kind] = material
	return _materials[kind]
