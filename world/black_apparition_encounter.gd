extends Node3D
class_name BlackApparitionEncounter
## One transient encounter per World3D, and one in the rooms of a station. It follows one player there; anyone can set it off.

const SCENE := preload("res://enemies/black_apparition/black_apparition.tscn")
const Perception := preload("res://core/apparition_perception.gd")

@onready var _domain := get_parent() as Node3D
@onready var _start := _domain.get_node_or_null("StartRun") as StartRun
@onready var _instances := _domain.get_node_or_null("PoiInstances") as PoiInstanceManager
@onready var _clock := _domain.get_node_or_null("WorldClock") as WorldClock

var _indoors := false
var _player: CharacterBody3D
var _actor: BlackApparition
var _delay := 0.0
var _rng: RandomNumberGenerator

static func attach_interior(domain: Node3D, field: WorldField, site_seed: int, entry_count: int) -> BlackApparitionEncounter:
	var encounter := BlackApparitionEncounter.new()
	encounter.name = "BlackApparitionEncounter"
	encounter._indoors = true
	var source := field if field != null else WorldField.new()
	encounter._rng = source.rng_for(site_seed, "black_apparition_indoor:%d" % entry_count)
	domain.add_child(encounter)
	return encounter

func _ready() -> void:
	if not _indoors:
		var field: WorldField = _domain.get_node("WorldGenerator").field
		_rng = field.rng_for(0, "black_apparition_outdoor")

func _physics_process(delta: float) -> void:
	# A frenzy turns on whoever set it off.
	if is_instance_valid(_actor) and is_instance_valid(_actor._player): _player = _actor._player
	var player := Perception.subject(_domain, _player, _belongs) as CharacterBody3D
	if player == null:
		if _indoors or not _instances.busy: _clear()
		return
	if not PlayerSurvival.simulation_active(player): return
	if not _indoors and _start.phase not in ["started", "closing", "sealed"]: return
	if _player != player:
		_clear()
		_player = player
		_delay = _new_delay()

	var hour := 0.0 if _indoors else _clock.hour_of_day()
	var daylight := not _indoors and hour >= 6.0 and hour < 18.0
	if is_instance_valid(_actor):
		_actor.set_daylight(daylight)
		if _actor.phase != BlackApparition.Phase.HIDDEN: return
		_actor.queue_free()
		_actor = null
		_delay = _new_delay()
	if daylight or Perception.subject_camera(_domain, player) == null: return
	_delay -= delta * PlayerSanity.strange_event_rate(player)
	if _delay > 0.0: return

	var actor := SCENE.instantiate() as BlackApparition
	var container := self if _indoors else WorldEntities.get_container(_domain)
	container.add_child(actor)
	actor.configure(player, _indoors, _rng)
	if actor.try_emerge():
		_actor = actor
	else:
		actor.queue_free()
		_delay = _rng.randf_range(15.0, 30.0) if _indoors else _rng.randf_range(45.0, 90.0)

## The rooms of a station stand in the open world. Its encounter keeps to whoever is in them, the open world's to the rest.
func _belongs(player: Node3D) -> bool:
	var floors := _domain as StationFloors
	if floors != null: return floors.contains(player.global_position)
	return _indoors or StationFloors.enclosing(player) == null

func _new_delay() -> float:
	return Difficulty.monster_wait(_rng.randf_range(60.0, 120.0) if _indoors else _rng.randf_range(300.0, 540.0))

func _clear() -> void:
	if is_instance_valid(_actor): _actor.queue_free()
	_actor = null
	_player = null
