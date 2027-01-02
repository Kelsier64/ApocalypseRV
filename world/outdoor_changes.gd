extends Node3D
class_name OutdoorChanges
## Reliable changes to seeded scenery, including tiles the guest has yet to load.
signal tree_felled(id: String, direction: Vector3, vehicle_position: Vector3)
signal mine_spent(id: String)

const BLAST := preload("res://enemies/barrel_explosion_effect.gd")

static func at(chunk: Node) -> OutdoorChanges:
	var generator := chunk.get_parent()
	return generator.get_parent().get_node_or_null("OutdoorChanges") as OutdoorChanges if generator != null else null

func fell_tree(id: String, direction: Vector3, vehicle_position: Vector3) -> void:
	var field: WorldField = get_parent().get_node("WorldGenerator").field
	if field.destroyed_trees.has(id): return
	field.destroyed_trees[id] = true
	tree_felled.emit(id, direction, vehicle_position)

func spend_mine(id: String, origin: Vector3) -> void:
	var field: WorldField = get_parent().get_node("WorldGenerator").field
	if field.spent_mines.has(id): return
	field.spent_mines[id] = true
	mine_spent.emit(id)
	show_mine_blast(origin)

func show_mine_blast(origin: Vector3) -> void:
	var effect := BLAST.new()
	effect.position = to_local(origin)
	effect.blast_scale = MineField.RADIUS / BarrelManSettings.DEFAULT_BLAST_RADIUS
	effect.fragment_color = Color("5b4a35")
	effect.boom = SoundEvent.new()
	add_child(effect)
	get_node("/root/Sfx").play(BLAST.BOOM, self, to_local(origin), 0.0, true)
