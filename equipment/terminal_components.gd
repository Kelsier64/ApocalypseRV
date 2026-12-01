extends RefCounted
## Native controls shared by the vehicle and training terminals.

const FRAME = preload("res://equipment/terminal_panel.gd")
const PAGE_SPACING := 12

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

static func wire_button_focus(control: BaseButton, idle_hover: Color) -> void:
	var apply_focus := func(button: BaseButton, focused: bool): _style_button(button, focused, idle_hover)
	control.focus_entered.connect(apply_focus.bind(control, true))
	control.focus_exited.connect(apply_focus.bind(control, false))
	_style_button(control, false, idle_hover)

static func _style_button(control: BaseButton, focused: bool, idle_hover: Color) -> void:
	# Native hover and pressed styles can override the focused colors.
	for color in ["font_color", "font_focus_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		control.add_theme_color_override(color, RVTerminalTheme.BACKGROUND if focused else RVTerminalTheme.INK)
	for state in ["normal", "hover", "pressed", "hover_pressed"]:
		var fill := idle_hover if state in ["hover", "hover_pressed"] else Color.TRANSPARENT
		control.add_theme_stylebox_override(state, RVTerminalTheme.style(RVTerminalTheme.AMBER if focused else fill))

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
