extends Monster
class_name Crawler
## A visual encounter. Retains its scene type for existing checkpoint records.

func _ready() -> void:
	current_health = max_health
	set_physics_process(false)
