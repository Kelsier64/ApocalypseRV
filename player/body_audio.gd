extends Node
## Short breaths and paired heart sounds leave gaps for directional threats.
const BREATHS := [
	preload("res://assets/audio/actions/breath_a.wav"), preload("res://assets/audio/actions/breath_b.wav"),
	preload("res://assets/audio/actions/breath_c.wav"), preload("res://assets/audio/actions/breath_d.wav")]
const PANTS := [
	preload("res://assets/audio/actions/pant_a.wav"), preload("res://assets/audio/actions/pant_b.wav"),
	preload("res://assets/audio/actions/pant_c.wav")]
const HEART := preload("res://assets/audio/actions/heart.wav")
const HURT := [
	preload("res://assets/audio/actions/hurt.wav"), preload("res://assets/audio/actions/hurt_b.wav"),
	preload("res://assets/audio/actions/hurt_c.wav")]
const LOW_HEALTH := .3
var voice := AudioStreamPlayer.new()
var pulse := AudioStreamPlayer.new()
var _next_breath := 0.0
var _next_beat := 0.0
var _effort := 0.0
var _rng := RandomNumberGenerator.new()
var _last_hurt: AudioStream
var _last_breath: AudioStream
@onready var actor := get_parent() as CharacterBody3D
@onready var sfx := get_node("/root/Sfx")


func _ready() -> void:
	for sound in [voice, pulse]:
		sound.bus = &"Effects"
		add_child(sound)
	pulse.stream = HEART


func hurt() -> void:
	if not _listening(): return
	_last_hurt = _take(HURT, _last_hurt)
	voice.stream = _last_hurt
	voice.pitch_scale = 1.0
	voice.volume_db = -12.0
	voice.play()
	_next_breath = 1.0


func _take(clips: Array, previous: AudioStream) -> AudioStream:
	var index := clips.find(previous)
	if index < 0: return clips[_rng.randi_range(0, clips.size() - 1)]
	return clips[(index + _rng.randi_range(1, clips.size() - 1)) % clips.size()]


func _listening() -> bool:
	if not is_instance_valid(actor) or actor.is_player_dead or actor.drowning.active or actor.sleep.active(): return false
	var view: Camera3D = actor.seated_in.seat_camera if is_instance_valid(actor.seated_in) else actor.camera
	return is_instance_valid(view) and view == sfx.listener_camera()


func _physics_process(delta: float) -> void:
	if not _listening():
		if voice.playing: voice.stop()
		if pulse.playing: pulse.stop()
		_effort = 0.0
		_next_breath = 0.0
		_next_beat = 0.0
		return
	_next_breath -= delta
	_next_beat -= delta
	var exertion: float = 1.0 - float(actor.current_stamina) / actor.MAX_STAMINA
	_effort = move_toward(_effort, 1.0 if actor.stamina_exhausted else exertion, delta * .65)
	if _effort > .24 and _next_breath <= 0.0 and not voice.playing:
		var rapid := _effort > .72
		_last_breath = _take(PANTS if rapid else BREATHS, _last_breath)
		voice.stream = _last_breath
		voice.volume_db = lerpf(-30, -16, _effort)
		voice.pitch_scale = _rng.randf_range(.96, 1.02)
		voice.play()
		_next_breath = voice.stream.get_length() / voice.pitch_scale + lerpf(1.45, .09, _effort)
	var health: float = float(actor.current_player_health) / actor.max_player_health
	if health < LOW_HEALTH and _next_beat <= 0.0:
		pulse.volume_db = lerpf(-16, -26, health / LOW_HEALTH)
		pulse.play()
		_next_beat = lerpf(.62, .98, health / LOW_HEALTH)
