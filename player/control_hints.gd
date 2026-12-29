extends CanvasLayer
## Right-aligned guide in the console font. The interaction ray supplies the bindings.
## Keys are reversed blocks, like the shortcut list of a terminal editor.

var _guide: PanelContainer
var _layout: VBoxContainer
var _bindings: Dictionary = {}
var _primary := ""

func _ready() -> void:
	layer = 6
	hide()
	HUDVisibility.attach(self)
	_guide = RVTerminalTheme.ground()
	# Keep optional guides within short viewports.
	RVTerminalTheme.right_edge(self, func(logical_size: Vector2) -> float:
		return minf(logical_size.y * 0.25, logical_size.y - 465.0)).add_child(_guide)
	_layout = VBoxContainer.new()
	_layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layout.add_theme_constant_override("separation", 3)
	_guide.add_child(_layout)

func present(bindings: Dictionary, preferred := "") -> void:
	if bindings.is_empty():
		_bindings = {}
		hide()
		return
	show()
	if _bindings == bindings and _primary == preferred: return
	_bindings = bindings
	_primary = preferred
	for row in _layout.get_children():
		_layout.remove_child(row)
		row.queue_free()
	# Prefer the aimed interaction, then the active tool. Placement keeps LMB first.
	var primary: String = bindings.keys()[0]
	for key in [preferred, "E", "Hold E", "LMB", "RMB"]:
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
	row.add_child(RVTerminalTheme.bitmap_label(action, RVTerminalTheme.DIM if secondary else RVTerminalTheme.INK))
	var cap := RVTerminalTheme.bitmap_label(key, RVTerminalTheme.DIM if secondary else Color.BLACK)
	cap.add_theme_stylebox_override("normal", RVTerminalTheme.block(fill, Vector2(4, 0)))
	row.add_child(cap)
