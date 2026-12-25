extends PanelContainer
## Character-cell frames surround native, focusable Godot controls.
var heading := "":
	set(value):
		if heading == value: return
		heading = value
		queue_redraw()
var trailing := "":
	set(value):
		if trailing == value: return
		trailing = value
		queue_redraw()

func _ready() -> void:
	var padding := StyleBoxEmpty.new()
	padding.content_margin_left = 20
	padding.content_margin_right = 20
	padding.content_margin_top = 36
	padding.content_margin_bottom = 16
	add_theme_stylebox_override("panel", padding)
	resized.connect(queue_redraw)

func _draw() -> void:
	var font := get_theme_default_font()
	var font_size := get_theme_default_font_size()
	var cell := font.get_string_size("M", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var height := font.get_height(font_size)
	var columns := maxi(4, int(size.x / cell))
	var title := "┌─ " + heading.to_upper() + " "
	var end := "┐" if trailing.is_empty() else " " + trailing + " ─┐"
	var top := title + "─".repeat(maxi(0, columns - title.length() - end.length())) + end
	draw_string(font, Vector2(0, font.get_ascent(font_size)), top, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, RVTerminalTheme.DIM)
	draw_string(font, Vector2(0, size.y - font.get_descent(font_size)), "└" + "─".repeat(columns - 2) + "┘", HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, RVTerminalTheme.DIM)
	# Panel heights need not be whole rows. Join the corner glyphs across partial rows too.
	var inset := height * 0.75
	for x in [cell * 0.5, (columns - 0.5) * cell]:
		draw_line(Vector2(x, inset), Vector2(x, size.y - inset), RVTerminalTheme.DIM, 1.0, true)
