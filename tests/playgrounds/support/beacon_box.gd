class_name BeaconBox
extends Node3D
## The emergency beacon's clockwork, until the station's equipment drives it. The origin is on the wall.

const KIT := preload("res://assets/models/dispatch_network/beacon_box.glb")
const TICK := 1.5 ## Seconds between ticks.
const POSITIONS := 12 ## Ticks in one turn of the wheel.
const BLANK := 6 ## The position without a notch: a tick without a flash.
const SNAP := 0.09 ## Seconds the wheel takes to jump to its next position.
const DROP := 0.19 ## Radians the finger falls into a notch.
const HOLD := 0.16
const FADE := 0.11 ## The filament's time constant after the contact opens.
const SHINE := 1.5
const EMBER := 0.05 ## The filament never goes quite dark while the clockwork runs.

var light := OmniLight3D.new()
var dial := OmniLight3D.new() ## A pilot behind the glass shows the wheel as the contact closes.
var elapsed := 0.0
var _lens: StandardMaterial3D
var _wheel: Node3D
var _contact: Node3D


func _init() -> void:
	var model := KIT.instantiate()
	add_child(model)
	_wheel = model.get_node("Wheel")
	_contact = model.get_node("Contact")
	var lamp: MeshInstance3D = model.get_node("Lamp")
	_lens = lamp.get_active_material(0).duplicate()
	lamp.set_surface_override_material(0, _lens)
	# The cage throws its bars on the walls; the glass must not shade its own light.
	for clear: MeshInstance3D in [lamp, model.get_node("Window")]: clear.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light.light_color = Color("ff8c2e")
	light.light_specular = 0.2
	light.omni_range = 5.0
	light.omni_attenuation = 1.3
	light.shadow_enabled = true
	light.position = lamp.position + Vector3(0, 0.035, 0)
	add_child(light)
	dial.light_color = light.light_color
	dial.light_specular = 0.3
	dial.omni_range = 0.12
	dial.position = _wheel.position + Vector3(0, 0.03, 0.014)
	add_child(dial)
	advance(0.0, false)


## Runs the clockwork while `live`; it stops where it stands.
func advance(delta: float, live: bool) -> void:
	if live: elapsed += delta
	var step := int(elapsed / TICK)
	var since := fmod(elapsed, TICK)
	_wheel.rotation.z = TAU / POSITIONS * (step - 1 + smoothstep(0.0, SNAP, since))
	var notch := step % POSITIONS != BLANK
	_contact.rotation.z = DROP * smoothstep(SNAP * 0.7, SNAP, since) if notch else 0.0
	var closed := since - SNAP
	var flash := 0.0
	if live and notch and closed >= 0.0: flash = smoothstep(0.0, 0.03, closed) * exp(-maxf(closed - HOLD, 0.0) / FADE)
	_lens.emission_energy_multiplier = 3.0 * flash + (EMBER if live else 0.0)
	light.light_energy = SHINE * flash
	dial.light_energy = 0.5 * flash
	light.visible = flash > 0.01
	dial.visible = light.visible
