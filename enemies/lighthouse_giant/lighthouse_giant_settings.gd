extends Resource
class_name LighthouseGiantSettings
## Tuning of the lighthouse giant. World generation keeps its own numbers in LighthouseGiantSpawns.
@export_group("Beam")
## How far the lamp reaches and can confirm a target.
@export var beam_range := 160.0
## Half the opening angle of the light itself. A target outside it is not lit.
@export var beam_half_angle_degrees := 4.0
## Patrol sweep to each side of the body and its pace.
@export var sweep_degrees := 70.0
@export var sweep_speed_degrees := 14.0
## Downward tilt of successive sweeps: far, middle and near ground.
@export var sweep_pitches_degrees: Array[float] = [5.5, 13.0, 26.0]
## The sweep slows to this share while an unlit target lies in the beam.
@export_range(0.0, 1.0) var dark_sweep_share := 0.2
@export_group("Investigation")
## Light and sound can draw the lamp before the beam finds anyone.
@export var headlight_range := 350.0
@export var cabin_light_range := 200.0
@export var carried_light_range := 180.0
@export var engine_range := 120.0
@export var sprint_range := 40.0
@export var investigate_degrees := 30.0
@export_group("Lock-on")
## Seconds in the beam before it locks on, with a light on and with every light off.
@export var lock_lit_seconds := 1.0
@export var lock_dark_seconds := 2.5
## The lock empties at this share of the lit filling rate outside the beam.
@export_range(0.0, 1.0) var lock_drain := 0.5
## The lamp head's own turning speed.
@export var lamp_turn_degrees := 90.0
## How fast the beam can follow a target across it. In the dark it only follows what it still lights.
@export var follow_lit_degrees := 60.0
@export var follow_dark_degrees := 9.0
## A light is noticed this far to the side of where the lamp points once the giant hunts.
@export var notice_lit_degrees := 75.0
@export_group("Movement")
@export var patrol_speed := 2.6
## After someone on foot: faster than a walk, slower than a sprint.
@export var foot_chase_speed := 5.8
## After an RV: 36 km/h, so an RV that gets going drives away.
@export var vehicle_chase_speed := 10.0
@export var acceleration := 2.5
@export var braking := 6.0
@export var turn_degrees := 70.0
@export var patrol_radius := 90.0
@export_group("Losing a target")
## Seconds without a sight before the chase turns into a search.
@export var lose_lit_seconds := 3.0
@export var lose_dark_seconds := 1.5
@export var search_seconds := 10.0
@export_group("Stomp")
## Ground distance from the body at which it can put a foot on the target.
@export var stomp_reach := 3.6
@export var stomp_windup := 1.25
## The landing point stops following the target this long before the impact.
@export var stomp_lock_seconds := 0.35
@export var stomp_recovery := 1.75
## Radius of the pad under which someone on foot dies.
@export var stomp_radius := 1.0
## A full roof panel gives way in one stomp.
@export var stomp_panel_damage := 120.0
@export var stomp_equipment_damage := 120.0
@export var stomp_chassis_damage := 60.0
## To someone inside the cabin once the roof above them is gone.
@export var stomp_cabin_damage := 60.0
## Downward speed the hit gives the RV body where the pad lands.
@export var stomp_jolt := 0.8
@export_group("Vehicle impact")
@export var impact_speed := 10.0
@export var stagger_seconds := 1.0
@export var stagger_cooldown := 8.0
@export_group("Relay coverage")
@export var edge_watch_seconds := 10.0
@export var edge_leave_distance := 250.0
