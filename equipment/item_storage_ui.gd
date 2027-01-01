extends CanvasLayer
## Moves items between the player's inventory and the vehicle's shared storage.
## Presentation only: Chassis and PlayerInventory own the records and the rules.
const Readout = preload("res://core/item_readout.gd")
const CELL := 72
const GAP := 8
const STORAGE_COLUMNS := 6
const STORAGE_ROWS := 4

var user: Node3D
var rv: Node3D
var inventory_grid: GridContainer
var storage_grid: GridContainer
var storage_scroll: ScrollContainer
var inventory_count: Label
var storage_count: Label
var item_name: Label
var item_detail: Label
var action: Label
var _feedback := ""
var _pointed: Button
var _elapsed := 0.0

func _ready() -> void:
	layer = 30
	var screen := Control.new()
	screen.theme = RVTerminalTheme.hud(17)
	add_child(screen)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.02, 0.03, 0.04, 0.82)
	screen.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	screen.add_child(center)
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 14)
	# The panel covers the hotbar, whose text would run through the grids.
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", RVTerminalTheme.box(RVTerminalTheme.BACKGROUND, RVTerminalTheme.BORDER, 20))
	center.add_child(panel)
	panel.add_child(page)

	var header := HBoxContainer.new()
	page.add_child(header)
	_label(header, "STORAGE", 22).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var close_button := Button.new()
	close_button.text = "Close [Esc]"
	close_button.focus_mode = Control.FOCUS_NONE
	close_button.pressed.connect(close)
	header.add_child(close_button)
	page.add_child(_rule())

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 40)
	page.add_child(columns)
	var left := _column(columns, "INVENTORY")
	inventory_count = left.count
	inventory_grid = _grid(left.box, 2)
	var right := _column(columns, "RV STORAGE")
	storage_count = right.count
	storage_scroll = ScrollContainer.new()
	storage_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	storage_scroll.follow_focus = true
	storage_scroll.custom_minimum_size = Vector2(_span(STORAGE_COLUMNS), _span(STORAGE_ROWS))
	right.box.add_child(storage_scroll)
	storage_grid = _grid(storage_scroll, STORAGE_COLUMNS)

	page.add_child(_rule())
	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 20)
	footer.custom_minimum_size.y = 28
	page.add_child(footer)
	item_name = _label(footer, "", 17)
	item_name.uppercase = true
	item_detail = _label(footer, "", 15)
	item_detail.add_theme_color_override("font_color", RVTerminalTheme.DIM)
	item_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	item_detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	action = _label(footer, "", 17)
	UILayout.attach(self, screen)
	hide()

func open(player: Node3D, vehicle: Node3D) -> void:
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/box_open.tres"), get_parent())
	user = player
	player.grab_started.connect(close)
	rv = vehicle
	_feedback = ""
	_pointed = null
	show()
	_refresh()
	var first := storage_grid if user.inventory.items.is_empty() else inventory_grid
	if first.get_child_count() > 0: first.get_child(0).grab_focus()

func close() -> void:
	if visible and is_inside_tree():
		get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/box_close.tres"), get_parent())
	hide()
	if is_instance_valid(user) and user.is_inside_tree(): user.exit_ui_mode()
	if is_instance_valid(user) and user.grab_started.is_connected(close): user.grab_started.disconnect(close)
	user = null
	rv = null

func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()

func _process(delta: float) -> void:
	if not visible: return
	if not is_instance_valid(user) or user.is_player_dead or not is_instance_valid(rv) or get_parent().get_connected_rv() != rv or not get_parent().can_operate():
		close()
		return
	_elapsed += delta
	if _elapsed >= 0.2:
		_elapsed = 0.0
		_refresh()

func _refresh() -> void:
	var carried: Array = user.inventory.items
	_fill(inventory_grid, carried, PlayerInventory.MAX_SLOTS, true)
	_fill(storage_grid, rv.stored_items, maxi(rv.item_capacity, rv.stored_items.size()), false)
	# A vehicle with more than four rows needs room for the scroll bar.
	var overflow := storage_grid.get_child_count() > STORAGE_COLUMNS * STORAGE_ROWS
	storage_scroll.custom_minimum_size.x = _span(STORAGE_COLUMNS) + (12 if overflow else 0)
	_count(inventory_count, user.inventory.item_count(), PlayerInventory.MAX_SLOTS)
	_count(storage_count, rv.stored_items.size(), rv.item_capacity)
	_describe()

func _count(label: Label, used: int, limit: int) -> void:
	label.text = "%d/%d" % [used, limit]
	label.add_theme_color_override("font_color", RVTerminalTheme.WARN if used >= limit else RVTerminalTheme.DIM)

## Cells stay in place while their items change, so the pointer and the keyboard keep their spot.
func _fill(grid: GridContainer, items: Array, slots: int, deposit: bool) -> void:
	while grid.get_child_count() > slots:
		var extra := grid.get_child(-1)
		grid.remove_child(extra)
		extra.queue_free()
	while grid.get_child_count() < slots:
		grid.add_child(_make_cell(grid.get_child_count(), deposit))
	for index in slots:
		var cell := grid.get_child(index) as Button
		var item: Dictionary = items[index] if index < items.size() else {}
		cell.set_meta("item_id", item.state.id if not item.is_empty() else "")
		var icon := cell.get_node("Icon") as TextureRect
		icon.texture = InventoryItemIcons.texture_for(item.scene_path, item.state) if not item.is_empty() else null
		icon.modulate.a = 1.0 if item.is_empty() or _refusal(item, deposit).is_empty() else 0.35
		var reading := Readout.new(item)
		(cell.get_node("Count") as Label).text = reading.count
		var charge := cell.get_node("Charge") as ColorRect
		charge.visible = reading.charge >= 0
		charge.size.x = maxf(1.0, (CELL - 16) * reading.charge / 100.0)
		charge.color = RVTerminalTheme.FAULT if reading.charge == 0 else (RVTerminalTheme.WARN if reading.charge < 20 else RVTerminalTheme.INK)

func _make_cell(index: int, deposit: bool) -> Button:
	var cell := Button.new()
	cell.custom_minimum_size = Vector2(CELL, CELL)
	cell.pressed.connect(_transfer.bind(cell, index, deposit))
	cell.mouse_entered.connect(_point.bind(cell))
	cell.mouse_exited.connect(func():
		if _pointed == cell: _point(null))
	cell.focus_entered.connect(_point.bind(null))
	var icon := TextureRect.new()
	icon.name = "Icon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.position = Vector2(8, 6)
	icon.size = Vector2(CELL - 16, CELL - 16)
	cell.add_child(icon)
	var count := _label(cell, "", 12)
	count.name = "Count"
	count.position = Vector2(6, 2)
	count.size.x = CELL - 12
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var charge := ColorRect.new()
	charge.name = "Charge"
	charge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	charge.position = Vector2(8, CELL - 7)
	charge.size.y = 2
	cell.add_child(charge)
	return cell

func _point(cell: Button) -> void:
	_pointed = cell
	_feedback = ""
	if is_instance_valid(user) and is_instance_valid(rv): _describe()

## The footer follows the pointer, or the keyboard focus while the pointer is off the grids.
func _describe() -> void:
	var cell := _pointed if is_instance_valid(_pointed) else get_viewport().gui_get_focus_owner()
	var item := {}
	var deposit := false
	if cell != null and cell.get_parent() in [inventory_grid, storage_grid]:
		deposit = cell.get_parent() == inventory_grid
		var source: Array = user.inventory.items if deposit else rv.stored_items
		if cell.get_index() < source.size(): item = source[cell.get_index()]
	item_name.text = Item.display_label(item.get("scene_path", ""), item.get("name", ""))
	var details := PackedStringArray()
	if not item.is_empty():
		var reading := Readout.new(item)
		if not reading.detail.is_empty(): details.append(reading.detail)
		if item.state.has("condition"): details.append("DUR %.0f" % item.state.condition)
	item_detail.text = "   ".join(details)
	var refusal := _refusal(item, deposit) if not item.is_empty() else ""
	if not _feedback.is_empty(): refusal = _feedback
	action.text = refusal if not refusal.is_empty() else ("" if item.is_empty() else ("Store >" if deposit else "< Take"))
	action.add_theme_color_override("font_color", RVTerminalTheme.WARN if not refusal.is_empty() else RVTerminalTheme.INK)

## Why the vehicle would turn this transfer down, or an empty string.
func _refusal(item: Dictionary, deposit: bool) -> String:
	if deposit:
		if item.state.has("materials"): return "Cannot be stored"
		# A lit flare burns away instead of taking a place.
		if rv.stored_items.size() >= rv.item_capacity and not DisposableLight.lit_flare(item): return "Storage full"
		return ""
	if not user.can_use_hands(2 if item.is_large else 1): return "Arms unavailable"
	if user.inventory.item_count() >= PlayerInventory.MAX_SLOTS: return "Inventory full"
	if not user.inventory.can_add_item(item.is_large): return "Already carrying a large item"
	return ""

func _transfer(cell: Button, index: int, deposit: bool) -> void:
	if not is_instance_valid(user) or not is_instance_valid(rv) or not get_parent().can_operate(): return
	var expected: String = cell.get_meta("item_id")
	if expected.is_empty(): return
	var source: Array = user.inventory.items if deposit else rv.stored_items
	_feedback = ""
	# The item may have moved or burned out since the cell was drawn.
	if index >= source.size() or source[index].get("state", {}).get("id") != expected:
		_feedback = "Items changed. Select again."
	else:
		var okay: bool = rv.store_player_item(user, index) if deposit else rv.take_stored_item(user, index)
		if okay:
			var cue := preload("res://assets/audio/events/actions/store.tres") if deposit else preload("res://assets/audio/events/actions/take.tres")
			get_node("/root/Sfx").play(cue, get_parent())
		else:
			get_node("/root/Sfx").ui(&"reject")
			_feedback = _refusal(source[index], deposit)
			if _feedback.is_empty(): _feedback = "Cannot transfer"
	_refresh()

func _column(parent: Control, heading: String) -> Dictionary:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	parent.add_child(box)
	var row := HBoxContainer.new()
	box.add_child(row)
	_label(row, heading, 15).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return {"box": box, "count": _label(row, "", 15)}

func _grid(parent: Control, columns: int) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = columns
	grid.add_theme_constant_override("h_separation", GAP)
	grid.add_theme_constant_override("v_separation", GAP)
	parent.add_child(grid)
	return grid

func _span(cells: int) -> int:
	return cells * CELL + (cells - 1) * GAP

func _rule() -> ColorRect:
	var rule := ColorRect.new()
	rule.color = RVTerminalTheme.BORDER
	rule.custom_minimum_size.y = 1
	return rule

func _label(parent: Control, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	parent.add_child(label)
	return label
