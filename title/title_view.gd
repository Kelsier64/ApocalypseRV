class_name TitleView
extends Control
## Draws the terminal: three panes with thin borders and a status bar, in the pixels of a bitmap font.
## Everything is laid out in view units, where a terminal cell is 16 by 32 and a printed cell 10 by 16.
## Screens are only ever scaled by whole numbers, so other sizes get more columns and rows instead.

const COLORS: Dictionary[StringName, Color] = {&"fg": Color("d3d7cf"), &"dim": Color("888a85"), &"line": Color("555753"), &"ok": Color("73d216"),
	&"bad": Color("ef2929"), &"warn": Color("edd400"), &"user": Color("8ae234"), &"path": Color("729fcf"), &"bar": Color("4e9a06"),
	&"eye": Color.WHITE, &"back": Color.BLACK}
const TEXT := preload("res://assets/fonts/spleen/spleen_8x16.png")
const PRINT := preload("res://assets/fonts/spleen/spleen_5x8.png")
const CELL := Vector2(16, 32)
const DOT := Vector2(10, 16) ## One character of the figure.
const MENU_COLUMNS := 26
const BODY_COLUMNS := 33
const MENU_TOP := 8
const RECORD_TOP := 12 ## The lost unit's record, on the failure screen.
const JOBS_TOP := Vector2i(14, 22) ## The list of jobs, on the main menu and under that record.
const DRAFT := Vector2(1920, 1080) ## The size the rare events were composed for.
const DRAFT_FEED := Vector2(448, 944) ## Left edge and width of its middle pane.
# The one who stands in the log: each part a segment with its thickness, the head and neck first.
const MAN: Array[Array] = [[0, 40, 0, 58, 31], [0, 85, 0, 115, 15], [-48, 140, 48, 140, 24], [-24, 160, -20, 290, 38], [24, 160, 20, 290, 38],
	[-68, 150, -98, 285, 14], [68, 150, 98, 285, 14], [-98, 285, -104, 345, 15], [98, 285, 104, 345, 15], [-26, 310, -30, 570, 24], [26, 310, 30, 570, 24]]
const PLACES: Array[Vector3] = [Vector3(1190, 500, .72), Vector3(1090, 250, 1.25), Vector3(990, 250, 2.2), Vector3(912, 430, 4)] ## Middle, head height and size.
const FACE := Vector2(245, 350) ## Half size of the face that looks out.

var screen: TitleScreen
var unit_scale := 1.0 ## Pixels of the window per view unit.
var columns := 120
var lines := 32 ## Rows of the log pane.
var feed_columns := 59
var _extent := DRAFT
var _split := 87 ## Column of the body pane's border.
var _feet := 984.0
var _gap_key := []
var _gap: Array[Rect2] = []
var _face_key := []
var _face: Array[Array] = []
var _cover: Array[Array] = []


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(_lay_out)
	_lay_out()


func _lay_out() -> void:
	unit_scale = maxf(1.0, floorf(minf(size.x / 960.0, size.y / 540.0))) / 2.0
	_extent = (size / unit_scale).max(DRAFT) # A smaller window cuts off the right and the bottom.
	columns = int(_extent.x / CELL.x)
	lines = int((_extent.y - CELL.y) / CELL.y)
	_split = columns - BODY_COLUMNS
	feed_columns = _split - MENU_COLUMNS - 2
	_feet = (lines - 1) * CELL.y - 8.0
	_gap_key = []
	_face_key = []
	_cover = []


func item_at(point: Vector2) -> int:
	if point.x > MENU_COLUMNS * CELL.x: return -1
	var index := floori(point.y / CELL.y) - MENU_TOP
	return index if index >= 0 and index < screen.items().size() else -1


func item_place(index: int) -> Vector2:
	return Vector2(10, MENU_TOP + index + .5) * CELL


func _body_left() -> float:
	return (_split + 2) * CELL.x


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), COLORS.back)
	if screen.black: return
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * unit_scale)
	var events := screen.events
	for column: int in [MENU_COLUMNS, _split]:
		draw_rect(Rect2(column * CELL.x + 6, 0, 2, _extent.y - CELL.y), COLORS.line)
	_draw_jobs()
	if events.hanging > 0: _draw_hanging()
	_draw_menu()
	_draw_feed()
	if not events.absent: _draw_body()
	if events.hole > 0: _draw_gap()
	if not events.fingers.is_empty(): _draw_face()
	_draw_progress()
	_draw_status()
	if screen.spread > 0.0: _draw_cover()


func _text(column: float, row: float, text: String, color: StringName) -> void:
	var at := Vector2(column * CELL.x, row * CELL.y)
	for character in text:
		if character == "█": draw_rect(Rect2(at, CELL), COLORS[color])
		else: _glyph(TEXT, CELL, character.unicode_at(0), at, COLORS[color])
		at.x += CELL.x


func _glyph(sheet: Texture2D, cell: Vector2, code: int, at: Vector2, color: Color) -> void:
	if code <= 32 or code > 126: return
	var source := cell / 2.0
	draw_texture_rect_region(sheet, Rect2(at, cell), Rect2(Vector2((code - 32) % 16, (code - 32) / 16) * source, source), color)


func _draw_menu() -> void:
	_text(1, 0, "dispatch tty1", &"fg")
	_text(1, 2, "Last login: unit %d" % (screen.unit - 1), &"dim")
	_text(1, 3, "No mail.", &"dim")
	if screen.choosing: _text(1, 6, "difficulty:", &"dim")
	var items := screen.items()
	for i in items.size():
		if i == screen.selected:
			draw_rect(Rect2(Vector2(1, MENU_TOP + i) * CELL, Vector2(24, 1) * CELL), COLORS.fg)
			_text(1, MENU_TOP + i, "> " + items[i], &"back")
		else: _text(3, MENU_TOP + i, items[i], &"fg")


func _draw_jobs() -> void:
	var lost := screen.mode == TitleScreen.Mode.LOST
	if lost:
		var record := screen.record_rows()
		for i in screen.recorded: _text(1, RECORD_TOP + i, record[i], &"fg" if i == 0 else &"dim")
	var copying := screen.body != null and screen.printed < screen.total
	var rows := screen.jobs.rows(screen.unit if copying else 0, screen.printed)
	var top := JOBS_TOP.y if lost else JOBS_TOP.x
	for i in rows.size():
		# The head that comes down pushes the list away.
		if (top + i) * CELL.y >= screen.events.hanging * DOT.y: _text(1, top + i, rows[i], &"dim")


func _draw_feed() -> void:
	var first := maxi(0, screen.feed.size() - lines)
	for i in range(first, screen.feed.size()):
		var column := MENU_COLUMNS + 2
		for segment: Array in screen.feed[i]:
			_text(column, i - first, segment[0], segment[1])
			column += segment[0].length()
		if i == screen.feed.size() - 1 and screen.cursor and fmod(screen.clock, 1.06) < .53:
			draw_rect(Rect2(Vector2(column, i - first) * CELL, CELL), COLORS.fg)


func _row(row: PackedInt32Array, at: Vector2) -> void:
	for i in row.size():
		var cell := row[i]
		if cell != 0: _glyph(PRINT, DOT, cell, at + Vector2(i * DOT.x, 0), COLORS.fg)


func _draw_body() -> void:
	var events := screen.events
	var left := _body_left() - events.near * DOT.x
	var head := screen.total - UnitPrint.HEAD_ROWS
	for k in screen.paper.size():
		var lifted := events.extra_neck if k >= head else 0
		_row(screen.paper[k], Vector2(left, _feet - (k + 1 + lifted) * DOT.y))
	for i in events.extra_neck: _row(screen.paper[head - 1], Vector2(left, _feet - (head + i + 1) * DOT.y))
	if screen.body != null and (events.watching or events.glance):
		var turned := roundi(events.tilt / UnitPrint.CELL.x)
		var sunk := roundi(UnitPrint.drop(events.tilt) / UnitPrint.CELL.y)
		var eyes := Vector2(left + (21 + turned) * DOT.x, _feet - (screen.total - 4 - sunk + events.extra_neck) * DOT.y)
		_eyes(eyes)
		if screen.body.misprint == &"heads": _eyes(eyes + Vector2(UnitPrint.SECOND_EYES) * DOT)
	if events.at_border():
		for i in 4:
			for k in 9:
				var at := Vector2(_split * CELL.x + 52 - k * DOT.x, _feet - (28 - i * 2) * DOT.y)
				draw_rect(Rect2(at, DOT), COLORS.back)
				_glyph(PRINT, DOT, "###%%%**=".unicode_at(k), at, COLORS.eye)
	if screen.printed > 0 and screen.printed < screen.total:
		var y := _feet - screen.printed * DOT.y - 2
		draw_rect(Rect2(_body_left(), y, UnitPrint.COLUMNS * DOT.x, 2), COLORS.line)
		draw_rect(Rect2(_body_left() + screen.head_column * DOT.x, y, DOT.x, 2), COLORS.fg)


## Two characters that move to the pointer's side, each in a dark gap.
func _eyes(at: Vector2) -> void:
	var lid := screen.events.lid
	for side: int in [0, 5]:
		var gap := at + Vector2(side * DOT.x, 0)
		var eye := gap + Vector2(DOT.x if screen.pointer.x > gap.x + DOT.x else 0.0, 0)
		draw_rect(Rect2(gap, Vector2(DOT.x * 2, DOT.y)), COLORS.back)
		_glyph(PRINT, DOT, "o-_".unicode_at(lid), eye, COLORS.dim if lid == TitleEvents.Lid.SHUT else COLORS.eye)


## The head comes down behind the menu, upside down.
func _draw_hanging() -> void:
	var events := screen.events
	var bottom := events.hanging * DOT.y
	var head := screen.total - UnitPrint.HEAD_ROWS
	draw_set_transform_matrix(Transform2D(Vector2(unit_scale, 0), Vector2(0, -unit_scale), Vector2(226, bottom) * unit_scale))
	for i in events.hanging:
		var row := screen.paper[screen.total - 1 - i] if i < UnitPrint.HEAD_ROWS else screen.paper[head - 1]
		_row(row.slice(16, 33), Vector2(0, i * DOT.y))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * unit_scale)
	if events.looking: _eyes(Vector2(226 + 5 * DOT.x, bottom - 5 * DOT.y))


func _draw_progress() -> void:
	if screen.printed == 0: return
	var share := float(screen.printed + screen.events.extra_neck + screen.events.hanging) / screen.total
	_text(_split + 2, lines - 1, "unit%d %s" % [screen.unit, TitleScreen.bar(share, 14)], &"fg")


func _draw_status() -> void:
	var row := _extent.y / CELL.y - 1.0
	draw_rect(Rect2(0, row * CELL.y, _extent.x, CELL.y), COLORS.bar)
	var time := Time.get_time_dict_from_system()
	var right := "\"unit%d\" %02d:%02d" % [screen.unit, time.hour, time.minute]
	_text(0, row, "[dispatch] %d:lost  %d:lost- %d:%s*" % [screen.unit - 2, screen.unit - 1, screen.unit, screen.job], &"back")
	_text(columns - right.length(), row, right, &"back")


## Characters spreading from the body over the whole screen.
func _draw_cover() -> void:
	if _cover.is_empty():
		var rng := RandomNumberGenerator.new()
		rng.seed = 9
		var middle := Vector2(_body_left() + 246, _feet - 424)
		for y in ceili(_extent.y / DOT.y):
			for x in ceili(_extent.x / DOT.x):
				var at := Vector2(x, y) * DOT
				var away := ((at - middle) / (Vector2(1900, 1300) * _extent / DRAFT)).length()
				_cover.append([(rng.randf() * .35 + away) / 1.5, at, UnitPrint.RAMP.unicode_at(2 + rng.randi() % 8)])
	for cell in _cover:
		if cell[0] >= screen.spread: continue
		draw_rect(Rect2(cell[1], DOT), COLORS.back)
		_glyph(PRINT, DOT, cell[2], cell[1], COLORS.fg)


# ---- It is gone: a person-shaped gap in the log ----

func _place(stage: int) -> Vector3:
	var place := PLACES[stage - 1]
	var tall := _extent.y / DRAFT.y
	return Vector3((MENU_COLUMNS + 2) * CELL.x + (place.x - DRAFT_FEED.x) / DRAFT_FEED.y * feed_columns * CELL.x, place.y * tall, place.z * tall)


func _draw_gap() -> void:
	var events := screen.events
	var place := _place(events.hole)
	var key := [events.hole, events.lean, events.found]
	if key != _gap_key:
		_gap_key = key
		_gap = _blanked(place, events.lean, lines - 1 if events.found else lines)
	for blank in _gap: draw_rect(blank, COLORS.back)
	if not events.looking: return
	for side: float in [-13.0, 13.0]:
		var at := Vector2(place.x, place.y) + (_tilted(Vector2(side, 48), events.lean) - Vector2(0, 48)) * place.z
		var column := roundi(at.x / CELL.x) - (1 if screen.pointer.x < at.x else 0)
		_text(column, roundi(at.y / CELL.y - .5), "o", &"eye")


static func _tilted(point: Vector2, angle: float) -> Vector2:
	return (point - Vector2(0, 110)).rotated(angle) + Vector2(0, 110)


## The log cells inside the shape, one rectangle per run.
func _blanked(place: Vector3, lean: float, rows: int) -> Array[Rect2]:
	var first := MENU_COLUMNS + 2
	var inside: Dictionary[Vector2i, bool] = {}
	for index in MAN.size():
		var part := MAN[index]
		var a := Vector2(part[0], part[1])
		var b := Vector2(part[2], part[3])
		if index < 2:
			a = _tilted(a, lean)
			b = _tilted(b, lean)
		a = Vector2(place.x, place.y) + (a - Vector2(0, 48)) * place.z
		b = Vector2(place.x, place.y) + (b - Vector2(0, 48)) * place.z
		var thick: float = (part[4] + (10 if index > 4 and place.z > 3.0 else 0)) * place.z
		var low := ((a.min(b) - Vector2(thick, thick)) / CELL).floor()
		var high := ((a.max(b) + Vector2(thick, thick)) / CELL).ceil()
		for row in range(maxi(0, int(low.y)), mini(rows, int(high.y) + 1)):
			for column in range(maxi(first, int(low.x)), mini(first + feed_columns, int(high.x) + 1)):
				var middle := (Vector2(column, row) + Vector2(.5, .5)) * CELL
				if middle.distance_to(Geometry2D.get_closest_point_to_segment(middle, a, b)) < thick: inside[Vector2i(column, row)] = true
	var blanks: Array[Rect2] = []
	for cell in inside: blanks.append(Rect2(Vector2(cell) * CELL, CELL))
	return blanks


# ---- It looks out: fingers round the border, then a face ----

func _draw_face() -> void:
	var events := screen.events
	var border := _split * CELL.x + 7
	var key := [events.face_at, floori(screen.clock / .16), events.looking, (screen.pointer / 4.0).round(), events.fingers.duplicate()]
	if key != _face_key:
		_face_key = key
		_face.clear()
		if is_finite(events.face_at): _shape_face(border)
		_shape_fingers(border)
	for cell in _face:
		draw_rect(Rect2(cell[0], DOT), COLORS.back)
		_glyph(PRINT, DOT, cell[1], cell[0], cell[2])


func _put_cell(at: Vector2, light: float) -> void:
	_face.append([at, UnitPrint.RAMP.unicode_at(clampi(int(light * 10.0), 0, 9)), COLORS.fg])


func _shape_face(border: float) -> void:
	var tall := _extent.y / DRAFT.y
	var middle := Vector2(border - screen.events.face_at, 470 * tall)
	var stare := ((screen.pointer - middle) / 22.0).clamp(Vector2(-26, -16), Vector2(26, 16)) / tall
	var reach := FACE.y * 1.15 * tall
	var beat := floori(screen.clock / .16)
	var x := border - 7 - DOT.x
	while x > (MENU_COLUMNS + 2) * CELL.x and x > middle.x - reach:
		for y in range(maxi(0, int((middle.y - reach) / DOT.y)), mini(int((_extent.y - CELL.y) / DOT.y), int((middle.y + reach) / DOT.y))):
			var at := Vector2(x, y * DOT.y)
			var p := ((at + DOT / 2.0 - middle) / tall).rotated(.16)
			var q := (p / Vector2(FACE.x, 370.0 if p.y > 0 else 330.0)).length_squared()
			if q > 1.0: continue
			var light := maxf(.05, -.5 * p.x / FACE.x - .3 * p.y / 340.0 + .72 * sqrt(1.0 - q))
			var socket := false
			var pupil := false
			for eye: float in [-100.0, 95.0]:
				var depth := ((p - Vector2(eye, -50)) / Vector2(66, 50)).length_squared()
				if depth < 1.0:
					socket = true
					pupil = pupil or screen.events.looking and ((p - Vector2(eye, -50) - stare) / Vector2(13, 15)).length_squared() < 1.0
				elif depth < 1.5: light *= .45
			if socket: _face.append([at, 64 if pupil else 32, COLORS.eye])
			else:
				# A few characters are always being reprinted.
				var noise := (hash(Vector3i(int(x), y, beat)) & 0xffff) / 65535.0
				_put_cell(at, light if noise >= .03 else (hash(Vector3i(int(x), y, beat + 7)) & 0xffff) / 65535.0)
		x -= DOT.x


func _shape_fingers(border: float) -> void:
	for i in 4:
		var length := screen.events.fingers[i]
		if length <= 0.0: continue
		var root := Vector2(border + 10, 790 * _extent.y / DRAFT.y + i * 50)
		var knuckle := root + Vector2(-length * .55, -5)
		var tip := root + Vector2(-length, 7)
		var y := root.y - 32
		while y < root.y + 36:
			var x := border + 9
			while x > border - length - 30:
				var light := maxf(_lit(Vector2(x + 5, y + 8), root, knuckle, 19, 18), _lit(Vector2(x + 5, y + 8), knuckle, tip, 18, 14))
				if light > 0.0: _put_cell(Vector2(x, y), light)
				x -= DOT.x
			y += DOT.y


## Light on a rounded segment seen from the front, 0 outside it.
static func _lit(point: Vector2, a: Vector2, b: Vector2, thick_a: float, thick_b: float) -> float:
	var along := b - a
	var t := clampf((point - a).dot(along) / along.length_squared(), 0.0, 1.0)
	var e := (point - a - along * t) / lerpf(thick_a, thick_b, t)
	var d := e.length_squared()
	return 0.0 if d >= 1.0 else maxf(.06, UnitPrint.LIGHT.x * e.x + UnitPrint.LIGHT.y * e.y + UnitPrint.LIGHT.z * sqrt(1.0 - d))