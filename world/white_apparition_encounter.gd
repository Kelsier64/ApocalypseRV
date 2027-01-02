extends Node3D
## Owns the transient outdoor apparition for this world.

const Perception := preload("res://core/apparition_perception.gd")
const APPARITION_SCENE := preload("res://enemies/white_apparition/white_apparition.tscn")

@onready var world := get_parent() as Node3D
@onready var generator := world.get_node("WorldGenerator")
@onready var start := world.get_node("StartRun") as StartRun
@onready var instances := world.get_node("PoiInstances") as PoiInstanceManager
@onready var clock := world.get_node("WorldClock") as WorldClock

var _apparition: WhiteApparition
var _player: Node3D
var _rng: RandomNumberGenerator

func _ready() -> void:
	_rng = generator.field.rng_for(0, "white_apparition")

func _physics_process(_delta: float) -> void:
	_player = Perception.subject(world, _player, _outdoors)
	# With nobody left outdoors the wait is kept for whoever comes back out.
	if instances.busy and not PlayerSurvival.simulation_active(_player) or _player == null and _anyone_away():
		if is_instance_valid(_apparition): _apparition.suspend_outdoors()
		return
	if _player == null or not _outdoors_open():
		_reset_encounter()
		return
	if not is_instance_valid(_apparition):
		var container := WorldEntities.get_container(world)
		_apparition = APPARITION_SCENE.instantiate() as WhiteApparition
		container.add_child(_apparition)
	_apparition.configure(_player, clock, _rng)
	_apparition.set_physics_process(true)

## The whole rooms of a station stand in this world, yet count as indoors.
func _outdoors(player: Node3D) -> bool:
	return StationFloors.enclosing(player) == null

func _anyone_away() -> bool:
	return Players.all(world).any(func(player: Node3D) -> bool: return not WorldEntities.same_world(world, player) or not _outdoors(player))

func _outdoors_open() -> bool:
	return world.get("play_ready") and not generator.restoring_entities \
		and start.phase in ["started", "closing", "sealed"]

func _reset_encounter() -> void:
	if is_instance_valid(_apparition): _apparition.queue_free()
	_apparition = null

