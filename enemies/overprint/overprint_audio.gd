extends Node3D
## Overprint sounds. Hands slap the floor faster the faster it moves, a doorway
## takes the whole weight at once, and while it listens it makes no sound at all.

const HAND: SoundEvent = preload("res://assets/audio/events/overprint/hand.tres")
const JAM: SoundEvent = preload("res://assets/audio/events/overprint/jam.tres")
const WAKE: SoundEvent = preload("res://assets/audio/events/overprint/wake.tres")
const STRIKE: SoundEvent = preload("res://assets/audio/events/overprint/strike.tres")
## Travel between two slaps, slow and at full speed. More hands land when it runs.
const STRIDE := Vector2(0.55, 1.25)
const HEIGHT := Vector3(0.0, 0.8, 0.0)
## Seconds between slaps while it feels out the floor in front of it.
const GROPE_SECONDS := 0.55

var actor: Overprint
var _travelled := 0.0
var _last := Vector3.ZERO
var _grope := 0.0
var _rng := RandomNumberGenerator.new()

func _ready() -> void:
	actor = get_parent()
	_rng.randomize()
	_last = actor.global_position
	actor.phase_changed.connect(_on_phase)
	actor.doorway_entered.connect(func(): _sfx().play(JAM, actor, HEIGHT))
	actor.remains_claimed.connect(func(): _sfx().play(JAM, actor, HEIGHT, -5.0))

func _on_phase(phase: Overprint.Phase) -> void:
	if phase == Overprint.Phase.ROUSED: _sfx().play(WAKE, actor, HEIGHT)
	elif phase == Overprint.Phase.STRIKING: _sfx().play(STRIKE, actor, HEIGHT)

func _physics_process(delta: float) -> void:
	var moved := (actor.global_position - _last).slide(Vector3.UP).length()
	_last = actor.global_position
	if actor.phase == Overprint.Phase.GROPING:
		_grope -= delta
		if _grope <= 0.0: _slap(-8.0)
	elif moved < 2.0:
		_travelled += moved
		if _travelled >= lerpf(STRIDE.x, STRIDE.y, clampf(actor.speed / actor.settings.top_speed, 0.0, 1.0)): _slap(-4.0 if actor.speed < Overprint.CHARGE_SPEED else 0.0)

func _slap(gain_db: float) -> void:
	_travelled = 0.0
	_grope = GROPE_SECONDS * _rng.randf_range(0.6, 1.5)
	_sfx().play(HAND, actor, Vector3(_rng.randf_range(-1.0, 1.0), 0.1, _rng.randf_range(-1.0, 2.5)), gain_db)

func _sfx() -> Node:
	return get_node("/root/Sfx")
