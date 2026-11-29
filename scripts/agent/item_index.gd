extends SceneTree

const ITEM_SCENES := preload("res://scripts/agent/item_scene_data.gd")
const EMPTY := "—"
const REGENERATE_COMMAND := "powershell -NoProfile -ExecutionPolicy Bypass -File scripts/agent/item-index.ps1 -Write"
const TABLE_HEADER := "| 名稱 | 場景路徑 | 尺寸 | 重量（kg） | 耐久度 | 設備 | 配方 | 回收產出 | 可存檔 | 有圖示 |"
const TABLE_DIVIDER := "| --- | --- | --- | ---: | ---: | --- | --- | --- | --- | --- |"

func _init() -> void: run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var filter := args[0] if not args.is_empty() else ""
	printraw(markdown(ITEM_SCENES.scan(root), filter))
	quit()

static func markdown(items: Dictionary, filter: String = "") -> String:
	var recipes := {}
	for recipe in RecipeCatalog.all():
		if not recipes.has(recipe.scene_path):
			recipes[recipe.scene_path] = PackedStringArray()
		recipes[recipe.scene_path].append("%s（材料 %s、耗電 %s、%s 秒）" % [
			recipe.recipe_id, amounts(recipe.costs), number(recipe.power_cost), number(recipe.duration)])
	for path in recipes:
		recipes[path].sort()
	var paths := items.keys()
	paths.sort_custom(func(a: String, b: String) -> bool:
		var order: int = items[a].name.naturalnocasecmp_to(items[b].name)
		return a < b if order == 0 else order < 0)
	var rows := {
		"設備": PackedStringArray(),
		"食物": PackedStringArray(),
		"回收物": PackedStringArray(),
		"物品": PackedStringArray(),
	}
	for path: String in paths:
		var item: Dictionary = items[path]
		if not filter.is_empty() and not path.containsn(filter) and not item.name.containsn(filter):
			continue
		var cells := PackedStringArray([
			item.name, path, "大型" if item.large else "小型", number(item.weight), number(item.health),
			yes_no(item.requires_rv), "<br>".join(recipes[path]) if recipes.has(path) else EMPTY,
			amounts(item.scrap_yields), yes_no(item.saveable), yes_no(item.has_icon),
		])
		for i in cells.size():
			cells[i] = cells[i].replace("|", "\\|").replace("\n", " ").replace("\r", "")
		rows[group_for(path)].append("| " + " | ".join(cells) + " |")
	var sections := PackedStringArray([
		"> 此檔案由程式產生，請勿手動編輯。請執行 `%s` 重新產生。" % REGENERATE_COMMAND,
		"# 物品目錄",
		"「設備」欄對應 `ItemDefinition.requires_rv_connection`：用設備的搬運姿勢，生成在 RV 上時自動固定；不代表離開 RV 就不能運作。",
	])
	for group in rows:
		if rows[group].is_empty() and not filter.is_empty():
			continue
		var table := PackedStringArray(["## " + group, "", TABLE_HEADER, TABLE_DIVIDER])
		table.append_array(rows[group])
		sections.append("\n".join(table))
	return "\n\n".join(sections) + "\n"

static func group_for(path: String) -> String:
	if path.begins_with("res://equipment/") or path == ITEM_SCENES.BATTERY_SOCKET:
		return "設備"
	if path.begins_with("res://props/food/"):
		return "食物"
	if path.begins_with("res://props/scavenge_loot/") or path == "res://props/scrap.tscn":
		return "回收物"
	return "物品"

static func amounts(values: Dictionary) -> String:
	if values.is_empty(): return EMPTY
	var keys := values.keys()
	keys.sort()
	var formatted := PackedStringArray()
	for key in keys:
		var value: Variant = values[key]
		var count := str(value)
		if value is Vector2:
			count = number(value.x) if value.x == value.y else "%s–%s" % [number(value.x), number(value.y)]
		elif value is float:
			count = number(value)
		formatted.append("%s × %s" % [count, key])
	return ", ".join(formatted)

static func number(value: float) -> String:
	return String.num(value, 4)

static func yes_no(value: bool) -> String:
	return "是" if value else "否"
