extends RefCounted
class_name BunkerContent
## Persistent content state and Raker tuning for an isolated bunker.
const VERSION := 2


static func empty(version := VERSION) -> Dictionary:
	return {"version": version, "cargo_id": "", "cargo_room": "", "barrel_rooms": []}


static func configure_monster(enemy: Monster) -> void:
	if not enemy is Raker: return
	enemy.requires_sight = true
	enemy.detection_range = 10.0
	enemy.lose_interest_range = 16.0
	enemy.wander_min_distance = 2.0
	enemy.wander_max_distance = 4.0
