extends Control
## Shared instrument artwork for the tablet glass and enlarged panel.
const INK := Color("a9ffcc")
const GRID := Color("305852")
const GOLD := Color("ffc87d")
var frame := {}
var live := false
var expanded := false
var preview := 0
var scale_m := 1000.0
var center := Vector2.ZERO
var radius := 1.0

func show_frame(data: Dictionary, connected: bool) -> void:
	if is_same(data, frame) and connected == live: return
	frame = data
	live = connected
	if expanded: modulate = Color.WHITE if live or frame.is_empty() else Color("bdc6ce")
	queue_redraw()

func preview_band(band: int) -> void:
	preview = band
	queue_redraw()

func _line(a: Vector2, b: Vector2, tint: Color, weight := 1.0) -> void:
	draw_line(a, b, tint, weight, true)

func _label(at: Vector2, value: String, tint: Color, height: int) -> void:
	draw_string(RVTerminalTheme.FONT if expanded else ThemeDB.fallback_font, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, height, tint)

func _project(point: Vector2) -> Vector2:
	return center + (point - frame.origin) * radius / scale_m

func _ready() -> void:
	resized.connect(_layout_plot)
	_layout_plot()

func _layout_plot() -> void:
	# Hit testing must match the plot even before the next redraw.
	if expanded:
		center = (size * 0.5).round()
		radius = maxf(1.0, floorf(minf(size.x, size.y) * 0.5) - 28)
	else:
		center = size * Vector2(0.5, 0.49)
		radius = minf(size.x * 0.43, size.y * 0.329)

func _search_area(area: PackedVector2Array, rim: PackedVector2Array) -> void:
	var pixels := PackedVector2Array()
	for vertex in area: pixels.append(_project(vertex))
	for clipped in Geometry2D.intersect_polygons(pixels, rim):
		if clipped.size() < 3: continue
		draw_colored_polygon(clipped, Color(GOLD, 0.30))
		clipped.append(clipped[0])
		draw_polyline(clipped, GOLD, 2.0, true)

func _draw() -> void:
	var font := 20 if expanded else 24
	if expanded:
		_plot_grid()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color("081c1c"))
	if frame.is_empty():
		_label(center - Vector2(42 if expanded else 55, 0), "NO DATA", GOLD, font)
		return
	var heading: float = frame.heading
	var az := deg_to_rad(frame.azimuth)
	var half := deg_to_rad(frame.width) / 2.0
	var fan := PackedVector2Array([center])
	for i in 51:
		fan.append(center + Vector2.UP.rotated(az + half * (i / 25.0 - 1.0)) * radius)
	draw_colored_polygon(fan, Color("1a4238") if expanded else Color("164338"))
	var grid := Color("3a5963") if expanded else GRID
	for i in range(1, 5):
		draw_arc(center, radius * i / 4.0, 0.0, TAU, 128, grid, 1.4, true)
	for i in 72:
		var dir := Vector2.UP.rotated(TAU * i / 72)
		_line(center + dir * radius * (0.93 if i % 3 == 0 else 0.97), center + dir * radius, INK if i % 18 == 0 else grid, 2.0)
		if i % 18 == 0:
			_line(center, center + dir * radius * 0.91, grid)
			_label(center + dir * (radius + font * 0.92) + Vector2(-font * 0.39, font * 0.35), "NESW"[i / 18], INK, font)
	for edge in [fan[1], fan[-1]]: _line(center, edge, Color("64af91"))
	if expanded:
		for i in range(1, 8, 2):
			var dir := Vector2.UP.rotated(TAU * i / 8)
			draw_dashed_line(center, center + dir * radius, grid, 1.0, 4.0)
			_label(center + dir * (radius + 23) + Vector2(-15, 6), "%03d" % (i * 45), RVTerminalTheme.DIM, 16)
	for i in range(1, frame.trail.size()):
		var a := _project(frame.trail[i - 1])
		var b := _project(frame.trail[i])
		if a.distance_to(center) > radius or b.distance_to(center) > radius or a.distance_to(b) > radius * 50 / scale_m: continue
		_line(a, b, Color("8aaed4"), 4.0 if frame.paved[i] else 1.5)
	if not frame.regions.is_empty():
		var rim := PackedVector2Array()
		for i in 96: rim.append(center + Vector2.UP.rotated(TAU * i / 96.0) * radius)
		for region in frame.regions:
			_search_area(region.area, rim)
	for fix in frame.fixes:
		var pos := _project(fix.point)
		if pos.distance_to(center) > radius: continue
		var uncertainty: float = fix.radius * radius / scale_m
		if uncertainty > 5.0 and pos.distance_to(center) + uncertainty <= radius:
			draw_circle(pos, uncertainty, Color(GOLD, 0.10))
			draw_arc(pos, uncertainty, 0.0, TAU, 64, GOLD, 1.5, true)
		draw_arc(pos, 5.0, 0.0, TAU, 20, Color("78aaa5"), 2.0, true)
		if fix.visited: _line(pos + Vector2(-5, 8), pos + Vector2(5, 8), INK, 2.0)
	for ray in frame.rays:
		var end: Vector2 = _project(ray.fix) if ray.fix.is_finite() else Vector2.INF
		var fixed := end.distance_to(center) <= radius
		if not fixed: end = center + Vector2.UP.rotated(ray.angle) * radius
		var tint := Color(0.47, 1, 0.66, clampf(ray.level, 0.45, 1))
		if preview:
			tint = RVTerminalTheme.AMBER if ray.band == preview else tint.darkened(0.55)
		if ray.overload: tint = Color("ff7969")
		if not fixed:
			var cone := PackedVector2Array([center])
			for i in 9:
				cone.append(center + Vector2.UP.rotated(ray.angle + ray.spread * (i / 4.0 - 1)) * radius)
			draw_colored_polygon(cone, Color(tint, 0.24))
			for edge in [cone[1], cone[-1]]: _line(center, edge, tint, 1.5)
		else:
			_line(center, end, tint, 2.0)
			draw_circle(end, 10, Color(0.4, 1, 0.65, 0.18))
			draw_circle(end, 5, RVTerminalTheme.AMBER if preview == ray.band else INK)
	for mark in frame.marks:
		var pos := _project(mark)
		if pos.distance_to(center) <= radius:
			for dir in [Vector2.UP, Vector2.RIGHT]: _line(pos - dir * 8, pos + dir * 8, GOLD, 2.0)
	var arrow := PackedVector2Array()
	for p in [Vector2(0, -12), Vector2(8, 9), Vector2(0, 5), Vector2(-8, 9)]:
		arrow.append(center + p.rotated(heading))
	draw_colored_polygon(arrow, Color.WHITE)
	if expanded: return
	_label(Vector2(12, font + 6), ("LIVE  " if live else "LAST  ") + frame.stamp, INK if live else GOLD, font)
	_label(Vector2(size.x - 5.1 * font, font + 6), "%d m" % scale_m, INK, font)
	_label(Vector2(12, size.y - 12), "%03d°  G%02d" % [frame.azimuth, frame.gain], INK, font)
	var step := size.x * 0.45 / SignalSurvey.CHANNELS
	for i in SignalSurvey.CHANNELS:
		var height := 3.0 + minf(1.0, frame.spectrum[i]) * font * 1.45
		var tint := GOLD if frame.channel == i + 1 else INK
		draw_rect(Rect2(size.x * 0.51 + step * i, size.y - 12 - height, step - 3, height), tint)

func _plot_grid() -> void:
	for x in range(-13, 14):
		for y in range(-11, 12):
			var dot := center + Vector2(x, y) * 20
			if dot.y < 55 and absf(dot.x - center.x) > radius - 30: continue
			draw_rect(Rect2(dot, Vector2(2, 2)), Color("223039"))
	_label(Vector2(5, 18), "RADIUS", RVTerminalTheme.DIM, 16)
	_label(Vector2(5, 45), "%d m" % scale_m, RVTerminalTheme.CYAN, 20)
	_label(Vector2(size.x - 77, 18), "HEADING", RVTerminalTheme.DIM, 16)
	var heading := "---" if frame.is_empty() else "%03d°" % posmod(roundi(rad_to_deg(frame.heading)), 360)
	_label(Vector2(size.x - 55, 45), heading, RVTerminalTheme.CYAN, 20)

func to_world(pixel: Vector2) -> Vector2:
	return frame.origin + (pixel - center) * scale_m / radius
