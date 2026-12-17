extends Control
## Cached ground under the receiver dial. Only terrain and view changes redraw it.
const Terrain := SurveyAntenna.Terrain
const WATER := Color("29739c")
const WOODS := Color("32745c")
const EARTH := Color("73694d")
const ROAD := Color("f1dbac")
const INTERVAL := 5
var tiles := {}
var centre := Vector2.ZERO
var metres_per_pixel := 1.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	for x in range(9, int(size.x), 18):
		for y in range(9, int(size.y), 18):
			draw_rect(Rect2(x, y, 1.5, 1.5), Color("29404b"))
	if tiles.is_empty(): return
	var view := Rect2(to_world(Vector2.ZERO), size * metres_per_pixel).grow(Terrain.STEP)
	var side := Terrain.TILE * Terrain.STEP
	var edge := Vector2.ONE * Terrain.STEP * 0.5
	var contours := PackedVector2Array()
	for tile: Vector2i in tiles:
		if not view.intersects(Rect2(Vector2(tile * side), Vector2.ONE * side).grow(Terrain.STEP)): continue
		var block: Dictionary = tiles[tile]
		for cell: Vector2i in block:
			var p := Vector2(cell * Terrain.STEP)
			if not view.has_point(p): continue
			var data: Vector2 = block[cell]
			var a := project(p - edge).round()
			var b := project(p + edge).round()
			var color := EARTH
			match int(data.y):
				Terrain.Cover.ROAD: color = ROAD
				Terrain.Cover.WATER: color = WATER
				Terrain.Cover.WOODS: color = WOODS
			if color == EARTH or color == WOODS:
				color = color.lightened(clampf(data.x * 0.004, 0, 0.34))
			draw_rect(Rect2(a, b - a), color)
			if metres_per_pixel * size.x > 1600 or color == WATER or color == ROAD: continue
			for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var neighbor := cell + step
				var other: Dictionary = block
				if not block.has(neighbor):
					other = tiles.get(Vector2i((Vector2(neighbor) / Terrain.TILE).floor()), {})
				if not other.has(neighbor): continue
				if floori(other[neighbor].x / INTERVAL) == floori(data.x / INTERVAL): continue
				contours.append(Vector2(b.x, a.y) if step.x else Vector2(a.x, b.y))
				contours.append(b)
	if not contours.is_empty(): draw_multiline(contours, Color("b6d2af"), 1.0)
