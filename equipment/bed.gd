extends RestFurniture
class_name Bed

func interact(player: Node3D) -> String:
	if not can_operate() or is_instance_valid(occupant): return "Bed unavailable"
	return player.begin_rest(self)
