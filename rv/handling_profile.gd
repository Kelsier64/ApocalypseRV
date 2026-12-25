class_name RVHandlingProfile
extends Resource

@export_group("Rollover")
@export var rollover_side_up_dot := 0.45
@export var rollover_inverted_up_dot := -0.7
@export var tilt_warning_roll := 0.42
@export var shell_scrape_min_speed := 2.0
@export var shell_scrape_damage_per_meter := 0.65
@export var tire_impact_puncture_damage := 45.0
@export var tire_side_impact_min_speed := 4.0
@export var tire_side_impact_damage_scale := 0.75

@export_group("Occupants")
@export var crash_injury_speed := 4.0
@export var crash_sever_speed := 10.0
@export var crash_lethal_speed := 14.0
@export var crash_seated_damage_scale := 0.5
@export var crash_seated_sever_scale := 0.3
@export var crash_damage_at_lethal_speed := 105.0
@export var crash_launch_lift := 2.0
@export var camera_inertia_scale := 0.035

@export_group("Suspension")
@export var base_center_of_mass := Vector3(0.0, 0.12, 0.0)
@export var suspension_rest_length := 0.3
## Bump stop keeps the inflated tire below the wheel housing at full lock.
@export var suspension_travel := 0.28
@export var suspension_stiffness := 32.0
@export var compression_damping := 2.2
@export var rebound_damping := 3.8
@export var max_suspension_force := 24000.0
@export var anti_roll_stiffness := 8500.0
@export var bump_stop_compression := 0.21
@export var bump_stop_stiffness := 45000.0

@export_group("Tires")
@export var asphalt_grip := 0.82
@export var shoulder_grip := 0.69
@export var loose_surface_drag := 0.022
@export var rolling_drag := 0.009
@export var flat_grip := 0.45
@export var flat_rolling_drag := 0.12
@export var flat_radius_scale := 0.8
@export var flat_steering_scale := 0.55
@export var flat_alignment := 0.065
@export var tire_load_sensitivity := 0.15
@export var lateral_peak_angle := 0.13
@export var longitudinal_peak_slip := 0.15
@export var sliding_grip_fraction := 0.64
@export var wheel_inertia := 8.0
@export var wheel_spin_limit := 115.0

@export_group("Blowout")
## A tyre that bursts below the first speed only drags to its side. From there
## the loss of control grows up to the second speed, in m/s.
@export var blowout_min_speed := 12.0
@export var blowout_full_speed := 25.0
## Time for a full burst to settle with both pedals up, and how much of that
## recovery a fully pressed pedal holds back.
@export var blowout_seconds := 2.2
@export var blowout_pedal_hold := 0.75
## Front burst: extra wheel angle toward the burst side, in radians.
@export var blowout_pull := 0.09
## Rear burst: share of rear axle grip left.
@export var blowout_rear_grip := 0.35
## Drag on the burst corner as a share of its load, and how much full braking
## adds to that drag and to the steering pull.
@export var blowout_drag := 0.35
@export var blowout_brake_gain := 1.0
## Presentation only: strength of the bang and the jolt to the driver's view, from 0 to 1.
@export var blowout_jolt := 0.6

@export_group("Open ground")
## Zero keeps the highway's accumulated suspension-loss model.
@export var tire_strike_speed := 0.0
@export var hard_landing_speed := 5.0
## Grip and rolling resistance at the four endpoints of the ground blend.
@export var dirt_response := Vector2(0.62, 0.029)
@export var grass_response := Vector2(0.51, 0.043)
@export var soil_response := Vector2(0.37, 0.073)
@export var mud_response := Vector2(0.26, 0.19)

@export_group("Ruts")
## A wheel spinning on soft ground digs itself in. Every value below is reached
## at full depth in deep mud; firmer soil allows a shallower rut.
@export var rut_depth := 0.16
## Share of full depth dug per second at fast wheelspin.
@export var rut_dig_rate := 0.35
## Travel over which the wheel climbs most of the way out onto fresh ground.
@export var rut_length := 1.0
@export var rut_grip := 0.6
## Resistance as a share of wheel load. It builds up to this crawl speed, so
## any traction left over still inches the RV out without a winch.
@export var rut_drag := 0.13
@export var rut_crawl_speed := 0.15

@export_group("Transmission")
@export var max_steering := 0.6
@export var high_speed_steering_ratio := 0.18
@export var steering_speed := 10.0
@export var gear_ratios := PackedFloat32Array([4.37, 2.19, 1.40, 1.0])
@export var reverse_torque_scale := 0.45
@export var engine_braking_force := 700.0
## Multipliers below apply only in first forward gear.
@export var crawl_torque := 1.0
@export var downhill_braking := 1.0
@export var front_brake_bias := 0.65

@export_group("Crosswind")
## Side force = 0.5 * air density * coefficient * side area * crosswind speed²,
## from the weather wind only (no general air drag), capped at the maximum.
@export var crosswind_side_area := 28.0
@export var crosswind_coefficient := 1.1
@export var air_density := 1.2
@export var crosswind_max_force := 12000.0
## Chassis-local point the side force acts on (front is -Z): above the centre
## of mass so the body leans, ahead of it so the nose is pushed downwind and
## an uncorrected RV drifts toward the lee side. Behind it, the nose would turn
## into the wind and the RV would wander upwind instead.
@export var crosswind_center := Vector3(0.0, 1.3, -0.5)
## Presentation only: steering wheel shake from how fast the side force
## changes, full at this rate in N/s, up to this angle in radians.
@export var crosswind_shake_rate := 6000.0
@export var crosswind_shake_angle := 0.05

@export_group("Departure")
@export var departure_safe_landing_speed := 10.0
@export var departure_safe_slide_speed := 8.0
@export var departure_safe_wall_speed := 8.0
@export var departure_damage_scale := 0.45
@export var departure_ground_deceleration := 24.0
@export var departure_stagger_seconds := 0.4
