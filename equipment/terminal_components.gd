extends RefCounted
## Native controls shared by the vehicle and training terminals.

const FRAME = preload("res://equipment/terminal_panel.gd")
const PAGE_SPACING := 12
const ROW_HEIGHT := 32
const ROW_MARGIN := 8

static func label(parent: Node, text: String, color: Color = RVTerminalTheme.INK) -> Label:
	var result := Label.new()
	result.text = text
	result.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_theme_color_override("font_color", color)
	parent.add_child(result)
	return result

static func button(parent: Node, text: String, action: Callable, idle_hover: Color = Color.TRANSPARENT) -> Button:
	var result := Button.new()
	result.text = "[ " + text + " ]"
	result.custom_minimum_size.y = 40
	result.pressed.connect(action)
	parent.add_child(result)
	wire_button_focus(result, idle_hover)
	return result

## One list line: a name on the left and a short status on the right.
static func row(parent: Node, text: String, action: Callable, idle_hover: Color) -> Button:
	var result := Button.new()
	result.text = text
	result.alignment = HORIZONTAL_ALIGNMENT_LEFT
	result.custom_minimum_size.y = ROW_HEIGHT
	result.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	result.clip_text = true
	result.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	result.set_meta(&"compact", true)
	var status := Label.new()
	status.name = "Status"
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	status.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	result.add_child(status)
	status.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	status.offset_right = -ROW_MARGIN
	result.pressed.connect(action)
	parent.add_child(result)
	wire_button_focus(result, idle_hover)
	return result

static func update_row(control: Button, status: String, ink: Color, status_ink: Color, fill: Color = Color.TRANSPARENT) -> void:
	var label: Label = control.get_node("Status")
	if label.text != status:
		label.text = status
		control.remove_meta(&"look")
	tint(control, ink, fill, status_ink)

## Colors a button outside its focus state. Focus always keeps the amber highlight.
static func tint(control: BaseButton, ink: Color, fill: Color = Color.TRANSPARENT, status_ink: Color = RVTerminalTheme.DIM) -> void:
	var look := [ink, fill, status_ink]
	if control.get_meta(&"look", []) == look: return
	control.set_meta(&"look", look)
	_style_button(control, control.has_focus(), control.get_meta(&"hover", Color.TRANSPARENT))

static func wire_button_focus(control: BaseButton, idle_hover: Color) -> void:
	control.set_meta(&"hover", idle_hover)
	var apply_focus := func(button: BaseButton, focused: bool): _style_button(button, focused, idle_hover)
	control.focus_entered.connect(apply_focus.bind(control, true))
	control.focus_exited.connect(apply_focus.bind(control, false))
	_style_button(control, false, idle_hover)

static func _style_button(control: BaseButton, focused: bool, idle_hover: Color) -> void:
	var look: Array = control.get_meta(&"look", [RVTerminalTheme.INK, Color.TRANSPARENT, RVTerminalTheme.DIM])
	var status: Label = control.get_node_or_null("Status")
	if status: status.add_theme_color_override("font_color", RVTerminalTheme.BACKGROUND if focused else look[2])
	# Native hover and pressed styles can override the focused colors.
	for color in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		control.add_theme_color_override(color, RVTerminalTheme.BACKGROUND if focused else look[0])
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var fill: Color = idle_hover if state in ["hover", "hover_pressed"] and look[1] == Color.TRANSPARENT else look[1]
		var box := RVTerminalTheme.style(RVTerminalTheme.AMBER if focused else fill)
		if control.has_meta(&"compact"):
			box.content_margin_top = 2
			box.content_margin_bottom = 2
			if status and not status.text.is_empty(): box.content_margin_right = status.get_minimum_size().x + ROW_MARGIN * 2
		control.add_theme_stylebox_override(state, box)

static func panel(parent: Node, heading: String, spacing: int = 8) -> VBoxContainer:
	var frame := PanelContainer.new()
	frame.set_script(FRAME)
	frame.heading = heading
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(frame)
	return column(frame, spacing)

static func scroll_page(parent: Node) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	return scroll

static func column(parent: Node, spacing: int = PAGE_SPACING) -> VBoxContainer:
	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", spacing)
	parent.add_child(body)
	return body
