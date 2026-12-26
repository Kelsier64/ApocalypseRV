class_name BunkerAlarmSettings
extends Resource

@export_group("Placement")
## Chance that a floor with a generator has sensors at all.
@export_range(0.0, 1.0) var floor_chance: float
## Fewest and most sensors on one floor.
@export var sensors: Vector2i
## Floor kept clear along the corridor on both sides of a beam.
@export var clear_run: float
## Half width of the lane through the middle of the corridor that stays walkable.
@export var lane: float
@export_group("Beam")
## Above a crouched player and below the head of a standing one.
@export var beam_height: float
@export var watch_seconds: float
@export var turn_seconds: float
@export var away_seconds: float
## How far the head tips up when it turns away.
@export_range(0.0, 89.0) var away_degrees: float
@export_group("Alarm")
@export var sound_seconds: float
## Hearing radius in metres, as in BunkerEncounterRules.
@export var loudness: float
## Seconds between two calls while it sounds.
@export var pulse_seconds: float
## Quiet time before the beams come back.
@export var rearm_seconds: float
