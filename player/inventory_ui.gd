extends CanvasLayer
## Presentation only: inventory records and input remain owned by Player.
const Readout = preload("res://core/item_readout.gd")
const SLOT_SIZE := Vector2(64, 88)
const SLOT_GAP := 18
const BAR_WIDTH := PlayerInventory.MAX_SLOTS * SLOT_SIZE.x + (PlayerInventory.MAX_SLOTS - 1) * SLOT_GAP

var slots_container: HBoxContainer
var selected_name: Label
var _detail := ""
var _progress := ""

func _ready() -> void:
	HUDVisibility.attach(self)
	var screen := Control.new()
	screen.theme = RVTerminalTheme.hud(15)
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	selected_name = _label(screen, "Readout", 15)
	selected_name.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	selected_name.offset_left = -420
	selected_name.offset_right = 420
	selected_name.offset_top = -145
	selected_name.offset_bottom = -118
	selected_name.uppercase = true
	selected_name.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	slots_container = HBoxContainer.new()
	slots_container.name = "Slots"
	slots_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(slots_container)
	slots_container.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	slots_container.offset_left = -BAR_WIDTH / 2.0
	slots_container.offset_right = BAR_WIDTH / 2.0
	slots_container.offset_top = -110
	slots_container.offset_bottom = -22
	slots_container.add_theme_constant_override("separation", SLOT_GAP)
	for index in PlayerInventory.MAX_SLOTS:
		_make_slot(index)
	update_slots([])
	UILayout.attach(self, screen)

func _make_slot(index: int) -> void:
	var slot := Control.new()
	slot.name = "Slot%d" % (index + 1)
	slot.custom_minimum_size = SLOT_SIZE
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slots_container.add_child(slot)
	var icon := TextureRect.new()
	icon.name = "ItemIcon"
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	slot.add_child(icon)
	icon.position = Vector2(4, 0)
	icon.size = Vector2(56, 56)
	var key := _label(slot, "Key", 13)
	key.text = str(index + 1)
	key.position = Vector2(0, 65)
	key.size.x = SLOT_SIZE.x
	var count := _label(slot, "AmmoCount", 12)
	count.position = Vector2(0, -4)
	count.size.x = 70
	count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var empty := _label(slot, "EmptyMark", 16)
	empty.text = "·"
	empty.position = Vector2(0, 18)
	empty.size.x = SLOT_SIZE.x
	_line(slot, "Selection", Vector2(18, 86), 28, RVTerminalTheme.WARN)
	_line(slot, "Track", Vector2(12, 60), 40, Color(RVTerminalTheme.INK, .2))
	_line(slot, "Charge", Vector2(12, 60), 40, RVTerminalTheme.INK)

func _line(slot: Control, id: String, pos: Vector2, width: float, color: Color) -> void:
	var line := ColorRect.new()
	line.name = id
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.color = color
	line.position = pos
	line.size = Vector2(width, 2)
	slot.add_child(line)

func update_slots(inventory: Array, active_slot := 0, show_detail := true, weapon_data: Dictionary = {}, two_hands := true) -> void:
	if not slots_container: return
	var selected: Dictionary = inventory[active_slot] if active_slot >= 0 and active_slot < inventory.size() else {}
	_detail = Item.display_label(selected.get("scene_path", ""), selected.get("name", ""))
	for index in slots_container.get_child_count():
		var slot := slots_container.get_child(index) as Control
		var item: Dictionary = inventory[index] if index < inventory.size() else {}
		var active := index == active_slot
		var locked: bool = not active and two_hands and selected.get("is_large", false)
		var reading := Readout.new(item, weapon_data)
		if active and show_detail and not reading.detail.is_empty():
			_detail += "   " + reading.detail
		slot.modulate.a = 1.0 if active else (.34 if locked else .76)
		slot.get_node("Key").visible = not locked
		slot.get_node("Key").modulate = Color.WHITE if active else RVTerminalTheme.DIM
		slot.get_node("Selection").visible = active
		slot.get_node("EmptyMark").visible = item.is_empty() and not locked
		var icon := slot.get_node("ItemIcon") as TextureRect
		icon.texture = InventoryItemIcons.texture_for(item.scene_path, item.state) if not item.is_empty() else null
		var count := slot.get_node("AmmoCount") as Label
		count.text = "" if locked else reading.count
		var track := slot.get_node("Track") as ColorRect
		var line := slot.get_node("Charge") as ColorRect
		track.visible = not locked and reading.charge >= 0
		line.visible = track.visible
		line.size.x = maxf(1.0, track.size.x * reading.charge / 100.0)
		line.color = RVTerminalTheme.FAULT if reading.charge == 0 else (RVTerminalTheme.WARN if reading.charge < 20 else RVTerminalTheme.INK)
	_update_text()

func set_consumable_hint(data: Dictionary) -> void:
	var progress := Readout.progress(data)
	if progress == _progress: return
	_progress = progress
	_update_text()

func _update_text() -> void:
	selected_name.text = _detail if _progress.is_empty() else _detail + "   " + _progress
	selected_name.visible = not _detail.is_empty()

func _label(parent: Control, id: String, font_size: int) -> Label:
	var label := Label.new()
	label.name = id
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(label)
	return label

func _process(_delta: float) -> void:
	visible = get_parent().seated_in == null
