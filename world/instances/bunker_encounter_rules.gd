extends Resource
class_name BunkerEncounterRules

@export_range(0.0, 1.0) var patrol_share: float
@export var patrol_speed: float
@export var sight_wake_distance: float
@export var flashlight_wake_distance: float
@export var hearing_height: float
@export var investigate_seconds: float
## On a later visit no awake Raker waits closer than this to where the player comes in.
@export var entry_clearance: float
## Loudness is the hearing radius in metres.
@export var running_loudness: float
## Walking upright. Crouching is silent.
@export var walking_loudness: float
@export var dropped_item_loudness: float
@export var gunshot_loudness: float
@export var generator_loudness: float
@export var explosion_loudness: float
@export_group("Heard by the Overprint alone")
## The jackpot scraping over the floor as it is lifted. Reaches the bed from anywhere on its floor.
@export var cargo_loudness: float
## A Raker's feet while it runs.
@export var raker_loudness: float
