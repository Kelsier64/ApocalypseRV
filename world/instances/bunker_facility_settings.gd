class_name BunkerFacilitySettings
extends Resource

@export var interval_seconds: Vector2
@export var source_radius: float
@export_range(0.0, 1.0) var broken_lamp_chance: float
@export var fan: SoundEvent
@export var fan_stop: SoundEvent
@export var pipe_knock: SoundEvent
@export var fall: SoundEvent
@export var pa_static: AudioStreamWAV
@export var pa_static_db: float
@export var broadcast_voice: WordBank
@export var broadcast_line: String
## Heard as well where the Overprint lives. Takes the number of units in it.
@export var count_line: String
@export var broadcast_db: float
@export_group("Noise")
## Hearing radius in metres, as in BunkerEncounterRules. Only the Overprint listens to the facility.
@export var speaker_loudness: float
@export var knock_loudness: float
@export var fall_loudness: float
@export_group("Leaks")
## Average seconds between drops, drawn per leak.
@export var leak_period: Vector2
## Chance that a dry room without a leaking pipe drips from its ceiling.
@export_range(0.0, 1.0) var dry_leak_chance: float
## Floor area each ceiling leak in a flooded room accounts for.
@export var flood_area_per_leak: float
## Gap between a flooded room's drops and its furniture.
@export var flood_leak_clearance: float
@export var flood_leak_db: float
@export_group("Rain room")
## Chance that a bunker with a shallow flooded room has water falling through its whole ceiling.
@export_range(0.0, 1.0) var rain_chance: float
## Falling streams per square metre.
@export var rain_density: float
@export var rain_db: float
## The falling water as heard from outside the room.
@export var rain_wall_db: float
