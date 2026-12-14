extends Node
## Short breaths and paired heart sounds leave gaps for directional threats.
const BREATHS := [preload("res://assets/audio/actions/breath_a.wav"), preload("res://assets/audio/actions/breath_b.wav")]
const HEART := preload("res://assets/audio/actions/heart.wav")
const HURT := preload("res://assets/audio/actions/hurt.wav")
var voice := AudioStreamPlayer.new()
var pulse := AudioStreamPlayer.new()
var _next_breath := 0.0
var _next_beat := 0.0
var _alternate := 0
var _effort := 0.0


func _ready() -> void:
	for sound in [voice, pulse]:
		sound.bus = &"Effects"
		add_child(sound)
	pulse.stream = HEART


func hurt() -> void:
	voice.stream = HURT
	voice.pitch_scale = 1.0
	voice.volume_db = -16.0
	voice.play()
	_next_breath = 1.0


func _physics_process(delta: float) -> void:
	var actor := get_parent() as CharacterBody3D
	var view: Camera3D = actor.seated_in.seat_camera if is_instance_valid(actor.seated_in) else actor.camera
	if actor.is_player_dead or actor.sleep.active() or not is_instance_valid(view) or not view.is_current():
		if voice.playing: voice.stop()
		if pulse.playing: pulse.stop()
		_effort = 0.0
		return
	_next_breath -= delta
	_next_beat -= delta
	var exertion: float = 1.0 - float(actor.current_stamina) / actor.MAX_STAMINA
	_effort = move_toward(_effort, 1.0 if actor.stamina_exhausted else exertion, delta * .65)
	if _effort > .24 and _next_breath <= 0.0 and not voice.playing:
		voice.stream = BREATHS[_alternate]
		_alternate = 1 - _alternate
		voice.volume_db = lerpf(-31, -18, _effort)
		voice.pitch_scale = lerpf(.91, 1.13, _effort)
		voice.play()
		_next_breath = lerpf(2.4, .91, _effort)
	var health: float = float(actor.current_player_health) / actor.max_player_health
	if health < .3 and _next_beat <= 0.0:
		pulse.volume_db = lerpf(-16, -26, health / .3)
		pulse.play()
		_next_beat = lerpf(.62, .98, health / .3)
