extends ItemDefinition
class_name PlantPotDefinition
## What one plant needs and gives. Hours are game hours on the WorldClock.

## Hours with both light and water from seed to harvest.
@export var growth_hours := 20.0
## Hours until watered soil is dry.
@export var water_hours := 24.0
## How near a window or an opening in the shell the plant must stand, in metres.
@export var window_reach := 1.5
## How near a lit cabin light strip the plant must stand, in metres.
@export var lamp_reach := 3.5
@export var seed_scene: PackedScene
@export var crop_scene: PackedScene
## Held items that can water the soil. They are not used up.
@export var water_scenes: Array[PackedScene] = []
