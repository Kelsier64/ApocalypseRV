extends CanvasLayer
## The receiver keeps sampling after this local terminal closes.
const UI := preload("res://equipment/terminal_components.gd")
const Display := preload("res://props/survey_display.gd")
const Spectrum := preload("res://props/survey_spectrum.gd")
const SURFACE := Vector2(1140, 680)
const BEARING_STEP := 5.0
const ZOOM_STEP := 1.25
const CENTER_SNAP_PX := 12.0
const TUNING := -1
const PAGE_SIZE := 2
const DIALS := ["Bearing", "Sector", "Gain"]
const HOVER := Color("26333c")

var tablet: SurveyTablet
var actor: Node3D
var display := Display.new()
var spectrum: Spectrum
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
var _signal_frame: PanelContainer
var _previous: Button
var _next: Button
var _readings: Array[Button] = []
var _first := 0
var _keys: Label
var _center_button: Button
var _snap_ready := false
var _links: Button
var _power_button: Button
var _seat: Node
var _closing := false
var _link_poll := 0.0
var _dragging := false
var _pressed := false
var _start := Vector2.ZERO
var _brush_start := Vector2.ZERO
var _brush_last := Vector2.ZERO
var _sweeping := false
var _erased := false
var _chart: SignalSurvey.Chart
var _vertices: Array[Vector2] = [] # The line being drawn, starting point first.
var _scan: Button
var _battery: Label
var _progress: Label
var _demo := false

func _ready() -> void:
	name = "SurveyPanel"
	layer = 51
	_seat = actor.seated_in
	_demo = not tablet.demo_station_id.is_empty()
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
	var plot := UI.panel(middle, "Field plot", 0)
	plot.get_parent().custom_minimum_size.x = 712
	display.expanded = true
	display.size_flags_vertical = Control.SIZE_EXPAND_FILL
	plot.add_child(display)
	display.gui_input.connect(_demo_map_input if _demo else _map_input)
	display.mouse_exited.connect(_leave_map)
	get_window().focus_exited.connect(_cancel_gesture)
	if _demo:
		_build_demo_controls(body, middle)
	else:
		_build_survey_controls(body, middle, plot)
	actor.grab_started.connect(close)
	tablet.operator = self
	tablet.refresh()
	_refresh(true)

func _build_demo_controls(body: Control, middle: Control) -> void:
	var right := UI.column(middle, 0)
	right.custom_minimum_size.x = 380
	_build_tuner(_section(right, "Receiver"))
	_hint = UI.label(right, "", RVTerminalTheme.AMBER)
	_hint.custom_minimum_size.y = 66
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	body.add_child(bar)
	_table_line(bar, "Left / Right or drag to turn", RVTerminalTheme.CYAN)
	_button(bar, "Esc Close", close)

func _build_survey_controls(body: Control, middle: Control, plot: Control) -> void:
	spectrum = Spectrum.new()
	var tools := HBoxContainer.new()
	plot.add_child(tools)
	_legend = _table_line(tools, "", RVTerminalTheme.DIM)
	# Long hover readouts must clip, or the plot widens and the map shifts under the cursor.
	_legend.clip_text = true
	_legend.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_button(tools, "-", _zoom.bind(ZOOM_STEP))
	var zoom := _table_line(tools, "Zoom", RVTerminalTheme.INK)
	zoom.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_button(tools, "+", _zoom.bind(1.0 / ZOOM_STEP))
	var right := UI.column(middle, 0)
	right.custom_minimum_size.x = 380
	right.size_flags_horizontal = Control.SIZE_SHRINK_END
	_build_tuner(_section(right, "Receiver"))
	var bands := _section(right, "Spectrum")
	bands.add_child(spectrum)
	spectrum.tuned.connect(_tune)
	spectrum.selected.connect(_select.bind(TUNING))
	spectrum.audio_toggled.connect(_toggle_audio)
	var log_row := HBoxContainer.new()
	bands.add_child(log_row)
	_hint = _table_line(log_row, "", RVTerminalTheme.AMBER)
	_record = _button(log_row, "Enter Log", _log_bearing)
	_record.add_theme_stylebox_override("normal", RVTerminalTheme.style(RVTerminalTheme.AMBER, 2))
	_record.add_theme_color_override("font_color", RVTerminalTheme.BACKGROUND)
	var signals := _section(right, "Bearing log")
	_signal_frame = signals.get_parent()
	_signal_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_signal_frame.gui_input.connect(_signal_input)
	var headings := HBoxContainer.new()
	signals.add_child(headings)
	_table_line(headings, " MHz      BRG        RANGE", RVTerminalTheme.DIM)
	_previous = _button(headings, "↑", _scroll_signals.bind(-1))
	_next = _button(headings, "↓", _scroll_signals.bind(1))
	for button in [_previous, _next]:
		button.text = "↑" if button == _previous else "↓"
		button.custom_minimum_size = Vector2(30, 21)
		button.add_theme_font_size_override("font_size", 14)
	for i in PAGE_SIZE:
		var entry := _button(signals, "", _recall.bind(i))
		entry.alignment = HORIZONTAL_ALIGNMENT_LEFT
		entry.custom_minimum_size.y = 22
		entry.add_theme_font_size_override("font_size", 15)
		entry.add_theme_color_override("font_color", RVTerminalTheme.AMBER)
		entry.gui_input.connect(_signal_input)
		_readings.append(entry)
	var scanner := _section(right, "Terrain scanner")
	var row := HBoxContainer.new()
	scanner.add_child(row)
	_scan = _button(row, "S Scan -%d" % SurveyAntenna.SCAN_COST, _scan_ground)
	_progress = _table_line(row, "", RVTerminalTheme.GREEN)
	_progress.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_progress.add_theme_font_size_override("font_size", 14)
	_battery = _table_line(row, "", RVTerminalTheme.CYAN)
	_battery.size_flags_horizontal = Control.SIZE_SHRINK_END
	_build_footer(body)

func _section(parent: Control, title: String) -> VBoxContainer:
	var column := UI.panel(parent, title, 0)
	var frame := column.get_parent() as PanelContainer
	var padding := frame.get_theme_stylebox("panel").duplicate() as StyleBoxEmpty
	padding.content_margin_top = 27
	padding.content_margin_bottom = 15
	frame.add_theme_stylebox_override("panel", padding)
	return column

func _build_header(body: Control) -> void:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size.y = 36
	bar.add_theme_constant_override("separation", 24)
	body.add_child(bar)
	var title := UI.label(bar, " ▂▄▆█  RADAR ", RVTerminalTheme.BACKGROUND)
	title.add_theme_stylebox_override("normal", RVTerminalTheme.style(RVTerminalTheme.CYAN, 2))
	title.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	if _demo: return
	_totals = UI.label(bar, "")
	_status = UI.label(bar, "")
	_status.autowrap_mode = TextServer.AUTOWRAP_OFF
	_status.size_flags_horizontal = Control.SIZE_SHRINK_END
	_time = UI.label(bar, "", RVTerminalTheme.DIM)
	_time.autowrap_mode = TextServer.AUTOWRAP_OFF
	_time.size_flags_horizontal = Control.SIZE_SHRINK_END

func _table_line(parent: Control, value: String, color: Color) -> Label:
	var line := UI.label(parent, value, color)
	line.add_theme_font_size_override("font_size", 16)
	line.autowrap_mode = TextServer.AUTOWRAP_OFF
	return line

func _button(parent: Control, text: String, action: Callable) -> Button:
	var button := UI.button(parent, text, action, HOVER)
	button.focus_mode = Control.FOCUS_NONE
	button.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	button.add_theme_font_size_override("font_size", 17)
	button.custom_minimum_size.y = 29
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := button.get_theme_stylebox(state).duplicate() as StyleBoxFlat
		style.content_margin_top = 2
		style.content_margin_bottom = 2
		button.add_theme_stylebox_override(state, style)
	return button

func _build_tuner(parent: Control) -> void:
	for i in (1 if _demo else DIALS.size()):
		var row := PanelContainer.new()
		_rows.append(row)
		parent.add_child(row)
		var cells := HBoxContainer.new()
		row.add_child(cells)
		cells.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.gui_input.connect(_row_input.bind(i))
		_labels.append(_table_line(cells, "", RVTerminalTheme.INK))
		controls.append(_button(cells, "<", _adjust.bind(i, -1)))
		var value := _table_line(cells, "----", RVTerminalTheme.CYAN)
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		value.custom_minimum_size.x = 76
		value.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		_values.append(value)
		controls.append(_button(cells, ">", _adjust.bind(i, 1)))

func _build_footer(body: Control) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	body.add_child(bar)
	_keys = _table_line(bar, "", RVTerminalTheme.CYAN)
	_center_button = _button(bar, "H Center RV", _center_chart)
	_links = _button(bar, "P Pair", _pair)
	_power_button = _button(bar, "R Standby", _power)
	_power_button.custom_minimum_size.x = 168
	_button(bar, "Esc Close", close)

func _near_center() -> bool:
	return display.center.distance_to(display.size * 0.5) <= CENTER_SNAP_PX

func _preview_center(ready_to_snap: bool) -> void:
	if _snap_ready == ready_to_snap: return
	_snap_ready = ready_to_snap
	var style := _center_button.get_theme_stylebox("normal") as StyleBoxFlat
	style.bg_color = Display.SECTOR if _snap_ready else Color.TRANSPARENT
	_center_button.add_theme_color_override("font_color", Display.FOCUS if _snap_ready else RVTerminalTheme.INK)

func _center_chart() -> void:
	_preview_center(false)
	display.center_on_rv()

func _scan_ground() -> void:
	tablet.refresh()
	if tablet.live and tablet.receiver.start_scan(): tablet.refresh()
	_refresh()

func _refresh_scanner() -> void:
	# Disabling a Button cancels a held mouse press, even if immediately re-enabled.
	if not tablet.live:
		_scan.disabled = true
		_battery.text = "BAT --"
		_progress.text = "Offline"
		return
	var antenna := tablet.receiver
	var rv := antenna.get_connected_rv() as Chassis
	_battery.text = "BAT %d" % rv.current_power
	var blocker := antenna.scan_blocker()
	_scan.disabled = not blocker.is_empty()
	if antenna.scanning:
		_progress.text = "SCAN %3d%%" % floori(100.0 * antenna.frame.scan_radius / SurveyAntenna.Terrain.RANGE)
	elif not blocker.is_empty(): _progress.text = blocker
	elif antenna.scan_status == "Survey complete": _progress.text = "Complete"
	elif antenna.scan_status == "Scan unavailable": _progress.text = "Unavailable"
	elif not antenna.scan_status.is_empty(): _progress.text = antenna.scan_status
	else: _progress.text = "%d m  %d s" % [SurveyAntenna.Terrain.RANGE, SurveyAntenna.SCAN_SECONDS]

func _highlight() -> void:
	if not _demo:
		_keys.text = "←→ Digit  ↑↓ Tune  0–9 Input  B Receiver" if _selected == TUNING else "↑↓ Select  ←→ Adjust  T Tune  Ctrl+Z Undo"
	for i in _rows.size():
		var selected := i == _selected and tablet.live
		var fill := RVTerminalTheme.AMBER if selected else Color.TRANSPARENT
		var ink := RVTerminalTheme.INK if tablet.live else RVTerminalTheme.DIM
		var tone := RVTerminalTheme.BACKGROUND if selected else ink
		_rows[i].add_theme_stylebox_override("panel", RVTerminalTheme.style(fill, 0))
		_labels[i].text = ("> " if selected else "  ") + DIALS[i]
		_labels[i].add_theme_color_override("font_color", tone)
		_values[i].add_theme_color_override("font_color", tone if selected or not tablet.live else RVTerminalTheme.CYAN)
		for button in [controls[2 * i], controls[2 * i + 1]]:
			button.disabled = not tablet.live
			button.add_theme_color_override("font_color", tone)
			button.add_theme_color_override("font_hover_color", RVTerminalTheme.CYAN)

func _select(index: int) -> void:
	if index != _selected:
		_selected = index
		_highlight()
		spectrum.show_frame(display.frame, tablet.live, index == TUNING, tablet.listening())

func _row_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_select(index)

func _zoom(factor: float) -> void:
	_preview_center(false)
	display.set_view(display.offset, display.scale_m * factor)

func _leave_map() -> void:
	display.pointer = Vector2.INF
	display.queue_redraw()

func _cancel_gesture() -> void:
	_pressed = false
	display.brushing = false
	_end_line()
	_leave_map()

func _start_line(point: Vector2) -> void:
	_vertices.clear()
	_vertices.append(point)
	display.anchor = point
	display.drawing = true
	display.queue_redraw()

func _end_line() -> void:
	_vertices.clear()
	display.anchor = Vector2.INF
	display.drawing = false
	display.queue_redraw()

func _undo_vertex() -> void:
	if _vertices.size() < 2 or not _chart.undo():
		_end_line()
		return
	_vertices.pop_back()
	display.anchor = _vertices.back()
	_publish_chart()

func _publish_chart() -> void:
	tablet.receiver.publish_chart()
	tablet.refresh()
	_refresh()

# Clicking the last point again finishes the line.
func _vertex(pixel: Vector2) -> void:
	var point := display.snap_point(pixel)
	if display.anchor.distance_to(point) < display.metres(2):
		_end_line()
		return
	if _chart.connect_points(display.anchor, point):
		_vertices.append(point)
		_publish_chart()
	display.anchor = point
	display.queue_redraw()

func _map_click(pixel: Vector2) -> void:
	if display.drawing:
		_vertex(pixel)
		return
	var hit := display.hit_point(pixel)
	if hit.is_finite():
		_start_line(hit)
	else:
		_chart.mark(display.to_world(pixel))
		_publish_chart()

func _brush_move(pixel: Vector2) -> void:
	if not _sweeping and pixel.distance_to(_brush_start) < 5: return
	_sweeping = true
	if _chart.erase_trail(_brush_last, display.to_world(pixel), display.metres(Display.BRUSH_PX), not _erased):
		_erased = true
		_publish_chart()
	_brush_last = display.to_world(pixel)

func _brush_button(event: InputEventMouseButton) -> void:
	if event.pressed:
		display.brushing = true
		_brush_start = event.position
		_brush_last = display.to_world(event.position)
		_sweeping = false
		_erased = false
	elif display.brushing:
		if not event.canceled:
			_brush_move(event.position)
			if not _sweeping:
				if _chart.erase_note(_brush_last, display.metres(Display.HIT_PX)) or _chart.erase_trail(
						_brush_last, _brush_last, display.metres(Display.BRUSH_PX), true):
					_publish_chart()
		display.brushing = false
	display.queue_redraw()

func _map_input(event: InputEvent) -> void:
	if not event is InputEventMouse: return
	var inside := Rect2(Vector2.ZERO, display.size).has_point(event.position)
	display.pointer = event.position if inside else Vector2.INF
	display.queue_redraw()
	if event is InputEventMouseMotion:
		if display.brushing:
			if not inside:
				display.brushing = false
			elif event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
				_brush_move(event.position)
			return
		if event.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			# Only a drag crossing inward can arm the snap. Zoom and small nudges cannot.
			var was_outside := not _near_center()
			display.set_view(display.offset - event.relative * display.scale_m / display.radius, display.scale_m)
			_preview_center(_near_center() and (was_outside or _snap_ready))
		elif _pressed and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_dragging = _dragging or event.position.distance_to(_start) >= 5
			if _dragging: _aim(event.position)
		return
	if not event is InputEventMouseButton: return
	if event.button_index == MOUSE_BUTTON_RIGHT:
		# Right click finishes a line in progress and never deletes at the same time.
		if display.drawing:
			if event.pressed: _end_line()
			return
		tablet.refresh()
		if tablet.live and _chart == tablet.receiver.survey.chart and inside:
			_brush_button(event)
		else:
			display.brushing = false
		return
	if display.brushing: return
	if event.button_index == MOUSE_BUTTON_MIDDLE:
		if not event.pressed and not event.canceled and _snap_ready and _near_center():
			_center_chart()
		else:
			_preview_center(false)
	elif event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_start = event.position
			_pressed = true
			_dragging = false
		else:
			tablet.refresh()
			if _pressed and inside and not event.canceled and not _dragging and tablet.live and _chart == tablet.receiver.survey.chart:
				_map_click(event.position)
			_pressed = false
	elif event.pressed:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP: _zoom(1.0 / ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN: _zoom(ZOOM_STEP)

func _demo_map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		_pressed = event.pressed
	elif event is InputEventMouseMotion and _pressed and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
		_aim(event.position)

func _aim(pixel: Vector2) -> void:
	if not tablet.live or not is_instance_valid(tablet.receiver): return
	var angle := rad_to_deg(Vector2.UP.angle_to(pixel - display.center))
	var bearing := wrapf(snappedf(angle, BEARING_STEP), 0, 360)
	if bearing == tablet.receiver.survey.azimuth: return
	_select(0)
	tablet.receiver.survey.azimuth = bearing
	_retune()

func _tune(frequency: int) -> void:
	tablet.refresh()
	if not tablet.live: return
	_select(TUNING)
	var s := tablet.receiver.survey
	var value := clampi(frequency, SignalSurvey.MIN_FREQ, SignalSurvey.MAX_FREQ)
	if s.frequency == value: return
	s.frequency = value
	_retune()

func _recall(index: int) -> void:
	var entries: Array = display.frame.get("entries", [])
	if _first + index >= entries.size(): return
	spectrum.select_digit(3)
	_tune(entries[_first + index].frequency)

func _retune() -> void:
	tablet.receiver.retune()
	tablet.refresh()
	_refresh()

func _power() -> void:
	tablet.refresh()
	if is_instance_valid(tablet.receiver):
		tablet.receiver.set_enabled(not tablet.receiver.enabled)
		tablet.refresh()
		_refresh()

func _toggle_audio() -> void:
	tablet.toggle_audio()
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
		"Bearing": s.azimuth = wrapf(s.azimuth + step * BEARING_STEP, 0, 360)
		"Sector": s.width = clampf(s.width * pow(2, step), 30, 120)
		"Gain": s.gain = clampf(s.gain + step * 5, 0, 100)
	_retune()

func _log_bearing() -> void:
	tablet.refresh()
	if not tablet.live: return
	if _demo and not _demo_can_log(): return
	if tablet.receiver.survey.log_bearing():
		_first = 0
		_retune()

func _signal_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton or not event.pressed: return
	match event.button_index:
		MOUSE_BUTTON_WHEEL_UP: _scroll_signals(-1)
		MOUSE_BUTTON_WHEEL_DOWN: _scroll_signals(1)
		_: return
	_signal_frame.accept_event()

func _scroll_signals(delta: int) -> void:
	var entries: Array = display.frame.get("entries", [])
	var total := entries.size()
	_first = clampi(_first + delta, 0, maxi(0, total - PAGE_SIZE))
	_previous.visible = total > PAGE_SIZE
	_next.visible = total > PAGE_SIZE
	_previous.disabled = _first == 0
	_next.disabled = _first + PAGE_SIZE >= total
	_signal_frame.trailing = "%02d–%02d/%02d" % [_first + 1, _first + PAGE_SIZE, total] if total > PAGE_SIZE else ""
	for i in PAGE_SIZE:
		var button := _readings[i]
		button.disabled = not tablet.live or _first + i >= total
		if _first + i >= total:
			button.text = "---.--   ---°       --       --"
			continue
		var entry: Dictionary = entries[_first + i]
		var bearing := posmod(roundi(rad_to_deg(entry.angle)), 360)
		var error := ceili(rad_to_deg(entry.spread) - 0.00001)
		var distance := "--"
		var status := "1 LOG" if entry.count == 1 else "%d LOGS" % entry.count
		if entry.point.is_finite():
			distance = "~%dm" % snappedf(display.frame.origin.distance_to(entry.point), 10.0)
			status = "FIX"
		button.text = "%.2f   %03d° ±%d°   %-7s %s" % [entry.frequency / 100.0, bearing, error, distance, status]

func _refresh(first := false) -> void:
	var f: Dictionary = tablet.record.frame
	if _demo:
		if first or display.live != tablet.live: _highlight()
		display.show_frame(f, tablet.live)
		_refresh_demo(f)
		return
	var chart := tablet.receiver.survey.chart if tablet.live else null
	if _chart != chart:
		_cancel_gesture()
		_chart = chart
	if first or display.live != tablet.live: _highlight()
	display.show_frame(f, tablet.live)
	spectrum.show_frame(f, tablet.live, _selected == TUNING, tablet.listening())
	_refresh_scanner()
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
	_scroll_signals(0)
	_record.disabled = not tablet.live or not f.can_log
	_hint.text = f.hint if tablet.live else "Receiver offline"
	_hint.add_theme_color_override("font_color", RVTerminalTheme.AMBER if _record.disabled else RVTerminalTheme.GREEN)
	if f.is_empty():
		_totals.text = ""
		for value in _values: value.text = "----"
		return
	_totals.text = "%02d %s   %02d %s" % [
		f.log_count, "LOG" if f.log_count == 1 else "LOGS",
		f.fixes.size(), "FIX" if f.fixes.size() == 1 else "FIXES"]

	_values[0].text = "%03d°" % f.azimuth
	_values[1].text = "%d°" % f.width
	_values[2].text = "%d%%" % f.gain

func _demo_can_log() -> bool:
	var f: Dictionary = tablet.record.frame
	return tablet.live and f.get("can_log", false) and f.get("heard") == tablet.demo_station_id \
		and not tablet.receiver.survey.fixes.has(tablet.demo_station_id)

func _refresh_demo(frame: Dictionary) -> void:
	_values[0].text = "%03d°" % frame.azimuth if not frame.is_empty() else "----"
	var located := tablet.live and tablet.receiver.survey.fixes.has(tablet.demo_station_id)
	var ready := _demo_can_log()
	if located: _hint.text = "Station %s located. Press Esc to close." % tablet.demo_station_code
	elif ready: _hint.text = "Signal locked. Press Enter to log."
	else: _hint.text = "Turn the radar south until the signal locks." if tablet.live else "Receiver offline"
	_hint.add_theme_color_override("font_color", RVTerminalTheme.GREEN if located or ready else RVTerminalTheme.AMBER)

func _update_legend() -> void:
	var f := display.frame
	if f.is_empty():
		_legend.text = "Pair a nearby roof receiver." if tablet.record.vehicle.is_empty() else "No recorded data"
		return
	var cursor := display.get_local_mouse_position()
	if Rect2(Vector2.ZERO, display.size).has_point(cursor):
		for fix in f.fixes:
			if cursor.distance_to(display._project(fix.point)) < 13:
				_legend.text = ("Visited   " if fix.visited else "Fix ±%d m   " % ceili(fix.radius)) + fix.stamp
				return
		for site: Dictionary in f.get("records", []):
			if cursor.distance_to(display._project(site.point)) < 13:
				_legend.text = "Old record   %s   %s from RV" % [site.name, SignalSurvey.Chart.distance_text(site.point.distance_to(f.origin))]
				return
		var length := -1.0 if display.drawing else display.line_length_at(cursor)
		if length >= 0:
			_legend.text = "Line   " + SignalSurvey.Chart.distance_text(length)
			return
		var d := cursor - display.center
		var angle := posmod(roundi(rad_to_deg(Vector2.UP.angle_to(d))), 360)
		var point := display.to_world(cursor)
		_legend.text = "%03d°   %4d m from RV%s" % [angle, d.length() * display.scale_m / display.radius, display.ground.elevation(point)]
		return
	if not f.regions.is_empty():
		var region: Dictionary = f.regions[0]
		var bound := "Range unknown" if region.count == 1 else "Within ~%d m" % ceili(region.radius)
		_legend.text = "%.2f MHz   %02d logged   %s" % [f.frequency / 100.0, region.count, bound]
		return
	_legend.text = "NORTH UP   %03d°   %d m" % [f.azimuth, display.scale_m]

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
	if not _demo: _update_legend()

func _input(event: InputEvent) -> void:
	if _closing: return
	if _demo:
		if event.is_action_pressed("ui_cancel"):
			close()
		elif event is InputEventKey and event.pressed:
			match event.keycode:
				KEY_LEFT: _adjust(0, -1)
				KEY_RIGHT: _adjust(0, 1)
				KEY_ENTER, KEY_KP_ENTER:
					if not event.echo: _log_bearing()
				_: return
		else: return
		get_viewport().set_input_as_handled()
		return
	# Let the plot receive right clicks before the usual item shortcut closes us.
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		var pixel: Vector2 = display.get_global_transform_with_canvas().affine_inverse() * event.position
		if Rect2(Vector2.ZERO, display.size).has_point(pixel): return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("use_held_item"):
		get_viewport().set_input_as_handled()
		if display.drawing: _end_line()
		else: close()
		return
	if not event is InputEventKey or not event.pressed: return
	match event.keycode:
		KEY_Z:
			if not event.ctrl_pressed: return
			if not event.echo and not display.brushing:
				tablet.refresh()
				if tablet.live and _chart == tablet.receiver.survey.chart:
					if display.drawing: _undo_vertex()
					elif _chart.undo(): _publish_chart()
		KEY_S:
			if not event.echo: _scan_ground()
		KEY_H: _center_chart()
		KEY_ENTER, KEY_KP_ENTER:
			if not event.echo: _log_bearing()
		KEY_T: _select(TUNING)
		KEY_B: _select(0)
		KEY_UP, KEY_DOWN:
			var direction := 1 if event.keycode == KEY_UP else -1
			if _selected == TUNING: spectrum.step(direction)
			else: _select(posmod(_selected - direction, DIALS.size()))
		KEY_LEFT, KEY_RIGHT:
			var direction := -1 if event.keycode == KEY_LEFT else 1
			if _selected == TUNING: spectrum.select_digit(spectrum.digit + direction)
			else: _adjust(_selected, direction)
		KEY_MINUS, KEY_KP_SUBTRACT: _zoom(ZOOM_STEP)
		KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: _zoom(1.0 / ZOOM_STEP)
		KEY_PAGEUP: _scroll_signals(-PAGE_SIZE)
		KEY_PAGEDOWN: _scroll_signals(PAGE_SIZE)
		KEY_P:
			if not event.echo: _pair()
		KEY_R:
			if not event.echo: _power()
		_:
			if event.keycode >= KEY_0 and event.keycode <= KEY_9:
				spectrum.type_number(event.keycode - KEY_0)
			elif event.keycode >= KEY_KP_0 and event.keycode <= KEY_KP_9:
				spectrum.type_number(event.keycode - KEY_KP_0)
			else: return
	get_viewport().set_input_as_handled()

func _release() -> void:
	if is_instance_valid(tablet) and tablet.operator == self:
		tablet.operator = null
		if tablet.is_inside_tree(): tablet.refresh()

func close() -> void:
	if _closing: return
	_closing = true
	_release()
	if is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
	queue_free()

func _exit_tree() -> void:
	_release()
	if not _closing and is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
