extends Resource

@export_group("Placement")
@export_range(0, 1) var steam_chance: float
@export_range(0, 1) var water_chance: float
@export_range(0, 1) var wire_chance: float
## Chance that steam or water claims floor held by optional furniture.
@export_range(0, 1) var clearing_chance := 0.2
@export var bypass_width: float
@export_group("Steam")
@export var steam_period: float
@export var warning_seconds: float
@export var vent_seconds: float
@export var burn_damage: float
@export var vent_loudness: float
@export_group("Electrical")
@export var water_stride_scale: float
@export var shock_damage: float
@export var damage_interval: float
@export var spark_interval: Vector2
@export var flash_seconds: float
@export_group("Collapse")
@export var dust_interval: Vector2
@export var dust_loudness: float
