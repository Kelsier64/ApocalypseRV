extends CanvasLayer
## The dispatch screen's full page: every listed station with all it asks for.
signal close_requested

const COMPONENTS = preload("res://equipment/terminal_components.gd")
const STATION_SPACING := 26

var screen: DispatchScreen
var _frame: Control
var _title: Label
var _quota: Label
var _list: VBoxContainer
var _scroll: ScrollContainer
var _shown := ""


func _ready() -> void:
	layer = 20
	_frame = Control.new()
	_frame.theme = RVTerminalTheme.make()
	add_child(_frame)
	var back := ColorRect.new()
	back.color = DispatchTube.BACK
	_frame.add_child(back)
	back.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	_frame.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.offset_bottom = -60
	for side in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + side, 28)
	var body := COMPONENTS.column(margin, 22)
	var bar := PanelContainer.new()
	bar.add_theme_stylebox_override("panel", RVTerminalTheme.style(DispatchTube.INK, 14.0))
	body.add_child(bar)
	var heads := HBoxContainer.new()
	bar.add_child(heads)
	_title = _text(heads, 34, DispatchTube.BACK)
	_quota = _text(heads, 34, DispatchTube.BACK)
	_quota.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_scroll = COMPONENTS.scroll_page(body)
	_scroll.focus_mode = Control.FOCUS_ALL
	_list = COMPONENTS.column(_scroll, STATION_SPACING)
	var footer := COMPONENTS.label(_frame, "Up / Down Scroll   Esc Close", DispatchTube.DIM)
	footer.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	footer.offset_left = 28
	footer.offset_right = -28
	footer.offset_top = -52
	footer.offset_bottom = -16
	UILayout.attach(self, _frame)


func open() -> void:
	visible = true
	_shown = ""
	refresh()
	_scroll.scroll_vertical = 0
	get_node("/root/Sfx").ui(&"open")


func _process(_delta: float) -> void:
	if visible: refresh()


func refresh() -> void:
	var strike: int = screen.page.strike
	_title.text = "STRIKE AUTHORIZED" if strike else "DELIVERY QUOTA"
	_quota.text = "LEVEL %d" % strike if strike else screen.page.quota
	var stations := entries()
	if str(stations) == _shown: return
	_shown = str(stations)
	for child in _list.get_children(): child.free()
	if stations.is_empty(): _text(_list, 28, DispatchTube.DIM).text = "No station in range is waiting for a delivery."
	for station: Dictionary in stations: _add_station(station)


## {code, bearing, frequency, state, needs: [[item, count]]} for each listed station.
func entries() -> Array:
	if screen.network == null: return screen.page.get("samples", [])
	return screen.network.list.map(func(row: Dictionary) -> Dictionary:
		return {"code": row.code, "bearing": SupervisorVoice.BEARINGS[row.bearing].to_upper(),
			"frequency": DispatchNetwork.megahertz(row.frequency), "state": "NO POWER" if row.power else "ONLINE",
			"needs": [["Battery" if row.power else row.item, screen.network.wanted(row)]]})


func _add_station(station: Dictionary) -> void:
	var block := COMPONENTS.column(_list, 6)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 30)
	block.add_child(head)
	var name_label := _text(head, 44, DispatchTube.INK)
	name_label.text = station.code
	name_label.size_flags_horizontal = Control.SIZE_FILL
	name_label.custom_minimum_size.x = 130
	_text(head, 26, DispatchTube.INK).text = station.bearing
	_text(head, 26, DispatchTube.INK).text = station.frequency + " MHz"
	var state := _text(head, 26, RVTerminalTheme.AMBER if station.state != "ONLINE" else DispatchTube.INK)
	state.text = station.state
	state.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	for need: Array in station.needs:
		var line := HBoxContainer.new()
		line.add_theme_constant_override("separation", 0)
		block.add_child(line)
		var gap := Control.new()
		gap.custom_minimum_size.x = 160
		line.add_child(gap)
		_text(line, 26, DispatchTube.INK).text = need[0]
		var count := _text(line, 26, DispatchTube.INK)
		count.text = "x%d" % need[1]
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	var rule := ColorRect.new()
	rule.color = Color(DispatchTube.DIM, 0.45)
	rule.custom_minimum_size.y = 2
	block.add_child(rule)


func _text(parent: Node, size: int, color: Color) -> Label:
	var label := COMPONENTS.label(parent, "", color)
	label.autowrap_mode = TextServer.AUTOWRAP_OFF
	label.add_theme_font_size_override("font_size", size)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed: return
	if event.keycode == KEY_ESCAPE and not event.echo:
		get_viewport().set_input_as_handled()
		get_node("/root/Sfx").ui(&"close")
		close_requested.emit()
	elif event.keycode in [KEY_UP, KEY_DOWN]:
		get_viewport().set_input_as_handled()
		_scroll.scroll_vertical += 60 if event.keycode == KEY_DOWN else -60
