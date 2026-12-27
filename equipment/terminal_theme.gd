extends RefCounted
class_name RVTerminalTheme

const FONT = preload("res://assets/fonts/NotoSansMono-Regular.ttf")
const INK := Color("d8dee9")
const NET := Color("9fe0c0")
const NET_DIM := Color("6fa792")
const INFO := Color("e3d36b")
const WARN := Color("edb04f")
const FAULT := Color("e5594b")
const BORDER := Color("46534e")
static var cached: Dictionary = {}
const GROUND := Color(0, 0, 0, .45) ## Behind HUD readings, so bright sky does not wash them out.
const CELL := Vector2(8, 16) ## One character of bitmap(), in font pixels.
const PAD := Vector2(6, 4) ## Font pixels between text and the edge of its ground.
const ASCENT := 12 ## Font pixels of a cell above the baseline.
const CORNER := Vector2(12, 13) ## HUD units between the readings and the edges of the window.
const DOT := 1.3 ## Wanted size of a font pixel in HUD units, before rounding to screen pixels.
const BITMAP_SHEET := preload("res://assets/fonts/spleen/spleen_8x16.png")
static var _bitmap: FontFile
const DIM := Color("8995a6")
const CYAN := Color("62d8df")
const AMBER := Color("edc967")
const GREEN := Color("70dc99")
const BACKGROUND := Color("101419")

## The console font of the title and death screens. Only its own size, CELL.y, is drawn cleanly.
static func bitmap() -> Font:
	if _bitmap != null: return _bitmap
	var height := int(CELL.y)
	var page := Vector2i(height, 0)
	_bitmap = FontFile.new()
	_bitmap.fixed_size = height
	_bitmap.antialiasing = TextServer.FONT_ANTIALIASING_NONE
	var image := BITMAP_SHEET.get_image()
	if image.is_compressed(): image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	_bitmap.set_texture_image(0, page, 0, image)
	_bitmap.set_cache_ascent(0, height, ASCENT)
	_bitmap.set_cache_descent(0, height, height - ASCENT)
	for code in range(32, 127):
		var index := code - 32
		_bitmap.set_glyph_advance(0, height, code, Vector2(CELL.x, 0))
		_bitmap.set_glyph_offset(0, page, code, Vector2(0, -ASCENT))
		_bitmap.set_glyph_size(0, page, code, CELL)
		_bitmap.set_glyph_uv_rect(0, page, code, Rect2(Vector2(index % 16, floori(index / 16.0)) * CELL, CELL))
		_bitmap.set_glyph_texture_idx(0, page, code, 0)
	return _bitmap

## Screen pixels per font pixel on a HUD layer scaled by `factor`. Whole, or strokes come out uneven.
## Windows too small for the layout shrink the font with everything else.
static func dot(factor: float) -> float:
	return factor if factor < 1.0 else maxf(1.0, roundf(factor * DOT))

static func bitmap_filter(factor: float) -> CanvasItem.TextureFilter:
	return CanvasItem.TEXTURE_FILTER_LINEAR if factor < 1.0 else CanvasItem.TEXTURE_FILTER_NEAREST

## A row for bitmap() panels that ends at the right margin, laid out in font pixels on whole
## screen pixels. `top` takes the size of the window in HUD units and returns the height to start at.
static func right_edge(layer: CanvasLayer, top: Callable) -> HBoxContainer:
	var screen := Control.new()
	screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(screen)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	screen.add_child(row)
	var place := func(logical_size: Vector2) -> void:
		var factor := layer.scale.x
		var pixel := dot(factor)
		var right := floorf((logical_size.x - CORNER.x) * factor)
		var width := floorf(right / pixel)
		row.texture_filter = bitmap_filter(factor)
		row.scale = Vector2.ONE * pixel / factor
		row.position = Vector2(right - width * pixel, roundf(top.call(logical_size) * factor)) / factor
		row.size = Vector2(width, 0)
	UILayout.attach(layer, screen).resized.connect(place)
	place.call(screen.size)
	return row

static func bitmap_label(text: String, ink: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_override("font", bitmap())
	label.add_theme_font_size_override("font_size", int(CELL.y))
	label.add_theme_color_override("font_color", ink)
	return label

static func block(fill: Color, padding: Vector2) -> StyleBoxFlat:
	var result := StyleBoxFlat.new()
	result.bg_color = fill
	result.anti_aliasing = false
	result.content_margin_left = padding.x
	result.content_margin_right = padding.x
	result.content_margin_top = padding.y
	result.content_margin_bottom = padding.y
	return result

## The dark ground behind a group of bitmap() text.
static func ground() -> PanelContainer:
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	panel.add_theme_stylebox_override("panel", block(GROUND, PAD))
	return panel

static func style(fill: Color, margin: float = 8.0) -> StyleBoxFlat:
	var result := StyleBoxFlat.new()
	result.bg_color = fill
	for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
		result.set_content_margin(side, margin)
	return result

static func make() -> Theme:
	var theme := Theme.new()
	theme.default_font = FONT
	theme.default_font_size = 20
	for type in ["Label", "Button", "CheckButton", "OptionButton", "LineEdit", "SpinBox", "RichTextLabel", "PopupMenu"]:
		theme.set_color("font_color", type, INK)
	for type in ["Button", "CheckButton", "OptionButton"]:
		theme.set_stylebox("normal", type, style(Color.TRANSPARENT))
		theme.set_stylebox("disabled", type, style(Color.TRANSPARENT))
		theme.set_stylebox("hover", type, style(Color("26333c")))
		theme.set_stylebox("pressed", type, style(AMBER))
		theme.set_stylebox("focus", type, style(AMBER))
		theme.set_color("font_focus_color", type, BACKGROUND)
		theme.set_color("font_pressed_color", type, BACKGROUND)
		theme.set_color("font_disabled_color", type, DIM)
	# ON is a value, not an interaction highlight. Keep the focus style so
	# keyboard users can still locate an enabled toggle when navigating.
	theme.set_stylebox("pressed", "CheckButton", style(Color.TRANSPARENT))
	theme.set_stylebox("hover_pressed", "CheckButton", style(Color("26333c")))
	theme.set_color("font_pressed_color", "CheckButton", INK)
	theme.set_color("font_hover_pressed_color", "CheckButton", INK)
	var empty := PlaceholderTexture2D.new()
	empty.size = Vector2.ZERO
	for icon in ["checked", "unchecked", "checked_disabled", "unchecked_disabled"]:
		theme.set_icon(icon, "CheckButton", empty)
	for type in ["LineEdit", "RichTextLabel"]:
		theme.set_stylebox("normal", type, style(Color.TRANSPARENT, 0))
		theme.set_stylebox("focus", type, style(Color.TRANSPARENT, 0))
		theme.set_color("caret_color", type, INK)
		theme.set_color("selection_color", type, AMBER)
		theme.set_color("font_selected_color", type, BACKGROUND)
	theme.set_stylebox("panel", "PopupMenu", style(BACKGROUND))
	theme.set_stylebox("hover", "PopupMenu", style(AMBER))
	theme.set_color("font_hover_color", "PopupMenu", BACKGROUND)
	return theme

static func box(fill: Color, edge: Color = BORDER, margin: int = 8) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_content_margin_all(margin)
	return style

static func hud(size: int = 22) -> Theme:
	if cached.has(size): return cached[size]
	var theme := Theme.new()
	theme.default_font_size = size
	theme.default_font = FONT
	for type in ["Label", "Button", "CheckButton", "LineEdit", "RichTextLabel"]:
		theme.set_color("font_color", type, INK)
		theme.set_color("font_hover_color", type, Color("fff2d2"))
		theme.set_color("font_focus_color", type, Color("fff2d2"))
		theme.set_color("font_disabled_color", type, Color("85897f"))
	theme.set_stylebox("normal", "Button", box(BACKGROUND))
	theme.set_stylebox("hover", "Button", box(Color("303831"), AMBER))
	theme.set_stylebox("pressed", "Button", box(Color("4b4637"), AMBER))
	theme.set_stylebox("disabled", "Button", box(Color("191e20"), Color("3a423e")))
	var focus := box(Color(0, 0, 0, 0), AMBER)
	focus.set_border_width_all(2)
	theme.set_stylebox("focus", "Button", focus)
	theme.set_stylebox("panel", "PanelContainer", box(Color(0.06, 0.08, 0.085, 0.94)))
	theme.set_color("font_shadow_color", "Label", Color(0, 0, 0, 0.8))
	theme.set_constant("shadow_offset_x", "Label", 1)
	theme.set_constant("shadow_offset_y", "Label", 1)
	cached[size] = theme
	return theme
