extends Control
## Cached ground for the navigation glass and receiver dial. Only terrain and view changes redraw it.
const Terrain := SurveyAntenna.Terrain
const WATER := Color("29739c")
const WOODS := Color("32745c")
const EARTH := Color("73694d")
const ROAD := Color("f1dbac")
const INTERVAL := 5
# Relief compares each observed cell with the ground under the RV in 10 m steps,
# brighter above and darker below, saturating three steps away.
const RELIEF_STEP := 10
const RELIEF_LEVELS := 3
const RELIEF_DARK := Color("1d4038")
const RELIEF_BRIGHT := Color("d2f7e2")
# Keep the reference until the RV ground changes this much, so small moves cannot recolour the map.
const RELIEF_HOLD := 2.5
const LIGHT := 0.35
var grid_visible := true
var relief := false
var _level := 0.0
var tiles := {}
var _visible_tiles := {}
var centre := Vector2.ZERO
var metres_per_pixel := 1.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	show_behind_parent = true
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)

func show_ground(data: Dictionary, at: Vector2, scale_m: float) -> void:
	if is_same(tiles, data) and centre == at and metres_per_pixel == scale_m: return
	tiles = data
	centre = at
	metres_per_pixel = scale_m
	queue_redraw()

# Show relief around the observed ground nearest the RV, or plain cover without any.
func set_relief(on: bool, at: Vector2) -> void:
	var level := _height_near(at) if on else NAN
	var enabled := is_finite(level)
	if enabled == relief and (not enabled or absf(level - _level) < RELIEF_HOLD): return
	relief = enabled
	_level = roundf(level) if enabled else 0.0
	queue_redraw()

func _height_near(at: Vector2) -> float:
	var origin := Vector2i((at / Terrain.STEP).round())
	for ring in 4:
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring: continue
				var cell := origin + Vector2i(x, y)
				var block: Dictionary = tiles.get(Vector2i((Vector2(cell) / Terrain.TILE).floor()), {})
				if block.has(cell): return block[cell].x
	return NAN

func to_world(pixel: Vector2) -> Vector2:
	return centre + (pixel - size * 0.5) * metres_per_pixel

func project(point: Vector2) -> Vector2:
	return size * 0.5 + (point - centre) / metres_per_pixel

func elevation(point: Vector2) -> String:
	if tiles.is_empty(): return ""
	var cell := Vector2i((point / Terrain.STEP).round())
	var tile := Vector2i((Vector2(cell) / Terrain.TILE).floor())
	var block: Dictionary = tiles.get(tile, {})
	if not block.has(cell): return ""
	if relief: return "   Elev %+.0f m  %+.0f vs RV" % [block[cell].x, block[cell].x - _level]
	return "   Elev %+.0f m" % block[cell].x

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c171f"))
	if grid_visible:
		for x in range(9, int(size.x), 18):
			for y in range(9, int(size.y), 18):
				draw_rect(Rect2(x, y, 1.5, 1.5), Color("29404b"))
	var view := Rect2(to_world(Vector2.ZERO), size * metres_per_pixel).grow(Terrain.STEP)
	var side := Terrain.TILE * Terrain.STEP
	var edge := Vector2.ONE * Terrain.STEP * 0.5
	var contours := PackedVector2Array()
	var visible_tiles := {}
	for tile: Vector2i in tiles:
		var corner := Vector2(tile * side) - edge
		if not view.intersects(Rect2(corner, Vector2.ONE * side)): continue
		var patch: Patch = _visible_tiles.get(tile)
		if not patch: patch = Patch.new()
		patch.refresh(tiles, tile, int(_level) if relief else Patch.COVER)
		visible_tiles[tile] = patch
		draw_texture_rect(patch.texture, Rect2(project(corner), Vector2.ONE * side / metres_per_pixel), false)
		if metres_per_pixel * size.x <= 1600:
			for point in patch.lines: contours.append(project(point).round())
	_visible_tiles = visible_tiles
	if not contours.is_empty():
		if grid_visible: draw_multiline(contours, Color("b6d2af"), 1.0)
		else: draw_multiline(contours, Color("b6d2af99"), 2.0)

# A scan replaces only the blocks touched by the new ring. Keep one texel per
# observed cell and contour endpoints in world space, independent of pan/zoom.
class Patch:
	var texture: ImageTexture
	var lines := PackedVector2Array()
	const EMPTY := {}
	const COVER := -(1 << 30)
	const NEIGHBORS := [Vector2i.RIGHT, Vector2i.DOWN]
	var _cells: Dictionary
	var _east: Dictionary
	var _south: Dictionary
	var _mode := COVER
	var _tile := Vector2i.ZERO

	func refresh(atlas: Dictionary, tile: Vector2i, mode := COVER) -> void:
		var cells: Dictionary = atlas[tile]
		var east: Dictionary = atlas.get(tile + Vector2i.RIGHT, EMPTY)
		var south: Dictionary = atlas.get(tile + Vector2i.DOWN, EMPTY)
		# A later ring can supply the other side of an existing tile's contour.
		if not is_same(_cells, cells) or mode != _mode:
			_cells = cells
			_mode = mode
			_paint(atlas, tile)
		elif is_same(_east, east) and is_same(_south, south):
			return
		_east = east
		_south = south
		lines.clear()
		for cell: Vector2i in cells:
			var data: Vector2 = cells[cell]
			if data.y == Terrain.Cover.WATER or data.y == Terrain.Cover.ROAD: continue
			var level := floori(data.x / INTERVAL)
			for step: Vector2i in NEIGHBORS:
				var other := cell + step
				var adjacent := cells
				if not cells.has(other):
					adjacent = east if step.x else south
					if not adjacent.has(other): continue
				if floori(adjacent[other].x / INTERVAL) == level: continue
				var end := (Vector2(cell) + Vector2.ONE * 0.5) * Terrain.STEP
				lines.append(end - (Vector2.DOWN if step.x else Vector2.RIGHT) * Terrain.STEP)
				lines.append(end)

	func _height(atlas: Dictionary, cell: Vector2i, fallback: float) -> float:
		var tile := Vector2i((Vector2(cell) / Terrain.TILE).floor())
		var block: Dictionary = _cells if tile == _tile else atlas.get(tile, EMPTY)
		return block[cell].x if block.has(cell) else fallback

	# _mode holds the RV ground height in metres. A faint northwest light keeps
	# slopes visible without being mistaken for another height step.
	func _relief(atlas: Dictionary, cell: Vector2i, data: Vector2) -> Color:
		if data.y == Terrain.Cover.WATER: return WATER.darkened(0.25)
		var step := clampi(roundi((data.x - _mode) / RELIEF_STEP), -RELIEF_LEVELS, RELIEF_LEVELS)
		var color := RELIEF_DARK.lerp(RELIEF_BRIGHT, float(step + RELIEF_LEVELS) / (2 * RELIEF_LEVELS))
		var east := _height(atlas, cell + Vector2i.RIGHT, data.x) - _height(atlas, cell + Vector2i.LEFT, data.x)
		var south := _height(atlas, cell + Vector2i.DOWN, data.x) - _height(atlas, cell + Vector2i.UP, data.x)
		var shade := clampf(1.0 + (east + south) / (2.0 * Terrain.STEP) * LIGHT, 0.88, 1.12)
		color = Color(color.r * shade, color.g * shade, color.b * shade)
		if data.y == Terrain.Cover.ROAD: color = color.lerp(ROAD, 0.35)
		return color

	func _paint(atlas: Dictionary, tile: Vector2i) -> void:
		_tile = tile
		var image := Image.create_empty(Terrain.TILE, Terrain.TILE, false, Image.FORMAT_RGBA8)
		for cell: Vector2i in _cells:
			var data: Vector2 = _cells[cell]
			if _mode != COVER:
				image.set_pixelv(cell - tile * Terrain.TILE, _relief(atlas, cell, data))
				continue
			var color := EARTH
			match int(data.y):
				Terrain.Cover.ROAD: color = ROAD
				Terrain.Cover.WATER: color = WATER
				Terrain.Cover.WOODS: color = WOODS
			if color == EARTH or color == WOODS:
				color = color.lightened(clampf(data.x * 0.004, 0, 0.34))
			image.set_pixelv(cell - tile * Terrain.TILE, color)
		if texture: texture.update(image)
		else: texture = ImageTexture.create_from_image(image)
