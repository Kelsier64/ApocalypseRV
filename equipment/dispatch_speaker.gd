extends Item
class_name DispatchSpeaker
## Plays the vehicle's welcome recording and the supervisor's private line.

const SCENE := "res://equipment/dispatch_speaker.tscn"
const KNOB := preload("res://assets/audio/events/dispatch_speaker/knob.tres")
const KEY := preload("res://assets/audio/events/dispatch_speaker/key.tres")
const LIFT := preload("res://assets/audio/events/dispatch_speaker/lift.tres")
const HANG := preload("res://assets/audio/events/dispatch_speaker/hang.tres")
const LEVEL_NAMES := ["Low", "Medium", "High"]
const ZERO_ANGLE := 55.0

@export var level_db: Vector3
@export var power_draw: float
## Below this a reminder starts to break up.
@export var clear_signal: float
@export var dropout_interval: Vector2
@export var dropout_depth_db: float
## Share of intervals a reminder loses with no signal at all. Everything else loses none.
@export_range(0.0, 1.0) var dropout_share: float
## Static under a voice with no signal at all, relative to the volume.
@export var hiss_db: float
## Local answers the receiver speaks from the broadcast word bank.
@export var replies: PackedStringArray

@onready var speaker: AudioStreamPlayer3D = $Speaker
@onready var noise: AudioStreamPlayer3D = $Static
@onready var _speaker_cap := speaker.max_db
@onready var _noise_cap := noise.max_db
@onready var knob := $Model.find_child("VolumeKnob", true, false) as Node3D
@onready var pilot := $Model.find_child("PilotLens", true, false) as MeshInstance3D
@onready var meter := $Model.find_child("MeterBezel", true, false) as MeshInstance3D
var _lamp_on: StandardMaterial3D
var _lamp_off: StandardMaterial3D
var _dial_lit: StandardMaterial3D

var level := 1
var strength := 0.0
var powered := false
var replying := false
## The supervisor is speaking. It waits only for a reply or the dispatch screen.
var inserting := false
var caption := "" ## Last line spoken here.
var _cues := {} ## Timed captions of the recording that plays, or empty.
var network: DispatchNetwork
var _inserts: Array[Dictionary] = [] ## Clips waiting their turn, reminders last.
var _reminding := false ## What plays is a reminder: it breaks up outside coverage and gives way.
var _reply_index := 0
var _rng := RandomNumberGenerator.new()
var _sample_in := 0.0
var _jitter := 0.0
var _drop_in := 0.0
var _drop_db := 0.0

func _ready() -> void:
	super._ready()
	_lamp_on = _backlit_material(pilot, 0.85)
	_lamp_off = pilot.mesh.surface_get_material(0).duplicate()
	_lamp_off.albedo_color = Color(0.45, 0.33, 0.25)
	_dial_lit = _backlit_material(meter, 0.26)
	speaker.finished.connect(_finished)
	availability_changed.connect(_availability_changed)
	_update_controls()
	set_process(false)

func _backlit_material(part: MeshInstance3D, energy: float) -> StandardMaterial3D:
	var material: StandardMaterial3D = part.mesh.surface_get_material(0).duplicate()
	material.emission_enabled = true
	material.emission_texture = material.albedo_texture
	material.emission_energy_multiplier = energy
	return material

func _update_controls() -> void:
	pilot.material_override = _lamp_on if powered else _lamp_off
	meter.material_override = _dial_lit if powered else null
	knob.rotation_degrees.z = (1 - level) * 42.0 if enabled else 80.0

func restore_item_state(state: Dictionary) -> void:
	super.restore_item_state(state)
	level = 1
	if is_node_ready():
		_on_service_stopped()

func _availability_changed() -> void:
	if not can_operate(): _on_service_stopped()
	_update_controls()

func step_work(delta: float) -> void:
	var supplied := can_operate() and consume_rv_power(power_draw * delta)
	if supplied == powered: return
	if not supplied:
		_on_service_stopped()
		return
	powered = true
	_sample()
	_update_controls()
	set_process(true)

func _on_service_stopped() -> void:
	if speaker == null: return
	var sfx := get_node_or_null("/root/Sfx")
	if sfx: sfx.stop_from(self)
	powered = false
	replying = false
	inserting = false
	_reminding = false
	_inserts.clear()
	_drop_db = 0.0
	_drop_in = 0.0
	strength = 0.0
	speaker.stop()
	noise.stop()
	$Needle.rotation_degrees.z = ZERO_ANGLE
	_update_controls()
	set_process(false)

func _sample() -> void:
	_sample_in = 0.5
	if network == null:
		network = DispatchNetwork.find(self)
		if network != null:
			network.announced.connect(insert)
			network.reminded.connect(remind)
	strength = network.signal_at(global_position) if network != null else 1.0
	_jitter = _rng.randf_range(-2.8, 2.8) * (1.0 - strength)

func _process(delta: float) -> void:
	if not _inserts.is_empty(): _play_insert()
	_sample_in -= delta
	if _sample_in <= 0.0: _sample()
	var angle := lerpf(ZERO_ANGLE, -ZERO_ANGLE, strength) + _jitter
	$Needle.rotation_degrees.z = lerpf($Needle.rotation_degrees.z, angle, 1.0 - exp(-7.0 * delta))
	var base := level_db[level] + _exterior_gain()
	if speaker.playing:
		if not _cues.is_empty():
			var line := OpeningBriefing.caption_at(speaker.get_playback_position(), _cues)
			if line != caption:
				caption = line
				BroadcastCaptions.show_for(speaker, caption)
		_drop_in -= delta
		if _drop_in <= 0.0:
			_drop_in = _rng.randf_range(dropout_interval.x, dropout_interval.y)
			_drop_db = -dropout_depth_db if _rng.randf() < dropout_share * (1.0 - strength) else 0.0
		var loss := 0.0 if replying or not _reminding or strength >= clear_signal else _drop_db
		SoundAttenuation.set_level_db(speaker, move_toward(speaker.volume_db, base + loss, 135.0 * delta), _speaker_cap)
	# The line is silent between messages; only a voice carries its static.
	var hiss := 1.0 - strength if speaker.playing and not replying else 0.0
	if hiss <= 0.001:
		noise.stop()
	else:
		SoundAttenuation.set_level_db(noise, base + linear_to_db(hiss) + hiss_db, _noise_cap)
		if not noise.playing: noise.play()

func _exterior_gain() -> float:
	var camera := get_viewport().get_camera_3d()
	var vehicle_audio := get_connected_rv().get_node_or_null("Audio") if powered else null
	if camera == null or vehicle_audio == null or not vehicle_audio.contains_cabin_point(global_position): return 0.0
	if vehicle_audio.contains_cabin_point(camera.global_position): return 0.0
	return -14.0 * vehicle_audio.shell_cover()

func play_briefing(briefing := OpeningBriefing.record()) -> void:
	_queue(briefing, false)

## Quota, demands and strikes. Urgent lines open with the attention tone, news with the network ident.
func insert(lines: PackedStringArray, urgent := true) -> void:
	_queue(SupervisorVoice.record(lines, SupervisorVoice.ALERT.data if urgent else SupervisorVoice.ident()), false)

func remind(lines: PackedStringArray) -> void:
	if lines.size() == 1 and lines[0] == OpeningBriefing.ORDER:
		_queue(OpeningBriefing.reminder(), true)
		return
	_queue(SupervisorVoice.record(lines, SupervisorVoice.ident()), true)

func _queue(speech: Dictionary, reminder: bool) -> void:
	if not powered or speech.is_empty(): return
	speech.reminder = reminder
	if reminder:
		_inserts.append(speech)
	else:
		# Ahead of the waiting reminders, and over one that is playing.
		var first := _inserts.find_custom(func(waiting: Dictionary) -> bool: return waiting.reminder)
		_inserts.insert(first if first >= 0 else _inserts.size(), speech)
		if _reminding: inserting = false
	_play_insert()

func _play_insert() -> void:
	if inserting or replying or _screen_speaking(): return
	var speech: Dictionary = _inserts.pop_front()
	inserting = true
	_reminding = speech.reminder
	_say(speech)

func _say(speech: Dictionary) -> void:
	caption = speech.caption
	_cues = speech.get("cues", {})
	speaker.stream = speech.clip
	SoundAttenuation.set_level_db(speaker, level_db[level] + _exterior_gain(), _speaker_cap)
	speaker.play()
	BroadcastCaptions.show_for(speaker, caption)

func speaking() -> bool:
	return speaker.playing

## A reminder sent now will play immediately instead of going into the queue.
func ready_for_reminder() -> bool:
	return powered and not speaking() and not inserting and not replying and _inserts.is_empty() and not _screen_speaking()

func _screen_speaking() -> bool:
	var rv := get_connected_rv() as Chassis
	return rv != null and rv.get_equipment().any(func(device: Node) -> bool: return device is DispatchScreen and device.speaking())

func _finished() -> void:
	if replying: _cue(HANG, $HandsetCollision.position)
	replying = false
	inserting = false
	_reminding = false

func aims_at_handset(point: Vector3) -> bool:
	var local: Vector3 = to_local(point) - $HandsetCollision.position
	var half: Vector3 = $HandsetCollision.shape.size * 0.5 + Vector3.ONE * 0.001
	return AABB(-half, 2.0 * half).has_point(local)

func use_panel(point: Vector3) -> String:
	if aims_at_handset(point): return key_handset()
	return cycle_volume()

func interact(player: Node3D) -> String:
	if not is_fixed: return super.interact(player)
	return cycle_volume()

func cycle_volume() -> String:
	if not enabled:
		level = 0
		set_enabled(true)
	elif level == 2:
		set_enabled(false)
	else:
		level += 1
		_update_controls()
	_cue(KNOB, knob.position)
	return "Speaker: " + LEVEL_NAMES[level] if enabled else "Speaker off"

func key_handset() -> String:
	var at: Vector3 = $HandsetCollision.position
	_cue(KEY, at)
	if not powered or not can_operate() or not get_connected_rv().has_usable_power(0.000001): return "Handset clicks"
	if replying or inserting and not _reminding: return "Line busy"
	_cue(LIFT, at)
	noise.stop()
	replying = true
	inserting = false
	_reminding = false
	_say(SupervisorVoice.record(PackedStringArray([replies[_reply_index]])))
	_reply_index = (_reply_index + 1) % replies.size()
	return "Receive only"

func _cue(event: SoundEvent, at: Vector3) -> void:
	var sfx := get_node_or_null("/root/Sfx")
	if sfx: sfx.play(event, self, at)

func get_status() -> String:
	if not enabled: return "Off"
	if not powered or not can_operate(): return "No power: disabled, removed or damaged"
	return "Weak signal" if strength < clear_signal else "Receiving"
