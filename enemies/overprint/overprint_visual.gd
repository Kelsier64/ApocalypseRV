extends Node3D
class_name OverprintVisual
## The mass of printed dispatchers: a head, some middles and a tail, picked by a
## seed and sunk into each other along the body. It grows by another middle. Only
## the shader lays the segments along the spine; their nodes all stand on the actor.

const ATLAS := preload("res://assets/models/player_test_v020/player_export_test_v020_PLAYER_BaseColor_512.png")
const SHADER := preload("res://enemies/overprint/overprint.gdshader")
## Loaded with the first body and not before, because the script catalogues load this file at startup.
const SEGMENTS := "res://assets/models/overprint/%s_%d.glb"
const HEADS := 3
const MIDDLES := 3
const TAILS := 2
const KINDS := {"OVERPRINT_Body": 0, "OVERPRINT_Mask": 1, "OVERPRINT_Core": 2}
const MAX_MIDDLES := 4
## Distance between two segments. Their cores are about two metres long.
const PITCH := 1.4
## How far the solid part of a segment reaches back from its middle.
const SEGMENT_BACK := 1.0
## The longest tail trails this far behind its middle.
const TAIL_BACK := 3.7
const JOINED := 3
const SHELLS := 3
## Speeds the travelling clips were authored for, in metres per second.
const CLIP_SPEEDS := {&"crawl": 1.6, &"charge": 8.8, &"squeeze": 0.9}
## The whole body does these at once. In the others each segment runs behind the one before.
const TOGETHER: Array[StringName] = [&"listen", &"strike"]
const CLIP_LAG := 0.31
## Share of the strike clip spent coiling, as authored in animate.py.
const STRIKE_WIND_UP := 0.26

var middles := 0
## The head's player. The others follow its clips.
var animation: AnimationPlayer
## Meshes of the head by module name.
var _parts := {}
var _segments: Array[Dictionary] = [] # Head, middles, tail: {meshes, player, at}
var _middle_styles: Array[int] = []
var _middle_scenes: Array[PackedScene] = [] # Kept, so growing never waits for a file.
var _hidden: Array[int] = [] # The melted shell group of each segment, or SHELLS for none.
var _materials := {}
var _spine: OverprintSpine
var _clip := &""

## The same seed always gives the same body.
func configure(layout_seed: int, size: int) -> void:
	for segment in _segments: segment.model.free()
	_segments.clear()
	_middle_styles.clear()
	_hidden.clear()
	_clip = &""
	middles = size
	var rng := RandomNumberGenerator.new()
	rng.seed = layout_seed
	var head := rng.randi() % HEADS
	var tail := rng.randi() % TAILS
	for i in MAX_MIDDLES:
		var style := rng.randi() % MIDDLES
		if i > 0 and style == _middle_styles[i - 1]: style = (style + 1) % MIDDLES
		_middle_styles.append(style)
	for _i in MAX_MIDDLES + 2: _hidden.append(rng.randi_range(0, SHELLS))
	if _middle_scenes.is_empty():
		for style in MIDDLES: _middle_scenes.append(load(SEGMENTS % ["mid", style]))
	_add_segment(load(SEGMENTS % ["head", head]), 0.0, 0)
	for i in middles: _add_segment(_middle_scenes[_middle_styles[i]], (i + 1) * PITCH, i + 2)
	_add_segment(load(SEGMENTS % ["tail", tail]), (middles + 1) * PITCH, 1)
	animation = _segments[0].player
	_parts.clear()
	for mesh: MeshInstance3D in _segments[0].meshes: _parts[mesh.name.trim_prefix("OVERPRINT_")] = mesh
	set_joined(0)

func _add_segment(scene: PackedScene, at: float, roll: int) -> Dictionary:
	var model := scene.instantiate() as Node3D
	model.rotation.y = PI # The files face +Z.
	add_child(model)
	var meshes: Array[MeshInstance3D] = []
	for mesh: MeshInstance3D in model.find_children("OVERPRINT_*", "MeshInstance3D"):
		meshes.append(mesh)
		mesh.extra_cull_margin = OverprintSpine.MAX_LENGTH
		for surface in mesh.mesh.get_surface_count():
			var material := _material(mesh.mesh.surface_get_material(surface).resource_name)
			material.set_shader_parameter("to_body", global_transform.affine_inverse() * mesh.global_transform)
			mesh.set_surface_override_material(surface, material)
		if mesh.name == "OVERPRINT_Shell%d" % _hidden[roll]: mesh.hide()
	var segment := {"model": model, "meshes": meshes, "player": model.get_node("AnimationPlayer"), "at": at}
	_place(segment, at)
	_segments.append(segment)
	return segment

func _place(segment: Dictionary, at: float) -> void:
	segment.at = at
	for mesh: MeshInstance3D in segment.meshes: mesh.set_instance_shader_parameter("along", at)

## Where the solid body ends behind the actor's model origin.
func body_end() -> float:
	return end_of(middles)

static func end_of(middle_count: int) -> float:
	return (middle_count + 1) * PITCH + SEGMENT_BACK

## How far the tail of a body that ends here trails.
static func trail_of(solid: float) -> float:
	return solid - SEGMENT_BACK + TAIL_BACK

## Pushes another middle out of the mass in front of the tail. False once it is full grown.
func grow(seconds: float) -> bool:
	if middles >= MAX_MIDDLES: return false
	var tail: Dictionary = _segments.pop_back()
	middles += 1
	var segment := _add_segment(_middle_scenes[_middle_styles[middles - 1]], middles * PITCH, middles + 1)
	_segments.append(tail)
	for mesh: MeshInstance3D in segment.meshes: _rise(mesh, seconds)
	create_tween().tween_method(func(at: float): _place(tail, at), tail.at, (middles + 1) * PITCH, seconds) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	if _clip != &"": _start(segment, middles, _clip, 0.0, 1.0)
	return true

## Shows how many of the player's own bodies the mass has taken. New ones push out
## of it over the given time.
func set_joined(count: int, seconds := 0.0) -> void:
	for i in JOINED:
		var part: MeshInstance3D = _parts["Joined%d" % i]
		var emerging := seconds > 0.0 and i < count and not part.visible
		part.visible = i < count
		if emerging: _rise(part, seconds)

func _rise(part: MeshInstance3D, seconds: float) -> void:
	part.set_instance_shader_parameter("risen", 0.0)
	create_tween().tween_method(func(risen: float): part.set_instance_shader_parameter("risen", risen), 0.0, 1.0, seconds) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)

## Plays a clip. A travelling clip keeps its hands planted at the given ground speed.
func play(clip: StringName, speed := 0.0, blend := 0.25) -> void:
	var rate := 1.0
	if speed > 0.0 and CLIP_SPEEDS.has(clip): rate = speed / CLIP_SPEEDS[clip]
	for i in _segments.size():
		if clip == _clip: _segments[i].player.play(clip, blend, rate)
		else: _start(_segments[i], i, clip, blend, rate)
	_clip = clip

func _start(segment: Dictionary, index: int, clip: StringName, blend: float, rate: float) -> void:
	segment.player.play(clip, blend, rate)
	if clip not in TOGETHER: segment.player.seek(fmod(index * CLIP_LAG, 1.0) * clip_length(clip))

func clip_length(clip: StringName) -> float:
	return animation.get_animation(clip).length

## Lays the model along a spine from now on. Its bend is drawn, never simulated.
func follow(spine: OverprintSpine) -> void:
	_spine = spine

func _process(_delta: float) -> void:
	if _spine == null: return
	var rows := _spine.rows(Engine.get_physics_interpolation_fraction() if get_tree().physics_interpolation else 1.0)
	for material: ShaderMaterial in _materials.values():
		material.set_shader_parameter("spine", rows[0])
		material.set_shader_parameter("flank", rows[1])
		material.set_shader_parameter("stations", _spine.count)
		material.set_shader_parameter("bent", true)

func _material(kind: String) -> ShaderMaterial:
	if not _materials.has(kind):
		var material := ShaderMaterial.new()
		material.shader = SHADER
		material.set_shader_parameter("surface_kind", KINDS[kind])
		material.set_shader_parameter("atlas", ATLAS)
		_materials[kind] = material
	return _materials[kind]
