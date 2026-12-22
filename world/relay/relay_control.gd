class_name RelayControl
extends StaticBody3D
## One thing in the dispatch room the player can use: the port, the terminal or the battery socket.

var used: Callable ## (player) -> void
var hint: Callable ## (player) -> String, for the control guide


static func attach(parent: Node3D, at: Vector3, size: Vector3) -> RelayControl:
	var control := RelayControl.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	shape.position = at
	control.add_child(shape)
	parent.add_child(control)
	return control


func interact(player: Node3D) -> void:
	if used.is_valid(): used.call(player)


func interaction_hint(player: Node3D) -> String:
	return hint.call(player) if hint.is_valid() else "Interact"
