extends Control
## Transient notices. The game clock stamps events, real seconds pace the text.
const MAX_LINES := 4
const FADE := 1.4
const RATE := 60.0
const PIN_BRIGHT := 9.0 ## Seconds before a pinned line dims.
const PIN_DIM := 0.55
var lines: Array[Dictionary] = []
var pinned: Dictionary = {} ## One open record under the notices. It stays until unpin().

func _ready() -> void:
	mouse_filter = MOUSE_FILTER_IGNORE
	set_anchors_preset(PRESET_BOTTOM_LEFT)
	position = Vector2(24, get_parent().size.y - 260)
	size = Vector2(570, 88)
	set_process(false)

func _stamp() -> String:
	var world := get_tree().current_scene
	var clock := world.get_node_or_null("WorldClock") as WorldClock if world else null
	if not clock: return ""
	var minutes := floori(clock.hour_of_day() * 60)
	return "D%d %02d:%02d" % [clock.day_number(), floori(minutes / 60.0), minutes % 60]

func push(source: String, text: String, severity := "normal", lifetime := 9.0) -> void:
	var entry := {"source": source, "text": text, "severity": severity, "life": lifetime,
		"age": 0.0, "count": 1, "stamp": _stamp() if is_inside_tree() else ""}
	for line in lines:
		if line.source == source and line.text == text and line.severity == severity:
			entry.count = line.count + 1
			lines.erase(line)
			break
	lines.append(entry)
	if lines.size() > MAX_LINES: lines.pop_front()
	set_process(true)
	queue_redraw()

## Pinning the same text again changes nothing.
func pin(source: String, text: String) -> void:
	if not pinned.is_empty() and pinned.life == INF and pinned.source == source and pinned.text == text: return
	pinned = {"source": source, "text": text, "severity": "normal", "life": INF,
		"age": 0.0, "count": 1, "stamp": _stamp() if is_inside_tree() else ""}
	set_process(true)
	queue_redraw()

## Lets the pinned line fade like any notice.
func unpin() -> void:
	if not pinned.is_empty(): pinned.life = minf(pinned.life, pinned.age)

func _process(delta: float) -> void:
	if not pinned.is_empty():
		pinned.age += delta
		if pinned.age >= pinned.life + FADE: pinned = {}
	for i in range(lines.size() - 1, -1, -1):
		var line := lines[i]
		line.age += delta
		if line.age >= line.life + FADE: lines.remove_at(i)
	set_process(not lines.is_empty() or not pinned.is_empty())
	queue_redraw()

func _draw() -> void:
	var y := size.y - 5
	var shown_lines := lines.duplicate()
	if not pinned.is_empty(): shown_lines.append(pinned)
	for i in range(shown_lines.size() - 1, -1, -1):
		var line: Dictionary = shown_lines[i]
		var alpha := clampf(1.0 - (line.age - line.life) / FADE, 0, 1)
		if is_same(line, pinned): alpha *= lerpf(1.0, PIN_DIM, clampf((line.age - PIN_BRIGHT) / FADE, 0, 1))
		var ink := RVTerminalTheme.INK if line.source == "SYS" else RVTerminalTheme.NET
		var tone: Color = {"warn": RVTerminalTheme.WARN, "fault": RVTerminalTheme.FAULT, "info": RVTerminalTheme.INFO}.get(line.severity, ink)
		var text: String = line.text
		var n := floori(line.age * RATE)
		var suffix := " ×%d" % line.count if line.count > 1 else ""
		var shown := text.left(n) + ("█" if n < text.length() + 30 and line.count == 1 else suffix)
		var prefix: String = ("%s  " % line.stamp if line.stamp else "") + line.source + "  "
		var x := RVTerminalTheme.FONT.get_string_size(prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var width := RVTerminalTheme.FONT.get_string_size(text + suffix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		draw_rect(Rect2(0, y - 16, x + width + 22, 21), Color(0, 0, 0, .5 * alpha))
		draw_string(RVTerminalTheme.FONT, Vector2(6, y), prefix, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(ink, alpha))
		draw_string(RVTerminalTheme.FONT, Vector2(6 + x, y), shown, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(tone, alpha))
		y -= 22
