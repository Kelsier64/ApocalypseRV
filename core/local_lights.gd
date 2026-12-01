extends Node
## Index native lights as their scenes enter or leave the tree, including runtime lights.

func _enter_tree() -> void:
	get_tree().node_added.connect(_register)

func _register(node: Node) -> void:
	if node is OmniLight3D or node is SpotLight3D:
		node.add_to_group(Groups.LOCAL_LIGHTS)
