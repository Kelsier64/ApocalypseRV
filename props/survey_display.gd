extends Control
## Shared instrument artwork for the tablet glass and enlarged panel.
const INK := Color("a9ffcc")
const RIM := Color("427a70")
const RINGS := Color("4e7d7294")
const TICK := Color("72a597")
const FOCUS := Color("b0d3c5")
const SECTOR := Color("23665e7a")
const EDGE := Color("5e968a")
const BEARING := Color("88bcb0")
const Ground := preload("res://props/survey_map.gd")
const GOLD := Color("ffc87d")
var ground: Ground
var offset := Vector2.ZERO
var _pan_pixels := 0.0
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
	if expanded:
		modulate = Color.WHITE if live or frame.is_empty() else Color("bdc6ce")
		_update_ground()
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
	if expanded:
		clip_contents = true
		scale_m = 330.0
		ground = Ground.new()
		add_child(ground)
	resized.connect(_layout_plot)
	_layout_plot()

func _layout_plot() -> void:
	# Hit testing must match the plot even before the next redraw.
	if expanded:
		radius = maxf(1.0, floorf(minf(size.x, size.y) * 0.5) - 28)
		center = size * 0.5 - offset * radius / scale_m
		_update_ground()
	else:
		center = size * Vector2(0.5, 0.49)
		radius = minf(size.x * 0.43, size.y * 0.329)

func _update_ground() -> void:
	ground.show_ground(frame.get("terrain", {}), frame.get("origin", Vector2.ZERO) + offset, scale_m / radius)

func center_on_rv() -> void:
	set_view(Vector2.ZERO, scale_m)
	_pan_pixels = 0.0

func set_view(pan: Vector2, distance: float) -> void:
	# Count drag travel, so zooming or crossing the RV cannot reverse the fade.
	_pan_pixels += offset.distance_to(pan) * radius / scale_m
	offset = pan
	scale_m = clampf(distance, 66.0, 4000.0)
	_layout_plot()
	queue_redraw()

func _search_area(area: PackedVector2Array, rim: PackedVector2Array) -> void:
	var pixels := PackedVector2Array()
	for vertex in area: pixels.append(_project(vertex))
	if expanded:
		# Control clipping preserves the real survey boundary when it crosses the view.
		draw_colored_polygon(pixels, Color(GOLD, 0.30))
		pixels.append(pixels[0])
		draw_polyline(pixels, GOLD, 2.0, true)
		return
	for clipped in Geometry2D.intersect_polygons(pixels, rim):
		if clipped.size() < 3: continue
		draw_colored_polygon(clipped, Color(GOLD, 0.30))
		clipped.append(clipped[0])
		draw_polyline(clipped, GOLD, 2.0, true)

func _bearing_label(at: Vector2, value: String, tint: Color, font: int, opacity := 1.0) -> void:
	if expanded:
		draw_rect(Rect2(at - Vector2(2, font), Vector2(value.length() * font * 0.61 + 4, font + 5)), Color("0b161f", 0.91 * opacity))
	_label(at, value, Color(tint, opacity), font)

func _rim_alpha() -> float:
	if not expanded: return 1.0
	return maxf(0.0, 1.0 - _pan_pixels / 50.0)

func _fan_radius() -> float:
	if not expanded or _pan_pixels == 0.0: return radius
	# Clip aim to the viewport. Keep even the chords of the outer arc beyond its farthest corner.
	var corner := center.abs().max((size - center).abs())
	return corner.length() * 1.01

# The scale bar and range rings use the same 1/2/5 metre intervals.
func _interval() -> float:
	var limit := scale_m * 0.4
	var unit := pow(10.0, floorf(log(limit) / log(10.0)))
	if unit * 5.0 <= limit: return unit * 5.0
	if unit * 2.0 <= limit: return unit * 2.0
	return unit

func _distance_rings(opacity: float) -> void:
	if not expanded:
		for i in range(1, 4):
			draw_arc(center, radius * i / 4.0, 0.0, TAU, 128, RINGS, 1.2, true)
		return
	var metres := _interval()
	var step := metres * radius / scale_m
	var limit := radius * lerpf(1.6, 0.96, opacity)
	var tint := Color(RINGS, RINGS.a * lerpf(0.48, 1.0, opacity))
	for i in range(1, floori(limit / step) + 1):
		var r := step * i
		draw_arc(center, r, 0, TAU, 160, tint, 1.0, true)
		if r > radius - 30 and opacity > 0: continue
		var at := center + Vector2.UP.rotated(deg_to_rad(73)) * r
		if Rect2(Vector2(35, 60), size - Vector2(70, 110)).has_point(at):
			var text := "%dm" % (metres * i)
			_bearing_label(at + Vector2(-4 * text.length(), 5), text, FOCUS, 13)

func _dial(font: int) -> void:
	var az := deg_to_rad(frame.azimuth)
	var half := deg_to_rad(frame.width) / 2.0
	var extent := _fan_radius()
	var fan := PackedVector2Array([center])
	var highlight := PackedVector2Array()
	# Use the same north-based directions even when panning extends the fan beyond the rim.
	for i in 51:
		var direction := Vector2.UP.rotated(az + half * (i / 25.0 - 1.0))
		fan.append(center + direction * extent)
		if expanded: highlight.append(center + direction * radius)
	draw_colored_polygon(fan, SECTOR if expanded else Color("164338"))
	for edge in [fan[1], fan[-1]]: _line(center, edge, EDGE)
	var opacity := _rim_alpha()
	_distance_rings(opacity)
	if opacity <= 0: return
	draw_arc(center, radius, 0.0, TAU, 160, Color(RIM, opacity), 1.2, true)
	if expanded:
		draw_polyline(highlight, Color(BEARING, opacity), 2.0, true)
	for i in 72:
		var dir := Vector2.UP.rotated(TAU * i / 72)
		var cardinal := i % 18 == 0
		var length := 13 if cardinal else (8 if i % 3 == 0 else 4)
		var tint := FOCUS if cardinal else (TICK if i % 3 == 0 else Color(TICK, 0.65))
		tint.a *= opacity
		_line(center + dir * (radius - length), center + dir * radius, tint, 1.8 if cardinal else 1.2)
		var spoke := not expanded or absf(angle_difference(az, TAU * i / 72)) > half + 0.00001
		if cardinal:
			if spoke: _line(center, center + dir * (radius - length), Color(RINGS, RINGS.a * opacity))
			_bearing_label(center + dir * (radius + font * 0.92) + Vector2(-font * 0.32, font * 0.35), "NESW"[i / 18], FOCUS, font, opacity)
		elif expanded and i % 9 == 0:
			if spoke: draw_dashed_line(center, center + dir * (radius - 14), Color(RINGS, 0.46 * opacity), 1.0, 4.0)
			_bearing_label(center + dir * (radius + 23) + Vector2(-15, 6), "%03d" % (i * 5), RVTerminalTheme.DIM, 16, opacity)

# A sparse band of stationary cell-sized dots, strongest at the advancing edge.
# Anchor it to the scan site in metres so panning and zooming keep it on the terrain.
func _scan_wave() -> void:
	var distance: int = frame.get("scan_radius", -1)
	if not live or distance <= 0: return
	var step := SurveyAntenna.Terrain.STEP
	var pitch := step * radius / scale_m
	var origin := _project(frame.scan_origin)
	var edge := roundi(float(distance) / step)
	var view := Rect2(Vector2.ZERO, size).grow(pitch)
	if not view.intersects(Rect2(origin - Vector2.ONE * edge * pitch, Vector2.ONE * 2 * edge * pitch)): return
	const DEPTH := 8
	for row in range(maxi(1, edge - DEPTH + 1), edge + 1):
		var strength := 1.0 - float(edge - row) / DEPTH
		var samples := ceili(TAU * row)
		for i in samples:
			var grain := hash(Vector2i(row, i)) % 100
			if grain > strength * 62.0: continue
			var point := origin + Vector2.UP.rotated(TAU * i / samples) * row * pitch
			if not view.has_point(point): continue
			var width := clampf(pitch * (0.52 if grain > 21 else 0.86), 1.0, 6.0)
			draw_rect(Rect2((point - Vector2.ONE * width * 0.5).round(), Vector2.ONE * width), Color(FOCUS, strength * 0.68))

func _draw() -> void:
	var font := 18 if expanded else 24
	if not expanded:
		draw_rect(Rect2(Vector2.ZERO, size), Color("081c1c"))
	if frame.is_empty():
		_label(size * 0.5 - Vector2(42 if expanded else 55, 0), "NO DATA", GOLD, font)
		return
	var heading: float = frame.heading
	if expanded: _scan_wave()
	_dial(font)
	for i in range(1, frame.trail.size()):
		var a := _project(frame.trail[i - 1])
		var b := _project(frame.trail[i])
		if a.distance_to(b) > radius * 50 / scale_m: continue
		if not expanded and maxf(a.distance_to(center), b.distance_to(center)) > radius: continue
		_line(a, b, Color("8aaed4"), 4.0 if frame.paved[i] else 1.5)
	if not frame.regions.is_empty():
		var rim := PackedVector2Array()
		if not expanded:
			for i in 96: rim.append(center + Vector2.UP.rotated(TAU * i / 96.0) * radius)
		for region in frame.regions:
			_search_area(region.area, rim)
	for fix in frame.fixes:
		var pos := _project(fix.point)
		if not expanded and pos.distance_to(center) > radius: continue
		var uncertainty: float = fix.radius * radius / scale_m
		if uncertainty > 5.0 and (expanded or pos.distance_to(center) + uncertainty <= radius):
			draw_circle(pos, uncertainty, Color(GOLD, 0.10))
			draw_arc(pos, uncertainty, 0.0, TAU, 64, GOLD, 1.5, true)
		draw_arc(pos, 5.0, 0.0, TAU, 20, Color("78aaa5"), 2.0, true)
		if fix.visited: _line(pos + Vector2(-5, 8), pos + Vector2(5, 8), INK, 2.0)
	var extent := _fan_radius()
	var selected: int = preview if preview else frame.channel
	for ray in frame.rays:
		var hot: bool = selected != 0 and ray.band == selected
		var tint := FOCUS if hot else BEARING
		if ray.overload: tint = Color("d38f7f")
		if selected and not hot: tint.a = 0.43
		var end: Vector2 = _project(ray.fix) if ray.fix.is_finite() else Vector2.INF
		if not end.is_finite() or (not expanded and end.distance_to(center) > radius):
			var cone := PackedVector2Array([center])
			for i in 9:
				cone.append(center + Vector2.UP.rotated(ray.angle + ray.spread * (i / 4.0 - 1)) * extent)
			draw_colored_polygon(cone, Color(tint, tint.a * (0.27 if hot else 0.13)))
			for edge in [cone[1], cone[-1]]: _line(center, edge, tint, 1.6 if hot else 1.1)
			if expanded and hot and frame.rays.size() == 1:
				var at := center + Vector2.UP.rotated(ray.angle) * (radius - 40)
				draw_rect(Rect2(at - Vector2(28, 12), Vector2(56, 24)), Color("0b161f"))
				_label(at + Vector2(-24, 6), "CH %02d" % ray.band, FOCUS, 16)
		else:
			_line(center, end, tint, 1.6)
			draw_circle(end, 5, tint)
	for mark in frame.marks:
		var pos := _project(mark)
		if expanded or pos.distance_to(center) <= radius:
			for dir in [Vector2.UP, Vector2.RIGHT]: _line(pos - dir * 8, pos + dir * 8, GOLD, 2.0)
	var arrow := PackedVector2Array()
	for p in [Vector2(0, -12), Vector2(8, 9), Vector2(0, 5), Vector2(-8, 9)]:
		arrow.append(center + p.rotated(heading))
	draw_colored_polygon(arrow, Color.WHITE)
	if expanded:
		arrow.append(arrow[0])
		draw_polyline(arrow, Color("0b161f"), 1.6, true)
		_plot_grid()
		return
	_label(Vector2(12, font + 6), ("LIVE  " if live else "LAST  ") + frame.stamp, INK if live else GOLD, font)
	_label(Vector2(size.x - 5.1 * font, font + 6), "%d m" % scale_m, INK, font)
	_label(Vector2(12, size.y - 12), "%03d°  G%02d" % [frame.azimuth, frame.gain], INK, font)
	var step := size.x * 0.45 / SignalSurvey.CHANNELS
	for i in SignalSurvey.CHANNELS:
		var height := 3.0 + minf(1.0, frame.spectrum[i]) * font * 1.45
		var tint := Color("647e74") if (i + 1) in frame.weak else BEARING
		if frame.channel == i + 1: tint = GOLD
		draw_rect(Rect2(size.x * 0.51 + step * i, size.y - 12 - height, step - 3, height), tint)

func _plot_grid() -> void:
	for x in [0.0, size.x - 86.0]:
		draw_rect(Rect2(x, 0, 86, 53), Color("0b161fdf"))
	var distance := _interval()
	var pos := Vector2(10, size.y - 13)
	var length := distance * radius / scale_m
	draw_rect(Rect2(pos - Vector2(7, 35), Vector2(maxf(length, 74) + 14, 45)), Color("0b161fdf"))
	_label(pos - Vector2(0, 10), "%d m" % distance, RVTerminalTheme.INK, 16)
	_line(pos, pos + Vector2.RIGHT * length, RVTerminalTheme.INK, 2.0)
	draw_rect(Rect2(size - Vector2(127, 31), Vector2(127, 31)), Color("0b161fdf"))
	_label(size - Vector2(117, 10), "%03d° ±%d°" % [frame.azimuth, frame.width / 2], FOCUS, 17)
	if _rim_alpha() > 0:
		_label(Vector2(5, 18), "RADIUS", RVTerminalTheme.DIM, 16)
		_label(Vector2(5, 45), "%d m" % scale_m, RVTerminalTheme.CYAN, 20)
	else:
		_label(Vector2(5, 18), "TO RV", RVTerminalTheme.DIM, 16)
		var bearing := posmod(roundi(rad_to_deg(Vector2.UP.angle_to(-offset))), 360)
		_label(Vector2(5, 45), "---" if offset.is_zero_approx() else "%03d°" % bearing, RVTerminalTheme.CYAN, 20)
	_label(Vector2(size.x - 77, 18), "HEADING", RVTerminalTheme.DIM, 16)
	var heading := "---" if frame.is_empty() else "%03d°" % posmod(roundi(rad_to_deg(frame.heading)), 360)
	_label(Vector2(size.x - 55, 45), heading, RVTerminalTheme.CYAN, 20)

func to_world(pixel: Vector2) -> Vector2:
	return frame.origin + (pixel - center) * scale_m / radius
