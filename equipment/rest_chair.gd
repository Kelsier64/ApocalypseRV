extends RestFurniture
class_name RestChair

## Returns why the player cannot sit, or "".
func interact(player: Node3D) -> String:
	if not can_operate() or is_instance_valid(occupant): return "Chair unavailable"
	return player.sitting.begin(player, self)
