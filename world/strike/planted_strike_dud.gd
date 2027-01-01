class_name PlantedStrikeDud
extends OilBarrel
## The strike owns this frozen body until it is pulled or detonated.

const PULL_TIME := 3.0
const SALVAGE := preload("res://props/strike_dud.tscn")


func _ready() -> void:
	super._ready()
	remove_from_group(Groups.ITEMS)


func can_pickup(_player: Node3D) -> bool:
	return false


func can_pull(player: CharacterBody3D) -> bool:
	return _can_ignite() and player.get_player_mode() == player.PlayerMode.NORMAL \
		and not player.is_gameplay_input_blocked() and player.can_use_hands(2) and player.inventory.can_add_item(true)


func interact_hold(player: CharacterBody3D) -> void:
	if not can_pull(player): return
	var container := WorldEntities.get_container(self)
	if container == null: return
	var salvage := SALVAGE.instantiate() as Item
	salvage.persistent_id = persistent_id
	salvage.position = container.to_local(global_position)
	container.add_child(salvage)
	if player.add_prop_item(salvage, salvage.scene_file_path):
		queue_free()
		removing.emit()
	salvage.queue_free()
