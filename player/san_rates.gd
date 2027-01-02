class_name SanRates
extends Resource
## Every tuning value of the SAN rules. Rates are points per real minute at any day length.

@export_group("Falling on foot")
@export var calm := 0.25 ## Driving by day, lit shelter, a floor with power.
@export var day := 1.0 ## Outdoors on foot by day.
@export var night_lit := 4.0 ## Outdoors at night with a light in hand or on the player.
@export var night_dark := 6.0
@export var bunker_dark := 8.0 ## An unlit floor or room with a light in hand or on the player.
@export var bunker_blind := 12.0 ## The same place without any light.
@export var bunker_lit_room := 4.0 ## A room whose lamps still burn on a floor without power.
@export var bunker_per_floor := 0.5 ## Added for each floor below the entrance while the floor has no power.
@export_group("Falling in the RV")
@export var night_drive := 2.7 ## Headlights on.
@export var night_drive_dark := 4.0
@export var night_cabin_dark := 2.0 ## Parked at night with the cabin lights off.
@export var driving_speed := 1.0 ## m/s from which a seated driver counts as driving.
@export_group("Shocks")
@export var bronze_gaze_per_second := 12.0 ## Points per second while the statue is visible.
@export var chase := 16.0 ## On top of the place, and stops every recovery.
@export var corpse := 5.0 ## Points, once for each corpse seen.
@export var corpse_distance := 14.0 ## Metres.
@export_group("Recovering")
@export_range(0.0, 1.0) var safe_share := 0.5 ## Safe places and the chair stop at this share of full SAN.
@export var safe_place := 1.5 ## Lit cabin of a whole RV, dispatch room of an online station.
@export var chair := 6.0
@export var chair_stamina := 2.5 ## Factor on stamina recovery while sitting.
@export var bed_per_game_hour := 10.0
@export_group("At zero and below")
@export var debt_depth := 50.0 ## Points of debt over which the values below move from x to y.
@export var strange_events := Vector2(2.0, 3.0) ## Factor on how fast random scares come up.
@export var steering_trouble := Vector2(1.6, 2.4) ## Factor on how often delay and drift start while driving.
@export var fault_seconds := Vector2(11.0, 6.0) ## Mean wait between control faults.
@export var stuck_throttle := Vector2(0.7, 1.9) ## Shortest and longest hold, in seconds.
@export var wheel_pull := Vector2(0.9, 2.2) ## Shortest and longest pull, in seconds.
@export var wheel_pull_strength := Vector2(0.35, 0.8) ## Share of full lock, weakest and strongest.
@export var gear_miss := Vector2(0.3, 0.55) ## Chance that a gear change does not take.

## How deep in debt a SAN value is: 0 at zero, 1 from debt_depth points below it.
func debt(san: float) -> float:
	return clampf(-san / maxf(debt_depth, 0.001), 0.0, 1.0)

func at_debt(range_value: Vector2, san: float) -> float:
	return lerpf(range_value.x, range_value.y, debt(san))
