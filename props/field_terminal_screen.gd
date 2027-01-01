extends Control
## The on-foot map: player in the middle, facing up, over the ground the RV has surveyed.
const Ground := preload("res://props/survey_map.gd")
const FONT = preload("res://assets/fonts/NotoSansMono-Regular.ttf")
const VIEW_M := 200.0 ## Across the glass.
const HEADER := 46.0
const MARGIN := 24.0
const OUTLINE := Color("071316")
const BAR := Color("0d2622")
const INK := Color("caeed7")
const MUTED := Color("7cad9a")
const TRAIL := Color("7ff0c0")
const VEHICLE := Color("ffc87d")
const GROUND_TINT := Color(0.7, 0.7, 0.7)

var active := false
var time := ""
var at := Vector2.ZERO
var heading := 0.0
var outdoors := true
var aboard := false
var known: PlayerNavigation.Record
var _revision := -1
var _ground: Ground

func _ready() -> void:
	_ground = Ground.new()
	_ground.grid_visible = false
	_ground.self_modulate = GROUND_TINT
	_ground.visible = false
	add_child(_ground)
	# Cover every corner as the map turns around the player.
	_ground.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_ground.size = Vector2.ONE * ceilf(size.length() + 32.0)
	_ground.pivot_offset = _ground.size * 0.5
	_ground.position = centre() - _ground.pivot_offset

func centre() -> Vector2:
	return Vector2(size.x * 0.5, (size.y + HEADER) * 0.5)

func pixels_per_metre() -> float:
	return size.x / VIEW_M

func standby() -> void:
	if not active: return
	active = false
	known = null
	_ground.visible = false
	_refresh()

func show_map(new_time: String, navigation: PlayerNavigation, record: PlayerNavigation.Record) -> void:
	if active and known == record and _revision == record.revision and time == new_time \
			and outdoors == navigation.outdoors and aboard == navigation.aboard \
			and at.distance_squared_to(navigation.at) < 0.04 and absf(angle_difference(heading, navigation.heading)) < 0.01: return
	active = true
	known = record
	_revision = record.revision
	time = new_time
	outdoors = navigation.outdoors
	aboard = navigation.aboard
	at = navigation.at if navigation.at.is_finite() else Vector2.ZERO
	heading = navigation.heading
	_ground.visible = true
	_ground.rotation = -heading
	_ground.show_ground(known.terrain, at, 1.0 / pixels_per_metre())
	_refresh()

func _refresh() -> void:
	queue_redraw()
	(get_viewport() as SubViewport).render_target_update_mode = SubViewport.UPDATE_ONCE

func project(point: Vector2) -> Vector2:
	return centre() + (point - at).rotated(-heading) * pixels_per_metre()

## Where the RV marker sits: on the map, or held at its edge when the RV is farther away.
func rv_mark() -> Vector2:
	var spot := project(known.rv)
	return spot if _frame().has_point(spot) else _edge(spot - centre())

func rv_in_view() -> bool:
	return known.rv.is_finite() and _frame().has_point(project(known.rv))

func _frame() -> Rect2:
	return Rect2(0, HEADER, size.x, size.y - HEADER).grow(-MARGIN)

func _edge(direction: Vector2) -> Vector2:
	var half := _frame().size * 0.5
	var reach := minf(half.x / maxf(absf(direction.x), 0.0001), half.y / maxf(absf(direction.y), 0.0001))
	return centre() + direction * reach

func _draw() -> void:
	if not active:
		draw_rect(Rect2(Vector2.ZERO, size), Color("0d201d"))
		draw_string(FONT, Vector2(31, size.y - 30), "STANDBY", HORIZONTAL_ALIGNMENT_LEFT, -1, 23, MUTED.darkened(0.45))
		return
	_draw_trail()
	_centred("N", _edge(Vector2.UP.rotated(-heading)), 24, INK)
	if known.rv.is_finite() and not aboard: _draw_vehicle()
	_draw_player()
	_draw_header()

func _draw_trail() -> void:
	var points := known.trail.duplicate()
	if points.is_empty(): return
	if not aboard and points[-1].distance_to(at) < PlayerNavigation.TRAIL_BREAK: points.append(at)
	if points.size() < 2: return
	for i in points.size(): points[i] = project(points[i])
	draw_polyline(points, OUTLINE, 9.0)
	draw_polyline(points, TRAIL, 5.0)

## Solid while the RV reports its position, hollow once the marker is only the last report.
func _draw_vehicle() -> void:
	var spot := rv_mark()
	if rv_in_view():
		draw_set_transform(spot, known.rv_heading - heading)
		var body := PackedVector2Array([Vector2(0, -19), Vector2(10, -10), Vector2(10, 17), Vector2(-10, 17), Vector2(-10, -10)])
		_shape(body)
	else:
		draw_set_transform(spot, Vector2.UP.angle_to(spot - centre()))
		_shape(PackedVector2Array([Vector2(0, -20), Vector2(17, 13), Vector2(-17, 13)]))
	draw_set_transform(Vector2.ZERO)

func _shape(points: PackedVector2Array) -> void:
	var rim := points.duplicate()
	rim.append(points[0])
	draw_polyline(rim, OUTLINE, 10.0)
	draw_colored_polygon(points, VEHICLE if known.live else OUTLINE)
	draw_polyline(rim, VEHICLE, 4.0)

func _draw_player() -> void:
	var body := PackedVector2Array([Vector2(0, -17), Vector2(12, 13), Vector2(0, 6), Vector2(-12, 13)])
	for i in body.size(): body[i] += centre()
	draw_colored_polygon(body, INK)
	body.append(body[0])
	draw_polyline(body, OUTLINE, 3.0)

func _draw_header() -> void:
	draw_rect(Rect2(0, 0, size.x, HEADER), BAR)
	draw_string(FONT, Vector2(14, 33), time if not time.is_empty() else "--:--", HORIZONTAL_ALIGNMENT_LEFT, -1, 27, MUTED)
	var text := "NO SIGNAL"
	if outdoors and aboard: text = "RV"
	elif outdoors: text = "RV ---" if not known.rv.is_finite() else "%s %d m" % ["RV" if known.live else "LAST RV", roundi(at.distance_to(known.rv))]
	var width := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30).x
	draw_string(FONT, Vector2(size.x - 14 - width, 34), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30, VEHICLE if known.live else INK)

func _centred(text: String, spot: Vector2, font_size: int, color: Color) -> void:
	var width := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var corner := spot + Vector2(-width * 0.5, font_size * 0.36)
	draw_string_outline(FONT, corner, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 8, OUTLINE)
	draw_string(FONT, corner, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
