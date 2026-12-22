class_name MachineWall
extends Node3D
## The supervisor's machine wall: small tubes with one pulse per dispatcher, and the relay lamps.
## The origin is on the floor at the wall; the terminal is a separate device hung in the bay.

const KIT := preload("res://assets/models/dispatch_network/supervisor_mainframe.glb")
const TUBES := preload("res://assets/models/dispatch_network/monitor_bank.gdshader")
const LAMPS := preload("res://assets/models/dispatch_network/lamp_bank.gdshader")
const BAY := Vector3(0, 1.62, 0.56) ## Where the terminal's origin goes.
const STAND := Vector3(0, 0.15, 1.45) ## Where everyone has stood.
const DEAD := 1 << 3 | 1 << 14
const PULLED := 1 << 1 | 1 << 6 | 1 << 12 | 1 << 19 | 1 << 22
const WAKE := 4.0 ## Seconds for the lamps and tubes to come up one after another.
const VOICE_SPAN := 1.1 ## Seconds of voice across a tube.

var tubes := ShaderMaterial.new()
var lamps := ShaderMaterial.new()
var glows: Array[OmniLight3D] = []
var _model: Node3D


func _init() -> void:
	_model = KIT.instantiate()
	add_child(_model)
	tubes.shader = TUBES
	lamps.shader = LAMPS
	for shader: ShaderMaterial in [tubes, lamps]: shader.set_shader_parameter("ink", DispatchTube.INK)
	tubes.set_shader_parameter("dead", DEAD)
	(_model.get_node("Tubes") as MeshInstance3D).set_surface_override_material(0, tubes)
	(_model.get_node("Lamps") as MeshInstance3D).set_surface_override_material(0, lamps)
	for side: float in [-1.0, 1.0]:
		var glow := OmniLight3D.new()
		glow.light_color = DispatchTube.INK
		glow.light_specular = 0.0
		glow.omni_range = 2.0 # Short of the side walls, which it would light through the wings.
		glow.position = Vector3(side * 0.8, 1.8, 1.76)
		add_child(glow)
		glows.append(glow)
		_block(Vector3(side * 1.32, 1.75, 1.06), Vector3(1.36, 3.5, 0.4), -side * deg_to_rad(41.0))
		_block(Vector3(side * 2.0, 1.75, 0.62), Vector3(0.42, 3.5, 1.24), 0.0)
	_block(Vector3(0, 1.75, 0.45), Vector3(1.6, 3.5, 0.9), 0.0)
	_block(Vector3(0, 0.075, 1.25), Vector3(2.6, 0.15, 1.06), 0.0)
	var ramp := _block(Vector3(0, 0.002, 1.93), Vector3(1.9, 0.14, 0.38), 0.0)
	ramp.rotation.x = atan2(0.15, 0.34)
	restore(false)


## Swaps between the working wall and one that lost its power, some tubes and most of its cables.
func restore(wrecked: bool) -> void:
	_model.get_node("Cables").visible = not wrecked
	_model.get_node("CablesTorn").visible = wrecked
	tubes.set_shader_parameter("missing", PULLED if wrecked else 0)


## Draws the moment. `awake` runs from 0 to 1 as the relays come up; `voice` gives the loudness at a time.
func show_at(clock: float, awake: float, speaking: bool, voice: Callable) -> void:
	tubes.set_shader_parameter("clock", clock)
	lamps.set_shader_parameter("awake", minf(awake * 1.3, 1.0))
	tubes.set_shader_parameter("lit", int(awake * 25.0))
	tubes.set_shader_parameter("speaking", speaking)
	var levels := PackedFloat32Array()
	for i in 24: levels.append(voice.call(clock - VOICE_SPAN * (1.0 - i / 23.0)) if speaking else 0.0)
	tubes.set_shader_parameter("levels", levels)
	for glow in glows: glow.light_energy = 0.35 * awake


## The relays' own clock, which can hold, and the player's heartbeats so far. Every death leaves
## one more flat line, taken from the tubes that never lit.
func show_pulse(relays: float, beats: float, fallen: int) -> void:
	lamps.set_shader_parameter("clock", relays)
	tubes.set_shader_parameter("pulse_at", beats)
	var dark := DEAD
	for i in fallen: dark &= dark - 1
	tubes.set_shader_parameter("dead", dark)


func _block(at: Vector3, size: Vector3, turn: float) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	body.position = at
	body.rotation.y = turn
	body.add_child(collision)
	add_child(body)
	return body
