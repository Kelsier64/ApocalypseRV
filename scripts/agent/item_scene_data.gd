extends RefCounted
## Shared resource scan for the item index and its consistency test.

const BATTERY_SOCKET := "res://rv/battery_socket.tscn"

static func scan(parent: Node) -> Dictionary:
	var paths: Array[String] = [BATTERY_SOCKET]
	collect_scenes("res://props", paths)
	collect_scenes("res://equipment", paths)
	var items := {}
	for path in paths:
		var scene := load(path) as PackedScene
		if scene == null:
			push_error("Cannot load scene " + path)
			continue
		var node := scene.instantiate()
		# RVStructurePanel and other non-Item roots have separate lifecycles.
		if node is Item:
			# Read the real initialized values, including engine and battery
			# subtype data, without mounting devices or advancing a world frame.
			node.presentation_only = true
			parent.add_child(node)
			var icon := InventoryItemIcons.texture_for(path)
			items[path] = {
				"name": node.item_name,
				"large": node.is_large,
				"weight": node.mass,
				"health": node.max_health,
				"requires_rv": node.definition.requires_rv_connection,
				"scrap_yields": node.scrap_yields,
				"definition": node.definition,
				"saveable": SaveSceneCatalog.resolve(path, "item") != null,
				"has_icon": icon != null and icon != InventoryItemIcons.FALLBACK,
			}
		node.free()
	return items

static func collect_scenes(directory: String, paths: Array[String]) -> void:
	if FileAccess.file_exists(directory.path_join(".gdignore")): return
	for file in DirAccess.get_files_at(directory):
		if file.get_extension() in ["tscn", "scn"]:
			paths.append(directory.path_join(file))
	for child in DirAccess.get_directories_at(directory):
		if not child.begins_with("."): collect_scenes(directory.path_join(child), paths)
