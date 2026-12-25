extends Resource
class_name BarrelManSettings
## Shared tuning for the actor, deterministic spawn policy and explosion resolver.
const MINOR_CHANCE := 0.15
const DEFAULT_BLAST_RADIUS := 4.0

@export_group("Pursuit")
@export var player_detection_range := 8.0
@export var vehicle_detection_range := 12.0
@export var rise_duration := 0.8
@export var retract_duration := 0.8
@export var chase_speed := 6.0
@export var vehicle_speed_margin := 1.2
@export var vehicle_speed_cap := 10.0
@export var acceleration := 8.0
## Radians per second. Keeps corners tight at speed instead of drifting into walls.
@export var turn_rate := 7.0
@export var lose_interest_range := 35.0
@export var lose_interest_time := 5.0
## How long a target that breaks sight is still followed exactly. After that the
## barrel only knows the last place it tracked the target to.
@export var unseen_tracking_time := 1.0
## Wait at that place before giving up and tucking the legs in.
@export var search_pause := 1.0
@export var max_health := 60.0
@export_group("Explosion")
## The countdown starts farther out for a player on foot, who needs time to react.
@export_range(0.0, 10.0, 0.05) var player_trigger_radius := 5.0
@export_range(0.0, 10.0, 0.05) var vehicle_trigger_radius := 3.0
@export_range(0.0, 60.0, 0.01) var proximity_fuse_duration := 2.0
@export var blast_radius := DEFAULT_BLAST_RADIUS
@export var player_full_damage_radius := 1.5
@export var player_damage := 70.0
@export var double_limb_radius := 0.8
@export var shell_full_damage_radius := 2.0
@export var shell_damage := 120.0
@export var engine_damage := 60.0
