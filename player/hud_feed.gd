extends Control
## Transient notices and one optional supervisor order.
const MAX_LINES := 4
const FADE := 1.4
const RATE := 60.0
const ORDER_LIFE := 5.0
const ORDER_DIM := 0.65
var lines: Array[Dictionary] = []
var order: Dictionary = {}
var accept_dispatch_notices := true
var order_hidden := false:
	set(value):
		if order_hidden == value: return
		order_hidden = value
		queue_redraw()

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_BOTTOM_LEFT)
	position = Vector2(24, get_parent().size.y - 260)
	size = Vector2(570, 88)
	set_process(false)

func push(source: String, text: String, severity := "normal", lifetime := 9.0) -> void:
	if source == "DSP" and not accept_dispatch_notices: return
	var entry := {"source": source, "text": text, "severity": severity, "life": lifetime, "age": 0.0, "count": 1}
	for line in lines:
		if line.source == source and line.text == text and line.severity == severity:
			entry.count = line.count + 1
			lines.erase(line)
			break
	lines.append(entry)
	if lines.size() > MAX_LINES: lines.pop_front()
	set_process(true)
	queue_redraw()

func show_order(text: String) -> void:
	if order.get("text") == text: return
	order = {"source": "DSP", "text": text, "severity": "normal", "age": 0.0, "count": 1}
	set_process(true)
	queue_redraw()

func clear_order() -> void:
	order.clear()
	queue_redraw()

func _process(delta: float) -> void:
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		line.age += delta
		if line.age >= line.life + FADE: lines.remove_at(i)
	var aging_order: bool = not order.is_empty() and order.age < ORDER_LIFE + FADE
	if aging_order: order.age += delta
	set_process(not lines.is_empty() or aging_order)
	queue_redraw()

func _draw() -> void:
	var y := size.y - 5
	var has_order := not order_hidden and not order.is_empty()
	if has_order:
		_draw_line(order, y, lerpf(1.0, ORDER_DIM, clampf((order.age - ORDER_LIFE) / FADE, 0, 1)))
		y -= 22
	var first := maxi(0, lines.size() - MAX_LINES + int(has_order))
	for i in range(lines.size() - 1, first - 1, -1):
		var line := lines[i]
		var alpha := clampf(1.0 - (line.age - line.life) / FADE, 0, 1)
		_draw_line(line, y, alpha)
		y -= 22

func _draw_line(line: Dictionary, y: float, alpha: float) -> void:
	var ink := RVTerminalTheme.INK if line.source == "SYS" else RVTerminalTheme.NET
	var tone: Color = {"warn": RVTerminalTheme.WARN, "fault": RVTerminalTheme.FAULT, "info": RVTerminalTheme.INFO}.get(line.severity, ink)
	var text: String = line.text
	var n := floori(line.age * RATE)
	var suffix := " ×%d" % line.count if line.count > 1 else ""
	var shown := text.left(n) + ("█" if n < text.length() + 30 and line.count == 1 else suffix)
	var prefix: String = line.source + "  "
	var x := RVTerminalTheme.FONT.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	var width := RVTerminalTheme.FONT.get_string_size(text + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
	draw_rect(Rect2(0, y - 16, x + width + 22, 21), Color(0, 0, 0, .5 * alpha))
	draw_string(RVTerminalTheme.FONT, Vector2(6, y), prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(ink, alpha))
	draw_string(RVTerminalTheme.FONT, Vector2(6 + x, y), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(tone, alpha))
