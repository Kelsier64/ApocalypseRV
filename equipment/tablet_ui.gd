extends CanvasLayer

signal close_requested
signal section_presented(section: String)
enum Mode { TUI, SHELL }
const PAGES := ["overview", "energy", "equipment", "crafting", "structure"]
const PAGE_NAMES := ["Overview", "Energy", "Equipment", "Crafting", "Structure"]
const COMPONENTS = preload("res://equipment/terminal_components.gd")
const BUTTON_HOVER := Color("26333c")
const HINTS := "Arrows Move   Tab Next   Enter Select   Esc Close"
const LEVEL_COLORS: Array[Color] = [RVTerminalTheme.DIM, RVTerminalTheme.DIM, RVTerminalTheme.WARN, RVTerminalTheme.FAULT]
const WARNING_PAGES := {"fuel": "energy", "battery": "energy", "tire": "structure"}
const LOW_HEALTH := 0.7
const OVERVIEW_CONTROLS := ["engine", "headlights", "cabin", "service"]
const HISTORY_LIMIT := 100
const OUTPUT_LIMIT := 500

var mode := Mode.TUI
var current_page := "overview"
var connected_rv: Node3D
var controls: Dictionary = {}
var slot_controls: Dictionary = {}
var device_selectors: Dictionary = {}
var attention: Array[Dictionary] = []
var selected_recipe := "gasoline"
var selected_slot := "front"
var selected_device := ""
var terminal_lines := PackedStringArray()
var command_history := PackedStringArray()
var commands := RVTerminalCommands.new()
var _pages: Dictionary = {}
var _texts: Dictionary = {}
var _row_boxes: Dictionary = {}
var _frames: Dictionary = {}
var _grids: Array[GridContainer] = []
var _nav: Dictionary = {}
var _devices: Array = []
var _device_ids := PackedStringArray()
var _station_ids := PackedStringArray()
var _station_id := ""
var _type_slot := ""
var _refresh_time := 0.0
var _refreshing := false
var _history_index := 0
var _history_draft := ""
var _message := ""
var _last_construction_message := ""
var _presentation_revision := 0
var _device_list: VBoxContainer
var _attention_list: VBoxContainer
var _clicked_row := ""
var _construction_row: HBoxContainer
@onready var _screen: Control = $Screen
@onready var _power_warning: Label = $Screen/Margin/Console/PowerWarning
@onready var _tui: VBoxContainer = $Screen/Margin/Console/TUI
@onready var _shell: VBoxContainer = $Screen/Margin/Console/Shell
@onready var shell_input: LineEdit = $Screen/Margin/Console/Shell/Prompt/Input
@onready var shell_output: RichTextLabel = $Screen/Margin/Console/Shell/Output

func _ready() -> void:
	_screen.theme = RVTerminalTheme.make()
	_power_warning.add_theme_color_override("font_color", RVTerminalTheme.AMBER)
	shell_input.text_submitted.connect(submit_command)
	shell_input.text_changed.connect(_sanitize_input)
	_build_tui()
	_screen.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	var layout := UILayout.attach(self, _screen)
	layout.resized.connect(_resize_console.unbind(1))
	_resize_console()
	select_page("overview", false)

func _label(parent: Node, id: String, text: String = "", color: Color = RVTerminalTheme.INK) -> Label:
	var label := COMPONENTS.label(parent, text, color)
	if not id.is_empty(): _texts[id] = label
	return label

func _button(parent: Node, id: String, text: String, action: Callable) -> Button:
	var button := COMPONENTS.button(parent, text, action, BUTTON_HOVER)
	button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls[id] = button
	return button

func _setting(parent: Node, text: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	parent.add_child(row)
	_label(row, "", text)
	return row

func _toggle(parent: Node, id: String, text: String, action: Callable) -> void:
	var button := CheckButton.new()
	button.custom_minimum_size = Vector2(115, 40)
	button.toggled.connect(action)
	_setting(parent, text).add_child(button)
	controls[id] = button
	COMPONENTS.wire_button_focus(button, BUTTON_HOVER)

func _number(parent: Node, id: String, text: String, maximum: float, step: float, action: Callable, suffix: String = "") -> void:
	var row := _setting(parent, text)
	var field := SpinBox.new()
	field.custom_minimum_size = Vector2(90, 40)
	field.max_value = maximum
	field.step = step
	field.suffix = suffix
	field.alignment = HORIZONTAL_ALIGNMENT_CENTER
	field.value_changed.connect(action)
	field.get_line_edit().context_menu_enabled = false
	# The < and > buttons replace the native arrows.
	var empty := PlaceholderTexture2D.new()
	empty.size = Vector2.ZERO
	for icon in ["up", "up_hover", "up_pressed", "up_disabled", "down", "down_hover", "down_pressed", "down_disabled", "updown"]:
		field.add_theme_icon_override(icon, empty)
	field.add_theme_constant_override("buttons_width", 0)
	field.add_theme_constant_override("field_and_buttons_separation", 0)
	for direction: int in [-1, 1]:
		var button := COMPONENTS.button(row, "", func(): field.value += direction * field.step, BUTTON_HOVER)
		button.text = "<" if direction < 0 else ">"
		button.focus_mode = Control.FOCUS_NONE
		if direction < 0: row.add_child(field)
	controls[id] = field

## Fixed name and value lines. _set_rows fills them.
func _rows(parent: Node, id: String) -> void:
	_row_boxes[id] = COMPONENTS.column(parent, 2)

## Each line is [name, value, optional color].
func _set_rows(id: String, lines: Array) -> void:
	var box: VBoxContainer = _row_boxes[id]
	while box.get_child_count() < lines.size():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		box.add_child(row)
		var title := COMPONENTS.label(row, "")
		title.autowrap_mode = TextServer.AUTOWRAP_OFF
		title.size_flags_horizontal = Control.SIZE_FILL
		COMPONENTS.label(row, "").horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for index in box.get_child_count():
		var row: HBoxContainer = box.get_child(index)
		row.visible = index < lines.size()
		if not row.visible: continue
		var line: Array = lines[index]
		for side in 2:
			var label: Label = row.get_child(side)
			label.text = line[side]
			_tint_label(label, line[2] if line.size() > 2 else RVTerminalTheme.INK)

func _tint_label(label: Label, color: Color) -> void:
	if label.get_theme_color("font_color") != color: label.add_theme_color_override("font_color", color)

## A panel that fills the height of its column, so only its own list scrolls.
func _filled_panel(parent: Node, id: String, heading: String, ratio: float = 1.0) -> VBoxContainer:
	var column := COMPONENTS.panel(parent, heading)
	var frame: PanelContainer = column.get_parent()
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.size_flags_stretch_ratio = ratio
	_frames[id] = frame
	return column

func _scroll(parent: Node, spacing: int = 0) -> VBoxContainer:
	var scroll := COMPONENTS.scroll_page(parent)
	# _reveal scrolls after layout. The built-in behavior uses stale positions on a page's first frame.
	scroll.follow_focus = false
	return COMPONENTS.column(scroll, spacing)

func _list_row(parent: Node, id: String, text: String, action: Callable) -> Button:
	var row := COMPONENTS.row(parent, text, action, BUTTON_HOVER)
	controls[id] = row
	row.focus_entered.connect(action)
	row.gui_input.connect(_row_input.bind(id))
	return row

func _row_input(event: InputEvent, id: String) -> void:
	if not event is InputEventMouseButton or not event.pressed or event.button_index != MOUSE_BUTTON_LEFT: return
	if event.double_click and _clicked_row == id:
		_clicked_row = ""
		_activate(id)
	else: _clicked_row = id

## Enter or a double-click runs a list line's main action. One click only selects it.
func _activate(id: String) -> void:
	if id.begins_with("recipe:"):
		select_recipe(id.trim_prefix("recipe:"))
		_craft()
	elif id.begins_with("select:"):
		select_device(id.trim_prefix("select:"))
		_toggle_device()

func _grid(parent: Node) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	parent.add_child(grid)
	_grids.append(grid)
	return grid

func _page(id: String) -> VBoxContainer:
	var body := _scroll(_tui, COMPONENTS.PAGE_SPACING)
	_pages[id] = body.get_parent()
	return body

## A page that never scrolls as a whole.
func _fixed_page(id: String) -> VBoxContainer:
	var body := COMPONENTS.column(_tui)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pages[id] = body
	return body

func _split(parent: Node) -> HBoxContainer:
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	parent.add_child(columns)
	return columns

func _build_tui() -> void:
	var header := HBoxContainer.new()
	_tui.add_child(header)
	_label(header, "", "rvctl / VEHICLE TERMINAL", RVTerminalTheme.CYAN)
	_label(header, "telemetry", "", RVTerminalTheme.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var navigation := HBoxContainer.new()
	navigation.add_theme_constant_override("separation", 8)
	_tui.add_child(navigation)
	for index in PAGES.size():
		var id: String = PAGES[index]
		var button := _button(navigation, "page:" + id, "", func(): select_page(id))
		button.text = "F%d %s" % [index + 1, PAGE_NAMES[index]]
		button.alignment = HORIZONTAL_ALIGNMENT_CENTER
		_nav[id] = button
	_build_overview(_page("overview"))
	_build_energy(_page("energy"))
	_build_equipment(_fixed_page("equipment"))
	_build_crafting(_fixed_page("crafting"))
	_build_structure(_page("structure"))
	_construction_row = HBoxContainer.new()
	_tui.add_child(_construction_row)
	_label(_construction_row, "construction")
	_button(_construction_row, "structure:cancel", "Cancel construction", _cancel_construction)
	var footer := HBoxContainer.new()
	_tui.add_child(footer)
	_label(footer, "message", "", RVTerminalTheme.AMBER)
	var hints := _label(footer, "", HINTS, RVTerminalTheme.DIM)
	hints.autowrap_mode = TextServer.AUTOWRAP_OFF
	hints.size_flags_horizontal = Control.SIZE_SHRINK_END

func _build_overview(body: Node) -> void:
	var grid := _grid(body)
	var vehicle := COMPONENTS.panel(grid, "Vehicle", 0)
	_label(vehicle, "overview:status")
	var structure := HBoxContainer.new()
	structure.add_theme_constant_override("separation", 24)
	vehicle.add_child(structure)
	var ready := _label(structure, "overview:structure")
	ready.autowrap_mode = TextServer.AUTOWRAP_OFF
	ready.size_flags_horizontal = Control.SIZE_FILL
	_label(structure, "overview:destroyed")
	var warnings := COMPONENTS.panel(grid, "Attention", 0)
	_label(warnings, "warnings", "No faults", RVTerminalTheme.DIM)
	_attention_list = COMPONENTS.column(warnings, 0)
	var actions := COMPONENTS.panel(grid, "Controls", 0)
	var engine := _button(_setting(actions, "Engine"), "engine", "", _toggle_engine)
	engine.size_flags_horizontal = Control.SIZE_SHRINK_END
	engine.custom_minimum_size.x = 115
	_label(actions, "engine:reason", "", RVTerminalTheme.DIM)
	_toggle(actions, "headlights", "Headlights", func(value: bool): _set_light("headlights", value))
	_toggle(actions, "cabin", "Cabin lights", func(value: bool): _set_light("cabin", value))
	_toggle(actions, "service", "Engine bay lamp", func(value: bool): _set_light("service", value))
	_label(actions, "lights:state", "", RVTerminalTheme.DIM)
	_rows(COMPONENTS.panel(grid, "In progress"), "work")

func _build_energy(body: Node) -> void:
	var grid := _grid(body)
	var left := COMPONENTS.column(grid)
	var right := COMPONENTS.column(grid)
	var battery := COMPONENTS.panel(left, "Battery")
	_label(battery, "energy:battery")
	_rows(battery, "energy:rates")
	var fuel := COMPONENTS.panel(left, "Fuel", 2)
	_label(fuel, "energy:fuel")
	_label(fuel, "energy:reserve", "", RVTerminalTheme.DIM)
	var settings := COMPONENTS.panel(right, "Charging", 0)
	_toggle(settings, "charging_enabled", "RV charging", func(value: bool):
		if _can_write():
			get_node("/root/Sfx").ui(&"tick")
			connected_rv.energy.charging_enabled = value
			if not value: connected_rv.energy.charging = false
			_refresh())
	_number(settings, "charging_threshold", "Start below", 100, 5, func(value: float):
		if _can_write(): connected_rv.energy.recharge_below = value / 100.0, "%")
	_number(settings, "charging_reserve", "Fuel reserve", 100, 1, func(value: float):
		if _can_write(): connected_rv.energy.fuel_reserve = value)
	_label(settings, "charging:state", "", RVTerminalTheme.DIM)
	_rows(COMPONENTS.panel(right, "Load by source"), "energy:load")

func _build_equipment(body: Node) -> void:
	var columns := _split(body)
	_device_list = _scroll(_filled_panel(columns, "devices", "Installed", 1.05))
	var detail := _filled_panel(columns, "device", "Selected equipment")
	_rows(_scroll(detail), "device:detail")
	_button(detail, "device:toggle", "Turn on", _toggle_device)

func _build_crafting(body: Node) -> void:
	var materials := GridContainer.new()
	materials.columns = ItemNames.MATERIALS.size()
	body.add_child(materials)
	for material: String in ItemNames.MATERIALS: _label(materials, "material:" + material)
	var columns := _split(body)
	var recipes := _scroll(_filled_panel(columns, "recipes", "Recipes", 1.05))
	for recipe in RecipeCatalog.all():
		var id: String = recipe.recipe_id
		_list_row(recipes, "recipe:" + id, RVTerminalPresenter.recipe_name(recipe), func(): select_recipe(id))
	_frames.recipes.trailing = "%d items" % RecipeCatalog.all().size()
	var side := COMPONENTS.column(columns, 4)
	var detail := _filled_panel(side, "recipe", "Recipe", 1.25)
	var selector := OptionButton.new()
	selector.custom_minimum_size.y = 40
	selector.clip_text = true
	detail.add_child(selector)
	controls["craft:station"] = selector
	selector.item_selected.connect(func(index: int):
		_station_id = str(selector.get_item_metadata(index))
		_refresh())
	_wire_popup(selector)
	_rows(_scroll(detail), "recipe:detail")
	var action := HBoxContainer.new()
	detail.add_child(action)
	_button(action, "craft:add", "Add to queue", _craft).size_flags_horizontal = Control.SIZE_FILL
	_label(action, "craft:reason", "", RVTerminalTheme.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var queue := _filled_panel(side, "queue", "Queue", 1.15)
	_rows(_scroll(queue), "queue")
	_button(queue, "craft:cancel", "Cancel queue / refund", _cancel_crafting)

func _build_structure(body: Node) -> void:
	var grid := _grid(body)
	var left := COMPONENTS.column(grid)
	var right := COMPONENTS.column(grid)
	var cells := GridContainer.new()
	cells.columns = 4
	cells.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	COMPONENTS.panel(left, "Body").add_child(cells)
	for title in ["", "LEFT", "ROOF", "RIGHT"]: _cell_label(cells, title)
	_slot_row(cells, "Front wall", ["", "front", ""])
	for index in 3:
		_slot_row(cells, ["Front", "Middle", "Rear"][index], ["left_%d" % index, "roof_%d" % index, "right_%d" % index])
	_slot_row(cells, "Rear doors", ["", "rear", ""])
	var tires := HBoxContainer.new()
	tires.add_theme_constant_override("separation", 16)
	COMPONENTS.panel(left, "Tires").add_child(tires)
	_rows(tires, "tires:left")
	_rows(tires, "tires:right")
	var detail := _filled_panel(right, "slot", "Selected part")
	_frames.slot.size_flags_vertical = Control.SIZE_FILL
	_rows(detail, "structure:detail")
	var selector := OptionButton.new()
	selector.custom_minimum_size.y = 40
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_setting(detail, "Change type").add_child(selector)
	controls["structure:type"] = selector
	selector.item_selected.connect(func(_index: int): _refresh())
	_wire_popup(selector)
	for operation in ["repair", "rebuild", "convert"]:
		_button(detail, "structure:" + operation, operation.capitalize(), func(): _begin_structure(operation))
		_label(detail, "structure:reason:" + operation, "", RVTerminalTheme.DIM)
	_rows(COMPONENTS.panel(right, "Work conditions"), "structure:conditions")

func _cell_label(parent: Node, text: String) -> void:
	_label(parent, "", text, RVTerminalTheme.DIM).horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

func _slot_row(parent: Node, title: String, ids: Array) -> void:
	_cell_label(parent, title)
	for id: String in ids:
		if id.is_empty(): _cell_label(parent, "")
		else: _slot_button(parent, id)

func _slot_button(parent: Node, id: String) -> void:
	var button := _button(parent, "slot:" + id, "", func(): select_slot(id))
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.custom_minimum_size.y = 36
	button.set_meta(&"compact", true)
	button.focus_entered.connect(func(): select_slot(id, false))
	slot_controls[id] = button

func _wire_popup(selector: OptionButton) -> void:
	COMPONENTS.wire_button_focus(selector, BUTTON_HOVER)
	# PopupMenu is a separate Window/Viewport, so it forwards the global chords.
	selector.get_popup().window_input.connect(_input)

func _resize_console() -> void:
	for grid in _grids: grid.columns = 1 if _screen.size.x < 1050 else 2

func on_open() -> void:
	get_node("/root/Sfx").ui(&"open")
	connected_rv = get_parent().get_connected_rv()
	_refresh_power_warning()
	_message = ""
	_type_slot = ""
	enter_tui()
	select_page("overview")

func is_management_active() -> bool:
	return visible and mode == Mode.TUI

func enter_shell() -> void:
	_presentation_revision += 1
	dismiss_popups()
	if mode == Mode.TUI and is_instance_valid(connected_rv):
		var construction := _construction()
		if construction: construction.cancel_for(get_parent())
	mode = Mode.SHELL
	_tui.hide()
	_shell.show()
	_history_index = command_history.size()
	_history_draft = ""
	shell_input.grab_focus()

func enter_tui() -> void:
	mode = Mode.TUI
	_shell.hide()
	_tui.show()
	_refresh()
	select_page(current_page)

func select_page(id: String, focus: bool = true) -> void:
	if not _pages.has(id): return
	if visible and current_page != id and _owns_session(): get_node("/root/Sfx").ui(&"page")
	_presentation_revision += 1
	dismiss_popups()
	if current_page != id: _message = ""
	current_page = id
	for page in _pages:
		_pages[page].visible = page == id
		if page == id: COMPONENTS.tint(_nav[page], RVTerminalTheme.BACKGROUND, RVTerminalTheme.CYAN)
		else: COMPONENTS.tint(_nav[page], RVTerminalTheme.INK)
	_refresh()
	if focus and mode == Mode.TUI:
		var target: String = {"overview": "engine", "energy": "charging_enabled",
			"equipment": "select:" + selected_device, "crafting": "recipe:" + selected_recipe, "structure": "slot:" + selected_slot}[id]
		if not _focus_id(target): _focus_first(_focus_order())
	if id in ["overview", "energy", "equipment"] and _owns_session():
		_report_section.call_deferred(id, _presentation_revision, get_parent().current_user)

func _report_section(id: String, revision: int, user: Node3D) -> void:
	# Page selection must survive a layout/render frame with the same owner.
	await get_tree().process_frame
	if revision != _presentation_revision or current_page != id or not is_management_active(): return
	if not is_instance_valid(user) or get_parent().current_user != user or not _owns_session(): return
	var page: Control = _pages[id]
	if not page.is_visible_in_tree() or page.size.x <= 0.0 or page.size.y <= 0.0: return
	section_presented.emit(id)

func select_slot(id: String, focus: bool = true) -> void:
	if not slot_controls.has(id): return
	if visible and selected_slot != id and _owns_session(): get_node("/root/Sfx").ui(&"tick")
	selected_slot = id
	_refresh()
	if focus: slot_controls[id].grab_focus()

func select_device(id: String) -> void:
	if not device_selectors.has(id): return
	if visible and selected_device != id and _owns_session(): get_node("/root/Sfx").ui(&"tick")
	selected_device = id
	_refresh()

func select_recipe(id: String) -> void:
	if not controls.has("recipe:" + id): return
	if visible and selected_recipe != id and _owns_session(): get_node("/root/Sfx").ui(&"tick")
	selected_recipe = id
	_refresh()

func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed: return
	if mode == Mode.SHELL and event.unicode >= 32: get_node("/root/Sfx").ui(&"tick")
	if event.keycode == KEY_ESCAPE:
		_handle_event()
		_close()
		return
	if event.ctrl_pressed and event.keycode in [KEY_C, KEY_D]:
		_handle_event()
		if mode == Mode.TUI:
			enter_shell()
		elif event.keycode == KEY_C:
			shell_input.clear()
		return
	if mode == Mode.SHELL:
		if event.keycode in [KEY_UP, KEY_DOWN]:
			_history(-1 if event.keycode == KEY_UP else 1)
			_handle_event()
		elif event.keycode == KEY_TAB:
			_complete()
			_handle_event()
		return
	if event.keycode >= KEY_F1 and event.keycode <= KEY_F5:
		_handle_event()
		select_page(PAGES[event.keycode - KEY_F1])
		return
	# OptionButton menus own their arrows, Tab and activation keys. Their
	# separate viewport forwards only the global shortcuts handled above.
	if _popup_open(): return
	if event.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		var id := _focused_id()
		if id.begins_with("recipe:") or id.begins_with("select:"):
			if not event.echo: _activate(id)
			_handle_event()
	elif event.keycode == KEY_TAB:
		_move_focus_order(-1 if event.shift_pressed else 1)
		_handle_event()
	elif event.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN]:
		_move_focus(event.keycode)
		_handle_event()

func _unhandled_input(_event: InputEvent) -> void:
	if visible: _handle_event()

func _handle_event() -> void:
	get_viewport().set_input_as_handled()
	for id in ["craft:station", "structure:type"]:
		var popup: PopupMenu = controls[id].get_popup()
		if popup.visible: popup.get_viewport().set_input_as_handled()

func _close() -> void:
	dismiss_popups()
	close_requested.emit()

func dismiss_popups() -> void:
	for id in ["craft:station", "structure:type"]: controls[id].get_popup().hide()

func _popup_open() -> bool:
	return controls["craft:station"].get_popup().visible or controls["structure:type"].get_popup().visible

func _focus_control(id: String) -> Control:
	var control: Control = controls.get(id)
	if not is_instance_valid(control) or not control.is_visible_in_tree(): return null
	if control is BaseButton and (control.disabled or control.focus_mode == Control.FOCUS_NONE): return null
	return control.get_line_edit() if control is SpinBox else control

func _focused_id() -> String:
	var focused := get_viewport().gui_get_focus_owner()
	for id in controls:
		var control: Control = controls[id]
		if focused == control or (control is SpinBox and focused == control.get_line_edit()): return id
	return ""

func _focus_id(id: String) -> bool:
	var control := _focus_control(id)
	if not control: return false
	control.grab_focus()
	_reveal(control)
	return true

func _reveal(control: Control) -> void:
	# A page or detail that changed this frame has no final layout yet.
	await get_tree().process_frame
	if not is_instance_valid(control) or not control.is_visible_in_tree(): return
	var parent := control.get_parent()
	while parent != null and not parent is ScrollContainer: parent = parent.get_parent()
	if parent != null: (parent as ScrollContainer).ensure_control_visible(control)

func _focus_first(ids: Array) -> bool:
	for id in ids:
		if _focus_id(id): return true
	return false

func _recipe_ids() -> Array:
	var ids: Array = []
	for recipe in RecipeCatalog.all(): ids.append("recipe:" + recipe.recipe_id)
	return ids

func _device_rows() -> Array:
	var ids: Array = []
	for id in _device_ids: ids.append("select:" + id)
	return ids

func _attention_rows() -> Array:
	var ids: Array = []
	for index in _attention_list.get_child_count(): ids.append("attention:%d" % index)
	return ids

func _structure_actions() -> Array:
	return ["structure:type", "structure:repair", "structure:rebuild", "structure:convert", "structure:cancel"]

func _focus_order() -> Array:
	# Tab uses reading order, independent of panel sizes, wrapped text, or
	# disabled/hidden actions. Arrows additionally preserve logical columns.
	var ids: Array = []
	match current_page:
		"overview": ids = OVERVIEW_CONTROLS + _attention_rows()
		"energy": ids = ["charging_enabled", "charging_threshold", "charging_reserve"]
		"equipment": ids = _device_rows() + ["device:toggle"]
		"crafting": ids = _recipe_ids() + ["craft:station", "craft:add", "craft:cancel"]
		"structure":
			for id in slot_controls: ids.append("slot:" + id)
			ids.append_array(_structure_actions())
	if current_page != "structure": ids.append("structure:cancel")
	return ids

func _move_in_list(ids: Array, id: String, direction: int, wrap: bool = false) -> void:
	var available: Array = []
	for candidate in ids:
		if _focus_control(candidate): available.append(candidate)
	if available.is_empty(): return
	var index: int = available.find(id)
	if index < 0:
		_focus_id(available[0 if direction > 0 else -1])
		return
	var next := index + direction
	if wrap: next = posmod(next, available.size())
	if next >= 0 and next < available.size(): _focus_id(available[next])

func _move_focus_order(direction: int) -> void:
	var id := _focused_id()
	if id.begins_with("page:"):
		# Tab from the page bar always enters the visible page's controls.
		_focus_first(_focus_order() if direction > 0 else _reversed(_focus_order()))
	else: _move_in_list(_focus_order(), id, direction, true)

func _reversed(ids: Array) -> Array:
	var result := ids.duplicate()
	result.reverse()
	return result

func _move_focus(key: Key) -> void:
	var id := _focused_id()
	var vertical := key in [KEY_UP, KEY_DOWN]
	var direction := -1 if key in [KEY_UP, KEY_LEFT] else 1
	if id.begins_with("page:"):
		if vertical: _focus_first(_focus_order())
		else:
			var pages: Array = []
			for page in PAGES: pages.append("page:" + page)
			_move_in_list(pages, id, direction, true)
		return
	if id.is_empty():
		_focus_first(_focus_order())
		return
	if id == "structure:cancel" and current_page != "structure":
		if vertical: _focus_first(_reversed(_focus_order().slice(0, -1)))
		return
	match current_page:
		"overview":
			var in_controls := id in OVERVIEW_CONTROLS
			if vertical: _move_in_list(OVERVIEW_CONTROLS + ["structure:cancel"] if in_controls else _attention_rows(), id, direction)
			elif in_controls and direction > 0: _focus_first(_attention_rows())
			elif not in_controls and direction < 0: _focus_first(OVERVIEW_CONTROLS)
		"energy":
			if vertical: _move_in_list(_focus_order(), id, direction)
			elif controls.get(id) is SpinBox:
				var field: SpinBox = controls[id]
				field.apply()
				field.value += direction * field.step
		"equipment":
			if id.begins_with("select:"):
				if vertical: _move_in_list(_device_rows(), id, direction)
				elif direction > 0: _focus_first(["device:toggle", "structure:cancel"])
			elif vertical: _move_in_list(["device:toggle", "structure:cancel"], id, direction)
			elif direction < 0: _focus_id("select:" + selected_device)
		"crafting":
			var actions: Array = ["craft:station", "craft:add", "craft:cancel", "structure:cancel"]
			if id.begins_with("recipe:"):
				if vertical: _move_in_list(_recipe_ids(), id, direction)
				elif direction > 0: _focus_first(["craft:add", "craft:station", "craft:cancel", "structure:cancel"])
			elif vertical: _move_in_list(actions, id, direction)
			elif direction < 0: _focus_id("recipe:" + selected_recipe)
		"structure":
			if id.begins_with("slot:"): _move_structure_slot(id.trim_prefix("slot:"), key)
			elif vertical: _move_in_list(_structure_actions(), id, direction)
			elif direction < 0: _focus_id("slot:" + selected_slot)

func _move_structure_slot(id: String, key: Key) -> void:
	if id in ["front", "rear"]:
		if key == KEY_RIGHT: _focus_first(_structure_actions())
		elif key == KEY_DOWN and id == "front": _focus_id("slot:roof_0")
		elif key == KEY_UP and id == "rear": _focus_id("slot:roof_2")
		return
	var side := id.get_slice("_", 0)
	var row := int(id.get_slice("_", 1))
	var sides := ["left", "roof", "right"]
	var column: int = sides.find(side)
	match key:
		KEY_UP: _focus_id("slot:front" if row == 0 else "slot:%s_%d" % [side, row - 1])
		KEY_DOWN: _focus_id("slot:rear" if row == 2 else "slot:%s_%d" % [side, row + 1])
		KEY_LEFT:
			if column > 0: _focus_id("slot:%s_%d" % [sides[column - 1], row])
		KEY_RIGHT:
			if column < 2: _focus_id("slot:%s_%d" % [sides[column + 1], row])
			else: _focus_first(_structure_actions())

func _sanitize_input(text: String) -> void:
	var clean := text.replace("\r", " ").replace("\n", " ")
	if clean != text:
		shell_input.text = clean
		shell_input.caret_column = clean.length()

func _command_context() -> Dictionary:
	return {"rv": connected_rv, "terminal": get_parent(), "player": get_parent().current_user, "status_lines": _status_lines}

func submit_command(line: String) -> void:
	if not visible or mode != Mode.SHELL or not _owns_session(): return
	var clean := line.strip_edges()
	shell_input.clear()
	if clean.is_empty(): return
	command_history.append(clean)
	while command_history.size() > HISTORY_LIMIT: command_history.remove_at(0)
	_history_index = command_history.size()
	_history_draft = ""
	_append_output(PackedStringArray(["operator@rv:~$ " + clean]))
	var result := commands.execute(clean, _command_context())
	get_node("/root/Sfx").ui(&"accept" if result.ok else &"reject")
	_append_output(result.lines)
	match result.action:
		"open_tui": enter_tui()
		"close_tablet": _close()
		"clear":
			terminal_lines.clear()
			shell_output.text = ""

func _append_output(lines: PackedStringArray) -> void:
	terminal_lines.append_array(lines)
	while terminal_lines.size() > OUTPUT_LIMIT: terminal_lines.remove_at(0)
	shell_output.text = "\n".join(terminal_lines)

func _history(direction: int) -> void:
	if _history_index == command_history.size(): _history_draft = shell_input.text
	_history_index = clampi(_history_index + direction, 0, command_history.size())
	shell_input.text = command_history[_history_index] if _history_index < command_history.size() else _history_draft
	shell_input.caret_column = shell_input.text.length()

func _complete() -> void:
	var candidates := commands.completion_candidates(shell_input.text, _command_context())
	if candidates.size() == 1:
		shell_input.text = candidates[0]
		shell_input.caret_column = shell_input.text.length()
	elif not candidates.is_empty(): _append_output(PackedStringArray(["  ".join(candidates)]))

func _process(delta: float) -> void:
	if not visible: return
	_refresh_time -= delta
	if _refresh_time <= 0:
		_refresh_time = 0.2
		_refresh_power_warning()
		if mode == Mode.TUI: _refresh()

func _refresh_power_warning() -> void:
	_power_warning.visible = is_instance_valid(connected_rv) and not connected_rv.has_usable_power()

func _text(id: String, value: String) -> void:
	_texts[id].text = value

func _bar(value: float, maximum: float, width: int = 16) -> String:
	var filled := clampi(int(round(value / maxf(maximum, 0.001) * width)), 0, width)
	return "[" + "#".repeat(filled) + "-".repeat(width - filled) + "]"

func _pressed(id: String, value: bool) -> void:
	var button: CheckButton = controls[id]
	button.set_pressed_no_signal(value)
	button.text = "[ ON  ]" if value else "[ OFF ]"

func _number_value(id: String, value: float, maximum: float) -> void:
	var field: SpinBox = controls[id]
	if field.get_line_edit().has_focus(): return
	field.set_block_signals(true)
	field.max_value = maxf(maximum, value)
	field.set_value_no_signal(value)
	field.set_block_signals(false)

func _unlimited(enabled: bool) -> String:
	return " UNLIMITED" if enabled else ""

func _refresh() -> void:
	if not is_instance_valid(connected_rv) or _refreshing: return
	var focused_id := _focused_id()
	_refreshing = true
	var rv := connected_rv
	_text("telemetry", "FUEL %.0f   BATTERY %.0f   STORAGE %d/%d" % [rv.current_fuel, rv.current_power, rv.storage.used(), rv.storage.capacity])
	_refresh_structure()
	_refresh_devices()
	_refresh_crafting()
	_refresh_energy()
	_refresh_overview()
	_text("message", _message)
	_refreshing = false
	# A completed job or equipment removal can hide/disable the focused
	# action. Keep focus in this page instead of falling back to geometry.
	if not focused_id.is_empty() and not focused_id.begins_with("page:") and not _focus_control(focused_id):
		var order := _focus_order()
		var index := order.find(focused_id)
		if index >= 0: _focus_first(order.slice(index + 1) + _reversed(order.slice(0, index)))
		elif focused_id.begins_with("attention:"): _focus_first(order)

func _refresh_overview() -> void:
	var rv := connected_rv
	var energy: VehicleEnergy = rv.energy
	var engine: EngineState = rv.get_engine()
	var engine_name := "No engine installed"
	var engine_health := "--"
	if engine:
		engine_name = engine.definition().display_name
		engine_health = "%s %5.0f / %.0f" % [_bar(engine.health, engine.definition().max_health, 10), engine.health, engine.definition().max_health]
	_text("overview:status", "ENGINE   %s   %s\nHEALTH   %s\nFUEL     %s %5.1f / %.1f%s\nBATTERY  %s %5.1f / %.1f%s\nSTORAGE  %s %5d / %d%s" % [
		"RUNNING" if energy.engine_running else "STOPPED", engine_name, engine_health,
		_bar(rv.current_fuel, rv.max_fuel, 10), rv.current_fuel, rv.max_fuel, _unlimited(rv.unlimited_fuel),
		_bar(rv.current_power, rv.max_power, 10), rv.current_power, rv.max_power, _unlimited(rv.unlimited_power),
		_bar(rv.storage.used(), rv.storage.capacity, 10), rv.storage.used(), rv.storage.capacity, _unlimited(rv.unlimited_materials)])
	controls.engine.text = "[ Stop ]" if energy.engine_running else "[ Start ]"
	var engine_reason: String = "" if energy.engine_running else rv.engine_start_reason()
	controls.engine.disabled = not engine_reason.is_empty()
	_optional_text("engine:reason", engine_reason)
	_pressed("headlights", rv.headlights_requested)
	for kind in ["cabin", "service"]: _pressed(kind, rv.interior_requested[kind])
	var waiting := PackedStringArray()
	if rv.headlights_requested and not rv.lamps_powered: waiting.append("Headlights: Waiting for power")
	for kind: String in ["cabin", "service"]:
		if rv.interior_requested[kind] and not rv.interior_powered[kind]:
			waiting.append("%s: %s" % ["Cabin lights" if kind == "cabin" else "Engine bay lamp", _light_state(kind)])
	_optional_text("lights:state", "\n".join(waiting))
	_refresh_attention()
	_refresh_work()

## Problems first by severity. A row with a page opens the place that handles it.
func _attention_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for row in RVTerminalPresenter.warnings(connected_rv):
		if row.level <= 0 or row.id == "headlight": continue
		var message: String = row.message
		var separator := " | " if " | " in message else ": "
		entries.append({"level": row.level, "text": message.get_slice(separator, 0),
			"detail": message.substr(message.find(separator) + separator.length()) if separator in message else "",
			"page": WARNING_PAGES.get(row.id, "")})
	if connected_rv.storage.used() > connected_rv.storage.capacity:
		entries.append({"level": 2, "text": "Storage full", "detail": "Spend materials before recycling", "page": "crafting"})
	var slots := connected_rv.get_node_or_null("StructureSlots")
	if slots:
		var damaged: Array[String] = []
		for id: String in slot_controls:
			var part: Node = slots.panel(id)
			if part.is_destroyed:
				entries.append({"level": 3, "text": RVTerminalPresenter.slot_name(id) + " destroyed", "page": "structure", "slot": id})
			elif part.current_health < part.max_health: damaged.append(id)
		if not damaged.is_empty():
			entries.append({"level": 2, "text": "%d damaged body part%s" % [damaged.size(), "" if damaged.size() == 1 else "s"], "page": "structure", "slot": damaged[0]})
	for device in _devices:
		var fault := _device_fault(device)
		if not fault.is_empty():
			entries.append({"level": 2, "text": "%s %s" % [_device_title(device), fault.to_lower()], "page": "equipment", "device": device.persistent_id})
	var sorted: Array[Dictionary] = []
	for level in [3, 2, 1]:
		for entry in entries:
			if entry.level == level: sorted.append(entry)
	return sorted

func _refresh_attention() -> void:
	attention = _attention_entries()
	_texts["warnings"].visible = attention.is_empty()
	while _attention_list.get_child_count() < attention.size():
		var index := _attention_list.get_child_count()
		var entry_box := COMPONENTS.column(_attention_list, 0)
		var button := COMPONENTS.row(entry_box, "", _open_attention.bind(index), BUTTON_HOVER)
		controls["attention:%d" % index] = button
		var margin := MarginContainer.new()
		margin.add_theme_constant_override("margin_left", 24)
		entry_box.add_child(margin)
		COMPONENTS.label(margin, "", RVTerminalTheme.DIM)
	for index in _attention_list.get_child_count():
		var entry_box: VBoxContainer = _attention_list.get_child(index)
		entry_box.visible = index < attention.size()
		if not entry_box.visible: continue
		var entry := attention[index]
		var button: Button = entry_box.get_child(0)
		var page: String = entry.page
		button.text = entry.text
		button.focus_mode = Control.FOCUS_NONE if page.is_empty() else Control.FOCUS_ALL
		COMPONENTS.update_row(button, "" if page.is_empty() else "F%d" % (PAGES.find(page) + 1), LEVEL_COLORS[entry.level], RVTerminalTheme.DIM)
		var detail: Label = entry_box.get_child(1).get_child(0)
		detail.text = entry.get("detail", "")
		detail.get_parent().visible = not detail.text.is_empty()

func _open_attention(index: int) -> void:
	if index >= attention.size(): return
	var entry := attention[index]
	if str(entry.page).is_empty(): return
	if entry.has("slot"): selected_slot = entry.slot
	if entry.has("device"): selected_device = entry.device
	select_page(entry.page)

func _refresh_work() -> void:
	var lines := []
	var station_found := false
	for device in _devices:
		if device is CraftingStation:
			station_found = true
			lines.append_array(_queue_rows(device, "Crafting: ", "Next: ") if not device.jobs.is_empty() else [["Crafting", "Idle", RVTerminalTheme.DIM]])
		elif "props_being_crushed" in device:
			var count: int = device.props_being_crushed.size()
			if count == 0: lines.append(["Recycling", "Idle", RVTerminalTheme.DIM])
			else: lines.append(["Recycling %d / %d" % [count, device.queue_capacity], _bar(device.crush_time - device.props_being_crushed[0].timer, device.crush_time, 10)])
	if not station_found: lines.push_front(["Crafting", "No workstation", RVTerminalTheme.DIM])
	var construction := _construction()
	if construction and construction.is_building():
		lines.append([construction.job.label, "%s %.1fs" % [_bar(construction.progress(), 1, 10), construction.job.remaining]])
	else: lines.append(["Construction", "Idle", RVTerminalTheme.DIM])
	_set_rows("work", lines)

func _queue_rows(station: CraftingStation, first: String = "", rest: String = "") -> Array:
	var lines := []
	for index in station.jobs.size():
		var job: Dictionary = station.jobs[index]
		var recipe := RecipeCatalog.find(job.recipe)
		var title := RVTerminalPresenter.recipe_name(recipe)
		if index > 0: lines.append([rest + title, "%.1fs" % job.remaining, RVTerminalTheme.DIM])
		elif not station.work_blockage.is_empty(): lines.append([first + title, station.work_blockage, RVTerminalTheme.WARN])
		else: lines.append([first + title, "%s %.1fs" % [_bar(recipe.duration - job.remaining, recipe.duration, 10), job.remaining]])
	return lines

func _refresh_energy() -> void:
	var rv := connected_rv
	var energy: VehicleEnergy = rv.energy
	_text("energy:battery", "%s %.1f / %.1f%s" % [_bar(rv.current_power, rv.max_power, 20), rv.current_power, rv.max_power, _unlimited(rv.unlimited_power)])
	var net := energy.generated_rate - energy.load_rate
	var remaining := ["Time remaining", "--", RVTerminalTheme.DIM]
	if not rv.unlimited_power and rv.current_power > 0.0:
		if net > 0.005 and rv.current_power < rv.max_power: remaining = ["Full in", _duration((rv.max_power - rv.current_power) / net)]
		elif net < -0.005: remaining = ["Empty in", _duration(rv.current_power / -net), RVTerminalTheme.WARN if rv.current_power / -net < 60.0 else RVTerminalTheme.INK]
	_set_rows("energy:rates", [["Generation", "%+.2f /s" % energy.generated_rate], ["Load", "%.2f /s" % -energy.load_rate],
		["Net", "%+.2f /s" % net, RVTerminalTheme.CYAN], remaining])
	var fuel_bar := _bar(rv.current_fuel, rv.max_fuel, 20)
	fuel_bar[1 + clampi(int(energy.fuel_reserve / maxf(rv.max_fuel, 0.001) * 20), 0, 19)] = "|"
	_text("energy:fuel", "%s %.1f / %.1f%s" % [fuel_bar, rv.current_fuel, rv.max_fuel, _unlimited(rv.unlimited_fuel)])
	_text("energy:reserve", "|  %.0f reserved for driving" % energy.fuel_reserve)
	_pressed("charging_enabled", energy.charging_enabled)
	_number_value("charging_threshold", energy.recharge_below * 100.0, 100)
	_number_value("charging_reserve", energy.fuel_reserve, rv.max_fuel)
	_text("charging:state", energy.charging_status())
	var strips := 0
	for device in _devices:
		if device is CabinLightStrip and device.can_operate(): strips += 1
	var lines := []
	for source: Array in [["standby", "Standby"], ["exterior", "Exterior lights"], ["cabin", "Cabin light strips x%d" % strips], ["service", "Engine bay lamp"]]:
		var rate: float = energy.load_sources.get(source[0], 0.0)
		lines.append([source[1], "%.2f /s" % rate] if rate > 0.0 else [source[1], "off", RVTerminalTheme.DIM])
	for device in _devices:
		if energy.load_sources.has(device.persistent_id):
			lines.append([_device_title(device), "%.2f /s" % energy.load_sources[device.persistent_id]])
	_set_rows("energy:load", lines)

func _duration(seconds: float) -> String:
	var total := int(seconds)
	if total >= 360000: return "over 99 h"
	if total >= 3600: return "%d:%02d:%02d" % [total / 3600, total / 60 % 60, total % 60]
	return "%d:%02d" % [total / 60, total % 60]

func _optional_text(id: String, value: String) -> void:
	_text(id, value)
	_texts[id].visible = not value.is_empty()

func _light_state(kind: String) -> String:
	return "Powered" if connected_rv.interior_powered[kind] else ("Waiting for power / equipment" if connected_rv.interior_requested[kind] else "Off")

func _toggleable(device: Item) -> bool:
	return device.has_method("step_work") or device is CabinLightStrip

func _device_fault(device: Item) -> String:
	if device.is_destroyed or device.current_health <= 0.0: return "DAMAGED"
	return "DISCONNECTED" if device.enabled and not device.can_operate() else ""

func _device_by_id(id: String) -> Item:
	for device in _devices:
		if is_instance_valid(device) and device.persistent_id == id: return device
	return null

func _toggle_device() -> void:
	var device := _device_by_id(selected_device)
	if not _can_write() or device == null or not _toggleable(device): return
	get_node("/root/Sfx").ui(&"tick")
	device.set_enabled(not device.enabled)
	_refresh()

func _refresh_devices() -> void:
	_devices = connected_rv.get_equipment().duplicate()
	_devices.sort_custom(func(a: Node, b: Node): return RVTerminalPresenter.display_name(a) < RVTerminalPresenter.display_name(b))
	var ids := PackedStringArray()
	for device in _devices: ids.append(device.persistent_id)
	if ids != _device_ids:
		var focus_id := _focused_id()
		var old_index := _device_ids.find(focus_id.get_slice(":", 1))
		for child in _device_list.get_children():
			child.hide()
			child.queue_free()
		for id in _device_ids: controls.erase("select:" + id)
		device_selectors.clear()
		_device_ids = ids
		for device in _devices:
			var id: String = device.persistent_id
			device_selectors[id] = _list_row(_device_list, "select:" + id, _device_title(device), func(): select_device(id))
		if not ids.has(selected_device): selected_device = ids[0] if not ids.is_empty() else ""
		_frames.devices.trailing = "%d items" % ids.size()
		if focus_id.begins_with("select:") and not _focus_id(focus_id) and not ids.is_empty():
			_focus_id("select:" + ids[clampi(old_index, 0, ids.size() - 1)])
	for device: Item in _devices:
		var id: String = device.persistent_id
		var fault := _device_fault(device)
		var parts := PackedStringArray()
		var color := RVTerminalTheme.INK
		if not fault.is_empty():
			parts.append(fault)
			color = RVTerminalTheme.FAULT
		elif device.current_health < device.max_health * LOW_HEALTH:
			parts.append("HP %.0f%%" % (device.current_health / device.max_health * 100.0))
			color = RVTerminalTheme.WARN
		if _toggleable(device): parts.append("[ ON  ]" if device.enabled else "[ OFF ]")
		COMPONENTS.update_row(device_selectors[id], "  ".join(parts), RVTerminalTheme.INK, color, BUTTON_HOVER if id == selected_device else Color.TRANSPARENT)
	var selected := _device_by_id(selected_device)
	var toggle: Button = controls["device:toggle"]
	toggle.visible = selected != null and _toggleable(selected)
	if selected == null:
		_frames.device.heading = "Selected equipment"
		_set_rows("device:detail", [["No installed equipment", ""]])
		_refresh_tires()
		return
	toggle.text = "[ Turn off ]" if selected.enabled else "[ Turn on ]"
	_frames.device.heading = _device_title(selected)
	var fault := _device_fault(selected)
	var state: String = fault.capitalize() if not fault.is_empty() else ("Ready" if selected.enabled else "Disabled")
	if selected is DispatchSpeaker: state = selected.get_status()
	var lines := [["Status", state, RVTerminalTheme.INK if fault.is_empty() else RVTerminalTheme.FAULT],
		["Durability", "%s %.0f / %.0f" % [_bar(selected.current_health, selected.max_health, 14), selected.current_health, selected.max_health]],
		["Mounted to", _mount_location(selected)]]
	if selected is CabinLightStrip: lines.append(["Lighting", "Powered" if selected.enabled and selected.can_operate() and connected_rv.interior_powered.cabin else "Off"])
	elif selected is BatterySocket: lines.append(["Battery", "%.1f / %.1f%s" % [connected_rv.current_power, connected_rv.max_power, _unlimited(connected_rv.unlimited_power)]])
	elif selected is CraftingStation: lines.append(["Craft queue", "%d / %d" % [selected.jobs.size(), selected.queue_capacity]])
	elif "props_being_crushed" in selected: lines.append(["Recycling queue", "%d / %d" % [selected.props_being_crushed.size(), selected.queue_capacity]])
	_set_rows("device:detail", lines)
	_refresh_tires()

func _refresh_tires() -> void:
	var sides := [[], []]
	for index in TireDynamics.NAMES.size():
		var health: float = connected_rv.wheel_health[index]
		var value := "%s %3.0f" % [_bar(health, 100, 5), health]
		var color := RVTerminalTheme.INK
		if connected_rv.installed_wheels[index] == null: value = "MISSING"
		elif health <= 0.0: value = "FLAT"
		if value in ["MISSING", "FLAT"]: color = RVTerminalTheme.FAULT
		elif health < 30.0: color = RVTerminalTheme.WARN
		var title: String = TireDynamics.NAMES[index]
		sides[0 if title.ends_with("left") else 1].append([title, value, color])
	_set_rows("tires:left", sides[0])
	_set_rows("tires:right", sides[1])

func _mount_location(device: Item) -> String:
	var support: Node = device.mount_support
	if support is RVStructurePanel: return RVTerminalPresenter.slot_name(support.mount_slot)
	if support == connected_rv: return "Chassis"
	return RVTerminalPresenter.display_name(support)

func _device_title(device: Item) -> String:
	var title := RVTerminalPresenter.display_name(device)
	if device is CabinLightStrip and device.mount_support is RVStructurePanel:
		var slot: String = device.mount_support.mount_slot
		if slot.begins_with("roof_"): title += " / " + ["front", "middle", "rear"][int(slot.right(1))]
	return title

func _station() -> CraftingStation:
	return _device_by_id(_station_id) as CraftingStation

func _shortages(recipe: RecipeDefinition) -> PackedStringArray:
	var missing := PackedStringArray()
	if connected_rv.unlimited_materials: return missing
	for material: String in recipe.costs:
		var short: int = recipe.costs[material] - connected_rv.get_item_count(material)
		if short > 0: missing.append("-%d %s" % [short, material])
	return missing

func _refresh_crafting() -> void:
	var ids := PackedStringArray()
	for device in _devices:
		if device is CraftingStation: ids.append(device.persistent_id)
	var selector: OptionButton = controls["craft:station"]
	if ids != _station_ids:
		_station_ids = ids
		selector.clear()
		for device in _devices:
			if device is CraftingStation:
				selector.add_item("%s %d / %s" % [RVTerminalPresenter.display_name(device), selector.item_count + 1, _mount_location(device)])
				selector.set_item_metadata(selector.item_count - 1, device.persistent_id)
		if not ids.has(_station_id): _station_id = ids[0] if not ids.is_empty() else ""
		if not ids.is_empty(): selector.select(ids.find(_station_id))
	selector.visible = ids.size() > 1
	var network := DispatchNetwork.find(connected_rv)
	for entry in RecipeCatalog.all():
		var missing := _shortages(entry)
		var status := ""
		if network != null and not network.authorized(entry.recipe_id): status = "LOCKED"
		elif not missing.is_empty(): status = missing[0] + (" ..." if missing.size() > 1 else "")
		COMPONENTS.update_row(controls["recipe:" + entry.recipe_id], status, RVTerminalTheme.INK if status.is_empty() else RVTerminalTheme.DIM,
			RVTerminalTheme.DIM, BUTTON_HOVER if entry.recipe_id == selected_recipe else Color.TRANSPARENT)
	var recipe := RecipeCatalog.find(selected_recipe)
	for material: String in ItemNames.MATERIALS:
		var owned: int = connected_rv.get_item_count(material)
		var used: bool = recipe.costs.has(material)
		var enough: bool = not used or connected_rv.unlimited_materials or owned >= recipe.costs[material]
		_text("material:" + material, "%s\n%d%s" % [material, owned, _unlimited(connected_rv.unlimited_materials)])
		_tint_label(_texts["material:" + material], RVTerminalTheme.FAULT if not enough else (RVTerminalTheme.CYAN if used else RVTerminalTheme.DIM))
	_frames.recipe.heading = RVTerminalPresenter.recipe_name(recipe)
	var lines := []
	for material: String in recipe.costs:
		var owned: int = connected_rv.get_item_count(material)
		var enough: bool = connected_rv.unlimited_materials or owned >= recipe.costs[material]
		lines.append([material, "%d needed / %3d owned" % [recipe.costs[material], owned], RVTerminalTheme.INK if enough else RVTerminalTheme.FAULT])
	lines.append(["Time %.1fs" % recipe.duration, "Power %.1f" % recipe.power_cost, RVTerminalTheme.DIM])
	_set_rows("recipe:detail", lines)
	var station := _station()
	var reason: String = station.craft_rejection_reason(selected_recipe) if station else "Workstation unavailable"
	_text("craft:reason", reason if not reason.is_empty() else "Enter")
	_tint_label(_texts["craft:reason"], RVTerminalTheme.DIM if reason.is_empty() else RVTerminalTheme.FAULT)
	controls["craft:add"].disabled = not reason.is_empty()
	controls["craft:cancel"].disabled = station == null or station.jobs.is_empty()
	_frames.queue.heading = "Queue %d / %d" % [station.jobs.size(), station.queue_capacity] if station else "Queue"
	_set_rows("queue", _queue_rows(station) if station else [["No workstation installed", "", RVTerminalTheme.DIM]])

func _construction() -> RVStructureConstruction:
	if not is_instance_valid(connected_rv): return null
	var slots := connected_rv.get_node_or_null("StructureSlots")
	return slots.construction if slots else null

func _refresh_structure() -> void:
	var slots := connected_rv.get_node_or_null("StructureSlots")
	if not slots: return
	var damaged := 0
	var destroyed := 0
	for id in slot_controls:
		var part: Node = slots.panel(id)
		var color := RVTerminalTheme.INK
		if part.is_destroyed:
			destroyed += 1
			color = RVTerminalTheme.FAULT
		elif part.current_health < part.max_health:
			damaged += 1
			color = RVTerminalTheme.WARN
		slot_controls[id].text = "[  X  ]" if part.is_destroyed else "[ %3.0f ]" % part.current_health
		COMPONENTS.tint(slot_controls[id], color, BUTTON_HOVER if id == selected_slot else Color.TRANSPARENT)
	_text("overview:structure", "BODY     %d ready  %d damaged" % [slot_controls.size() - damaged - destroyed, damaged])
	_text("overview:destroyed", "%d destroyed" % destroyed)
	_tint_label(_texts["overview:destroyed"], RVTerminalTheme.FAULT if destroyed > 0 else RVTerminalTheme.INK)
	var target: Node = slots.panel(selected_slot)
	var selector: OptionButton = controls["structure:type"]
	if _type_slot != selected_slot:
		_type_slot = selected_slot
		selector.clear()
		for type in RVStructureSlots.types_for_slot(selected_slot):
			selector.add_item(RVTerminalPresenter.type_name(type))
			selector.set_item_metadata(selector.item_count - 1, type)
			if type == target.definition.type_id: selector.select(selector.item_count - 1)
	selector.get_parent().visible = selector.item_count > 1
	var type: String = str(selector.get_selected_metadata())
	_frames.slot.heading = RVTerminalPresenter.slot_name(selected_slot)
	var attached: PackedStringArray = target.dependent_names()
	_set_rows("structure:detail", [["Type", RVTerminalPresenter.type_name(target.definition.type_id)],
		["Durability", "%s %.0f / %.0f" % [_bar(target.current_health, target.max_health, 14), target.current_health, target.max_health], RVTerminalTheme.FAULT if target.is_destroyed else RVTerminalTheme.INK],
		["Attached", "None" if attached.is_empty() else ", ".join(attached)]])
	var construction: RVStructureConstruction = slots.construction
	var cost := 0
	for operation in ["repair", "rebuild", "convert"]:
		var button: Button = controls["structure:" + operation]
		var show_action: bool = target.is_destroyed if operation == "rebuild" else not target.is_destroyed
		if operation == "convert": show_action = show_action and type != target.definition.type_id
		button.visible = show_action
		if not show_action:
			_optional_text("structure:reason:" + operation, "")
			continue
		var chosen: String = "" if operation == "repair" else type
		var definition: Resource = target.definition if operation == "repair" else RVStructureSlots.definition_for(type)
		var reason: String = construction.rejection_reason(get_parent(), selected_slot, operation, chosen)
		cost = maxi(cost, construction.operation_cost(operation, definition))
		button.text = "[ %s / %d Metal Parts / %.1fs ]" % [operation.capitalize(), construction.operation_cost(operation, definition), construction.operation_seconds(operation, definition)]
		button.disabled = not reason.is_empty()
		_optional_text("structure:reason:" + operation, reason)
	var speed: float = connected_rv.linear_velocity.length()
	var metal: int = connected_rv.get_item_count(ItemNames.METAL_PARTS)
	_set_rows("structure:conditions", [
		_condition("Vehicle power", connected_rv.has_usable_power(), "NO POWER"),
		_condition("Engine off", not connected_rv.energy.engine_running, "RUNNING"),
		_condition("Speed %.1f / %.1f m/s" % [speed, RVStructureConstruction.MAX_SPEED], speed <= RVStructureConstruction.MAX_SPEED, "TOO FAST"),
		_condition("Metal Parts %d / %d%s" % [metal, cost, _unlimited(connected_rv.unlimited_materials)], connected_rv.unlimited_materials or metal >= cost, "SHORT")])
	_construction_row.visible = construction.is_building()
	if construction.is_building():
		_text("construction", _bar(construction.progress(), 1, 12) + " " + construction.status_message())
		controls["structure:cancel"].disabled = construction.job.terminal != get_parent()
	elif construction.last_message != _last_construction_message:
		_last_construction_message = construction.last_message
		_message = construction.last_message

func _condition(title: String, met: bool, problem: String) -> Array:
	return [title, "OK"] if met else [title, problem, RVTerminalTheme.FAULT]

func _can_write() -> bool:
	return not _refreshing and is_management_active() and _owns_session()

func _owns_session() -> bool:
	var terminal := get_parent()
	if not is_instance_valid(connected_rv) or not is_instance_valid(terminal.current_user): return false
	var user: Node = terminal.current_user
	if user.get("is_player_dead") == true: return false
	if user.has_method("can_use_hands") and not user.can_use_hands(): return false
	if user.has_method("get_player_mode") and user.get_player_mode() != user.PlayerMode.UI: return false
	return terminal.can_operate() and terminal.get_connected_rv() == connected_rv

func _toggle_engine() -> void:
	if not _can_write(): return
	var okay: bool = connected_rv.set_engine_running(not connected_rv.energy.engine_running)
	get_node("/root/Sfx").ui(&"accept" if okay else &"reject")
	_message = ("Engine started" if connected_rv.energy.engine_running else "Engine stopped") if okay else connected_rv.engine_start_reason()
	_refresh()

func _set_light(kind: String, value: bool) -> void:
	if not _can_write(): return
	get_node("/root/Sfx").ui(&"tick")
	if kind == "headlights": connected_rv.headlights_requested = value
	elif bool(connected_rv.interior_requested[kind]) != value:
		connected_rv.toggle_interior_light(kind)
		if kind == "cabin" and bool(connected_rv.interior_requested.cabin) == value:
			connected_rv.cabin_lights_changed.emit(value, get_parent())
	_refresh()

func _craft() -> void:
	if not _can_write(): return
	var station := _station()
	if station == null:
		get_node("/root/Sfx").ui(&"reject")
		_message = "Workstation unavailable"
		_refresh()
		return
	var accepted: bool = station.request_craft(selected_recipe)
	if not accepted: get_node("/root/Sfx").ui(&"reject")
	_message = "Queued " + RVTerminalPresenter.recipe_name(RecipeCatalog.find(selected_recipe)) if accepted else station.last_error
	_refresh()

func _cancel_crafting() -> void:
	var station := _station()
	if not _can_write() or not station: return
	get_node("/root/Sfx").ui(&"close")
	station.cancel_jobs()
	_message = "Queue cancelled; reserved materials refunded"
	_refresh()

func _begin_structure(operation: String) -> void:
	if not _can_write(): return
	var type: String = "" if operation == "repair" else str(controls["structure:type"].get_selected_metadata())
	var reason := _construction().begin(get_parent(), selected_slot, operation, type)
	get_node("/root/Sfx").ui(&"reject" if not reason.is_empty() else &"accept")
	_message = reason if not reason.is_empty() else "Construction started"
	_refresh()

func _cancel_construction() -> void:
	var construction := _construction()
	if not _can_write() or not construction or not construction.is_building() or construction.job.terminal != get_parent(): return
	get_node("/root/Sfx").ui(&"close")
	construction.cancel()
	_refresh()

func _status_lines() -> PackedStringArray:
	if not is_instance_valid(connected_rv): return PackedStringArray(["RV unavailable"])
	var rv := connected_rv
	return PackedStringArray(["ENGINE %s" % ("RUNNING" if rv.energy.engine_running else "STOPPED"),
		"FUEL %.1f / %.1f%s" % [rv.current_fuel, rv.max_fuel, _unlimited(rv.unlimited_fuel)], "BATTERY %.1f / %.1f%s" % [rv.current_power, rv.max_power, _unlimited(rv.unlimited_power)],
		"SPEED %.1f m/s" % rv.linear_velocity.length(), "MATERIALS %d / %d%s" % [rv.storage.used(), rv.storage.capacity, _unlimited(rv.unlimited_materials)],
		rv.energy.charging_status()])
