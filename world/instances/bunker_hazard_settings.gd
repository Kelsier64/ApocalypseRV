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
@export_group("Flooding")
## Share of eligible lower-floor rooms under water from wall to wall.
@export_range(0, 1) var flood_chance: float
## The same for large rooms and halls, the only ones with space for a pit.
@export_range(0, 1) var roomy_flood_chance: float
## Shortest side of a room that counts as roomy.
@export var roomy_side: float
@export var flood_depth: float
## Chance that a roomy flooded room tries to open a deep pit.
@export_range(0, 1) var pit_chance: float
@export var pit_depth: float
## Shortest and longest side of a pit.
@export var pit_side: Vector2
## Floor kept clear all the way around a pit.
@export var pit_margin: float
@export var sink_speed: float
@export var drown_seconds: float
## How long the skin on the water takes to close behind a footstep.
@export var skin_close_seconds: float
## Pause between bubbles that rise near the player.
@export var bubble_interval: Vector2
## Height the walls of a flooded room are slimed to, above the floor.
@export var tide_height: float
@export_group("Collapse")
@export var dust_interval: Vector2
@export var dust_loudness: float
