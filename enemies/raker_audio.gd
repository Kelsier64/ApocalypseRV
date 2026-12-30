extends Node3D
## Spatial one-shots follow the actor. The chase clock only uses what the
## Raker knows, so hiding around a corner can't change its breathing rate.

const STEP: SoundEvent = preload("res://assets/audio/events/raker/step.tres")
const RUN: SoundEvent = preload("res://assets/audio/events/raker/run.tres")
const GROWL: SoundEvent = preload("res://assets/audio/events/raker/growl.tres")
const CLICK: SoundEvent = preload("res://assets/audio/events/raker/click.tres")
const ALERT: SoundEvent = preload("res://assets/audio/events/raker/alert.tres")
const PANT: SoundEvent = preload("res://assets/audio/events/raker/pant.tres")
const SNIFF: SoundEvent = preload("res://assets/audio/events/raker/sniff.tres")
const WINDUP: SoundEvent = preload("res://assets/audio/events/raker/windup.tres")
const LUNGE: SoundEvent = preload("res://assets/audio/events/raker/lunge.tres")
const HOLD: SoundEvent = preload("res://assets/audio/events/raker/hold.tres")
const SNAP: SoundEvent = preload("res://assets/audio/events/raker/snap.tres")
const BITE: SoundEvent = preload("res://assets/audio/events/raker/bite.tres")
const TEAR: SoundEvent = preload("res://assets/audio/events/raker/tear.tres")
const HURT: SoundEvent = preload("res://assets/audio/events/raker/hurt.tres")
const DEATH: SoundEvent = preload("res://assets/audio/events/raker/death.tres")

enum Voice { QUIET, WANDER, CHASE, SEARCH }
const WANDER_VOCAL_SECONDS := Vector2(5.0, 10.0)
const PANT_SECONDS := Vector2(0.58, 1.18)
## Awareness ranges differ between the demo and the bunker. The same closing
## distance should sound equally urgent in both.
const PANT_DISTANCE := Vector2(2.5, 14.0)
const SNIFF_SECONDS := Vector2(1.9, 2.6)
const VOCAL_HEARD_WITHIN := 30.0
## Plant phases of the gait clips, from the foot bones' lowest points.
const PLANTS := {
	&"game/walk": [[0.19, 0], [0.69, 1]],
	&"game/chase": [[0.24, 0], [0.74, 1]],
	&"game/sprint": [[0.34, 0], [0.84, 1]],
	&"game/crouch_walk": [[0.17, 0], [0.67, 1]],
}
const FEET := ["foot_L", "foot_R"]

var actor: Raker
var footfalls := MonsterFootfalls.new(PLANTS)
var vocal_in := 0.0
var _breath_length := 0.0
var _voice := Voice.WANDER
var _rng := RandomNumberGenerator.new()
@onready var _sfx := get_node("/root/Sfx")


func _ready() -> void:
	actor = get_parent()
	_rng.randomize()
	vocal_in = _wander_gap()
	actor.attack_started.connect(_on_attack_started)
	actor.alert_started.connect(_on_alert_started)
	actor.grab.bite_clamped.connect(_play.bind(BITE))
	actor.reaction_started.connect(_interrupt.bind(HURT))
	actor.death_started.connect(_interrupt.bind(DEATH))


func _physics_process(delta: float) -> void:
	if actor.is_dead or actor.ragdoll.is_busy() or (actor.bunker_behavior != null and actor.bunker_behavior.dormant):
		footfalls.advance(&"", 0.0)
		_quiet()
		return
	_footfalls()
	if actor.grab.busy() or actor.strike_elapsed >= 0.0 or actor.reaction_remaining > 0.0 or actor.impact_stagger_remaining > 0.0:
		_quiet()
		return
	if actor.alert_remaining > 0.0:
		vocal_in -= delta
		return
	var next := Voice.WANDER
	if actor.ai_state != Monster.State.WANDER:
		next = Voice.SEARCH if actor.searching_nearby() else Voice.CHASE
	if next != _voice:
		_quiet()
		_voice = next
		vocal_in = _wander_gap() if next == Voice.WANDER else 0.0
	vocal_in -= delta
	if vocal_in > 0.0: return
	match _voice:
		Voice.CHASE:
			var target := actor._get_current_combat_target_node()
			var goal := target.global_position if target != null else actor._last_seen_position
			var urgency := 1.0 - smoothstep(PANT_DISTANCE.x, PANT_DISTANCE.y, actor.global_position.distance_to(goal))
			vocal_in = lerpf(PANT_SECONDS.y, PANT_SECONDS.x, urgency) * _rng.randf_range(0.92, 1.08)
			_breath_length = vocal_in
			_play(PANT, lerpf(-2.0, 1.0, urgency))
		Voice.SEARCH:
			vocal_in = _rng.randf_range(SNIFF_SECONDS.x, SNIFF_SECONDS.y)
			_breath_length = vocal_in
			_play(SNIFF)
		Voice.WANDER:
			vocal_in = _wander_gap()
			_play(GROWL if _rng.randf() < 0.6 else CLICK)


## One chest movement per audible breath. A sniff ends well before the next one.
func breath_lift() -> float:
	if _voice not in [Voice.CHASE, Voice.SEARCH] or _breath_length <= 0.0: return 0.0
	var duration := .32 if _voice == Voice.SEARCH else _breath_length
	var t := clampf((_breath_length - vocal_in) / duration, 0.0, 1.0)
	return smoothstep(0.0, .32, t) * (1.0 - smoothstep(.32, 1.0, t))


func _wander_gap() -> float:
	return _rng.randf_range(WANDER_VOCAL_SECONDS.x, WANDER_VOCAL_SECONDS.y)


func _footfalls() -> void:
	var visual: Node = actor.get_node_or_null("BodyMesh")
	if visual == null or actor.locomotion_state != Monster.LocomotionState.NORMAL or not actor.is_on_floor():
		footfalls.advance(&"", 0.0)
		return
	var player: AnimationPlayer = visual.get("animation_player")
	var step := RUN if player.current_animation in ["game/chase", "game/sprint"] else STEP
	for foot in footfalls.advance(player.current_animation, MonsterFootfalls.player_phase(player)):
		_sfx.play(step, actor, actor.to_local(visual.bone_world_position(FEET[foot])))


func _play(event: SoundEvent, gain_db := 0.0) -> void:
	_sfx.play(event, actor, actor.to_local(actor.grab_face_position()), gain_db)


func _quiet() -> void:
	if _voice != Voice.QUIET:
		_sfx.stop_from(actor)
		_voice = Voice.QUIET


func _interrupt(event: SoundEvent) -> void:
	_breath_length = 0.0
	_sfx.stop_from(actor)
	_voice = Voice.QUIET
	_play(event)


func _on_alert_started() -> void:
	_interrupt(ALERT)
	_voice = Voice.CHASE
	vocal_in = 1.12


func _on_attack_started(clip: String, _duration: float) -> void:
	if clip.begins_with("grab_"):
		match clip.get_slice("_", 2):
			"reach": _interrupt(LUNGE)
			"hold": _play(HOLD)
			"miss": _play(SNAP)
			"release": _play(TEAR)
			"escape": _interrupt(HURT)
	elif clip in ["attack_left", "attack_right", "crouch_attack", "attack_door", "attack_down"]:
		_interrupt(WINDUP)
