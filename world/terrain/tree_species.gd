extends Resource
class_name TreeSpecies
## Parameters for one procedural tree species. ForestMeshes derives every health
## state from the same skeleton, so a dead pine and a dead broadleaf differ.
enum Form { CONIFER, HARDWOOD }
## Half-buried trees reuse the dead mesh; only their placement differs.
enum Health { LIVING, DYING, DEAD, BURNT, SNAPPED, HALF_BURIED }
const HEALTH_NAMES := ["living", "dying", "dead", "burnt", "snapped", "half_buried"]

@export var id: StringName
@export var form := Form.CONIFER
## Living skeletons. Other health states use the first one.
@export_range(1, 4) var variants := 2
@export var bark := Color("918676")
## Weathered bark of dead and snapped trees.
@export var dead_bark := Color("bdb39f")
@export var foliage := Color("62684f")
## Broad crowns for hardwoods; conifers ignore it.
@export var wide := true
## Mesh-space height of the first fork or the base of the leader.
@export_range(0.2, 0.8) var fork := 0.52
## Mesh-space offset of the crown tip from the root axis.
@export_range(0.0, 0.4) var lean := 0.14
## Mesh-space bole radius at the root. Visual trunks and trunk collision both
## multiply it by the instance's crown width scale.
@export_range(0.04, 0.2) var bole_radius := 0.096
## Mesh-space height where snapped trees broke. Trunk collision stops there too.
@export_range(0.2, 0.9) var snap_height := 0.46
@export var height_range := Vector2(9, 19)
@export var width_range := Vector2(3.3, 4.8)
## Per-instance colour multipliers chosen at random.
@export var tints := PackedColorArray([Color.WHITE])

func seed_for(variant: int) -> int:
	return ("tree:%s:%d" % [id, variant]).hash()
