extends Control
## Transient notices, paced in real seconds. They carry no time: the HUD never tells the hour.
const MAX_LINES := 4
const FADE := 1.4
const RATE := 60.0
var lines: Array[Dictionary] = []

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_BOTTOM_LEFT)
	position = Vector2(24, get_parent().size.y - 260)
	size = Vector2(570, 88)
	set_process(false)

func push(source: String, text: String, severity := "normal", lifetime := 9.0) -> void:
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

func _process(delta: float) -> void:
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		line.age += delta
		if line.age >= line.life + FADE: lines.remove_at(i)
	set_process(not lines.is_empty())
	queue_redraw()

func _draw() -> void:
	var y := size.y - 5
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		var alpha := clampf(1.0 - (line.age - line.life) / FADE, 0, 1)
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
		y -= 22
