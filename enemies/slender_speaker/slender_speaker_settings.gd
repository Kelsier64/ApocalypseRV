extends Resource
class_name SlenderSpeakerSettings
## Runtime defaults; generation uses its own independently seeded planner.
@export var sight_range := 220.0
@export var sight_half_angle_degrees := 65.0
@export var confirm_time := 0.25
@export var patrol_speed := 4.0
## Only behind an RV that is driving. It runs for nothing else.
@export var chase_speed := 45.0 / 3.6 # 45 km/h, in world metres per second.
## After someone on foot or toward a parked RV: a fast walk, quicker than a
## player's walk and slower than their sprint.
@export var walk_chase_speed := 6.5
@export var acceleration := 2.5
@export var braking := 6.0
@export_range(0.0, 1.0) var turn_speed_ratio := 0.45
## Share of its speed the giant keeps after knocking down one tree. Real dense
## forest puts a trunk in a straight path only every 27-50 m, so a high share
## makes the forest no safer than open ground for someone on foot.
@export_range(0.0, 1.0) var tree_speed_retained := 0.3
@export var fast_turn_degrees := 45.0
@export var near_turn_degrees := 90.0
## How fast a turn on open ground gathers and loses speed, per second.
@export var turn_acceleration_degrees := 180.0
@export var head_yaw_degrees := 75.0
@export var head_pitch_degrees := 20.0
@export var head_turn_degrees := 120.0
@export_group("Scan")
## On a walk with nobody in sight the head swings this far to each side and
## tilts down this much. Sight follows the head: it finds people farther to the
## side it faces and misses them on the other.
@export var scan_yaw_degrees := 50.0
@export var scan_pitch_degrees := 8.0
## Average speed of a swing, and the pause at each end of it.
@export var scan_turn_degrees := 40.0
@export var scan_hold_seconds := 0.9
@export_group("")
@export var search_seconds := 8.0
@export var cabin_enter_speed := 6.0 / 3.6
@export var pursuit_enter_speed := 10.0 / 3.6
@export var cabin_enter_seconds := 0.5
@export var pursuit_enter_seconds := 0.75
@export_group("Cabin attacks")
## Ignore suspension drift when deciding whether to pace the RV.
@export var cabin_pace_min_speed := 0.25
@export var cabin_pace_lookahead := 0.6
@export var cabin_pace_correction := 3.0
@export var cabin_pace_standoff_band := 2.0
## Give a briefly occluded survivor a chance to cross back into view.
@export var cabin_grab_sight_grace := 0.75
@export var cabin_grab_facing_dot := 0.5
@export var cabin_grab_tracking_distance := 2.5
@export var cabin_grab_tracking_speed := 5.0
@export var cabin_grab_lock_seconds := 0.18
@export var cabin_grab_dodge_distance := 0.75
@export_group("")
@export var smash_windup := 1.8
@export var smash_lock_seconds := 0.5
@export var smash_recovery := 3.0
@export var smash_chassis_damage := 60.0
@export var smash_wall_damage := 60.0
@export var smash_equipment_damage := 60.0
@export var smash_player_damage := 40.0
@export var foot_player_damage := 40.0
@export var grab_windup := 1.0
@export_range(1.0, 3.0, .1) var ground_running_grab_speed_scale := 2.2
@export var ground_running_grab_min_speed := 4.0
@export var ground_running_grab_tracking_distance := 5.0
@export var ground_running_grab_tracking_speed := 12.0
@export var ground_running_grab_lock_seconds := 0.05
@export var lift_seconds := 1.4
@export var hold_seconds := 2.0
@export var crush_seconds := 0.4
@export var impact_speed := 10.0
@export var stagger_seconds := 0.8
@export var stagger_cooldown := 8.0
@export_group("Relay coverage")
## Seconds it stands at the edge watching whoever got inside.
@export var edge_watch_seconds := 12.0
## It then walks this far from the edge, out of sight of anyone inside.
@export var edge_leave_distance := 250.0
@export_group("Liveness")
## Tracking without this much travel or turning, for this long, is a stall.
@export var liveness_stall_seconds := 3.0
@export var liveness_progress_distance := 1.5
@export var liveness_progress_degrees := 45.0
## Attacks from one spot that damage or capture nothing before recovery starts.
@export var liveness_ineffective_attacks := 2
## Recoveries (replan, then reposition) before the engagement is abandoned.
@export var liveness_attempts := 2
@export var liveness_reposition_seconds := 6.0
## Recovery attempts are forgotten after this long without another stall.
@export var liveness_calm_seconds := 30.0
## Slow tracking with no damage or capture for this long ends the engagement.
@export var liveness_drought_seconds := 25.0
## An abandoned target is ignored this long, unless it visibly moves this far
## or its RV drives off at pursuit speed.
@export var disengage_seconds := 20.0
@export var disengage_rearm_distance := 6.0
## Consecutive unreachable patrol points before patrol adopts its current place.
@export var patrol_rehome_skips := 3
