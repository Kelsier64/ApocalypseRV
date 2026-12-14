class_name BunkerFacilitySettings
extends Resource

@export var interval_seconds: Vector2
@export var source_radius: float
@export_range(0.0, 1.0) var broken_lamp_chance: float
@export var fan: SoundEvent
@export var fan_stop: SoundEvent
@export var pipe_knock: SoundEvent
@export var fall: SoundEvent
@export var drip: SoundEvent
@export var pa_static: AudioStreamWAV
@export var pa_static_db: float
@export var broadcast_voice: WordBank
@export var broadcast_line: String
@export var broadcast_db: float
