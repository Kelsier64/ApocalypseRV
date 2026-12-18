extends Control
## Cached ground for the navigation glass and receiver dial. Only terrain and view changes redraw it.
const Terrain := SurveyAntenna.Terrain
const WATER := Color("29739c")
const WOODS := Color("32745c")
const EARTH := Color("73694d")
const ROAD := Color("f1dbac")
const INTERVAL := 5
# Each contour band above zero lightens the ground one step and each band below darkens it.
const BAND_TINT := 0.06
# Light from the northwest shades slopes, so 1-2 m banks show inside a single band.
const LIGHT := 1.2
var grid_visible := true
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

func to_world(pixel: Vector2) -> Vector2:
	return centre + (pixel - size * 0.5) * metres_per_pixel

func project(point: Vector2) -> Vector2:
	return size * 0.5 + (point - centre) / metres_per_pixel

func elevation(point: Vector2) -> String:
	if tiles.is_empty(): return ""
	var cell := Vector2i((point / Terrain.STEP).round())
	var tile := Vector2i((Vector2(cell) / Terrain.TILE).floor())
	var block: Dictionary = tiles.get(tile, {})
	return "   Elev %+.0f m" % block[cell].x if block.has(cell) else ""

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
		patch.refresh(tiles, tile)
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
	const NEIGHBORS := [Vector2i.RIGHT, Vector2i.DOWN]
	var _cells: Dictionary
	var _east: Dictionary
	var _south: Dictionary
	var _west: Dictionary
	var _north: Dictionary
	var _tile := Vector2i.ZERO

	func refresh(atlas: Dictionary, tile: Vector2i) -> void:
		var cells: Dictionary = atlas[tile]
		var east: Dictionary = atlas.get(tile + Vector2i.RIGHT, EMPTY)
		var south: Dictionary = atlas.get(tile + Vector2i.DOWN, EMPTY)
		var west: Dictionary = atlas.get(tile + Vector2i.LEFT, EMPTY)
		var north: Dictionary = atlas.get(tile + Vector2i.UP, EMPTY)
		# A later ring can supply the other side of an existing tile's contour or edge shading.
		var contours := not (is_same(_cells, cells) and is_same(_east, east) and is_same(_south, south))
		if not contours and is_same(_west, west) and is_same(_north, north): return
		_cells = cells
		_east = east
		_south = south
		_west = west
		_north = north
		_tile = tile
		_paint(tile)
		if not contours: return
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

	func _height(cell: Vector2i, fallback: float) -> float:
		var local := cell - _tile * Terrain.TILE
		var block := _cells
		if local.x >= Terrain.TILE: block = _east
		elif local.x < 0: block = _west
		elif local.y >= Terrain.TILE: block = _south
		elif local.y < 0: block = _north
		return block[cell].x if block.has(cell) else fallback

	# Unobserved neighbours count as level ground, so a scan edge adds no false slope.
	func color_at(cell: Vector2i) -> Color:
		var data: Vector2 = _cells[cell]
		var color := EARTH
		match int(data.y):
			Terrain.Cover.ROAD: return ROAD
			Terrain.Cover.WATER: return WATER
			Terrain.Cover.WOODS: color = WOODS
		var tint := clampf(floori(data.x / INTERVAL) * BAND_TINT, -0.3, 0.5)
		color = color.lightened(tint) if tint >= 0.0 else color.darkened(-tint)
		var rise := _height(cell + Vector2i.RIGHT, data.x) - _height(cell + Vector2i.LEFT, data.x) \
				+ _height(cell + Vector2i.DOWN, data.x) - _height(cell + Vector2i.UP, data.x)
		var light := clampf(1.0 + rise / (2.0 * Terrain.STEP) * LIGHT, 0.65, 1.3)
		return Color(color.r * light, color.g * light, color.b * light)

	func _paint(tile: Vector2i) -> void:
		var image := Image.create_empty(Terrain.TILE, Terrain.TILE, false, Image.FORMAT_RGBA8)
		for cell: Vector2i in _cells:
			image.set_pixelv(cell - tile * Terrain.TILE, color_at(cell))
		if texture: texture.update(image)
		else: texture = ImageTexture.create_from_image(image)
