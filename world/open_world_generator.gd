extends "res://world/world_generator.gd"
class_name OpenWorldGenerator
## Separate preview entry. Main-world checkpoints still select the highway.
func _init() -> void:
	layout.square = true
	profile = OpenWorldProfile.new()

func _create_field() -> WorldField:
	if restore_keys.is_empty() and is_instance_valid(player):
		restore_keys = layout.window(layout.at(player.global_position, profile), profile)
	ScatterCatalog.layers()
	return OpenWorldField.new(world_seed, profile)

func _new_chunk() -> ChunkGenerator:
	return OpenWorldChunk.new()
