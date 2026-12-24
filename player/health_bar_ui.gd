extends CanvasLayer
## Body readings and the event feed share the same visibility and scale gate.
const Feed = preload("res://player/hud_feed.gd")
const ROWS := ["HP", "STA", "FOOD", "SAN"]
const TICKS := 15
const LINK_SAMPLE := 0.5 ## Seconds between readings of the coverage, as on the cab speaker.
var panel: Control
var feed := Feed.new()
var values := [100, 100, ceili(PlayerSurvival.MAX_HUNGER), ceili(PlayerSurvival.MAX_SAN)]
var ticks := [TICKS, TICKS, TICKS, TICKS]
var linked := true
var _link_in := 0.0

func _ready() -> void:
	HUDVisibility.attach(self)
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	panel = Control.new()
	panel.position = Vector2(12, 13)
	panel.size = Vector2(237, 132)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(panel)
	panel.draw.connect(_draw_panel)
	screen.add_child(feed)
	UILayout.attach(self, screen)

func _process(delta: float) -> void:
	_link_in -= delta
	if _link_in > 0.0: return
	_link_in = LINK_SAMPLE
	var player := get_parent() as Node3D
	if player == null: return
	var network := DispatchNetwork.find(player)
	var now := network == null or network.linked_at(StrikeControl.position_of(player), linked)
	if now == linked: return
	linked = now
	panel.queue_redraw()

func link_text() -> String:
	return "LINK OK" if linked else "NO CARRIER"

func _draw_panel() -> void:
	panel.draw_rect(Rect2(Vector2.ZERO, panel.size), Color(0, 0, 0, 0.30))
	var x := 13.0
	for part: Array in [["UNIT ", RVTerminalTheme.NET_DIM], ["K-%d" % DispatchNetwork.unit, RVTerminalTheme.NET],
		[" · ", RVTerminalTheme.DIM], [link_text(), RVTerminalTheme.NET_DIM if linked else RVTerminalTheme.WARN]]:
		_text(Vector2(x, 23), part[0], 13, part[1])
		x += RVTerminalTheme.FONT.get_string_size(part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	for i in ROWS.size():
		var y := 45 + 22 * i
		var ink := RVTerminalTheme.INK
		if i == 2 and values[i] < 40:
			ink = RVTerminalTheme.FAULT if values[i] <= 20 else RVTerminalTheme.WARN
		_text(Vector2(13, y), ROWS[i], 14, ink)
		for j in TICKS:
			panel.draw_rect(Rect2(66 + j * 8, y - 9, 6, 8), ink if j < ticks[i] else Color(ink, .21))
		_text(Vector2(184, y), str(values[i]), 15, ink, HORIZONTAL_ALIGNMENT_RIGHT)

func _text(pos: Vector2, text: String, size: int, ink: Color, align := HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var width := 40 if align == HORIZONTAL_ALIGNMENT_RIGHT else -1
	panel.draw_string(RVTerminalTheme.FONT, pos + Vector2.ONE, text, align, width, size, Color(0, 0, 0, .75))
	panel.draw_string(RVTerminalTheme.FONT, pos, text, align, width, size, ink)

func _set_row(index: int, current: float, maximum: float, displayed: int) -> void:
	var filled := roundi(TICKS * clampf(current / maxf(maximum, .001), 0, 1))
	if ticks[index] == filled and values[index] == displayed: return
	values[index] = displayed
	ticks[index] = filled
	if panel: panel.queue_redraw()

func set_health(current: float, maximum: float) -> void:
	_set_row(0, current, maximum, int(current))

func set_stamina(current: float, maximum: float) -> void:
	_set_row(1, current, maximum, ceili(current))

func set_food(current: float) -> void:
	_set_row(2, current, PlayerSurvival.MAX_HUNGER, ceili(current))

func set_san(current: float) -> void:
	_set_row(3, current, PlayerSurvival.MAX_SAN, floori(current) if current < 0 else ceili(current))
