extends Control
## North-up XZ chart. Pan and layer visibility belong to this display alone.
const Terrain := SurveyAntenna.Terrain
const WATER := Color("29739c")
const WOODS := Color("32745c")
const EARTH := Color("73694d")
const ROAD := Color("f1dbac")
const TRACK := Color("7be4ff")
const AMBER := Color("ffbd64")
const INTERVAL := 5
var frame := {}
var offset := Vector2.ZERO
var span := 1000.0
var ground := true
var signals := true
var trail := true
# Keep the terrain draw commands when only the radio or clock changes.
var _base := Control.new()
var _last_tiles: Dictionary
var _last_view := []

func _ready() -> void:
	clip_contents = true
	_base.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_base.show_behind_parent = true
	add_child(_base)
	_base.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_base.draw.connect(_terrain)
	resized.connect(queue_redraw)

func to_world(pixel: Vector2) -> Vector2:
	return frame.origin + offset + (pixel - size * 0.5) * span / size.x

func project(point: Vector2) -> Vector2:
	return size * 0.5 + (point - frame.origin - offset) * size.x / span

func pan(direction: Vector2) -> void:
	offset += direction * span * 0.15
	queue_redraw()

func zoom(factor: float) -> void:
	span = clampf(span * factor, 200.0, 6400.0)
	queue_redraw()

func elevation(point: Vector2) -> String:
	if not ground or frame.is_empty(): return ""
	var cell := Vector2i((point / Terrain.STEP).round())
	var tile := Vector2i((Vector2(cell) / Terrain.TILE).floor())
	var block: Dictionary = frame.terrain.get(tile, {})
	return "   Elev %+.0f m" % block[cell].x if block.has(cell) else ""

func _terrain() -> void:
	_base.draw_rect(Rect2(Vector2.ZERO, size), Color("0c171f"))
	if frame.is_empty() or not ground: return
	var view := Rect2(to_world(Vector2.ZERO), size * span / size.x).grow(Terrain.STEP)
	var side := Terrain.TILE * Terrain.STEP
	var edge := Vector2.ONE * Terrain.STEP * 0.5
	var contours := PackedVector2Array()
	for tile: Vector2i in frame.terrain:
		if not view.intersects(Rect2(Vector2(tile * side), Vector2.ONE * side).grow(Terrain.STEP)): continue
		var block: Dictionary = frame.terrain[tile]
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
			_base.draw_rect(Rect2(a, b - a), color)
			if span > 1600 or color == WATER or color == ROAD: continue
			for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
				var neighbor := cell + step
				var other: Dictionary = block
				if not block.has(neighbor):
					other = frame.terrain.get(Vector2i((Vector2(neighbor) / Terrain.TILE).floor()), {})
				if not other.has(neighbor): continue
				if floori(other[neighbor].x / INTERVAL) == floori(data.x / INTERVAL): continue
				contours.append(Vector2(b.x, a.y) if step.x else Vector2(a.x, b.y))
				contours.append(b)
	if not contours.is_empty(): _base.draw_multiline(contours, Color("b6d2af"), 1.0)

func _signals() -> void:
	for ray in frame.rays:
		if ray.fix.is_finite(): continue
		var fan := PackedVector2Array()
		for p in SignalSurvey.wedge(frame.origin, ray.angle, ray.spread): fan.append(project(p))
		draw_colored_polygon(fan, Color(RVTerminalTheme.GREEN, 0.18))
		draw_polyline(PackedVector2Array([fan[1], fan[0], fan[2]]), RVTerminalTheme.GREEN, 2.0, true)
	for region in frame.regions:
		var polygon := PackedVector2Array()
		for p in region.area: polygon.append(project(p))
		if polygon.size() < 3: continue
		draw_colored_polygon(polygon, Color(AMBER, 0.22))
		polygon.append(polygon[0])
		draw_polyline(polygon, AMBER, 1.5, true)
	for fix in frame.fixes:
		var point := project(fix.point)
		var radius := maxf(6, fix.radius * size.x / span)
		draw_arc(point, radius, 0, TAU, 64, AMBER, 1.6, true)
		if fix.visited: draw_circle(point, 3, AMBER)

func _grid() -> void:
	var step := span / 10
	var start := project(to_world(Vector2.ZERO).snapped(Vector2.ONE * step))
	var pitch := size.x / 10
	for i in range(12):
		var x := start.x + pitch * i
		var y := start.y + pitch * i
		draw_line(Vector2(x, 0), Vector2(x, size.y), Color("93bdd027"))
		draw_line(Vector2(0, y), Vector2(size.x, y), Color("93bdd027"))
	var at := Vector2(14, size.y - 18)
	draw_rect(Rect2(at - Vector2(7, 24), Vector2(pitch + 98, 38)), Color("0b151ddd"))
	draw_line(at, at + Vector2.RIGHT * pitch, Color.WHITE, 3)
	draw_string(RVTerminalTheme.FONT, at + Vector2(pitch + 10, 2), "%d m" % step, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	draw_rect(Rect2(Vector2(7, 6), Vector2(36, 47)), Color("0b151ddd"))
	draw_string(RVTerminalTheme.FONT, Vector2(20, 25), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
	draw_polyline(PackedVector2Array([Vector2(18, 44), Vector2(25, 31), Vector2(32, 44)]), Color.WHITE, 2)

func _draw() -> void:
	var center: Vector2 = frame.get("origin", Vector2.ZERO) + offset
	var view := [ground, span, size, (center * size.x / span).round()]
	var tiles: Dictionary = frame.get("terrain", {})
	if view != _last_view or not is_same(tiles, _last_tiles):
		_last_view = view
		_last_tiles = tiles
		_base.queue_redraw()
	if frame.is_empty(): return
	if signals: _signals()
	if trail:
		for i in range(1, frame.trail.size()):
			if frame.trail[i].distance_to(frame.trail[i - 1]) > 50: continue
			draw_line(project(frame.trail[i - 1]), project(frame.trail[i]), TRACK, 3 if frame.paved[i] else 1.5, true)
	var origin := project(frame.origin)
	draw_arc(origin, Terrain.RANGE * size.x / span, 0, TAU, 120, Color("85cad294"), 1.4, true)
	for mark in frame.marks:
		var pos := project(mark)
		draw_circle(pos, 9, Color("16202b"))
		for d in [Vector2.RIGHT, Vector2.UP]: draw_line(pos - d * 7, pos + d * 7, AMBER, 2)
	draw_circle(origin, 15, Color("101921ce"))
	var arrow := PackedVector2Array()
	for p in [Vector2(0, -12), Vector2(8, 9), Vector2(0, 5), Vector2(-8, 9)]:
		arrow.append(origin + p.rotated(frame.heading))
	draw_colored_polygon(arrow, Color.WHITE)
	_grid()
