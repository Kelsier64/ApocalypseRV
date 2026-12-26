class_name UnitPrint
extends RefCounted
## One printed body: a figure of characters shaded from simple shapes. Every body is the same, unless it
## carries a misprint, which only the title's horror event asks for. Rows run from the head down.

const COLUMNS := 49
const ROWS := 56 ## Without the extra rows of a long neck.
const CELL := Vector2(6.6, 10.6) ## One character in body units.
const HEAD_ROWS := 8
const NECK_ROWS := 4 ## Added by a long neck.
const CHANCE := .05 ## That a body comes out wrong, whatever its number.
const MISPRINTS: Array[StringName] = [&"heads", &"neck", &"handstand"]
const RAMP := "..:-=+*%#@"
const LIGHT := Vector3(-.5, -.35, .78)
const MOVING_ROWS := 12 ## Only these change when the head tilts.
const HAND_ROW := 28
# Segments as [ax, ay, bx, by, radius at a, radius at b].
const BODY: Array[Array] = [[-48, 120, 48, 120, 18, 18], [0, 130, 0, 215, 47, 42], [0, 215, 0, 280, 42, 45],
	[-62, 122, -80, 208, 16, 13], [-80, 208, -92, 292, 13, 9], [-92, 300, -95, 310, 12, 11],
	[62, 122, 80, 208, 16, 13], [80, 208, 92, 292, 13, 9], [92, 300, 95, 310, 12, 11],
	[-24, 290, -29, 424, 26, 17], [-29, 424, -31, 560, 18, 11], [-32, 572, -46, 580, 11, 9],
	[24, 290, 29, 424, 26, 17], [29, 424, 31, 560, 18, 11], [32, 572, 46, 580, 11, 9]]
const SECOND_HEAD: Array[Array] = [[62, 48, 64, 60, 29, 26], [50, 88, 20, 106, 13, 14]]
const SECOND_EYES := Vector2i(10, 1) ## Columns and rows from the first pair.
# On its hands, head down, with the elbows and knees out.
const HANDSTAND: Array[Array] = [[0, 512, 0, 526, 34, 30], [0, 488, 0, 460, 16, 17], [-48, 445, 48, 445, 18, 18],
	[0, 435, 0, 350, 47, 42], [0, 350, 0, 288, 42, 45], [-60, 445, -118, 380, 16, 12], [-118, 380, -112, 560, 12, 9],
	[60, 445, 118, 404, 16, 12], [118, 404, 112, 536, 12, 9], [-26, 285, -92, 178, 26, 16], [-92, 178, -48, 40, 17, 11],
	[26, 285, 92, 202, 26, 16], [92, 202, 48, 40, 17, 11], [-48, 40, -40, 18, 11, 9], [48, 40, 40, 18, 11, 9]]

var misprint: StringName ## Empty for the body every unit gets.
var rows: Array[PackedInt32Array] = [] ## Per row and column the character; 0 is blank.
var _still: Array[PackedInt32Array] = [] ## The unposed figure, before its hands.


static func roll() -> StringName:
	return MISPRINTS.pick_random() if randf() < CHANCE else &""


func _init(wrong := &"") -> void:
	misprint = wrong
	rows = render()


func total() -> int:
	return rows.size()


## How far the head sinks when it tilts.
static func drop(tilt: float) -> float:
	return tilt * tilt / 52.0 * .55


## The figure with its head tilted by `tilt` body units. A gripping left hand has let go of its own fingers.
func render(tilt := 0.0, grip := false) -> Array[PackedInt32Array]:
	var figure := _shaded(tilt)
	if misprint == &"handstand":
		_draw_hand(figure, -112, 52, 6, 4)
		_draw_hand(figure, 112, 51, 6, 4)
		return figure
	_draw_hand(figure, -95, HAND_ROW, 5, 2 if grip else 5)
	_draw_hand(figure, 95, HAND_ROW, 5, 5)
	if misprint == &"neck":
		var ring := figure[HEAD_ROWS]
		for k in NECK_ROWS: figure.insert(HEAD_ROWS, ring.duplicate())
	return figure


static func _blank() -> PackedInt32Array:
	var row := PackedInt32Array()
	row.resize(COLUMNS)
	return row


func _shaded(tilt: float) -> Array[PackedInt32Array]:
	if _still.is_empty(): _still = _shade(0.0, 0, ROWS)
	var figure: Array[PackedInt32Array] = []
	for row in _still: figure.append(row.duplicate())
	if tilt != 0.0:
		var head := _shade(tilt, 0, MOVING_ROWS)
		for r in MOVING_ROWS: figure[r] = head[r]
	return figure


func _shade(tilt: float, first: int, last: int) -> Array[PackedInt32Array]:
	var light: Array[PackedFloat32Array] = []
	var figure: Array[PackedInt32Array] = []
	for r in range(first, last):
		var values := PackedFloat32Array()
		values.resize(COLUMNS)
		light.append(values)
		figure.append(_blank())
	var sunk := drop(tilt)
	var parts: Array[Array] = [[tilt * 1.2, 36 + sunk, tilt * .8, 50 + sunk, 35, 30], [tilt * .7, 78 + sunk * .7, 0, 104, 16, 17]]
	parts.append_array(BODY)
	if misprint == &"handstand": parts = HANDSTAND
	elif misprint == &"heads": parts.append_array(SECOND_HEAD)
	for part in parts: _cover(part, first, light, figure)
	return figure


## Lays one rounded segment into the rows, where it is nearer the light than what is already there.
func _cover(part: Array, first: int, light: Array[PackedFloat32Array], figure: Array[PackedInt32Array]) -> void:
	var a := Vector2(part[0], part[1])
	var along := Vector2(part[2], part[3]) - a
	var length := along.length_squared()
	var reach := maxf(part[4], part[5])
	var low := a.min(a + along) - Vector2(reach, reach)
	var high := a.max(a + along) + Vector2(reach, reach)
	for r in range(maxi(0, floori((low.y - 5) / CELL.y) - first), mini(figure.size(), ceili((high.y - 5) / CELL.y) + 1 - first)):
		for i in range(maxi(0, floori(low.x / CELL.x + 24.0)), mini(COLUMNS, ceili(high.x / CELL.x + 24.0) + 1)):
			var from := Vector2((i - 24) * CELL.x, (r + first) * CELL.y + 5) - a
			var t := clampf(from.dot(along) / length, 0.0, 1.0)
			var e := (from - along * t) / lerpf(part[4], part[5], t)
			var d := e.length_squared()
			if d >= 1.0: continue
			var value := maxf(.06, LIGHT.x * e.x + LIGHT.y * e.y + LIGHT.z * sqrt(1.0 - d))
			if value <= light[r][i]: continue
			light[r][i] = value
			figure[r][i] = RAMP.unicode_at(mini(9, int(value * 10.0)))


## A palm of two rows with fingers under it; `shown` rows of it are drawn, from the wrist.
func _draw_hand(figure: Array[PackedInt32Array], x: float, row: int, fingers: int, shown: int) -> void:
	var left := roundi(COLUMNS / 2.0 + x / CELL.x - fingers / 2.0)
	var last := 3 if misprint == &"handstand" else 4
	for j in shown:
		for f in fingers:
			if j in [0, last] and f in [0, fingers - 1]: continue
			figure[row + j][left + f] = "%|".unicode_at(0 if j < 2 else 1)
