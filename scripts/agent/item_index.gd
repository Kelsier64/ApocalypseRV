extends SceneTree

const ITEM_SCENES := preload("res://scripts/agent/item_scene_data.gd")
const EMPTY := "—"

func _init() -> void: run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var filter := args[0] if not args.is_empty() else ""
	var items := ITEM_SCENES.scan(root)
	var recipes := {}
	for recipe in RecipeCatalog.all():
		if not recipes.has(recipe.scene_path):
			recipes[recipe.scene_path] = PackedStringArray()
		recipes[recipe.scene_path].append("%s (%s, %s power, %s s)" % [
			recipe.recipe_id, amounts(recipe.costs), number(recipe.power_cost), number(recipe.duration)])
	var paths := items.keys()
	paths.sort_custom(func(a: String, b: String) -> bool:
		var order: int = items[a].name.naturalnocasecmp_to(items[b].name)
		return a < b if order == 0 else order < 0)
	print("| Name | Scene path | Size | Weight (kg) | Health | Requires RV | Recipe | Scrap yields | Saveable | Has icon |")
	print("| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |")
	for path: String in paths:
		var item: Dictionary = items[path]
		if not filter.is_empty() and not path.containsn(filter) and not item.name.containsn(filter):
			continue
		var cells := PackedStringArray([
			item.name, path, "Large" if item.large else "Small", number(item.weight), number(item.health),
			yes_no(item.requires_rv), "<br>".join(recipes[path]) if recipes.has(path) else EMPTY,
			amounts(item.scrap_yields), yes_no(item.saveable), yes_no(item.has_icon),
		])
		for i in cells.size():
			cells[i] = cells[i].replace("|", "\\|").replace("\n", " ").replace("\r", "")
		print("| " + " | ".join(cells) + " |")
	quit()

func amounts(values: Dictionary) -> String:
	if values.is_empty(): return EMPTY
	var keys := values.keys()
	keys.sort()
	var formatted := PackedStringArray()
	for key in keys:
		var value: Variant = values[key]
		var count := str(value)
		if value is Vector2:
			count = number(value.x) if value.x == value.y else "%s–%s" % [number(value.x), number(value.y)]
		formatted.append("%s × %s" % [count, key])
	return ", ".join(formatted)

func number(value: float) -> String:
	return String.num(value, 4)

func yes_no(value: bool) -> String:
	return "Yes" if value else "No"
