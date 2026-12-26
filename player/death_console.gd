class_name DeathConsole
extends Control
## Shows a DeathLog as a bare text console: it fills from the top, then scrolls a line at a time.

const TEXT := preload("res://assets/fonts/spleen/spleen_8x16.png")
const GLYPH := Vector2(8, 16)
const DRAFT := Vector2(960, 540) ## The least window that holds the widest line, at one pixel per dot.
const BLINK := .5

var story: DeathLog
var time := 0.0
var _drawn := Vector2i(-1, -1)


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)
	hide()


func play(log_: DeathLog) -> void:
	story = log_
	_drawn = Vector2i(-1, -1)
	show()
	show_at(0.0)


func stop() -> void:
	story = null
	hide()


func finished() -> bool:
	return story == null or time >= story.length


func show_at(at: float) -> void:
	time = at
	var printed := story.lines.filter(func(line: DeathLog.Line) -> bool: return line.at <= at).size()
	var state := Vector2i(printed, int(_cursor_on()))
	if state == _drawn: return
	_drawn = state
	queue_redraw()


## Whether every word of a banner is on the screen.
func shows(words: Array[String]) -> bool:
	if story == null: return false
	var shown := story.visible_lines(time).map(func(line: DeathLog.Line) -> String: return line.banner)
	return words.all(func(word: String) -> bool: return word in shown)


func _cursor_on() -> bool:
	return fmod(time, BLINK) < BLINK / 2.0


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color.BLACK)
	if story == null: return
	var dot := maxf(1.0, floorf(minf(size.x / DRAFT.x, size.y / DRAFT.y)))
	var cell := GLYPH * dot
	var rows := maxi(2, int(size.y / cell.y))
	var shown := story.visible_lines(time)
	# The cursor waits on the row below the last line.
	var first := maxi(0, shown.size() - rows + 1)
	for i in range(first, shown.size()):
		var at := Vector2(0, (i - first) * cell.y)
		for part: Array in shown[i].parts:
			for character: String in part[0]:
				var code := character.unicode_at(0) - 32
				if code > 0 and code < 95:
					draw_texture_rect_region(TEXT, Rect2(at, cell), Rect2(Vector2(code % 16, code / 16) * GLYPH, GLYPH), DeathLog.COLORS[part[1]])
				at.x += cell.x
	if _cursor_on(): draw_rect(Rect2(0, (shown.size() - first) * cell.y + 13 * dot, cell.x, 2 * dot), DeathLog.COLORS.fg)
