extends CanvasLayer
## The receiver keeps sampling after this local terminal closes.
const UI := preload("res://equipment/terminal_components.gd")
const Display := preload("res://props/survey_display.gd")
const Spectrum := preload("res://props/survey_spectrum.gd")
const SURFACE := Vector2(1140, 680)
const DIALS := ["Bearing", "Sector", "Gain", "Channel"]
const HOVER := Color("26333c")

var tablet: SurveyTablet
var actor: Node3D
var display := Display.new()
var spectrum := Spectrum.new()
var controls: Array[BaseButton] = []
var _rows: Array[PanelContainer] = []
var _labels: Array[Label] = []
var _values: Array[Label] = []
var _selected := 0
var _status: Label
var _time: Label
var _totals: Label
var _legend: Label
var _record: Button
var _hint: Label
var _list: ScrollContainer
var _readings: Label
var _links: Button
var _power_button: Button
var _seat: Node
var _closing := false
var _link_poll := 0.0
var chart := preload("res://props/survey_map.gd").new()
var _survey_page: HBoxContainer
var _map_page: HBoxContainer
var _switch: Button
var _title: Label
var _keys: Label
var _scan: Button
var _battery: Label
var _progress: Label
var _cursor: Label
var _layers: Array[Button] = []

func _ready() -> void:
	name = "SurveyPanel"
	layer = 51
	_seat = actor.seated_in
	var shade := ColorRect.new()
	shade.color = Color(0.01, 0.02, 0.03, 0.82)
	add_child(shade)
	UILayout.attach(self, shade, SURFACE + Vector2(24, 24))
	var screen := ColorRect.new()
	screen.name = "Surface"
	screen.color = RVTerminalTheme.BACKGROUND
	screen.theme = RVTerminalTheme.make()
	shade.add_child(screen)
	screen.size = SURFACE
	screen.set_anchors_and_offsets_preset(Control.PRESET_CENTER, Control.PRESET_MODE_KEEP_SIZE)
	var body := UI.column(screen, 4)
	body.position = Vector2(18, 12)
	body.size = SURFACE - body.position * 2
	_build_header(body)
	var middle := HBoxContainer.new()
	middle.add_theme_constant_override("separation", 12)
	middle.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(middle)
	_survey_page = middle
	var plot := UI.panel(middle, "Direction plot", 0)
	plot.get_parent().custom_minimum_size.x = 612
	display.expanded = true
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plot.add_child(display)
	display.gui_input.connect(_map_input)
	_legend = UI.label(plot, "", RVTerminalTheme.DIM)
	_legend.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_legend.add_theme_font_size_override("font_size", 17)
	var action := HBoxContainer.new()
	plot.add_child(action)
	_record = _button(action, "Enter Log", _log_bearing)
	_hint = _table_line(action, "", RVTerminalTheme.AMBER)
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var right := UI.column(middle, 0)
	right.custom_minimum_size.x = 480
	_build_tuner(UI.panel(right, "Receiver", 1))
	var bands := UI.panel(right, "Spectrum")
	bands.add_child(spectrum)
	spectrum.tuned.connect(_tune)
	spectrum.preview.connect(display.preview_band)
	var signals := UI.panel(right, "Signals", 3)
	signals.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table_line(signals, "CH    BEARING      LEVEL        RANGE", RVTerminalTheme.DIM)
	_list = UI.scroll_page(signals)
	_readings = _table_line(_list, "", RVTerminalTheme.INK)
	_readings.add_theme_constant_override("line_spacing", 4)
	_build_map(body)
	_build_footer(body)
	actor.grab_started.connect(close)
	_refresh(true)

func _build_header(body: Control) -> void:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 46
	bar.add_theme_constant_override("separation", 24)
	body.add_child(bar)
	_title = UI.label(bar, " ▂▄▆█  SIGNAL SURVEY ", RVTerminalTheme.BACKGROUND)
	_title.add_theme_stylebox_override("normal", RVTerminalTheme.style(RVTerminalTheme.CYAN, 2))
	_title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_title.autowrap_mode = TextServer.AUTOWRAP_OFF
	_switch = _button(bar, "M Map", _switch_page)
	_totals = UI.label(bar, "")
	_status = UI.label(bar, "")
	_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	_status.size_flags_horizontal = Control.SIZE_SHRINK_END
	_time = UI.label(bar, "", RVTerminalTheme.DIM)
	_time.autowrap_mode = TextServer.AUTOWRAP_OFF
	_time.size_flags_horizontal = Control.SIZE_SHRINK_END

func _table_line(parent: Control, value: String, color: Color) -> Label:
	var line := UI.label(parent, value, color)
	line.add_theme_font_size_override("font_size", 18)
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	return line

func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := UI.button(parent, text, action, HOVER)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 18)
	return button

func _build_tuner(parent: Control) -> void:
	for i in DIALS.size():
		var row := PanelContainer.new()
		_rows.append(row)
		parent.add_child(row)
		var cells := HBoxContainer.new()
		row.add_child(cells)
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.gui_input.connect(_row_input.bind(i))
		_labels.append(UI.label(cells, ""))
		controls.append(_button(cells, "<", _adjust.bind(i, -1)))
		var value := UI.label(cells, "----")
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.custom_minimum_size.x = 92
		value.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_values.append(value)
		controls.append(_button(cells, ">", _adjust.bind(i, 1)))

func _build_footer(body: Control) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	body.add_child(bar)
	_keys = _table_line(bar, " ↑↓ Select   ←→ Tune", RVTerminalTheme.CYAN)
	_button(bar, "-", _zoom.bind(2.0))
	var zoom := _table_line(bar, "Zoom", RVTerminalTheme.INK)
	zoom.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button(bar, "+", _zoom.bind(0.5))
	_links = _button(bar, "P Pair nearest", _pair)
	_power_button = _button(bar, "R Standby", _power)
	_power_button.custom_minimum_size.x = 168
	_button(bar, "Esc Close", close)

func _build_map(body: Control) -> void:
	_map_page = HBoxContainer.new()
	_map_page.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_map_page.add_theme_constant_override("separation", 12)
	body.add_child(_map_page)
	_map_page.hide()
	var plot := UI.panel(_map_page, "Field map", 3)
	plot.get_parent().custom_minimum_size.x = 768
	chart.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chart.gui_input.connect(_chart_input)
	plot.add_child(chart)
	_cursor = _table_line(plot, "", RVTerminalTheme.DIM)
	var right := UI.column(_map_page, 0)
	var scanner := UI.panel(right, "Terrain scanner", 2)
	_battery = _table_line(scanner, "", RVTerminalTheme.CYAN)
	_scan = _button(scanner, "Enter Scan  -%d" % SurveyAntenna.SCAN_COST, _scan_ground)
	_progress = _table_line(scanner, "", RVTerminalTheme.AMBER)
	var layers := UI.panel(right, "Layers", 0)
	for i in 3: _layers.append(_button(layers, "", _toggle_layer.bind(i)))
	var key := UI.panel(right, "Field key", 3)
	key.get_parent().size_flags_vertical = Control.SIZE_EXPAND_FILL
	_table_line(key, "■ Road     + Pin", chart.ROAD)
	var land := HBoxContainer.new()
	key.add_child(land)
	_table_line(land, "■ Woods", chart.WOODS.lightened(0.4))
	_table_line(land, "■ Ground", chart.EARTH.lightened(0.4))
	_table_line(key, "■ Water", chart.WATER.lightened(0.42))
	_table_line(key, "─ Track   ○ %d m scan" % chart.Terrain.RANGE, chart.TRACK)
	_table_line(key, "─ Contours every %d m" % chart.INTERVAL, RVTerminalTheme.INK)
	_button(key, "Home Center RV", _center_chart)
	_update_layers()

func _switch_page() -> void:
	_map_page.visible = not _map_page.visible
	_survey_page.visible = not _map_page.visible
	_title.text = " ▂▄▆█  TERRAIN MAP   " if _map_page.visible else " ▂▄▆█  SIGNAL SURVEY "
	_switch.text = "[ M Survey ]" if _map_page.visible else "[ M Map ]"
	_keys.text = " ↑↓←→ Pan   Click pin" if _map_page.visible else " ↑↓ Select   ←→ Tune"
	_refresh()

func _center_chart() -> void:
	chart.offset = Vector2.ZERO
	chart.queue_redraw()

func _toggle_layer(index: int) -> void:
	match index:
		0: chart.ground = not chart.ground
		1: chart.trail = not chart.trail
		2: chart.signals = not chart.signals
	_update_layers()
	chart.queue_redraw()

func _update_layers() -> void:
	var enabled := [chart.ground, chart.trail, chart.signals]
	for i in _layers.size():
		var button := _layers[i]
		button.text = "[ %d  %-8s %s ]" % [i + 1, ["Terrain", "Track", "Signals"][i], " ON" if enabled[i] else "OFF"]
		button.add_theme_color_override("font_color", RVTerminalTheme.GREEN if enabled[i] else RVTerminalTheme.DIM)

func _scan_ground() -> void:
	tablet.refresh()
	if tablet.live: tablet.receiver.start_scan()
	_refresh()

func _refresh_map(f: Dictionary) -> void:
	chart.frame = f
	chart.queue_redraw()
	_scan.disabled = true
	_battery.text = "Battery  --"
	_progress.text = "Receiver offline"
	if not tablet.live: return
	var antenna := tablet.receiver
	var rv := antenna.get_connected_rv() as Chassis
	_battery.text = "Battery  %d / %d" % [rv.current_power, rv.max_power]
	var blocker := antenna.scan_blocker()
	_scan.disabled = not blocker.is_empty()
	if antenna.scanning:
		_progress.text = "Scanning  %3d%%" % mini(99, floori(100 * antenna.elapsed / antenna.SCAN_SECONDS))
	elif not blocker.is_empty(): _progress.text = blocker
	elif not antenna.scan_status.is_empty(): _progress.text = antenna.scan_status
	else: _progress.text = "Ready  /  %.1f s" % antenna.SCAN_SECONDS

func _chart_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
		chart.offset -= event.relative * chart.span / chart.size.x
		chart.queue_redraw()
	if not event is InputEventMouseButton or not event.pressed: return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP: _zoom(0.5)
		MOUSE_BUTTON_WHEEL_DOWN: _zoom(2.0)
		MOUSE_BUTTON_LEFT:
			tablet.refresh()
			if tablet.live and not chart.frame.is_empty():
				tablet.receiver.survey.mark(chart.to_world(event.position), 12 * chart.span / chart.size.x)

func _highlight() -> void:
	for i in _rows.size():
		var selected := i == _selected and tablet.live
		var fill := RVTerminalTheme.AMBER if selected else Color.TRANSPARENT
		var ink := RVTerminalTheme.INK if tablet.live else RVTerminalTheme.DIM
		var tone := RVTerminalTheme.BACKGROUND if selected else ink
		_rows[i].add_theme_stylebox_override("panel", RVTerminalTheme.style(fill, 0))
		_labels[i].text = (" > " if selected else "   ") + DIALS[i]
		_labels[i].add_theme_color_override("font_color", tone)
		_values[i].add_theme_color_override("font_color", tone if selected or not tablet.live else RVTerminalTheme.CYAN)
		for button in [controls[2 * i], controls[2 * i + 1]]:
			button.disabled = not tablet.live
			button.add_theme_color_override("font_color", tone)
			button.add_theme_color_override("font_hover_color", RVTerminalTheme.CYAN)

func _select(index: int) -> void:
	var next := posmod(index, DIALS.size())
	if next != _selected:
		_selected = next
		_highlight()

func _row_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select(index)

func _zoom(factor: float) -> void:
	if _map_page.visible:
		chart.zoom(factor)
		return
	display.scale_m = clampf(display.scale_m * factor, 125, 4000)
	display.queue_redraw()

func _map_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed: return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP: _zoom(0.5)
		MOUSE_BUTTON_WHEEL_DOWN: _zoom(2.0)
		MOUSE_BUTTON_LEFT:
			tablet.refresh()
			if tablet.live and not display.frame.is_empty() and event.position.distance_to(display.center) <= display.radius:
				tablet.receiver.survey.mark(display.to_world(event.position), 14 * display.scale_m / display.radius)

func _tune(band: int) -> void:
	tablet.refresh()
	if not tablet.live: return
	_select(DIALS.find("Channel"))
	var s := tablet.receiver.survey
	s.channel = 0 if s.channel == band else band
	_show_settings(s)

func _power() -> void:
	tablet.refresh()
	if is_instance_valid(tablet.receiver):
		tablet.receiver.set_enabled(not tablet.receiver.enabled)
		tablet.refresh()
		_refresh()

func _pair() -> void:
	tablet.pair(tablet.nearby(SurveyTablet.PAIR))
	_refresh()

func _adjust(index: int, step: int) -> void:
	tablet.refresh()
	if not tablet.live: return
	_select(index)
	var s := tablet.receiver.survey
	match DIALS[index]:
		"Bearing": s.azimuth = wrapf(s.azimuth + step * 5.0, 0, 360)
		"Sector": s.width = clampf(s.width * pow(2, step), 30, 120)
		"Gain": s.gain = clampf(s.gain + step * 5, 0, 100)
		"Channel": s.channel = posmod(s.channel + step, SignalSurvey.CHANNELS + 1)
	_show_settings(s)

func _log_bearing() -> void:
	tablet.refresh()
	if not tablet.live: return
	if tablet.receiver.survey.log_bearing():
		_record.disabled = true
		_hint.text = "Bearing logged"

func _signal_rows(f: Dictionary) -> String:
	if f.is_empty(): return "Waiting for receiver"
	var lines := PackedStringArray()
	for ray in f.rays:
		var bearing := posmod(roundi(rad_to_deg(ray.angle)), 360)
		var level := clampi(roundi(ray.level * 10), 1, 10)
		var meter := "█".repeat(level) + "░".repeat(10 - level)
		var distance := "  --"
		if ray.fix.is_finite():
			distance = "~%4d m" % snappedf(f.origin.distance_to(ray.fix), 10.0)
		if ray.overload: meter = " OVERLOAD "
		lines.append("%02d   %03d° ±%02d°   %s   %s" % [ray.band, bearing, ceili(rad_to_deg(ray.spread) - 0.00001), meter, distance])
	lines.sort()
	return "\n".join(lines) if not lines.is_empty() else "No signal at current settings"

func _refresh(first := false) -> void:
	var f: Dictionary = tablet.record.frame
	if first or display.live != tablet.live: _highlight()
	display.show_frame(f, tablet.live)
	spectrum.show_frame(f, tablet.live)
	if _map_page.visible: _refresh_map(f)
	var state := "UNPAIRED" if tablet.record.vehicle.is_empty() else "LINK LOST"
	if is_instance_valid(tablet.receiver):
		state = "ACQUIRING" if tablet.receiver.powered else "NO POWER"
		if not tablet.receiver.enabled: state = "STANDBY"
	_status.text = "● LIVE" if tablet.live else state
	_status.add_theme_color_override("font_color", RVTerminalTheme.GREEN if tablet.live else RVTerminalTheme.AMBER)
	_time.text = "--:--" if f.is_empty() else ("" if tablet.live else "LAST  ") + f.stamp
	_links.disabled = not is_instance_valid(tablet.nearby(SurveyTablet.PAIR))
	_power_button.disabled = not is_instance_valid(tablet.receiver)
	_power_button.text = "[ R Start RX ]" if not _power_button.disabled and not tablet.receiver.enabled else "[ R Standby ]"
	_readings.text = _signal_rows(f)
	_record.disabled = not tablet.live or not f.can_log
	_hint.text = f.hint if tablet.live else "Receiver offline"
	_hint.add_theme_color_override("font_color", RVTerminalTheme.AMBER if _record.disabled else RVTerminalTheme.GREEN)
	if f.is_empty():
		_totals.text = ""
		for value in _values: value.text = "----"
		return
	_totals.text = "%02d %s   %02d %s" % [
		f.rays.size(), "SIGNAL " if f.rays.size() == 1 else "SIGNALS",
		f.fixes.size(), "FIX" if f.fixes.size() == 1 else "FIXES"]
	# Show the operator's latest setting while the next measurement is pending.
	_show_settings(tablet.receiver.survey if tablet.live and is_instance_valid(tablet.receiver) else f)

func _show_settings(f: Variant) -> void:
	_values[0].text = "%03d°" % f.azimuth
	_values[1].text = "%d°" % f.width
	_values[2].text = "%d%%" % f.gain
	_values[3].text = "WIDE" if f.channel == 0 else "%02d" % f.channel

func _update_legend() -> void:
	var f := display.frame
	if f.is_empty():
		_legend.text = "Pair a nearby roof receiver." if tablet.record.vehicle.is_empty() else "No recorded data"
		return
	if display.preview > 0 and tablet.live:
		var mode := "Return to wide" if f.channel == display.preview else "Isolate channel"
		_legend.text = "CH %02d    [Click] %s" % [display.preview, mode]
		return
	var cursor := display.get_local_mouse_position()
	if cursor.distance_to(display.center) <= display.radius:
		for fix in f.fixes:
			var point := display._project(fix.point)
			if point.distance_to(display.center) <= display.radius and cursor.distance_to(point) < 13:
				_legend.text = ("Visited   " if fix.visited else "Fix ±%d m   " % ceili(fix.radius)) + fix.stamp
				return
		if tablet.live:
			var offset := cursor - display.center
			var angle := posmod(roundi(rad_to_deg(Vector2.UP.angle_to(offset))), 360)
			_legend.text = "%03d°   %4d m    [Click] Pin / clear" % [angle, offset.length() * display.scale_m / display.radius]
			return
	if f.channel and not f.regions.is_empty():
		var region: Dictionary = f.regions[0]
		var bound := "Range unknown" if region.count == 1 else "Within ~%d m" % ceili(region.radius)
		_legend.text = "CH %02d   %02d logged   %s   Amber area" % [f.channel, region.count, bound]
		return
	_legend.text = "Green  Live    Amber  Logged    ○ History    + Pin"

func _process(delta: float) -> void:
	if _closing: return
	if not is_instance_valid(actor) or not is_instance_valid(tablet) or not actor.in_ui_mode or actor.is_player_dead or actor.is_grabbed() or not actor.can_use_hands() or actor.seated_in != _seat:
		close()
		return
	if (tablet.presentation_only and actor.held_item_node != tablet) or (not tablet.presentation_only and (not tablet.is_fixed or actor.global_position.distance_to(tablet.global_position) > 4)):
		close()
		return
	# Pairing range can change even when the last received frame is frozen.
	_link_poll -= delta
	if _link_poll <= 0 or not is_same(display.frame, tablet.record.frame) or display.live != tablet.live:
		_link_poll = 0.2
		_refresh()
	if _map_page.visible:
		_cursor.text = "No receiver data"
		if not chart.frame.is_empty():
			_cursor.text = "Arrows / middle drag to pan    Click to pin"
			var mouse := chart.get_local_mouse_position()
			if Rect2(Vector2.ZERO, chart.size).has_point(mouse):
				var point := chart.to_world(mouse)
				var d: Vector2 = point - chart.frame.origin
				var angle := posmod(roundi(rad_to_deg(Vector2.UP.angle_to(d))), 360)
				_cursor.text = "%03d°   %4d m from RV%s" % [angle, d.length(), chart.elevation(point)]
	else: _update_legend()

func _input(event: InputEvent) -> void:
	if _closing: return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("use_held_item"):
		get_viewport().set_input_as_handled()
		close()
		return
	if not event is InputEventKey or not event.pressed: return
	if _map_page.visible:
		var handled := true
		match event.keycode:
			KEY_ENTER, KEY_KP_ENTER:
				if not event.echo: _scan_ground()
			KEY_UP: chart.pan(Vector2.UP)
			KEY_DOWN: chart.pan(Vector2.DOWN)
			KEY_LEFT: chart.pan(Vector2.LEFT)
			KEY_RIGHT: chart.pan(Vector2.RIGHT)
			KEY_HOME: _center_chart()
			KEY_1, KEY_2, KEY_3:
				if not event.echo: _toggle_layer(event.keycode - KEY_1)
			_: handled = false
		if handled:
			get_viewport().set_input_as_handled()
			return
	match event.keycode:
		KEY_M:
			if not event.echo: _switch_page()
		KEY_ENTER, KEY_KP_ENTER:
			if not event.echo: _log_bearing()
		KEY_UP: _select(_selected - 1)
		KEY_DOWN: _select(_selected + 1)
		KEY_LEFT: _adjust(_selected, -1)
		KEY_RIGHT: _adjust(_selected, 1)
		KEY_MINUS, KEY_KP_SUBTRACT: _zoom(2.0)
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: _zoom(0.5)
		KEY_PAGEUP, KEY_PAGEDOWN:
			var step := maxi(1, int(_list.size.y) - _readings.get_line_height())
			_list.scroll_vertical += step if event.keycode == KEY_PAGEDOWN else -step
		KEY_P:
			if not event.echo: _pair()
		KEY_R:
			if not event.echo: _power()
		_: return
	get_viewport().set_input_as_handled()

func close() -> void:
	if _closing: return
	_closing = true
	if is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
	queue_free()

func _exit_tree() -> void:
	if not _closing and is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
