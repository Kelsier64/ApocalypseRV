extends SceneTree
## Snapshot the production controls at fixed viewport size, using actual page and focus signals.
const BASELINE := "res://tests/support/terminal_ui_fingerprints.json"
const RV := preload("res://rv/new_rv.tscn")
const PLAYER := preload("res://player/player.tscn")
const TRAINING := preload("res://equipment/training_terminal.tscn")
const SIGNALS := ["pressed", "toggled", "focus_entered", "focus_exited", "value_changed",
	"item_selected", "text_changed", "text_submitted", "window_input", "resized",
	"close_requested", "section_presented", "current_conditions_visible"]
const PROPERTIES := ["layer", "visible", "heading", "text", "placeholder_text", "tooltip_text",
	"custom_minimum_size", "size_flags_horizontal", "size_flags_vertical", "mouse_filter",
	"focus_mode", "alignment", "horizontal_alignment", "vertical_alignment", "autowrap_mode",
	"clip_text", "clip_contents", "text_overrun_behavior", "columns", "disabled", "button_pressed",
	"horizontal_scroll_mode", "vertical_scroll_mode", "follow_focus", "editable", "context_menu_enabled",
	"value", "min_value", "max_value", "step", "selected", "color"]
var fingerprints := {}
var failures: Array[String] = []

class TutorialFixture extends Node:
	var terminal_id: String

	func terminal_page() -> Dictionary:
		return {"stage": 1, "title": "Terminal test", "available": true,
			"conditions": [{"label": "Check the console", "complete": true}],
			"steps": ["Read the display"], "reference": ["Esc closes the terminal"]}

	func conditions_viewed(_id: String, _player: Node3D) -> void:
		pass

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	root.size = Vector2i(1280, 800)
	var world := Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	var vehicle := RV.instantiate()
	world.add_child(vehicle)
	var rv: Chassis = vehicle.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	var player := PLAYER.instantiate() as CharacterBody3D
	player.position = Vector3(15, 2, 0)
	world.add_child(player)
	player.set_physics_process(false)
	await physics_frame

	var tablet: Item = rv.get_node("TabletScreen")
	tablet.interact_hold(player)
	var tablet_ui: CanvasLayer = tablet.ui_instance
	_check(tablet_ui.visible, "Mounted tablet opens")
	for page in tablet_ui.PAGES:
		tablet_ui.controls["page:" + page].pressed.emit()
		_check(tablet_ui.current_page == page, "Tablet selects " + page)
		await _capture("tablet/" + page, tablet_ui)
	tablet_ui.enter_shell()
	tablet_ui.submit_command("help")
	await _capture("tablet/shell", tablet_ui)
	tablet_ui.submit_command("rvctl")
	await _check_lists(tablet_ui, rv)
	tablet_ui.close_requested.emit()
	_check(not tablet_ui.visible, "Tablet closes")

	var start_run := Node.new()
	start_run.name = "StartRun"
	world.add_child(start_run)
	var tutorial := TutorialFixture.new()
	tutorial.name = "Tutorial"
	start_run.add_child(tutorial)
	var training := TRAINING.instantiate() as TrainingTerminal
	training.freeze = true
	training.is_fixed = true
	world.add_child(training)
	tutorial.terminal_id = training.persistent_id
	training.interact_hold(player)
	var training_ui := training.ui_instance
	_check(training_ui.visible and training_ui._boot.visible, "Training opens to boot")
	await _capture("training/boot", training_ui)
	training.start_boot()
	training_ui.close_requested.emit()
	_check(training.has_completed_boot(), "Training finishes boot on close after starting")
	training.interact_hold(player)
	for page in training_ui.PAGE_IDS:
		training_ui.controls[page].pressed.emit()
		_check(training_ui.current_page == page, "Training selects " + page)
		await _capture("training/" + page, training_ui)
	training.unlock_manual("completed")
	await _capture("training/field_manual", training_ui)
	training_ui._search.text = "battery"
	training_ui._search.text_changed.emit(training_ui._search.text)
	await _capture("training/manual_search", training_ui)
	training_ui.close_requested.emit()
	_check(not training_ui.visible, "Training closes")
	world.queue_free()
	await process_frame

	if "--record-terminal-fingerprints" in OS.get_cmdline_user_args():
		# Emit a candidate baseline for review. The test never rewrites its fixture.
		print(JSON.stringify(fingerprints, "\t"))
	else:
		var expected: Variant = JSON.parse_string(FileAccess.get_file_as_string(BASELINE))
		_check(expected is Dictionary and expected.size() == fingerprints.size(), "Fingerprint covers all terminal states")
		if expected is Dictionary:
			for state in fingerprints:
				_check(expected.get(state) == fingerprints[state], "Terminal UI fingerprint differs for " + state + " (" + fingerprints[state] + ")")
	if failures.is_empty(): print("PASS: tablet and training terminal structural fingerprints")
	quit(0 if failures.is_empty() else 1)

func _check_lists(ui: CanvasLayer, rv: Chassis) -> void:
	var recipes := RecipeCatalog.all()
	var last: RecipeDefinition = recipes.back()
	var screen: Rect2 = ui._screen.get_global_rect()
	# Reopening the page keeps the selected recipe in view.
	ui.select_page("overview")
	ui.select_page("crafting")
	for frame in 3: await process_frame
	_check(_list_shows(ui, "recipe:" + ui.selected_recipe), "Crafting opens with the selected recipe in view")
	ui._focus_id("recipe:" + last.recipe_id)
	for frame in 3: await process_frame
	_check(_list_shows(ui, "recipe:" + last.recipe_id), "The recipe list scrolls to the last recipe")
	for id in ["craft:add", "craft:cancel"]:
		_check(screen.encloses(ui.controls[id].get_global_rect()), "Scrolling the recipe list keeps %s on screen" % id)
	var status: Label = ui.controls["recipe:" + last.recipe_id].get_node("Status")
	_check(status.text.begins_with("-"), "A recipe without materials lists its shortage")
	for material: String in last.costs: rv.deposit_materials({material: last.costs[material] * 3}, true)
	ui._refresh()
	_check(status.text.is_empty(), "A recipe with enough materials has no shortage")
	var station: CraftingStation = ui._station()
	_press_enter(false)
	_check(station.jobs.size() == 1, "Enter queues the selected recipe")
	_press_enter(true)
	_check(station.jobs.size() == 1, "Holding Enter queues only once")
	var row: Control = ui.controls["recipe:" + last.recipe_id]
	_click(row, false)
	_check(station.jobs.size() == 1, "One click only selects a recipe")
	_click(row, true)
	_check(station.jobs.size() == 2, "A double-click queues the recipe")
	station.cancel_jobs()

	ui.select_page("equipment")
	ui.select_device(station.persistent_id)
	ui._focus_id("select:" + station.persistent_id)
	for frame in 3: await process_frame
	_press_enter(false)
	_check(not station.enabled, "Enter turns the selected device off")
	ui.controls["device:toggle"].pressed.emit()
	_check(station.enabled, "The detail button turns the device back on")

	var slot := "left_1"
	rv.get_node("StructureSlots").panel(slot).take_damage(1.0)
	ui.select_page("overview")
	var index: int = ui.attention.find_custom(func(entry: Dictionary): return entry.get("slot", "") == slot)
	_check(index >= 0, "Overview lists the damaged body part")
	if index >= 0: ui.controls["attention:%d" % index].pressed.emit()
	_check(ui.current_page == "structure" and ui.selected_slot == slot, "A warning opens the part it names")

func _list_shows(ui: CanvasLayer, id: String) -> bool:
	var row: Control = ui.controls[id]
	var scroll: Control = row.get_parent().get_parent()
	return scroll.get_global_rect().grow(1.0).encloses(row.get_global_rect())

func _press_enter(echo: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	event.echo = echo
	root.push_input(event)

func _click(control: Control, double_click: bool) -> void:
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = control.get_global_rect().get_center()
		event.global_position = event.position
		event.pressed = pressed
		event.double_click = double_click and pressed
		root.push_input(event)

func _check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error("FAIL: " + message)

func _capture(state: String, ui: CanvasLayer) -> void:
	await process_frame
	await process_frame
	var nodes := {}
	_fingerprint_node(ui, ".", nodes)
	fingerprints[state] = JSON.stringify(nodes).sha256_text()

func _fingerprint_node(node: Node, path: String, nodes: Dictionary) -> void:
	var data := {"type": node.get_class(), "name": _stable_name(node), "properties": {}, "signals": {}}
	for property: String in PROPERTIES:
		if property in node: data.properties[property] = node.get(property)
	if node is Control:
		data.minimum_size = node.get_combined_minimum_size()
		data.focused = node.has_focus()
		for property in node.get_property_list():
			var key: String = property.name
			if key.begins_with("theme_override_") and property.usage & PROPERTY_USAGE_STORAGE:
				data.properties[key] = _resource_value(node.get(key))
		if node.theme != null: data.theme = _resource_value(node.theme)
	if node is OptionButton or node is PopupMenu:
		data.items = []
		for index in node.item_count:
			data.items.append([node.get_item_text(index), node.is_item_disabled(index)])
	for signal_name: String in SIGNALS:
		if not node.has_signal(signal_name): continue
		var connections := []
		for connection in node.get_signal_connection_list(signal_name):
			var callable: Callable = connection.callable
			var args := callable.get_bound_arguments()
			if signal_name.begins_with("focus_") and args == [node, signal_name == "focus_entered"]:
				# Focus styling may move to another script. Check wiring and the resulting overrides.
				connections.append(["style focus", connection.flags])
				continue
			var target: Object = callable.get_object()
			if target is Node:
				connections.append([_relative_target(node, target), str(callable.get_method()), args,
					callable.get_unbound_arguments_count(), connection.flags])
		if not connections.is_empty(): data.signals[signal_name] = connections
	nodes[path] = data
	for child in node.get_children():
		_fingerprint_node(child, "%s/%s:%d" % [path, _stable_name(child), child.get_index()], nodes)
	if node is OptionButton: _fingerprint_node(node.get_popup(), path + "/popup", nodes)
	if node is SpinBox: _fingerprint_node(node.get_line_edit(), path + "/line_edit", nodes)

func _stable_name(node: Node) -> String:
	# Godot's generated names include a process-wide counter. The sibling index
	# preserves order and identity while explicit names remain part of the snapshot.
	return node.get_class() if node.name.begins_with("@") else str(node.name)

func _relative_target(source: Node, target: Node) -> String:
	var path := source.get_path_to(target)
	var cursor := source
	var parts := PackedStringArray()
	for index in path.get_name_count():
		var part := path.get_name(index)
		cursor = cursor.get_node(NodePath(part))
		parts.append(part if part in [".", ".."] else "%s:%d" % [_stable_name(cursor), cursor.get_index(true)])
	return "/".join(parts)

func _resource_value(value: Variant) -> Variant:
	if not value is Resource: return value
	if not value.resource_path.is_empty(): return value.resource_path
	var data := {"type": value.get_class()}
	for property in value.get_property_list():
		var key: String = property.name
		if property.usage & PROPERTY_USAGE_STORAGE and not key.begins_with("resource_"):
			data[key] = _resource_value(value.get(key))
	return data
