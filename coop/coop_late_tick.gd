extends Node
class_name CoopLateTick
## Runs after every body has moved this tick, which is what the frame shows.
var session: Node

func _init() -> void:
	process_physics_priority = 1000

func _physics_process(delta: float) -> void:
	session.late_tick(delta)
