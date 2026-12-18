extends Control
## All bands remain visible when the receiver is tuned to a single one.
signal tuned(band: int)
signal preview(band: int)

const BANDS := SignalSurvey.CHANNELS
const STEPS := 10
var _frame := {}
var _live := false
var _hover := 0

func _ready() -> void:
	custom_minimum_size.y = 68
	mouse_exited.connect(_set_hover.bind(0))

func show_frame(data: Dictionary, connected: bool) -> void:
	if is_same(data, _frame) and connected == _live: return
	_frame = data
	_live = connected
	if not connected: _set_hover(0)
	mouse_default_cursor_shape = CURSOR_POINTING_HAND if connected else CURSOR_ARROW
	queue_redraw()

func _set_hover(band: int) -> void:
	if band == _hover: return
	_hover = band
	preview.emit(band)
	queue_redraw()

func _gui_input(event: InputEvent) -> void:
	if not _live: return
	if event is InputEventMouse:
		_set_hover(1 + clampi(floori(event.position.x * BANDS / size.x), 0, BANDS - 1))
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		tuned.emit(_hover)
		accept_event()

func _draw() -> void:
	var pitch := size.x / BANDS
	var step := floorf((size.y - 28) / STEPS)
	for i in BANDS:
		var x := floorf(i * pitch)
		var selected: bool = not _frame.is_empty() and _frame.channel == i + 1
		var hover := _live and _hover == i + 1
		var ink := Color("88bcb0")
		if not _frame.is_empty() and (i + 1) in _frame.weak: ink = Color("647e74")
		if selected: ink = RVTerminalTheme.AMBER
		if not _live: ink = RVTerminalTheme.DIM
		var level := 0 if _frame.is_empty() else roundi(_frame.spectrum[i] * STEPS)
		if not _frame.is_empty() and _frame.spectrum[i] > 0: level = maxi(1, level)
		for j in STEPS:
			var color := ink if j < level else Color("27343e")
			if hover: color = color.lightened(0.24)
			draw_rect(Rect2(x + 5, (STEPS - 1 - j) * step, floorf(pitch) - 9, step - 2), color)
		var text := RVTerminalTheme.INK if level > 0 else RVTerminalTheme.DIM
		if selected or hover:
			draw_rect(Rect2(x + 2, size.y - 25, floorf(pitch) - 4, 25), ink)
			text = RVTerminalTheme.BACKGROUND
		draw_string(RVTerminalTheme.FONT, Vector2(x, size.y - 6), "%02d" % (i + 1), HORIZONTAL_ALIGNMENT_CENTER, floorf(pitch), 17, text)
