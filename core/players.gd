class_name Players
## Everyone playing, as the simulation sees them. Ask for the one you mean: never look a player up by node name.

## Every player body in the tree, dead ones included.
static func all(caller: Node) -> Array[Node3D]:
	var found: Array[Node3D] = []
	if caller == null or not caller.is_inside_tree(): return found
	for node in caller.get_tree().get_nodes_in_group(Groups.PLAYER):
		if node is Node3D and not node.is_queued_for_deletion(): found.append(node)
	return found

static func living(caller: Node) -> Array[Node3D]:
	return all(caller).filter(func(player: Node3D) -> bool: return player.get("is_player_dead") != true)

## Living players in the caller's own World3D, so someone underground is not "here" on the surface.
static func here(caller: Node3D) -> Array[Node3D]:
	return living(caller).filter(func(player: Node3D) -> bool: return WorldEntities.same_world(caller, player))

## The player whose screen this is, for sound, weather and HUD. Gameplay must not depend on it.
static func local(caller: Node) -> Node3D:
	for player in all(caller):
		if PlayerControls.of(player).is_local(): return player
	return null

static func nearest(candidates: Array[Node3D], origin: Vector3) -> Node3D:
	var found: Node3D = null
	for player in candidates:
		if found == null or player.global_position.distance_squared_to(origin) < found.global_position.distance_squared_to(origin): found = player
	return found

## The eyes of any player, local or not.
static func view_of(player: Node3D) -> Camera3D:
	var seat: Variant = player.get("seated_in")
	return (seat.get("seat_camera") if is_instance_valid(seat) else player.get("camera")) as Camera3D
