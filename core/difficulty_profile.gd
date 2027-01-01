extends Resource
class_name DifficultyProfile
## Every factor the difficulty presets apply, ordered easy, normal, hard. Normal stays 1, except in shares.

## Health the player loses to any damage. Scripted deaths do not pass through it.
@export var damage := Vector3.ONE
## How fast hunger falls.
@export var hunger := Vector3.ONE
## Roadside, site and bunker supplies.
@export var loot := Vector3.ONE
## How often monsters appear.
@export var monsters := Vector3.ONE
## Share of the barrels on roads that are Barrel Men. A plain share, not a factor.
@export var barrel_men := Vector3.ZERO
