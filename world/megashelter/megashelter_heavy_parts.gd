extends RefCounted
class_name MegashelterHeavyParts
## Large cast members of the four massed families, and the plant at a silo's foot.
## Same floor/front origin as the main kit. Shade barely reaches the surface
## shader, so relief, open joints and steel carry the drawing. Shades under 0.2
## darken a recess. "variant" only seeds wear.
const RECESS := 0.15
const CONCRETE := 0
const STEEL := 2
const NEST_SIDES := 8

static func pieces(kind: String, size: Vector3, variant: int) -> Array[Dictionary]:
	var p: Array[Dictionary] = []
	var rng := RandomNumberGenerator.new()
	rng.seed = 5501 + variant * 7919
	match kind:
		"soffit": _soffit(p, size, rng)
		"haunch": _haunch(p, size)
		"fin": _fin(p, size, rng)
		"strut": _strut(p, size, rng)
		"nest": _nest(p, size, rng)
		"silo_chute": _chute(p, size)
		"silo_hatch": _hatch(p, size)
		"silo_riser": _riser(p, size)
	return p

## A coffered underside: people stand below it, so the ribs are deep and the
## bays hold hatches, pipe runs and broken concrete.
static func _soffit(p: Array[Dictionary], size: Vector3, rng: RandomNumberGenerator) -> void:
	var middle := -size.z * 0.5
	_box(p, Vector3(0, size.y - 0.13, middle), Vector3(size.x - 0.2, 0.26, size.z - 0.2), CONCRETE, 0, RECESS)
	for side: float in [-1.0, 1.0]:
		_box(p, Vector3(side * (size.x * 0.5 - 0.45), size.y * 0.5, middle), Vector3(0.9, size.y, size.z), CONCRETE, 0.08)
		_box(p, Vector3(0, size.y * 0.5, middle + side * (size.z * 0.5 - 0.45)), Vector3(size.x - 1.8, size.y, 0.9), CONCRETE, 0.08)
	var rows := maxi(1, roundi(size.z / 4.0))
	var columns := maxi(1, roundi(size.x / 6.0))
	var bay := Vector2(size.x / columns, size.z / rows)
	for row in range(1, rows):
		_box(p, Vector3(0, 0.45, -row * bay.y), Vector3(size.x - 1.8, 0.9, 0.55), CONCRETE, 0.05)
	for column in range(1, columns):
		_box(p, Vector3(column * bay.x - size.x * 0.5, 0.52, middle), Vector3(0.55, 0.76, size.z - 1.8), CONCRETE, 0.05)
	for row in rows:
		for column in columns:
			var at := Vector3((column + 0.5) * bay.x - size.x * 0.5, size.y - 0.3, -(row + 0.5) * bay.y)
			var roll := rng.randf()
			if roll < 0.12:
				# A bolted inspection hatch.
				_box(p, at, Vector3(2.3, 0.14, 2.0), STEEL, 0.03, 0.7)
				_box(p, at + Vector3(0, -0.12, 0), Vector3(1.8, 0.12, 1.5), STEEL, 0.03)
				for x: float in [-1.0, 1.0]: _box(p, at + Vector3(x * 0.62, -0.21, 0), Vector3(0.12, 0.1, 1.2), STEEL)
			elif roll < 0.24:
				_spall(p, at, Vector3(rng.randf_range(2.4, 3.6), rng.randf_range(1.6, 2.4), 0.12), Basis(Vector3.RIGHT, PI * 0.5))
	# Pipe runs cross the ribs from edge to edge, off the haunches.
	for run in clampi(rows / 3, 1, 3):
		var z := -(rng.randi_range(0, rows - 1) + rng.randf_range(0.28, 0.72)) * bay.y
		var thick := rng.randf_range(0.26, 0.42)
		_pipe(p, Vector3(0, 0.36, z), Vector3(size.x - 1.6, thick, thick), 0.8)
		for column in range(columns):
			_box(p, Vector3((column + 0.5) * bay.x - size.x * 0.5, 0.58, z), Vector3(0.16, 0.55, thick + 0.16), STEEL)

## A bracket built like a plate girder: thin web, thick edges, stiffeners. It
## is deep at the top and has its back on the wall.
static func _haunch(p: Array[Dictionary], size: Vector3) -> void:
	const FOOT := 0.9
	var back := -size.z * 0.5
	var web := size.x * 0.62
	_loft(p, 0, size.y, size.z, Rect2(-web * 0.5, back, web, FOOT), Rect2(-web * 0.5, back, web, size.z))
	_loft(p, 0, size.y, size.z, Rect2(-size.x * 0.5, back, size.x, FOOT), Rect2(-size.x * 0.5, size.z * 0.5 - FOOT, size.x, FOOT))
	_box(p, Vector3(0, size.y - 0.35, back), Vector3(size.x, 0.7, size.z), CONCRETE, 0.06)
	_box(p, Vector3(0, size.y * 0.5, 0.2 - size.z), Vector3(size.x, size.y, 0.4), CONCRETE, 0.06)
	var out := 2.8
	while out < size.z - 1.4:
		var foot := size.y * (out - FOOT) / (size.z - FOOT) + 0.3
		_box(p, Vector3(0, (foot + size.y - 0.7) * 0.5, out - size.z), Vector3(size.x - 0.24, size.y - 0.7 - foot, 0.34), CONCRETE, 0.04)
		out += 2.8
	# Splice plates over the root, through-bolted.
	for y: float in [size.y - 2.0, size.y - 4.6]:
		_box(p, Vector3(0, y, 1.35 - size.z), Vector3(web + 0.16, 1.7, 1.5), STEEL, 0.03)
		for bolt: Vector2 in [Vector2(-0.5, -0.55), Vector2(0.5, -0.55), Vector2(-0.5, 0.55), Vector2(0.5, 0.55)]:
			_pipe(p, Vector3(0, y + bolt.y, 1.35 - size.z + bolt.x), Vector3(web + 0.36, 0.2, 0.2), 0.9, 0)

## A battered fin cast in lifts, with its back on the wall and a thick outer
## edge that has broken off in one place.
static func _fin(p: Array[Dictionary], size: Vector3, rng: RandomNumberGenerator) -> void:
	const HEAD := 1.0
	const EDGE := 0.75
	var back := -size.z * 0.5
	var web := size.x * 0.66
	var lifts := maxi(2, roundi(size.y / 9.0))
	var lift := size.y / lifts
	var depth := func(y: float) -> float: return lerpf(size.z, HEAD, y / size.y)
	# The core shows in the joints and behind the broken edge.
	_loft(p, 0, size.y, size.z, Rect2(-web * 0.5 + 0.12, back, web - 0.24, size.z - 0.3), Rect2(-web * 0.5 + 0.12, back, web - 0.24, HEAD - 0.3))
	var broken := rng.randi_range(0, lifts - 2)
	for index in lifts:
		var low := index * lift + 0.06
		var high := (index + 1) * lift - 0.06
		_loft(p, low, high, size.z, Rect2(-web * 0.5, back, web, depth.call(low) - 0.2), Rect2(-web * 0.5, back, web, depth.call(high) - 0.2))
		var runs: Array[Vector2] = [Vector2(low, high)]
		if index == broken:
			var hole := low + lift * rng.randf_range(0.35, 0.6)
			var gap := rng.randf_range(1.6, 2.8)
			runs = [Vector2(low, hole), Vector2(hole + gap, high)]
			for x: float in [-0.8, -0.3, 0.25, 0.75]:
				_loft(p, hole - 0.1, hole + gap + 0.1, size.z, Rect2(x, back + depth.call(hole) - 0.22, 0.09, 0.09), Rect2(x, back + depth.call(hole + gap) - 0.22, 0.09, 0.09), STEEL)
				p.back()["steel_corrosion"] = 0.95
		for run in runs:
			_loft(p, run.x, run.y, size.z, Rect2(-size.x * 0.5, back + depth.call(run.x) - EDGE, size.x, EDGE), Rect2(-size.x * 0.5, back + depth.call(run.y) - EDGE, size.x, EDGE))
			p.back()["ledge"] = run.y
		if index == 0: continue
		# Clamp plates tie each lift to the one below.
		var joint := index * lift
		var reach: float = depth.call(joint) - EDGE - 0.35
		if reach > 0.8: _box(p, Vector3(0, joint, reach * 0.5 - size.z + 0.2), Vector3(web + 0.18, 1.3, reach), STEEL, 0.03)
	_box(p, Vector3(0, 0.7, back), Vector3(size.x, 1.4, size.z), CONCRETE, 0.12)
	_box(p, Vector3(0, size.y - 0.2, HEAD * 0.5 - size.z), Vector3(size.x, 0.4, HEAD), CONCRETE, 0.06)

## A leg leaning from its foot at -X to its head at +X, cast in lifts with steel
## jackets over two joints.
static func _strut(p: Array[Dictionary], size: Vector3, rng: RandomNumberGenerator) -> void:
	var thick := size.z
	var lean := size.x - thick
	var middle := -thick * 0.5
	var lifts := maxi(3, roundi(size.y / 6.0))
	var lift := size.y / lifts
	var left := func(y: float) -> float: return lean * (y / size.y) - size.x * 0.5
	var shaft := func(low: float, high: float, grow: float, material: int) -> void:
		var across := thick + grow * 2.0
		_loft(p, low, high, size.z, Rect2(left.call(low) - grow, -across * 0.5, across, across), Rect2(left.call(high) - grow, -across * 0.5, across, across), material)
	shaft.call(0.0, size.y, -0.16, CONCRETE)
	for index in lifts:
		shaft.call(index * lift + 0.07, (index + 1) * lift - 0.07, 0.0, CONCRETE)
		p.back()["ledge"] = (index + 1) * lift
	var slope := Basis(Vector3.BACK, -atan2(lean, size.y))
	for index: int in [1, lifts - 1]:
		var joint := index * lift
		shaft.call(joint - 0.65, joint + 0.65, 0.1, STEEL)
		for x: float in [-0.36, 0.0, 0.36]:
			for y: float in [-0.36, 0.36]:
				_pipe(p, Vector3(left.call(joint + y) + thick * (0.5 + x), joint + y, middle), Vector3(0.28, 0.28, thick + 0.5), 0.9, 2)
	for face: float in [0.0, -thick]:
		var y := lift * rng.randf_range(1.35, 1.65)
		var out := 1.0 if face == 0.0 else -1.0
		_spall(p, Vector3(left.call(y) + thick * rng.randf_range(0.4, 0.6), y, face + out * 0.03), Vector3(2.1, 2.9, 0.1), slope, out)
	_box(p, Vector3(left.call(0.0) + thick * 0.5, 0.5, middle), Vector3(thick + 0.9, 1.0, thick + 0.9), CONCRETE, 0.12)
	_box(p, Vector3(left.call(1.1) + thick * 0.5, 1.09, middle), Vector3(thick + 0.6, 0.18, thick + 0.6), STEEL, 0.03)
	for x: float in [-1.0, 0.0, 1.0]:
		for z: float in [-1.0, 1.0]:
			_pipe(p, Vector3(left.call(1.1) + thick * 0.5 + x * thick * 0.42, 1.22, middle + z * (thick * 0.5 + 0.14)), Vector3(0.24, 0.5, 0.24), 0.9, 1)

## An eight-sided gun nest corbelled out of the wall. Steel shutters close some
## of its slits; the open ones stay black.
static func _nest(p: Array[Dictionary], size: Vector3, rng: RandomNumberGenerator) -> void:
	var corbel := size.y * 0.4
	var room := size.y - corbel
	var sill := corbel + room * 0.34
	var slit := room * 0.2
	_prism(p, corbel * 0.5, Vector3(size.x - 0.5, corbel, size.z - 0.5), size.z)
	p.back()["low"] = 0.42
	p.back()["ledge"] = corbel
	_prism(p, corbel + room * 0.17, Vector3(size.x - 0.2, room * 0.34, size.z - 0.2), size.z)
	p.back()["ledge"] = sill
	_prism(p, corbel + 0.2, Vector3(size.x, 0.4, size.z), size.z)
	_prism(p, sill + slit * 0.5, Vector3(size.x - 1.8, slit, size.z - 1.8), size.z, CONCRETE, 0.05)
	_prism(p, sill + 0.07, Vector3(size.x - 0.5, 0.14, size.z - 0.5), size.z, STEEL)
	_prism(p, sill + slit - 0.02, Vector3(size.x - 0.9, 0.2, size.z - 0.9), size.z, STEEL)
	_prism(p, corbel + room * 0.63, Vector3(size.x - 0.3, room * 0.18, size.z - 0.3), size.z)
	_prism(p, corbel + room * 0.86, Vector3(size.x - 3.4, room * 0.28, size.z - 3.4), size.z)
	var middle := Vector3(0, 0, -size.z * 0.5)
	var span := (size.x - 1.8) * tan(PI / NEST_SIDES) - 1.0
	for index in NEST_SIDES:
		var corner := Vector3.FORWARD.rotated(Vector3.UP, TAU * (index + 0.5) / NEST_SIDES) / cos(PI / NEST_SIDES)
		_box(p, middle + corner * (size.x * 0.5 - 0.75) + Vector3(0, sill + slit * 0.5, 0), Vector3(0.9, slit + 0.1, 0.9), CONCRETE, 0.05)
		# Ribs run down the corbel's edges.
		var high := corner * (size.x * 0.5 - 0.3)
		var low := high * 0.42
		high.y = corbel
		var along := high - low
		_box(p, middle + (low + high) * 0.5, Vector3(0.5, along.length() - 0.7, 0.5), CONCRETE, 0.06)
		p.back()["basis"] = Basis(Quaternion(Vector3.UP, along.normalized()))
		var face := Basis(Vector3.UP, TAU * index / NEST_SIDES)
		var roll := rng.randf()
		if roll < 0.4:
			_turned(p, middle, face, Vector3(0, sill + slit * 0.5, size.x * 0.5 - 0.72), Vector3(span, slit - 0.15, 0.2))
			for x: float in [-0.3, 0.3]: _turned(p, middle, face, Vector3(x * span, sill + slit * 0.5, size.x * 0.5 - 0.58), Vector3(0.18, slit - 0.3, 0.14))
		elif roll < 0.65:
			_turned(p, middle, face, Vector3(-span * 0.25, sill + slit * 0.5, size.x * 0.5 - 0.72), Vector3(span * 0.5, slit - 0.15, 0.2))
		if rng.randf() < 0.45:
			var at := Vector3(rng.randf_range(-0.5, 0.5), corbel + room * 0.19, size.x * 0.5 - 0.1)
			_turned(p, middle, face, at, Vector3(2.7, room * 0.17, 0.14))
			for x: float in [-1.1, 1.1]: _turned(p, middle, face, at + Vector3(x, 0, 0.05), Vector3(0.2, room * 0.13, 0.12))

## A discharge hopper on legs, with its slide gate over the loading pad.
static func _chute(p: Array[Dictionary], size: Vector3) -> void:
	var back := -size.z
	var spout := -1.15
	_box(p, Vector3(0, 0.16, back * 0.5), Vector3(size.x, 0.32, size.z), CONCRETE, 0.08)
	_box(p, Vector3(0, size.y - 1.5, back + 0.45), Vector3(size.x - 0.4, 3.0, 0.9), STEEL, 0.05)
	_loft(p, 3.1, size.y - 0.3, size.z, Rect2(-0.55, size.z * 0.5 + spout - 0.55, 1.1, 1.1), Rect2(-size.x * 0.5 + 0.45, -size.z * 0.5 + 0.5, size.x - 0.9, size.z - 0.8), STEEL)
	_box(p, Vector3(0, size.y - 0.18, back * 0.5 + 0.1), Vector3(size.x, 0.36, size.z - 0.2), STEEL, 0.04)
	_box(p, Vector3(0, 2.95, spout), Vector3(1.7, 0.36, 1.5), STEEL, 0.04)
	_pipe(p, Vector3(1.05, 2.95, spout), Vector3(0.14, 0.75, 0.75), 0.9, 0)
	_pipe(p, Vector3(0, 2.3, spout), Vector3(0.9, 1.0, 0.9), 0.8, 1)
	for x: float in [-1.0, 1.0]:
		_box(p, Vector3(x * (size.x * 0.5 - 0.2), size.y * 0.5, -0.3), Vector3(0.28, size.y - 0.4, 0.28), STEEL, 0.03)
		_box(p, Vector3(x * (size.x * 0.5 - 0.2), 0.4, -0.3), Vector3(0.5, 0.16, 0.5), STEEL, 0.02)
		_box(p, Vector3(x * (size.x * 0.5 - 0.2), 2.4, back * 0.5), Vector3(0.16, 0.2, size.z - 0.5), STEEL)

## A service door in a deep cast surround, shut for good.
static func _hatch(p: Array[Dictionary], size: Vector3) -> void:
	var middle := -size.z * 0.5
	for x: float in [-1.0, 1.0]: _box(p, Vector3(x * (size.x * 0.5 - 0.3), size.y * 0.5, middle), Vector3(0.6, size.y, size.z), CONCRETE, 0.08)
	_box(p, Vector3(0, size.y - 0.4, middle), Vector3(size.x - 1.2, 0.8, size.z), CONCRETE, 0.06)
	_box(p, Vector3(0, 0.12, middle), Vector3(size.x - 1.2, 0.24, size.z), CONCRETE)
	var wide := size.x - 1.2
	var tall := size.y - 1.04
	_box(p, Vector3(0, 0.24 + tall * 0.5, -0.75), Vector3(wide, tall, 0.2), STEEL, 0.02, 0.8)
	for y: float in [0.25, 0.75]: _box(p, Vector3(0, 0.24 + tall * y, -0.62), Vector3(wide - 0.4, tall * 0.4, 0.1), STEEL, 0.03)
	for y: float in [0.22, 0.5, 0.78]: _pipe(p, Vector3(0.12 - wide * 0.5, 0.24 + tall * y, -0.58), Vector3(0.16, 0.36, 0.16), 0.9, 1)
	_pipe(p, Vector3(wide * 0.22, 0.24 + tall * 0.5, -0.5), Vector3(0.62, 0.62, 0.1), 0.6, 2)
	_box(p, Vector3(0, size.y - 0.86, -0.3), Vector3(wide, 0.12, 0.6), STEEL, 0.02)

## Two risers strapped to the staves, from a valve box to the eaves.
static func _riser(p: Array[Dictionary], size: Vector3) -> void:
	_box(p, Vector3(0, 0.75, -size.z * 0.5), Vector3(size.x, 1.5, size.z), STEEL, 0.05)
	_box(p, Vector3(0, 0.12, -size.z * 0.5), Vector3(size.x, 0.24, size.z), CONCRETE, 0.04)
	for run: Vector2 in [Vector2(-0.42, 0.5), Vector2(0.46, 0.3)]:
		_pipe(p, Vector3(run.x, size.y * 0.5 + 0.6, -0.36), Vector3(run.y, size.y - 1.6, run.y), 0.7, 1)
		_box(p, Vector3(run.x, size.y - 0.3, -size.z * 0.5 - 0.05), Vector3(run.y + 0.12, 0.6, size.z - 0.1), STEEL, 0.08)
	var clamp_y := 3.0
	while clamp_y < size.y - 1.0:
		_box(p, Vector3(0, clamp_y, -size.z * 0.5), Vector3(size.x - 0.2, 0.18, size.z - 0.1), STEEL)
		clamp_y += 4.5

static func _box(p: Array[Dictionary], center: Vector3, size: Vector3, material: int, bevel := 0.0, shade := 0.95) -> void:
	p.append({"center": center, "size": size, "material": material, "shade": shade, "shape": "bevel" if bevel > 0.0 else "box", "bevel": bevel})

static func _pipe(p: Array[Dictionary], center: Vector3, size: Vector3, corrosion: float, axis := 0) -> void:
	p.append({"center": center, "size": size, "material": STEEL, "shade": 0.95, "shape": "cylinder", "bevel": 0.0, "axis": axis, "steel_corrosion": corrosion})

## A steel plate on one facet of a round body.
static func _turned(p: Array[Dictionary], middle: Vector3, face: Basis, at: Vector3, size: Vector3) -> void:
	_box(p, middle + face * at, size, STEEL, 0.03)
	p.back()["basis"] = face

static func _loft(p: Array[Dictionary], low: float, high: float, depth: float, foot: Rect2, head: Rect2, material := CONCRETE) -> void:
	var wide := maxf(foot.end.x, head.end.x) - minf(foot.position.x, head.position.x)
	# A loft's rectangles are measured from its centre, so the piece spans both.
	var center := Vector2((maxf(foot.end.x, head.end.x) + minf(foot.position.x, head.position.x)) * 0.5, (maxf(foot.end.y, head.end.y) + minf(foot.position.y, head.position.y)) * 0.5)
	var deep := maxf(foot.end.y, head.end.y) - minf(foot.position.y, head.position.y)
	p.append({"center": Vector3(center.x, (low + high) * 0.5, center.y - depth * 0.5), "size": Vector3(wide, high - low, deep), "material": material, "shade": 0.95,
		"shape": "loft", "bevel": 0.0, "low": Rect2(foot.position - center, foot.size), "high": Rect2(head.position - center, head.size)})

static func _prism(p: Array[Dictionary], y: float, size: Vector3, depth: float, material := CONCRETE, shade := 0.95) -> void:
	p.append({"center": Vector3(0, y, -depth * 0.5), "size": size, "material": material, "shade": shade, "shape": "prism", "bevel": 0.0, "sides": NEST_SIDES})

## Broken concrete with the bars showing. "turn" lays the patch on its face.
static func _spall(p: Array[Dictionary], center: Vector3, size: Vector3, turn: Basis, out := 1.0) -> void:
	p.append({"center": center, "size": size, "material": CONCRETE, "shade": 0.8, "shape": "spall", "bevel": 0.0, "basis": turn})
	for index in 5:
		_box(p, center + turn * Vector3((index - 2) * size.x * 0.15, 0, out * (size.z * 0.5 + 0.03)), Vector3(0.07, size.y * 0.72, 0.07), STEEL)
		p.back().merge({"basis": turn, "steel_corrosion": 0.95})
	for y: float in [-0.2, 0.18]:
		_box(p, center + turn * Vector3(0, y * size.y, out * (size.z * 0.5 + 0.08)), Vector3(size.x * 0.7, 0.07, 0.07), STEEL)
		p.back().merge({"basis": turn, "steel_corrosion": 0.95})
