extends SceneTree

const ITEM_SCENES := preload("res://scripts/agent/item_scene_data.gd")
const ITEM_INDEX := preload("res://scripts/agent/item_index.gd")
const CATALOG_PATH := "res://docs/systems/item-catalog.md"
const ITEM_NAMES_SCRIPT: Script = preload("res://core/item_names.gd")
# The legacy seat is an importable demonstration. The gas can backups under
# art_source are excluded from import by .gdignore and never enter the scan.
const REGISTRATION_EXCEPTIONS := ["res://rv/legacy/driver_seat.tscn"]

var failures: Array[String] = []

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func run() -> void:
	var items := ITEM_SCENES.scan(root)
	var names := {}
	for path: String in items:
		var item: Dictionary = items[path]
		check(item.has_icon, "InventoryItemIcons must provide an icon for " + path)
		var item_name: String = item.name
		check(not item_name.strip_edges().is_empty(), "Item name is empty for " + path)
		check(not names.has(item_name), "%s and %s share item name '%s'" % [names.get(item_name, ""), path, item_name])
		names[item_name] = path
	_check_registrations(items, names)
	_check_checkpoint_catalog()
	_check_recipes(items, ItemNames.MATERIALS)
	_check_loot(items)
	_check_scrap_signatures(items)
	_check_loot_tables(items)
	_check_found_batteries()
	_check_catalog_markdown(items)
	if failures.is_empty():
		print("PASS: Item catalog (%d item scenes, %d recipes)" % [items.size(), RecipeCatalog.all().size()])
	else:
		for message in failures: push_error("FAIL: " + message)
	quit(0 if failures.is_empty() else 1)

func _check_found_batteries() -> void:
	for path in ["res://props/battery.tscn", "res://props/battery_large.tscn"]:
		var battery: Item = load(path).instantiate()
		root.add_child(battery)
		var capacity: float = battery.battery.capacity
		check(is_equal_approx(battery.battery.charge, capacity), "A battery outside world loot starts full: " + path)
		var full := 0
		var total := 200
		for i in total:
			var identity := "found-check:%d" % i
			battery.apply_found_state(identity)
			var share: float = battery.battery.charge / capacity
			battery.apply_found_state(identity)
			check(is_equal_approx(battery.battery.charge / capacity, share), "Found charge repeats for one identity: " + path)
			if is_equal_approx(share, 1.0): full += 1
			else: check(share >= battery.found_charge_share.x - 0.0001 and share <= battery.found_charge_share.y + 0.0001, "Found charge stays in its share range: " + path)
		check(full > 0 and full < total / 2, "Found batteries are mostly drained with a few full ones: %s (%d/%d full)" % [path, full, total])
		battery.free()
	# World loot points apply the found state through the real spawn path.
	var holder := Node3D.new()
	root.add_child(holder)
	var point := PoiLootPoint.new()
	point.spawn_chance = 1.0
	point.candidates = [load("res://props/battery.tscn")]
	holder.add_child(point)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var spawned: Item = WalkInSites._spawn_loot(point, rng, holder, "found-check:spawn")
	var reference: Item = load("res://props/battery.tscn").instantiate()
	root.add_child(reference)
	reference.apply_found_state("found-check:spawn")
	check(spawned != null and is_equal_approx(spawned.battery.charge, reference.battery.charge), "Loot point batteries use the found charge")
	reference.free()
	holder.free()

func _check_catalog_markdown(items: Dictionary) -> void:
	var generated := ITEM_INDEX.markdown(items)
	var committed := FileAccess.get_file_as_string(CATALOG_PATH).replace("\r\n", "\n").replace("\r", "\n")
	if generated == committed:
		return
	var expected_lines := generated.split("\n")
	var actual_lines := committed.split("\n")
	for i in maxi(expected_lines.size(), actual_lines.size()):
		var expected := expected_lines[i] if i < expected_lines.size() else "<end of file>"
		var actual := actual_lines[i] if i < actual_lines.size() else "<end of file>"
		if i >= expected_lines.size() or i >= actual_lines.size() or expected != actual:
			check(false, "%s differs at line %d. Regenerate with `%s`.\nExpected: %s\nFound:    %s" % [
				CATALOG_PATH, i + 1, ITEM_INDEX.REGENERATE_COMMAND, expected, actual])
			return

func _check_registrations(items: Dictionary, names: Dictionary) -> void:
	for entry in SaveSceneCatalog.PROPS:
		check(items.has("res://props/%s.tscn" % entry), "SaveSceneCatalog PROPS entry must be an Item scene: " + entry)
	for entry in SaveSceneCatalog.DEVICES:
		check(items.has("res://equipment/%s.tscn" % entry), "SaveSceneCatalog DEVICES entry must be an Item scene: " + entry)
	check(items.has(ITEM_SCENES.BATTERY_SOCKET), "Battery socket must be an Item scene")
	for path in InventoryItemIcons.ICONS:
		check(items.has(path), "InventoryItemIcons entry must be an Item scene: " + path)
	var names_by_scene_id := {}
	for path: String in items:
		names_by_scene_id[path.get_file().get_basename().to_upper()] = items[path].name
	var constants := ITEM_NAMES_SCRIPT.get_script_constant_map()
	for key in constants:
		var value: Variant = constants[key]
		if value is String and value not in ItemNames.MATERIALS:
			check(names.has(value) and names_by_scene_id.get(key, value) == value,
				"ItemNames.%s does not match its Item name: '%s'" % [key, value])

func _check_checkpoint_catalog() -> void:
	var paths: Array[String] = []
	ITEM_SCENES.collect_scenes("res://", paths)
	var listed_items: Array = SaveSceneCatalog.PROPS.map(func(id): return "res://props/%s.tscn" % id)
	listed_items.append_array(SaveSceneCatalog.DEVICES.map(func(id): return "res://equipment/%s.tscn" % id))
	listed_items.append(ITEM_SCENES.BATTERY_SOCKET)
	var missing := {"item": listed_items, "monster": SaveSceneCatalog.MONSTERS.duplicate()}
	var exceptions := REGISTRATION_EXCEPTIONS.duplicate()
	for path in paths:
		var scene := load(path) as PackedScene
		if scene == null:
			check(false, "Cannot inspect scene " + path)
			continue
		var node := scene.instantiate()
		var kind := "item" if node is Item else "monster" if (node is Monster or node is BlackApparition or node is Overprint) else ""
		node.free()
		if kind.is_empty(): continue
		if path in exceptions:
			exceptions.erase(path)
			check(SaveSceneCatalog.resolve(path, kind) == null, "Stale registration exception for " + path)
			continue
		missing[kind].erase(path)
		check(SaveSceneCatalog.resolve(path, kind) != null, "Checkpoint catalog must resolve %s %s" % [kind, path])
	check(exceptions.is_empty(), "Registration exceptions must match importable actors: " + str(exceptions))
	for kind in missing:
		check(missing[kind].is_empty(), "Catalog has duplicate or unmatched %s entries: %s" % [kind, str(missing[kind])])

func _check_recipes(items: Dictionary, materials: Array) -> void:
	var disk_paths := {}
	for file in DirAccess.get_files_at("res://equipment"):
		if file.ends_with("_recipe.tres"):
			disk_paths["res://equipment/" + file] = true
	var ids := {}
	for recipe in RecipeCatalog.all():
		var path := recipe.resource_path
		check(disk_paths.erase(path), "RecipeCatalog entry is duplicated or has no matching recipe file: " + path)
		check(not recipe.recipe_id.strip_edges().is_empty(), "Recipe ID is empty for " + path)
		check(not ids.has(recipe.recipe_id), "Duplicate recipe ID '%s' in %s" % [recipe.recipe_id, path])
		ids[recipe.recipe_id] = true
		check(items.has(recipe.scene_path), "%s must output an Item scene: %s" % [path, recipe.scene_path])
		if items.has(recipe.scene_path):
			var output_name: String = items[recipe.scene_path].name
			check(recipe.display_name == output_name, "%s names its output '%s' but the scene uses '%s'" % [path, recipe.display_name, output_name])
		for material in recipe.costs:
			check(material in materials, "%s costs an unknown material: %s" % [path, material])
		check(recipe.costs.has(ItemNames.UNKNOWN_MATERIAL) == (recipe.recipe_id == "printed_player"), "Only the Player Body uses Unknown Material: " + path)
	for path in disk_paths:
		check(false, "RecipeCatalog is missing " + path)

func _check_loot(items: Dictionary) -> void:
	for path in items:
		var definition: ItemDefinition = items[path].definition
		if definition is FoodDefinition:
			check(path in FoodCatalog.SCENES, "FoodCatalog.SCENES is missing " + path)
			check(FoodCatalog.definition_for(path) == definition, "FoodCatalog must use the scene's FoodDefinition for " + path)
	var food_seen := {}
	for path in FoodCatalog.SCENES:
		check(not food_seen.has(path), "Duplicate FoodCatalog scene: " + path)
		food_seen[path] = true
		check(items.has(path) and items[path].definition is FoodDefinition and not items[path].large, "FoodCatalog requires a small Item with a FoodDefinition: " + path)
	for path in FoodCatalog.DEFINITIONS:
		check(food_seen.has(path), "FoodCatalog definition is absent from its scene pool: " + path)
	for path in items:
		if items[path].definition is MedicalDefinition:
			check(PlayerConsumables.MEDICINE.get(path) == items[path].definition and not items[path].large,
				"Treatment must use the small scene Item's MedicalDefinition: " + path)
	for path in PlayerConsumables.MEDICINE:
		check(items.has(path) and items[path].definition is MedicalDefinition, "Treatment must reference a medical Item: " + path)
	var loot_seen := {}
	for path in ScavengeLoot.SCENES:
		check(not loot_seen.has(path), "Duplicate ScavengeLoot scene: " + path)
		loot_seen[path] = true
		check(items.has(path) and not items[path].large, "ScavengeLoot requires a small Item scene: " + path)
		if items.has(path):
			check(ScavengeLoot.item_name(path) == items[path].name, "ScavengeLoot name differs from its scene: " + path)
	check(loot_seen.has(ScavengeLoot.LEGACY), "ScavengeLoot pool must retain its fallback scene")
	if items.has(ScavengeLoot.LEGACY):
		check(ScavengeLoot.item_name("") == items[ScavengeLoot.LEGACY].name, "ScavengeLoot fallback must use its scene's name")

func _check_scrap_signatures(items: Dictionary) -> void:
	var signatures := {
		"rusted_brake_drum": [ItemNames.METAL_PARTS],
		"old_exhaust_muffler": [ItemNames.METAL_PARTS],
		"bent_steel_plate": [ItemNames.METAL_PARTS],
		"industrial_valve": [ItemNames.METAL_PARTS],
		"broken_pipe_elbow": [ItemNames.METAL_PARTS],
		"field_ladle": [ItemNames.METAL_PARTS],
		"field_pot": [ItemNames.METAL_PARTS],
		"enamel_kettle": [ItemNames.METAL_PARTS],
		"discarded_electric_iron": [ItemNames.ELECTRONIC_SCRAP, ItemNames.METAL_PARTS],
		"broken_shortwave_radio": [ItemNames.ELECTRONIC_SCRAP],
		"copper_wire_spool": [ItemNames.ELECTRONIC_SCRAP, ItemNames.METAL_PARTS],
		"dented_paint_bucket": [ItemNames.CHEMICALS, ItemNames.RUBBER_PLASTIC],
		"medical_tin": [ItemNames.CHEMICALS],
		"salvaged_motor": [ItemNames.METAL_PARTS, ItemNames.ELECTRONIC_SCRAP],
		"corroded_car_battery": [ItemNames.CHEMICALS, ItemNames.METAL_PARTS],
		"alternator": [ItemNames.METAL_PARTS, ItemNames.ELECTRONIC_SCRAP],
		"seat_cushion": [ItemNames.RUBBER_PLASTIC],
		"cracked_headlight": [ItemNames.ELECTRONIC_SCRAP, ItemNames.RUBBER_PLASTIC],
		"bald_tire": [ItemNames.RUBBER_PLASTIC],
		"extension_cord": [ItemNames.ELECTRONIC_SCRAP, ItemNames.RUBBER_PLASTIC],
		"cleaning_supplies_jug": [ItemNames.CHEMICALS],
		"propane_tank": [ItemNames.UNREFINED_FUEL],
		"plastic_water_drum": [ItemNames.RUBBER_PLASTIC],
		"field_telephone": [ItemNames.ELECTRONIC_SCRAP],
		"empty_ammo_crate": [ItemNames.METAL_PARTS],
		"gas_mask": [ItemNames.RUBBER_PLASTIC, ItemNames.CHEMICALS],
		"military_radio_pack": [ItemNames.ELECTRONIC_SCRAP],
		"circuit_board_rack": [ItemNames.ELECTRONIC_SCRAP, ItemNames.METAL_PARTS],
		"pharmacy_bottles": [ItemNames.CHEMICALS],
		"cash_register": [ItemNames.ELECTRONIC_SCRAP, ItemNames.METAL_PARTS],
		"vending_machine_core": [ItemNames.METAL_PARTS, ItemNames.ELECTRONIC_SCRAP],
	}
	for slug in signatures:
		var path := "res://props/scavenge_loot/%s.tscn" % slug
		var yields: Dictionary = items.get(path, {}).get("scrap_yields", {})
		check(yields.size() == signatures[slug].size() and yields.has_all(signatures[slug]), "Scavenge signature matches the object: " + slug)
		for material in yields:
			check(yields[material].x > 0 and yields[material].y >= yields[material].x, "Scavenge signature guarantees its materials: " + slug)
	check(items[ScavengeLoot.LEGACY].scrap_yields.keys() == [ItemNames.METAL_PARTS], "Generic scrap yields Metal Parts")
	for path in items:
		if items[path].scrap_yields.has(ItemNames.UNKNOWN_MATERIAL):
			check(path == "res://props/corpse.tscn", "Only remains yield Unknown Material: " + path)
	var remains: Dictionary = items["res://props/corpse.tscn"].scrap_yields
	check(remains.has_all([ItemNames.UNKNOWN_MATERIAL, ItemNames.UNREFINED_FUEL]) and remains.size() == 2, "Raker remains yield anomalous matter and fuel")
	check(remains[ItemNames.UNKNOWN_MATERIAL].y < CorpseProp.PLAYER_ANOMALOUS_YIELD, "Player remains return more Unknown Material than Raker remains")

func _check_loot_tables(items: Dictionary) -> void:
	var wild_materials := {}
	for file in DirAccess.get_files_at("res://world/loot_tables"):
		if not file.ends_with(".tres"): continue
		var table := load("res://world/loot_tables/" + file) as LootTable
		check(table != null and table.validation_error().is_empty(), "Valid loot table: " + file)
		if table == null: continue
		for scene in table.scenes():
			check(SaveSceneCatalog.resolve(scene.resource_path, "item") != null, "Loot table lists a registered Item: " + scene.resource_path)
			if scene.resource_path == ScavengeLoot.CIRCUIT_BOARD_RACK:
				check(file == "bunker_deep.tres" and scene in table.uncommon, "Circuit Board Rack only rolls in the deep bunker table")
			if items.has(scene.resource_path):
				for material in items[scene.resource_path].scrap_yields: wild_materials[material] = true
		var a := RandomNumberGenerator.new()
		var b := RandomNumberGenerator.new()
		a.seed = 42
		b.seed = 42
		var rolls := {}
		for i in 1024:
			var scene := table.roll(a)
			check(scene != null and scene == table.roll(b), "Loot sequence repeats for a fixed seed: " + file)
			rolls[scene] = true
		if file in ["camp.tres", "civilian_shelter.tres", "orbit_kitchen.tres"]:
			for slug in ["field_pot", "field_ladle"]:
				check(rolls.has(load("res://props/scavenge_loot/%s.tscn" % slug)), "Field cookware rolls in " + file + ": " + slug)
		check(rolls.size() == table.scenes().size(), "Fixed sample reaches every entry: " + file)
	var raker := preload("res://enemies/raker.tscn").instantiate() as Monster
	for material in raker.loot_drops: wild_materials[material] = true
	raker.free()
	for material in ItemNames.MATERIALS:
		check(wild_materials.has(material), "Material has a wild source: " + material)
