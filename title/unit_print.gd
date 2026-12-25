class_name UnitPrint
extends RefCounted
## One printed body: a figure of characters shaded from simple shapes, and the misprints this print rolled.
## The same unit and seed always give the same body. Rows run from the head down.

enum Ink { PLAIN, BAD }
const COLUMNS := 49
const ROWS := 56 ## Without the extra rows of a repeated neck.
const CELL := Vector2(6.6, 10.6) ## One character in body units.
const HEAD_ROWS := 8
const MOST := 3
const KINDS: Array[StringName] = [&"left_hand", &"right_hand", &"arm", &"head", &"neck", &"slip", &"stomach", &"face"]
const RAMP := "..:-=+*%#@"
const FACE := "nofacedata"
const LIGHT := Vector3(-.5, -.35, .78)
const MOVING_ROWS := 12 ## Only these change when the head tilts.
const HAND_ROW := 28
# Segments as [ax, ay, bx, by, radius at a, radius at b].
const BODY: Array[Array] = [[-48, 120, 48, 120, 18, 18], [0, 130, 0, 215, 47, 42], [0, 215, 0, 280, 42, 45],
	[-62, 122, -80, 208, 16, 13], [-80, 208, -92, 292, 13, 9], [-92, 300, -95, 310, 12, 11],
	[62, 122, 80, 208, 16, 13], [80, 208, 92, 292, 13, 9], [92, 300, 95, 310, 12, 11],
	[-24, 290, -29, 424, 26, 17], [-29, 424, -31, 560, 18, 11], [-32, 572, -46, 580, 11, 9],
	[24, 290, 29, 424, 26, 17], [29, 424, 31, 560, 18, 11], [32, 572, 46, 580, 11, 9]]
const THIRD_ARM: Array[Array] = [[58, 150, 112, 196, 13, 11], [112, 196, 128, 262, 11, 8], [129, 270, 130, 280, 11, 10]]

var unit: int
var misprints: Array[StringName] = []
var rows: Array[PackedInt32Array] = [] ## Per row and column the character, plus its ink in the bits above 16; 0 is blank.
var notes: PackedStringArray ## What cp reports once a row is printed, or an empty line.
var shift := 0 ## Columns everything above the slipped line moved.
var _fingers := [5, 5]
var _slip_row := 0
var _slip := 0
var _stomach := 0
var _necks := 0
var _still: Array[PackedInt32Array] = [] ## The unposed figure before its misprints are laid over it.


## Each kind of misprint gets likelier with the number of bodies since the first one.
static func chance(of_unit: int) -> float:
	return clampf(.15 + .011 * (of_unit - UnitHistory.FIRST_UNIT), .15, .6)


func _init(of_unit: int, print_seed: int) -> void:
	unit = of_unit
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([of_unit, print_seed])
	var rolled: Array[StringName] = []
	for kind in KINDS:
		if rng.randf() < chance(unit): rolled.append(kind)
	while not rolled.is_empty() and misprints.size() < MOST:
		misprints.append(rolled.pop_at(rng.randi_range(0, rolled.size() - 1)))
	for side in 2:
		if [&"left_hand", &"right_hand"][side] in misprints:
			_fingers[side] = rng.randi_range(2, 3) if rng.randf() < .25 else rng.randi_range(6, 8)
	if &"stomach" in misprints: _stomach = rng.randi_range(16, 21)
	if &"slip" in misprints:
		_slip_row = rng.randi_range(26, 42)
		_slip = rng.randi_range(4, 6) * (-1 if rng.randf() < .5 else 1)
	if &"neck" in misprints: _necks = rng.randi_range(3, 4)
	shift = _slip
	rows = render()
	_report()


func total() -> int:
	return rows.size()


## How far the head sinks when it tilts.
static func drop(tilt: float) -> float:
	return tilt * tilt / 52.0 * .55


## The figure with its head tilted by `tilt` body units. A gripping left hand has let go of its own fingers.
func render(tilt := 0.0, grip := false) -> Array[PackedInt32Array]:
	var figure := _shaded(tilt)
	for side in 2: _draw_hand(figure, side, grip)
	if &"face" in misprints:
		var k := 0
		for r in range(1, 6):
			for i in COLUMNS:
				if figure[r][i] == 0 or i >= COLUMNS / 2.0 + 5.0 + tilt / CELL.x: continue
				figure[r][i] = _cell(FACE[k % FACE.length()], Ink.BAD)
				k += 1
	if _stomach > 0:
		for k in 3: figure[_stomach + k].fill(0)
	if _slip_row > 0:
		for r in _slip_row + 1:
			var moved := _blank()
			for i in COLUMNS:
				var from := i - _slip
				if from < 0 or from >= COLUMNS or figure[r][from] == 0: continue
				moved[i] = figure[r][from] if r <= _slip_row - 2 else figure[r][from] & 0xffff | Ink.BAD << 16
			figure[r] = moved
	if _necks > 0:
		var ring := figure[HEAD_ROWS].duplicate()
		for i in COLUMNS:
			if ring[i] != 0: ring[i] = ring[i] & 0xffff | Ink.BAD << 16
		for k in _necks: figure.insert(HEAD_ROWS, ring.duplicate())
	return figure


static func _blank() -> PackedInt32Array:
	var row := PackedInt32Array()
	row.resize(COLUMNS)
	return row


static func _cell(character: String, ink: Ink) -> int:
	return character.unicode_at(0) | ink << 16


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
	for part in parts: _cover(part, Ink.PLAIN, first, light, figure)
	if &"arm" in misprints:
		for part in THIRD_ARM: _cover(part, Ink.BAD, first, light, figure)
	if &"head" in misprints:
		_cover([62 + tilt, 48, 64 + tilt, 60, 29, 26], Ink.BAD, first, light, figure)
		_cover([50 + tilt * .6, 88, 20, 106, 13, 14], Ink.BAD, first, light, figure)
	return figure


## Lays one rounded segment into the rows, where it is nearer the light than what is already there.
func _cover(part: Array, ink: Ink, first: int, light: Array[PackedFloat32Array], figure: Array[PackedInt32Array]) -> void:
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
			figure[r][i] = _cell(RAMP[mini(9, int(value * 10.0))], ink)


func _draw_hand(figure: Array[PackedInt32Array], side: int, grip: bool) -> void:
	var count: int = _fingers[side]
	var ink := Ink.BAD if count != 5 else Ink.PLAIN
	var left := roundi(COLUMNS / 2.0 + (95.0 if side == 1 else -95.0) / CELL.x - count / 2.0)
	for j in 5:
		if grip and side == 0 and j > 1: break
		for f in count:
			var i := left + f
			if i < 0 or i >= COLUMNS or (j == 0 or j == 4 and count > 2) and (f == 0 or f == count - 1): continue
			figure[HAND_ROW + j][i] = _cell("%" if j < 2 else "|", ink)


## The rows where printing stops, and what is reported there. Two never share a row.
func _report() -> void:
	var found: Dictionary[int, String] = {}
	var add := func(row: int, message: String) -> void:
		while row > 0 and found.has(row): row -= 1
		found[row] = message
	for side in 2:
		if _fingers[side] != 5: add.call(HAND_ROW, "%s hand: expected 5 fingers, found %d" % [["left", "right"][side], _fingers[side]])
	if &"arm" in misprints: add.call(13, "arms: expected 2, found 3")
	if &"head" in misprints: add.call(1, "head: expected 1, found 2")
	if &"face" in misprints: add.call(0, "face: invalid data, printed as text")
	if _stomach > 0: add.call(_stomach - 1, "stomach: no data, left empty")
	if _slip_row > 0:
		add.call(_slip_row - 1, "line %d: slipped %d columns %s" % [ROWS - _slip_row, absi(_slip), "left" if _slip < 0 else "right"])
	if _necks > 0: add.call(HEAD_ROWS - 1, "neck: printed %d times" % (_necks + 1))
	notes.resize(rows.size())
	for row: int in found: notes[row if row < HEAD_ROWS else row + _necks] = found[row]
