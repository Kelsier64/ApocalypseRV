extends CanvasLayer
## Transparent, right-aligned guide. The interaction ray supplies the bindings.

const KEY_COLOR := Color.WHITE
const TEXT_OUTLINE := Color(0.025, 0.02, 0.015, 0.95)

var _layout: VBoxContainer
var _cap := StyleBoxFlat.new()
var _bindings: Dictionary = {}

func _ready() -> void:
	layer = 6
	hide()
	HUDVisibility.attach(self)
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	var right_edge := HBoxContainer.new()
	right_edge.alignment = BoxContainer.ALIGNMENT_END
	right_edge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(right_edge)
	right_edge.anchor_right = 1.0
	right_edge.offset_right = -28.0

	_layout = VBoxContainer.new()
	_layout.theme = RVTerminalTheme.hud(16)
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_layout.add_theme_constant_override("separation", 4)
	right_edge.add_child(_layout)
	_cap.bg_color = Color(0.04, 0.05, 0.06, 0.68)
	_cap.set_corner_radius_all(3)
	_cap.content_margin_left = 5
	_cap.content_margin_right = 5
	_cap.border_width_bottom = 1
	_cap.border_color = Color(1, 1, 1, 0.33)
	var layout := UILayout.attach(self, screen)
	var position_guide := func(logical_size: Vector2) -> void:
		# Keep optional guides within short viewports.
		var top := minf(logical_size.y * 0.25, logical_size.y - 465.0)
		right_edge.offset_top = top
		right_edge.offset_bottom = top
	layout.resized.connect(position_guide)
	position_guide.call(screen.size)

func present(bindings: Dictionary) -> void:
	if bindings.is_empty():
		hide()
		return
	show()
	if _bindings == bindings: return
	_bindings = bindings
	for row in _layout.get_children():
		_layout.remove_child(row)
		row.queue_free()
	# Prefer the aimed interaction, then the active tool. Placement keeps LMB first.
	var primary: String = bindings.keys()[0]
	for key in ["E", "Hold E", "LMB", "RMB"]:
		if bindings.has(key):
			primary = key
			break
	_add_row(primary, bindings[primary], RVTerminalTheme.WARN)
	for key: String in bindings:
		if key != primary: _add_row(key, bindings[key], KEY_COLOR)
	_add_row("J", "Hide", RVTerminalTheme.DIM)

func _add_row(key: String, action: String, ink: Color) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 9)
	_layout.add_child(row)
	var secondary := key == "J"
	row.add_child(_label(action, RVTerminalTheme.DIM if secondary else RVTerminalTheme.INK, 13 if secondary else 15))
	var cap := _label(key, ink, 14)
	cap.custom_minimum_size = Vector2(26, 20)
	cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cap.add_theme_stylebox_override("normal", _cap)
	row.add_child(cap)

func _label(text: String, ink: Color, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_font_size_override("outline_size", 2)
	label.add_theme_color_override("font_color", ink)
	label.add_theme_color_override("font_outline_color", TEXT_OUTLINE)
	return label
