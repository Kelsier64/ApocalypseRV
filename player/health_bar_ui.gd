extends CanvasLayer
## Body readings and the event feed share the same visibility and scale gate.
const Feed = preload("res://player/hud_feed.gd")
const ROWS := ["hp", "sta", "food", "san"]
const STAMINA := 1 ## Drains and refills all the time, so it never takes a warning color.
const TICKS := 10
const LOW := 40
const CRITICAL := 20
const COLUMNS := TICKS + 11 ## Name, brackets, ticks and number.
const LINE := 17.0
const LINK_SAMPLE := 0.5 ## Seconds between readings of the day and the coverage, as on the cab speaker.
var panel: Control
var feed := Feed.new()
var values := [100, 100, ceili(PlayerSurvival.MAX_HUNGER), ceili(PlayerSurvival.MAX_SAN)]
var ticks := [TICKS, TICKS, TICKS, TICKS]
var linked := true
var day := 0 ## Zero without a world clock, which leaves the day out.
var _link_in := 0.0

func _ready() -> void:
	HUDVisibility.attach(self)
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(screen)
	panel = Control.new()
	panel.size = Vector2(COLUMNS * RVTerminalTheme.CELL.x, ROWS.size() * LINE + RVTerminalTheme.CELL.y) + RVTerminalTheme.PAD * 2.0
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(panel)
	panel.draw.connect(_draw_panel)
	screen.add_child(feed)
	UILayout.attach(self, screen).resized.connect(_place_panel)
	_place_panel(screen.size)

## The panel is laid out in font pixels and sits on whole screen pixels.
func _place_panel(_logical_size: Vector2) -> void:
	var factor := scale.x
	panel.texture_filter = RVTerminalTheme.bitmap_filter(factor)
	panel.scale = Vector2.ONE * RVTerminalTheme.dot(factor) / factor
	panel.position = (RVTerminalTheme.CORNER * factor).round() / factor

func _process(delta: float) -> void:
	_link_in -= delta
	if _link_in > 0.0: return
	_link_in = LINK_SAMPLE
	var player := get_parent() as Node3D
	if player == null: return
	var network := DispatchNetwork.find(player)
	var now := network == null or network.linked_at(StrikeControl.position_of(player), linked)
	var clock := WorldClock.find(player)
	var today := clock.day_number() if clock != null else 0
	if now == linked and today == day: return
	linked = now
	day = today
	panel.queue_redraw()

func day_text() -> String:
	return "day %d" % day if day > 0 else ""

func link_text() -> String:
	return "LINK OK" if linked else "NO CARRIER"

func _ink(row: int) -> Color:
	if row == STAMINA or values[row] >= LOW: return RVTerminalTheme.INK
	return RVTerminalTheme.FAULT if values[row] <= CRITICAL else RVTerminalTheme.WARN

func _draw_panel() -> void:
	panel.draw_rect(Rect2(Vector2.ZERO, panel.size), RVTerminalTheme.GROUND)
	_text(0, 0, day_text(), RVTerminalTheme.NET_DIM)
	var link := link_text()
	var column := COLUMNS - link.length()
	if not linked:
		var at := RVTerminalTheme.PAD + Vector2(column * RVTerminalTheme.CELL.x - 2, 0)
		panel.draw_rect(Rect2(at, Vector2(link.length() * RVTerminalTheme.CELL.x + 4, RVTerminalTheme.CELL.y)), RVTerminalTheme.WARN)
	_text(column, 0, link, RVTerminalTheme.NET_DIM if linked else Color.BLACK)
	for i in ROWS.size():
		var ink := _ink(i)
		_text(0, i + 1, ROWS[i], ink)
		_text(5, i + 1, "[" + " ".repeat(TICKS) + "]", RVTerminalTheme.DIM)
		_text(6, i + 1, "#".repeat(ticks[i]), ink)
		_text(6 + ticks[i], i + 1, ".".repeat(TICKS - ticks[i]), RVTerminalTheme.DIM)
		_text(COLUMNS - 3, i + 1, "%3d" % values[i], ink)

func _text(column: int, row: int, text: String, ink: Color) -> void:
	var at := RVTerminalTheme.PAD + Vector2(column * RVTerminalTheme.CELL.x, row * LINE + RVTerminalTheme.ASCENT)
	panel.draw_string(RVTerminalTheme.bitmap(), at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(RVTerminalTheme.CELL.y), ink)

func _set_row(index: int, current: float, maximum: float, displayed: int) -> void:
	# Any remainder keeps one tick, so an empty bar means zero.
	var filled := ceili(TICKS * clampf(current / maxf(maximum, .001), 0, 1) - .00001)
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
