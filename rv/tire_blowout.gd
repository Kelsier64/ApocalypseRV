class_name RVTireBlowout
extends RefCounted
## The violent seconds right after a tyre bursts at speed. A front burst wrenches
## the steering toward its side, a rear burst lets the tail step out, and both drag
## that corner back. It fades into the steady limp of a flat tyre, sooner with both
## pedals up. Below `blowout_min_speed` there is only the limp.

## What is left of each burst, from 0 to 1. Not saved.
var strength := PackedFloat32Array([0.0, 0.0, 0.0, 0.0])

static func severity(profile: RVHandlingProfile, speed: float) -> float:
	return smoothstep(profile.blowout_min_speed, profile.blowout_full_speed, speed)

func start(vehicle: Chassis, slot: int) -> void:
	strength[slot] = severity(vehicle.handling_profile, vehicle.linear_velocity.length())
	if strength[slot] <= 0.0: return
	# The rim drops onto the road, and the head is thrown toward that corner.
	var corner: Vector3 = vehicle.WHEEL_SLOTS[slot].position
	vehicle.jolt_cabin(vehicle.global_basis.x * signf(corner.x), strength[slot] * vehicle.handling_profile.blowout_jolt, corner)

func step(vehicle: Chassis, delta: float) -> void:
	var profile := vehicle.handling_profile
	var limit := severity(profile, vehicle.linear_velocity.length())
	var pedal := maxf(vehicle.brake_input, vehicle.throttle_input)
	var fade := delta / profile.blowout_seconds * (1.0 - profile.blowout_pedal_hold * pedal)
	for slot in strength.size():
		if vehicle.installed_wheels[slot] == null or vehicle.wheel_health[slot] > 0.0: strength[slot] = 0.0
		strength[slot] = minf(maxf(0.0, strength[slot] - fade), limit)

## Extra front wheel angle in radians, positive to the left like `steering`.
func steering_pull(vehicle: Chassis) -> float:
	var pull := 0.0
	for slot in 2:
		pull -= signf(vehicle.WHEEL_SLOTS[slot].position.x) * strength[slot]
	return pull * vehicle.handling_profile.blowout_pull * _bite(vehicle)

## Grip left at one wheel. A burst unsettles both ends of the rear axle.
func grip(profile: RVHandlingProfile, slot: int) -> float:
	return lerpf(1.0, profile.blowout_rear_grip, maxf(strength[2], strength[3])) if slot >= 2 else 1.0

## Backward pull of the torn carcass as a share of wheel load.
func drag(vehicle: Chassis, slot: int) -> float:
	return strength[slot] * vehicle.handling_profile.blowout_drag * _bite(vehicle)

## Braking throws weight onto the rim and digs it in.
func _bite(vehicle: Chassis) -> float:
	return 1.0 + vehicle.handling_profile.blowout_brake_gain * vehicle.brake_input
