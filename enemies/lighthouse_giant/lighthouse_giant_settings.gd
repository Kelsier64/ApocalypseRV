extends Resource
class_name LighthouseGiantSettings
## Tuning of the lighthouse giant. World generation keeps its own numbers in LighthouseGiantSpawns.
@export_group("Beam")
## How far the lamp reaches and can confirm a target.
@export var beam_range := 160.0
## Half the opening angle of the light itself. A target outside it is not lit.
@export var beam_half_angle_degrees := 5.5
## How far to each side of the body the lamp wanders, and its usual pace.
@export var sweep_degrees := 100.0
@export var sweep_speed_degrees := 17.0
## Each swing takes its own share of that pace, then rests this many seconds.
@export var sweep_pace_range := Vector2(0.7, 1.4)
@export var sweep_rest_range := Vector2(0.2, 1.2)
## Downward tilts a swing picks from: far, middle and near ground.
@export var sweep_pitches_degrees: Array[float] = [5.5, 13.0, 26.0]
## Share of patrol swings that end beside a survivor in the open instead of anywhere.
## The tilt stays random and the end misses them by this many degrees, so only chance
## puts them in the light.
@export_range(0.0, 1.0) var sweep_near_chance := 0.45
@export var sweep_near_miss_degrees := Vector2(7.0, 20.0)
## While searching for someone it lost: chance per glance to aim at a silhouette.
@export var glance_interval := 3.0
@export_range(0.0, 1.0) var glance_chance := 0.9
@export_group("Investigation")
## Light and sound can draw the lamp before the beam finds anyone.
@export var headlight_range := 350.0
@export var cabin_light_range := 200.0
@export var carried_light_range := 180.0
@export var engine_range := 120.0
@export var hammer_range := 90.0
@export var sprint_range := 40.0
## The lamp is its only eye: it notices a light this far to each side of where it points.
## Sounds reach it from everywhere.
@export var light_view_degrees := 60.0
## Seconds a light or sound has to last before it reacts, close by and at its farthest range.
@export var notice_near_seconds := 0.5
@export var notice_far_seconds := 2.0
## How far off its first idea of the place can be, to each side.
@export var clue_error_degrees := 7.0
## Turning speed of the lamp while it looks for what it noticed.
@export var investigate_degrees := 36.0
@export_group("Suspicion")
## Share of the beam's half angle that counts as lit before the hunt. Only its faint rim goes unnoticed.
@export_range(0.0, 1.0) var beam_core_share := 0.95
## Seconds in a passing beam that make it stop, with and without a light on them. Short enough
## that a full-speed swing across someone counts.
@export var suspect_lit_seconds := 0.05
@export var suspect_dark_seconds := 0.12
## Then the lamp glides to a halt and hesitates before it turns back.
@export var suspect_pause := 0.5
## It combs the place where it saw them, and corrects that place only this often.
@export var suspect_refresh := 1.5
@export var suspect_comb_degrees := 16.0
## Seconds without a sight before it gives up and patrols on.
@export var suspect_seconds := 9.0
@export_group("Lock-on")
## Seconds a suspect must spend in the beam before the hunt, with a light on and with every light off.
@export var lock_lit_seconds := 0.7
@export var lock_dark_seconds := 1.5
## The lock empties at this share of the lit filling rate outside the beam.
@export_range(0.0, 1.0) var lock_drain := 0.5
## The heavy lamp gathers and loses speed at this rate (degrees per second squared), so it
## starts late and swings past. Its aim closes the gap by this share per second.
@export var lamp_acceleration := 110.0
@export var lamp_eagerness := 3.5
## Fastest tracking and peripheral vision after lock-on.
@export var follow_lit_degrees := 90.0
@export var follow_dark_degrees := 55.0
@export var notice_lit_degrees := 105.0
@export var notice_dark_degrees := 65.0
@export_group("Movement")
@export var patrol_speed := 2.6
## After someone on foot: faster than a walk, slower than a sprint.
@export var foot_chase_speed := 7.0
## A moving RV can still pull away at road speed.
@export var vehicle_chase_speed := 13.0
@export var acceleration := 2.5
@export var braking := 6.0
@export var turn_degrees := 70.0
@export var patrol_radius := 90.0
@export_group("Losing a target")
## Seconds without a sight before the chase turns into a search.
@export var lose_lit_seconds := 6.0
@export var lose_dark_seconds := 5.0
@export var search_seconds := 10.0
@export_group("Stomp")
## Ground distance from the body at which it can put a foot on the target.
@export var stomp_reach := 3.6
@export var stomp_windup := 1.25
## The landing point stops following the target this long before the impact.
@export var stomp_lock_seconds := 0.35
## Earlier for someone on foot: walking on gets them killed, stopping or turning as the foot falls saves them.
@export var stomp_foot_lock_seconds := 0.6
@export var stomp_recovery := 1.75
## Radius of the pad under which someone on foot dies.
@export var stomp_radius := 1.0
## A full roof panel gives way in one stomp.
@export var stomp_panel_damage := 120.0
@export var stomp_equipment_damage := 120.0
@export var stomp_chassis_damage := 60.0
## Downward speed the hit gives the RV body where the pad lands.
@export var stomp_jolt := 0.8
@export_group("Vehicle impact")
@export var impact_speed := 10.0
@export var stagger_seconds := 1.0
@export var stagger_cooldown := 8.0
@export_group("Relay coverage")
@export var edge_watch_seconds := 10.0
@export var edge_leave_distance := 250.0
