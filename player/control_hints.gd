extends CanvasLayer
## Right-aligned guide in the console font. The interaction ray supplies the bindings.
## Keys are reversed blocks, like the shortcut list of a terminal editor.

const MARGIN := 28.0
const PAD := Vector2(6, 4)

var _guide: PanelContainer
var _layout: VBoxContainer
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

	_guide = PanelContainer.new()
	_guide.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_guide.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_guide.add_theme_stylebox_override("panel", _block(RVTerminalTheme.GROUND, PAD))
	right_edge.add_child(_guide)
	_layout = VBoxContainer.new()
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_theme_constant_override("separation", 3)
	_guide.add_child(_layout)
	var layout := UILayout.attach(self, screen)
	# Laid out in font pixels, on whole screen pixels.
	var position_guide := func(logical_size: Vector2) -> void:
		var factor := scale.x
		var dot := RVTerminalTheme.dot(factor)
		# Keep optional guides within short viewports.
		var top := minf(logical_size.y * 0.25, logical_size.y - 465.0)
		var right := floorf((logical_size.x - MARGIN) * factor)
		var width := floorf(right / dot)
		right_edge.texture_filter = RVTerminalTheme.bitmap_filter(factor)
		right_edge.scale = Vector2.ONE * dot / factor
		right_edge.position = Vector2(right - width * dot, roundf(top * factor)) / factor
		right_edge.size = Vector2(width, 0)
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
		if key != primary: _add_row(key, bindings[key], RVTerminalTheme.DIM)
	_add_row("J", "Hide", RVTerminalTheme.BORDER)

func _add_row(key: String, action: String, fill: Color) -> void:
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", int(RVTerminalTheme.CELL.x))
	_layout.add_child(row)
	var secondary := key == "J"
	row.add_child(_label(action, RVTerminalTheme.DIM if secondary else RVTerminalTheme.INK))
	var cap := _label(key, RVTerminalTheme.DIM if secondary else Color.BLACK)
	cap.add_theme_stylebox_override("normal", _block(fill, Vector2(4, 0)))
	row.add_child(cap)

func _label(text: String, ink: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", RVTerminalTheme.bitmap())
	label.add_theme_font_size_override("font_size", int(RVTerminalTheme.CELL.y))
	label.add_theme_color_override("font_color", ink)
	return label

func _block(fill: Color, padding: Vector2) -> StyleBoxFlat:
	var block := StyleBoxFlat.new()
	block.bg_color = fill
	block.anti_aliasing = false
	block.content_margin_left = padding.x
	block.content_margin_right = padding.x
	block.content_margin_top = padding.y
	block.content_margin_bottom = padding.y
	return block
