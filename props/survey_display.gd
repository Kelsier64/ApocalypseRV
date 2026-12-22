extends Control
## The glass shows recorded observations heading-up. The expanded plot is north-up.
const DRIVE_WIDTH_M := 320.0
const OUTLINE := Color("0b161f")
const INK := Color("a9ffcc")
const RIM := Color("427a70")
const RINGS := Color("4e7d7294")
const TICK := Color("72a597")
const FOCUS := Color("b0d3c5")
const SECTOR := Color("23665e7a")
const EDGE := Color("5e968a")
const BEARING := Color("88bcb0")
const Ground := preload("res://props/survey_map.gd")
const Chart := preload("res://core/survey_chart.gd")
const ROUTE := Color("efa15f")
const HIT_PX := 10.0
const BRUSH_PX := 12.0
const GOLD := Color("ffc87d")
const FILED := Color("8fa3b5")
# The dashboard glass is minified about 3:1 in the cab at the default render scale.
# Its notes need widths that survive that, and dimmer ground underneath.
const DASH_LINE := 11.0
const DASH_EDGE := 19.0
const DASH_PIN_ARM := 19.0
const DASH_PIN := 9.0
const DASH_GROUND := Color(0.62, 0.62, 0.62)
var ground: Ground
var offset := Vector2.ZERO
var _pan_pixels := 0.0
var frame := {}
var live := false
var expanded := false
var scale_m := 330.0
var center := Vector2.ZERO
var radius := 1.0
var _origin := Vector2.ZERO
var anchor := Vector2.INF
var pointer := Vector2.INF
var drawing := false
var brushing := false

func show_frame(data: Dictionary, connected: bool) -> void:
	if is_same(data, frame) and connected == live: return
	frame = data
	live = connected
	modulate = Color.WHITE if live or frame.is_empty() else (Color("bdc6ce") if expanded else Color("77828a"))
	_update_ground()
	queue_redraw()

func _line(a: Vector2, b: Vector2, tint: Color, weight := 1.0) -> void:
	draw_line(a, b, tint, weight, true)

func _label(at: Vector2, value: String, tint: Color, height: int) -> void:
	draw_string(RVTerminalTheme.FONT, at, value, HORIZONTAL_ALIGNMENT_LEFT, -1, height, tint)

func _project(point: Vector2) -> Vector2:
	return center + (point - _origin).rotated(ground.rotation) * radius / scale_m

func _ready() -> void:
	clip_contents = true
	ground = Ground.new()
	ground.grid_visible = expanded
	ground.self_modulate = Color.WHITE if expanded else DASH_GROUND
	add_child(ground)
	resized.connect(_layout_plot)
	_layout_plot()

func _layout_plot() -> void:
	# Hit testing must match the plot even before the next redraw.
	if expanded:
		radius = maxf(1.0, floorf(minf(size.x, size.y) * 0.5) - 28)
		center = size * 0.5 - offset * radius / scale_m
	else:
		center = size * Vector2(0.5, 0.56)
		scale_m = DRIVE_WIDTH_M * 0.5
		radius = maxf(1.0, size.x * 0.5)
		# Cover all four corners as the map turns around the off-centre RV.
		ground.set_anchors_preset(Control.PRESET_TOP_LEFT)
		ground.size = Vector2.ONE * (ceilf(center.length()) + 32) * 2.0
		ground.pivot_offset = ground.size * 0.5
	_update_ground()

func _update_ground() -> void:
	_origin = frame.get("origin", Vector2.ZERO)
	ground.show_ground(frame.get("terrain", {}), _origin + offset, scale_m / radius)
	if not expanded:
		ground.rotation = -float(frame.get("heading", 0.0))
		ground.position = center - ground.pivot_offset

# Move the cached terrain between radio samples without querying the world.
func follow_rv(at: Vector2, heading: float) -> void:
	if expanded or not live or frame.is_empty(): return
	if _origin.distance_squared_to(at) < 0.001 and absf(angle_difference(-ground.rotation, heading)) < 0.0005: return
	_origin = at
	ground.rotation = -heading
	ground.position = _project(ground.centre) - ground.pivot_offset
	queue_redraw()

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

func _search_area(area: PackedVector2Array) -> void:
	var pixels := PackedVector2Array()
	for vertex in area: pixels.append(_project(vertex))
	# Clip to the display, without inventing edges at its boundary.
	draw_colored_polygon(pixels, Color(GOLD, 0.30))
	pixels.append(pixels[0])
	draw_polyline(pixels, GOLD, 2.0 if expanded else 3.5, true)

func _bearing_label(at: Vector2, value: String, tint: Color, font: int, opacity := 1.0) -> void:
	draw_rect(Rect2(at - Vector2(2, font), Vector2(value.length() * font * 0.61 + 4, font + 5)), Color("0b161f", 0.91 * opacity))
	_label(at, value, Color(tint, opacity), font)

func _rim_alpha() -> float:
	return maxf(0.0, 1.0 - _pan_pixels / 50.0)

func _fan_radius() -> float:
	if _pan_pixels == 0.0: return radius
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
		highlight.append(center + direction * radius)
	draw_colored_polygon(fan, SECTOR)
	for edge in [fan[1], fan[-1]]: _line(center, edge, EDGE)
	var opacity := _rim_alpha()
	_distance_rings(opacity)
	if opacity <= 0: return
	draw_arc(center, radius, 0.0, TAU, 160, Color(RIM, opacity), 1.2, true)
	draw_polyline(highlight, Color(BEARING, opacity), 2.0, true)
	for i in 72:
		var dir := Vector2.UP.rotated(TAU * i / 72)
		var cardinal := i % 18 == 0
		var length := 13 if cardinal else (8 if i % 3 == 0 else 4)
		var tint := FOCUS if cardinal else (TICK if i % 3 == 0 else Color(TICK, 0.65))
		tint.a *= opacity
		_line(center + dir * (radius - length), center + dir * radius, tint, 1.8 if cardinal else 1.2)
		var spoke := absf(angle_difference(az, TAU * i / 72)) > half + 0.00001
		if cardinal:
			if spoke: _line(center, center + dir * (radius - length), Color(RINGS, RINGS.a * opacity))
			_bearing_label(center + dir * (radius + font * 0.92) + Vector2(-font * 0.32, font * 0.35), "NESW"[i / 18], FOCUS, font, opacity)
		elif i % 9 == 0:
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
	if frame.is_empty():
		if expanded: _label(size * 0.5 - Vector2(42, 0), "NO DATA", GOLD, 18)
		return
	if expanded:
		_scan_wave()
		_dial(18)
	_track()
	for region in frame.regions: _search_area(region.area)
	for site: Dictionary in frame.get("records", []): _record(site)
	for fix in frame.fixes: _fix(fix)
	if expanded: _live_bearings()
	_notes()
	_vehicle()
	if expanded: _plot_grid()

func metres(pixels: float) -> float:
	return pixels * scale_m / radius

# A pin, a line end or the RV under the cursor, or INF over open ground.
func hit_point(pixel: Vector2) -> Vector2:
	var point := to_world(pixel)
	var margin := metres(HIT_PX)
	var pin := Chart.nearest(frame.marks, point, margin)
	if pin >= 0: return frame.marks[pin]
	var end := Chart.nearest(frame.lines, point, margin)
	if end >= 0: return frame.lines[end]
	if pixel.distance_to(center) < HIT_PX: return _origin
	return Vector2.INF

func snap_point(pixel: Vector2) -> Vector2:
	var hit := hit_point(pixel)
	return hit if hit.is_finite() else to_world(pixel)

# Length of the connected line under the pixel, or a negative value.
func line_length_at(pixel: Vector2) -> float:
	var i := Chart.nearest_line(frame.lines, to_world(pixel), metres(HIT_PX))
	return Chart.route_length(frame.lines, frame.lines[i]) if i >= 0 else -1.0

# The previewed segment and the whole line it would extend, in metres.
func draft_lengths() -> Vector2:
	if not drawing or not anchor.is_finite() or not pointer.is_finite(): return Vector2.ZERO
	var step := anchor.distance_to(snap_point(pointer))
	return Vector2(step, Chart.route_length(frame.lines, anchor) + step)

func _notes() -> void:
	var hover := expanded and live and pointer.is_finite()
	var pin := -1
	var line := -1
	if hover and not drawing and not brushing:
		var point := to_world(pointer)
		pin = Chart.nearest(frame.marks, point, metres(HIT_PX))
		if pin < 0: line = Chart.nearest_line(frame.lines, point, metres(HIT_PX))
	for i in range(0, frame.lines.size(), 2):
		var a := _project(frame.lines[i])
		var b := _project(frame.lines[i + 1])
		if expanded:
			_line(a, b, OUTLINE, 4.5)
			_line(a, b, Color.WHITE if i == line else ROUTE, 2.2)
			for end in [a, b]:
				draw_rect(Rect2(end - Vector2(2, 2), Vector2(4, 4)), GOLD)
		else:
			# Round ends close the gaps at bends.
			for end in [a, b]: draw_circle(end, DASH_EDGE * 0.5, OUTLINE)
			_line(a, b, OUTLINE, DASH_EDGE)
	if not expanded:
		for i in range(0, frame.lines.size(), 2):
			var a := _project(frame.lines[i])
			var b := _project(frame.lines[i + 1])
			for end in [a, b]: draw_circle(end, DASH_LINE * 0.5, ROUTE)
			_line(a, b, ROUTE, DASH_LINE)
	for i in frame.marks.size():
		var pos := _project(frame.marks[i])
		for dir in [Vector2.UP, Vector2.RIGHT]:
			var arm: Vector2 = dir * (8.0 if expanded else DASH_PIN_ARM)
			if not expanded: _line(pos - arm * 1.2, pos + arm * 1.2, OUTLINE, DASH_EDGE)
			_line(pos - arm, pos + arm, Color.WHITE if i == pin else GOLD, 2.0 if expanded else DASH_PIN)
	if not hover: return
	if brushing:
		draw_circle(pointer, BRUSH_PX, Color(OUTLINE, 0.35))
		draw_arc(pointer, BRUSH_PX, 0, TAU, 32, FOCUS, 1.5, true)
	elif drawing:
		var tip := _project(snap_point(pointer))
		if anchor.is_finite():
			var start := _project(anchor)
			draw_rect(Rect2(start - Vector2(3, 3), Vector2(6, 6)), GOLD)
			if start.distance_to(tip) > 2.0:
				draw_dashed_line(start, tip, GOLD, 2.0, 6.0)
				var lengths := draft_lengths()
				var text := Chart.distance_text(lengths.x)
				if lengths.y - lengths.x > 0.5: text += "  ·  " + Chart.distance_text(lengths.y)
				var width := text.length() * 15 * 0.61
				var at := tip + Vector2(12, -10)
				if at.x + width > size.x - 4: at.x = tip.x - 12 - width
				if at.y < 20: at.y = tip.y + 24
				_bearing_label(at, text, GOLD, 15)
		draw_rect(Rect2(tip - Vector2(5, 5), Vector2(10, 10)), GOLD, false, 1.5)

func _track() -> void:
	var reach := radius * 50 / scale_m
	var view := Rect2(Vector2.ZERO, size).grow(reach)
	for i in range(1, frame.trail.size()):
		if frame.surface[i] == Chart.Surface.GAP: continue
		var b := _project(frame.trail[i])
		if not view.has_point(b): continue
		var a := _project(frame.trail[i - 1])
		if expanded:
			_line(a, b, Color("8aaed4"), 4.0 if frame.surface[i] == Chart.Surface.ROAD else 1.5)
		else:
			var end := a.lerp(b, 0.65)
			_line(a, end, OUTLINE, 5.0)
			_line(a, end, Color("a6d8de"), 2.5)

func _fix(fix: Dictionary) -> void:
	var pos := _project(fix.point)
	var uncertainty: float = fix.radius * radius / scale_m
	if uncertainty > 5.0:
		draw_circle(pos, uncertainty, Color(GOLD, 0.10))
		draw_arc(pos, uncertainty, 0.0, TAU, 64, GOLD, 1.5 if expanded else 4.0, true)
	if expanded:
		draw_arc(pos, 5.0, 0.0, TAU, 20, Color("78aaa5"), 2.0, true)
	else:
		draw_circle(pos, 8.0, OUTLINE)
		draw_circle(pos, 5.0, GOLD)
	if fix.visited: _line(pos + Vector2(-5, 8), pos + Vector2(5, 8), INK, 2.0)

# An old record is drawn dimmer than anything the player has measured.
func _record(site: Dictionary) -> void:
	var pos := _project(site.point)
	var reach := 7.0 if expanded else 17.0
	var outline := PackedVector2Array()
	for corner in [Vector2.UP, Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT, Vector2.UP]: outline.append(pos + corner * reach)
	draw_polyline(outline, OUTLINE, 5.0 if expanded else DASH_EDGE * 0.7, true)
	draw_polyline(outline, FILED, 2.0 if expanded else DASH_PIN * 0.7, true)
	if expanded: _bearing_label(pos + Vector2(12, 5), site.name, FILED, 14)

func _live_bearings() -> void:
	var extent := _fan_radius()
	for ray in frame.rays:
		var cone := PackedVector2Array([center])
		for i in 9:
			cone.append(center + Vector2.UP.rotated(ray.angle + ray.spread * (i / 4.0 - 1)) * extent)
		draw_colored_polygon(cone, Color(FOCUS, 0.27))
		for edge in [cone[1], cone[-1]]: _line(center, edge, FOCUS, 1.6)

func _vehicle() -> void:
	var arrow := PackedVector2Array()
	for p in [Vector2(0, -12), Vector2(8, 9), Vector2(0, 5), Vector2(-8, 9)]:
		arrow.append(center + (p.rotated(frame.heading) if expanded else p * 2.35))
	draw_colored_polygon(arrow, Color.WHITE)
	arrow.append(arrow[0])
	draw_polyline(arrow, OUTLINE, 1.6 if expanded else 5.0, true)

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
	return _origin + (pixel - center).rotated(-ground.rotation) * scale_m / radius
