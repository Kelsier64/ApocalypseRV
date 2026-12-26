extends RefCounted
## Works a relay station's delivery port the way the player does: hatch, item, hatch.
const Wait := preload("res://tests/support/test_wait.gd")


static func open(tree: SceneTree, room: DispatchRoom, player: Node3D) -> bool:
	await Wait.until(tree, room.hatch_ready, 20000, true)
	room.port_control.interact(player)
	return await Wait.until(tree, room.hatch_open, 5000, true) if room.opening else false


## Puts the held item in and waits until it lies still.
static func put(tree: SceneTree, room: DispatchRoom, player: Node3D) -> bool:
	room.mouth_control.interact(player)
	return await Wait.until(tree, room.settled, 5000, true) if room.goods != null else false


static func send(tree: SceneTree, room: DispatchRoom, player: Node3D) -> void:
	if not await open(tree, room, player) or not await put(tree, room, player):
		push_error("FAIL: the delivery port did not take the held item")
		return
	room.port_control.interact(player)
