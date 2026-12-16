extends CanvasLayer
## Local controls. The receiver keeps sampling after this layer closes.
const Display := preload("res://props/survey_display.gd")
var tablet: SurveyTablet
var actor: Node3D
var display := Display.new()
var readout := Label.new()
var detail := Label.new()
var links: Button
var power: Button
var controls: Array[BaseButton] = []
var dials := {}
var _seat: Node
var _closing := false

func _button(parent: Control, title: String, action: Callable) -> Button:
	var b := Button.new()
	b.text = title
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size.y = 43
	b.add_theme_font_size_override("font_size", 17)
	b.add_theme_color_override("font_color", Display.INK)
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.bg_color = Color({"normal":"213f40", "hover":"34615a", "pressed":"183332", "disabled":"192c2d"}[state])
		style.set_corner_radius_all(5)
		b.add_theme_stylebox_override(state, style)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(action)
	parent.add_child(b)
	return b

func _ready() -> void:
	name = "SurveyPanel"
	layer = 51
	_seat = actor.seated_in
	var shade := ColorRect.new()
	add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.color = Color(0.01, 0.035, 0.04, 0.78)
	var center := CenterContainer.new()
	center.name = "Surface"
	shade.add_child(center)
	center.custom_minimum_size = Vector2(960, 660)
	center.size = center.custom_minimum_size
	var resize := func():
		var area := get_viewport().get_visible_rect().size
		center.scale = Vector2.ONE * minf(area.x / center.size.x, area.y / center.size.y) * 0.9
		center.position = (area - center.size * center.scale) * 0.5
	get_viewport().size_changed.connect(resize)
	center.tree_exiting.connect(func(): get_viewport().size_changed.disconnect(resize))
	resize.call()
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 22)
	var background := PanelContainer.new()
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color("0e2426")
	panel_style.border_color = Color("446560")
	panel_style.set_border_width_all(2)
	panel_style.set_corner_radius_all(12)
	panel_style.set_content_margin_all(22.0)
	background.add_theme_stylebox_override("panel", panel_style)
	center.add_child(background)
	background.add_child(box)
	var side := 592.0
	display.custom_minimum_size = Vector2.ONE * side
	box.add_child(display)
	display.gui_input.connect(_map_input)
	var col := VBoxContainer.new()
	box.add_child(col)
	col.custom_minimum_size.x = 284
	col.add_theme_constant_override("separation", 13)
	var title := Label.new()
	title.text = "FIELD SURVEY    /    RX"
	title.add_theme_font_size_override("font_size", 23)
	title.modulate = Display.INK
	col.add_child(title)
	col.add_child(readout)
	readout.modulate = Display.GOLD
	for dial in ["Bearing", "Sector", "Gain", "Channel"]:
		var row := HBoxContainer.new()
		col.add_child(row)
		controls.append(_button(row, "−", _adjust.bind(dial, -1)))
		var label := Label.new()
		row.add_child(label)
		label.custom_minimum_size.x = 168
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		dials[dial] = label
		controls.append(_button(row, "+", _adjust.bind(dial, 1)))
	var row := HBoxContainer.new()
	col.add_child(row)
	_button(row, "Zoom in", _zoom.bind(0.5))
	_button(row, "Zoom out", _zoom.bind(2.0))
	detail.text = "Select map to add or clear a pin.\nClick bars to select a channel.\nLines show bearings. Rings mark fixes."
	detail.add_theme_font_size_override("font_size", 15)
	detail.modulate = Color("a2c8c4")
	col.add_child(detail)
	var devices := HBoxContainer.new()
	col.add_child(devices)
	links = _button(devices, "Pair RV", _pair)
	power = _button(devices, "Standby", _power)
	_button(col, "Close    /    RMB", close)
	actor.grab_started.connect(close)

func _zoom(factor: float) -> void:
	display.scale_m = clampf(display.scale_m * factor, 125, 4000)
	display.queue_redraw()

func _map_input(event: InputEvent) -> void:
	if not event is InputEventMouseButton: return
	tablet.refresh()
	if not tablet.live or not is_instance_valid(tablet.receiver) or display.frame.is_empty(): return
	if event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var ratio: Vector2 = event.position / display.size
		if ratio.y > 0.91 and ratio.x >= 0.51 and ratio.x < 0.96:
			var band := 1 + floori((ratio.x - 0.51) * SignalSurvey.CHANNELS / 0.45)
			var s := tablet.receiver.survey
			s.channel = 0 if s.channel == band else band
		elif event.position.distance_to(display.center) <= display.radius:
			tablet.receiver.survey.mark(display.to_world(event.position), 14 * display.scale_m / display.radius)

func _power() -> void:
	tablet.refresh()
	if is_instance_valid(tablet.receiver):
		tablet.receiver.set_enabled(not tablet.receiver.enabled)
		tablet.refresh()

func _pair() -> void:
	tablet.pair(tablet.nearby(SurveyTablet.PAIR))

func _adjust(dial: String, step: int) -> void:
	tablet.refresh()
	if not tablet.live: return
	var s := tablet.receiver.survey
	match dial:
		"Bearing": s.azimuth = wrapf(s.azimuth + step * 5.0, 0, 360)
		"Sector": s.width = clampf(s.width * pow(2, step), 30, 120)
		"Gain": s.gain = clampf(s.gain + step * 5, 0, 100)
		"Channel": s.channel = posmod(s.channel + step, SignalSurvey.CHANNELS + 1)

func _process(_delta: float) -> void:
	if _closing: return
	if not is_instance_valid(actor) or not is_instance_valid(tablet) or not actor.in_ui_mode or actor.is_player_dead or actor.is_grabbed() or not actor.can_use_hands() or actor.seated_in != _seat:
		close()
		return
	if (tablet.presentation_only and actor.held_item_node != tablet) or (not tablet.presentation_only and (not tablet.is_fixed or actor.global_position.distance_to(tablet.global_position) > 4)):
		close()
		return
	var f: Dictionary = tablet.record.frame
	display.show_frame(f, tablet.live)
	var state := "UNPAIRED" if tablet.record.vehicle.is_empty() else "LINK LOST"
	if is_instance_valid(tablet.receiver):
		state = "ACQUIRING" if tablet.receiver.powered and tablet.receiver.enabled else "RECEIVER OFF"
	if tablet.live: state = "LIVE    /    %d signals" % f.rays.size()
	readout.text = state
	for b in controls: b.disabled = not tablet.live
	links.disabled = not is_instance_valid(tablet.nearby(SurveyTablet.PAIR))
	links.text = "Pair nearest"
	power.disabled = not is_instance_valid(tablet.receiver)
	power.text = "Start RX" if not power.disabled and not tablet.receiver.enabled else "Standby"
	for dial in dials: dials[dial].text = dial + "   —"
	if f.is_empty(): return
	dials.Bearing.text = "Bearing    %03d°" % f.azimuth
	dials.Sector.text = "Sector    %d°" % f.width
	dials.Gain.text = "Gain    %d%%" % f.gain
	dials.Channel.text = "Channel    " + ("WIDE" if f.channel == 0 else "%02d" % f.channel)
	var cursor := display.get_local_mouse_position()
	var note := "Select map to add or clear a pin."
	for fix in f.fixes:
		if cursor.distance_to(display._project(fix.point)) < 13:
			note = ("Visited    " if fix.visited else "Last fix    ") + fix.stamp
	detail.text = note + "\nClick bars to select a channel.\nLines show bearings. Rings mark fixes."

func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("use_held_item"):
		get_viewport().set_input_as_handled()
		close()

func close() -> void:
	if _closing: return
	_closing = true
	if is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
	queue_free()

func _exit_tree() -> void:
	if not _closing and is_instance_valid(actor) and actor.in_ui_mode: actor.exit_ui_mode()
