extends RefCounted
class_name MegashelterBreaks
## Models what MegashelterRuin decided: raw sections where the walls end, the
## floors behind them, bent reinforcement and the heaps below, in one mesh for
## megashelter_break.gdshader. Runs on a worker; the seed rolls every piece.
const RUIN = preload("res://world/megashelter/megashelter_ruin.gd")
const FLOOR := MegashelterFamilies.FLOOR
const FACADE := 2.0 ## The cassettes' depth in front of a mass.
const FLOOR_KEEP := 0.24 ## Floors reach this much further into a bite than the walls.
const COLUMN_KEEP := 0.12
const FLOOR_THICK := 0.45
const SHELL := 1.3 ## Wall of an empty drum.
const BAR := 0.09
const BURIED := -0.35 ## Tilted rubble reaches no further into the ground than the foundation.

var plan: Dictionary
var bites: Array[Dictionary] = []
var rng: RandomNumberGenerator
var vertices := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var extra := PackedVector2Array()
var _tone := Color(1, 0, 0, 0)
var _cut := Vector2.ZERO
var _boxes: Array[AABB] = []
var _drums: Array[Dictionary] = []
var _prisms: Array[Dictionary] = []

## Mesh arrays, or an empty array for a building that is whole.
static func arrays(source: Dictionary) -> Array:
	if source.ruin.is_empty(): return []
	StationLayout.of(source) # Tells the bites on which floor they stop.
	var made := MegashelterBreaks.new(source)
	var result: Array = []
	result.resize(Mesh.ARRAY_MAX)
	result[Mesh.ARRAY_VERTEX] = made.vertices
	result[Mesh.ARRAY_NORMAL] = made.normals
	result[Mesh.ARRAY_COLOR] = made.colors
	result[Mesh.ARRAY_TEX_UV2] = made.extra
	return result

func _init(source: Dictionary) -> void:
	plan = source
	bites.assign(plan.ruin.bites)
	rng = MegashelterPlan._rng(plan.seed, "breaks")
	for volume: AABB in plan.volumes:
		if RUIN.reach(bites, _skin(volume)) < 1.0 + RUIN.ROUGH: _boxes.append(volume)
	for drum in RUIN.drums(plan):
		if RUIN.reach(bites, AABB(Vector3(drum.at.x - drum.radius, 0, drum.at.y - drum.radius), Vector3(drum.radius * 2.0, drum.height, drum.radius * 2.0))) < 1.0 + RUIN.ROUGH: _drums.append(drum)
	for module: Dictionary in plan.modules:
		if module.kind == "polygon": _prisms.append(prism_of(module))
	for index in bites.size(): _section(index)
	for volume in _boxes: _storeys(volume)
	for prism in _prisms: _deck(prism)
	for drum in _drums:
		if StationLayout.supports(plan): _drum_floors(drum)
		else: _hollow(drum)
	for heap: Dictionary in plan.ruin.heaps: _heap(heap)
	for scree: Dictionary in plan.ruin.scree: _scree(scree.at, scree.radius)

static func _skin(volume: AABB) -> AABB:
	return AABB(volume.position - Vector3(FACADE, 0, FACADE), volume.size + Vector3(FACADE, 0, FACADE) * 2.0)

# --- Primitives ---------------------------------------------------------------

func _paint(tone: float, steel := false) -> void:
	_tone = Color(tone, 1.0 if steel else 0.0, 0, 0)
	_cut = Vector2.ZERO

## What is drawn next ends where the bites do, this much further inside them.
func _within(phase: float, keep: float) -> void:
	_tone.b = 1.0
	_cut = Vector2(phase, keep)

func _point(p: Vector3, normal: Vector3, deep := 0.0) -> void:
	p.y = maxf(p.y, BURIED)
	vertices.append(p)
	normals.append(normal)
	colors.append(Color(_tone.r, _tone.g, _tone.b, deep))
	extra.append(_cut)

func _quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, normal: Vector3, deep := 0.0) -> void:
	for p: Vector3 in [a, b, c, a, c, d]: _point(p, normal, deep)

func _box(pose: Transform3D, size: Vector3) -> void:
	for axis in 3:
		for side: float in [-1.0, 1.0]:
			var normal := Vector3.ZERO
			normal[axis] = side
			var u := Vector3.ZERO
			u[(axis + 1) % 3] = 1.0
			var v := normal.cross(u)
			var half := size * 0.5
			_quad(pose * ((normal - u - v) * half), pose * ((normal + u - v) * half), pose * ((normal + u + v) * half), pose * ((normal - u + v) * half), pose.basis * normal)

static func _along(at: Vector3, way: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(way, Vector3.UP if absf(way.normalized().y) < 0.95 else Vector3.RIGHT), at)

## A reinforcing bar in three bends, sagging away from where it was cast in.
func _bar(from: Vector3, way: Vector3, length: float) -> void:
	_paint(1.0, true)
	var bend := Vector3(rng.randf_range(-0.35, 0.35), rng.randf_range(-0.6, 0.05), rng.randf_range(-0.35, 0.35))
	for step in 3:
		var next := from + way * length / 3.0
		_box(_along((from + next) * 0.5, next - from), Vector3(BAR, BAR, length / 3.0 + 0.05))
		from = next
		way = (way + bend).normalized()

# --- Sections through the walls -------------------------------------------------

## Signed distance to the cast material; a drum is only its wall and its lid.
func _solid(p: Vector3) -> float:
	var nearest := 1000.0
	for volume in _boxes:
		var out := (p - volume.get_center()).abs() - volume.size * 0.5 - Vector3(FACADE, 0, FACADE)
		nearest = minf(nearest, maxf(out.x, maxf(out.y, out.z)))
	for drum in _drums:
		var radial := Vector2(p.x, p.z).distance_to(drum.at)
		if StationLayout.supports(plan): # Cast through, but for the round rooms cut from it.
			nearest = minf(nearest, maxf(radial - drum.radius + 0.1, p.y - drum.height))
			continue
		nearest = minf(nearest, maxf(absf(radial - drum.radius + SHELL * 0.5 + 0.1) - SHELL * 0.5, p.y - drum.height))
		nearest = minf(nearest, maxf(radial - drum.radius + 0.1, absf(p.y - drum.height + 0.2) - 0.7))
	for prism in _prisms: nearest = minf(nearest, maxf(_facet(prism, p), maxf(prism.low - p.y, p.y - prism.high)))
	return nearest

static func _facet(prism: Dictionary, p: Vector3) -> float:
	var out: Vector2 = Vector2(p.x, p.z) - prism.at
	var turn: float = TAU / prism.sides
	return out.length() * cos(fposmod(atan2(out.x, out.y) + turn * 0.5, turn) - turn * 0.5) - prism.apothem

## Where a ray from the middle of a bite leaves it, in bite radii.
func _rim(one: Array[Dictionary], way: Vector3, phase: float, keep: float, low: float, high: float) -> float:
	for step in 9:
		var middle := (low + high) * 0.5
		if RUIN.distance(one, one[0].at + way * middle, phase) + keep < 0.0: low = middle
		else: high = middle
	return high

## The inside of one bite, wherever it runs through cast material. It lies a
## hand behind the broken edge of the facade, which hides its own outline.
func _section(index: int) -> void:
	const AROUND := 96
	const UP := 48
	var one: Array[Dictionary] = [bites[index]]
	var others: Array[Dictionary] = bites.filter(func(bite: Dictionary) -> bool: return bite != bites[index])
	var points: Array[Vector3] = []
	var solid := PackedFloat32Array()
	var free := PackedFloat32Array()
	for v in UP + 1:
		for u in AROUND + 1:
			var way := Vector3(sin(PI * v / UP) * cos(TAU * u / AROUND), cos(PI * v / UP), sin(PI * v / UP) * sin(TAU * u / AROUND)) * Vector3(one[0].size)
			var p: Vector3 = one[0].at + way * (_rim(one, way, 0.0, 0.0, 0.0 if one[0].has("floor") else 1.0 - RUIN.ROUGH, 1.0 + RUIN.ROUGH) + 0.012)
			points.append(p)
			solid.append(_solid(p))
			free.append(1.0 if others.is_empty() else RUIN.distance(others, p))
	_paint(1.0)
	var bars: Array[Vector3] = []
	for v in UP:
		for u in AROUND:
			var a := v * (AROUND + 1) + u
			for corners: Array in [[a, a + 1, a + AROUND + 1], [a + 1, a + AROUND + 2, a + AROUND + 1]]:
				var shape: Array[Vector4] = [] # Position and distance to the material.
				var room := PackedFloat32Array()
				for corner: int in corners:
					shape.append(Vector4(points[corner].x, points[corner].y, points[corner].z, solid[corner]))
					room.append(free[corner])
				if solid[corners[0]] > 0.0 and solid[corners[1]] > 0.0 and solid[corners[2]] > 0.0: continue
				if room[0] < 0.0 and room[1] < 0.0 and room[2] < 0.0: continue
				shape = _clip(shape)
				for corner in range(1, shape.size() - 1):
					for p: Vector4 in [shape[0], shape[corner], shape[corner + 1]]: _point(Vector3(p.x, p.y, p.z), Vector3.UP, smoothstep(1.8, 5.0, -p.w))
			if solid[a] < -0.25 and solid[a] > -1.7 and free[a] > 0.05: bars.append(points[a])
	# Bars run along the wall they were cast in, level or upright.
	for count in mini(bars.size(), 110):
		var p := bars[rng.randi_range(0, bars.size() - 1)]
		var way: Vector3 = one[0].at - p
		way = Vector3(0, signf(way.y), 0) if rng.randf() < 0.4 else Vector3(way.x, 0, way.z)
		if way.length_squared() > 0.01: _bar(p - way.normalized() * 0.4, way.normalized(), rng.randf_range(0.8, 2.8))

## Keeps the part of a triangle that lies in the material.
static func _clip(shape: Array[Vector4]) -> Array[Vector4]:
	var result: Array[Vector4] = []
	for index in shape.size():
		var a := shape[index]
		var b := shape[(index + 1) % shape.size()]
		if a.w <= 0.0: result.append(a)
		if (a.w <= 0.0) != (b.w <= 0.0): result.append(a.lerp(b, a.w / (a.w - b.w)))
	return result

# --- Storeys ---------------------------------------------------------------------

func _storeys(volume: AABB) -> void:
	var floors := roundi(volume.size.y / FLOOR)
	for level in range(1, floors):
		# The rooms of a station stand on these floors, so their tops have to meet.
		var y := volume.position.y + level * FLOOR + (StationLayout.LIFT + 0.01 - FLOOR_THICK * 0.5 if StationLayout.supports(plan) else 0.0)
		_floor(y, float(level), volume, {})
	for at in _columns(volume): _column(at, volume.position.y, volume.end.y)

func _deck(prism: Dictionary) -> void:
	var levels := roundi((prism.high - prism.low) / FLOOR)
	for level in range(1, levels): _floor(prism.low + level * FLOOR, float(level), AABB(), prism)
	for at in _ring(prism): _column(at, prism.low, prism.high)

static func _columns(volume: AABB) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for x in range(roundi(volume.size.x / 8.0)):
		for z in range(roundi(volume.size.z / 8.0)): result.append(Vector2(volume.position.x + 4.0 + x * 8.0, volume.position.z + 4.0 + z * 8.0))
	return result

static func _ring(prism: Dictionary) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for index in 8: result.append(prism.at + Vector2.from_angle(TAU * index / 8.0) * (prism.apothem - 5.0))
	return result

static func prism_of(module: Dictionary) -> Dictionary:
	return {"at": Vector2(module.transform.origin.x, module.transform.origin.z - module.size.z * 0.5), "apothem": module.size.x * 0.5,
		"sides": int(module.variant), "low": float(module.transform.origin.y), "high": float(module.transform.origin.y + module.size.y)}

## What stands of the columns around the breaks above a height, for the colliders.
## Only for bites that end on a floor; any other ends on `base`.
static func stumps(source: Dictionary, base: float) -> Array[AABB]:
	const PIECE := 1.5
	var broken: Array[Dictionary] = []
	broken.assign(source.ruin.bites)
	var lowest := base
	for bite in broken: lowest = minf(lowest, bite.get("floor", base))
	var rows: Array[Dictionary] = []
	for volume: AABB in source.volumes: rows.append({"at": _columns(volume), "low": volume.position.y, "high": volume.end.y})
	for module: Dictionary in source.modules:
		if module.kind != "polygon": continue
		var prism := prism_of(module)
		rows.append({"at": _ring(prism), "low": prism.low, "high": prism.high})
	var result: Array[AABB] = []
	for row in rows:
		for at: Vector2 in row.at:
			var y := maxf(row.low + 0.2, lowest)
			while y < row.high - 0.3:
				var box := AABB(Vector3(at.x - 0.45, y, at.y - 0.45), Vector3(0.9, minf(PIECE, row.high - 0.2 - y), 0.9))
				var deep := RUIN.distance(broken, box.get_center()) + COLUMN_KEEP
				if deep > 0.0 and deep < 0.35 and broken.any(func(bite: Dictionary) -> bool: return box.position.y > bite.get("floor", base) - 0.1 and RUIN.distance([bite] as Array[Dictionary], box.get_center()) < 0.35): result.append(box)
				y += PIECE
	return result

func _column(at: Vector2, low: float, high: float) -> void:
	for bite in bites:
		var box := AABB(Vector3(at.x - 0.45, low + 0.2, at.y - 0.45), Vector3(0.9, high - low - 0.4, 0.9))
		if RUIN.reach([bite] as Array[Dictionary], box) > 1.0 + RUIN.ROUGH: continue
		var from := maxf(low + 0.2, bite.at.y - bite.size.y * 1.3)
		var to := minf(high - 0.2, bite.at.y + bite.size.y * 1.3)
		_paint(0.92)
		_within(0.0, COLUMN_KEEP)
		_box(Transform3D(Basis.IDENTITY, Vector3(at.x, (from + to) * 0.5, at.y)), Vector3(0.9, to - from, 0.9))
		return

## One floor slab as far as the bites reach, with its own ragged edge.
func _floor(y: float, phase: float, volume: AABB, prism: Dictionary) -> void:
	const THICK := FLOOR_THICK
	const AROUND := 132
	var whole := volume
	if not prism.is_empty(): whole = AABB(Vector3(prism.at.x - prism.apothem, 0, prism.at.y - prism.apothem), Vector3(prism.apothem * 2.0, 1, prism.apothem * 2.0))
	for index in bites.size():
		var bite := bites[index]
		if absf(y - bite.at.y) > bite.size.y * (1.0 + RUIN.ROUGH): continue
		var span := Vector3(bite.size.x, 1, bite.size.z) * 1.35
		var part := AABB(Vector3(bite.at.x - span.x, whole.position.y, bite.at.z - span.z), Vector3(span.x * 2.0, whole.size.y, span.z * 2.0)).intersection(whole)
		if not part.has_volume(): continue
		_paint(1.0)
		_within(phase, FLOOR_KEEP)
		if prism.is_empty(): _box(Transform3D(Basis.IDENTITY, Vector3(part.get_center().x, y, part.get_center().z)), Vector3(part.size.x, THICK, part.size.z))
		else: _polygon(prism, y, THICK)
		var one: Array[Dictionary] = [bite]
		var middle := Vector3(bite.at.x, y, bite.at.z)
		if RUIN.distance(one, middle, phase) + FLOOR_KEEP > 0.0: continue
		var last := Vector3.INF
		for step in AROUND + 1:
			var way := Vector3(cos(TAU * step / AROUND), 0, sin(TAU * step / AROUND))
			var low := 0.0
			var high := maxf(bite.size.x, bite.size.z) * 1.3
			for probe in 40: # March to the first edge, then close in on it.
				if RUIN.distance(one, middle + way * (probe * 0.6), phase) + FLOOR_KEEP > 0.0:
					high = probe * 0.6
					low = high - 0.6
					break
			for probe in 5:
				var half := (low + high) * 0.5
				if RUIN.distance(one, middle + way * half, phase) + FLOOR_KEEP < 0.0: low = half
				else: high = half
			var edge := middle + way * high
			var kept := volume.has_point(edge) if prism.is_empty() else _facet(prism, edge) < -0.4
			if not kept or RUIN.distance(bites, edge, phase) + FLOOR_KEEP < -0.03:
				last = Vector3.INF
				continue
			if last != Vector3.INF:
				var lift := Vector3(0, THICK * 0.5, 0)
				_paint(0.95)
				_quad(last - lift, edge - lift, edge + lift, last + lift, -way)
				if step % 3 == 0: _bar(edge + way * 0.3, -way, rng.randf_range(0.7, 2.6))
				# Here and there a piece of floor hangs from its reinforcement.
				if rng.randf() < 0.06: _hang(edge, -way)
			last = edge

func _polygon(prism: Dictionary, y: float, thick: float) -> void:
	var middle := Vector3(prism.at.x, y, prism.at.y)
	var radius: float = (prism.apothem - 0.4) / cos(PI / prism.sides)
	for index in int(prism.sides):
		var a := middle + Vector3(sin(TAU * (index - 0.5) / prism.sides), 0, cos(TAU * (index - 0.5) / prism.sides)) * radius
		var b := middle + Vector3(sin(TAU * (index + 0.5) / prism.sides), 0, cos(TAU * (index + 0.5) / prism.sides)) * radius
		for side: float in [-0.5, 0.5]:
			var lift := Vector3(0, thick * side, 0)
			for p: Vector3 in [middle, a, b]: _point(p + lift, Vector3.UP * signf(side))

func _hang(edge: Vector3, out: Vector3) -> void:
	var drop := rng.randf_range(0.9, 1.35)
	var way := out * cos(drop) + Vector3.DOWN * sin(drop)
	var length := rng.randf_range(1.8, 3.6)
	_paint(0.95)
	_box(_along(edge + way * (length * 0.5 + 0.2), way), Vector3(rng.randf_range(1.6, 3.4), 0.42, length))

func _drum_floors(drum: Dictionary) -> void:
	var round_plate := {"at": drum.at, "apothem": drum.radius - 0.3, "sides": 24}
	for level in range(1, roundi(drum.height / FLOOR)):
		_floor(level * FLOOR + StationLayout.LIFT + 0.01 - FLOOR_THICK * 0.5, float(level), AABB(), round_plate)

## The bare inside of a burst drum, with what is left of its grain.
func _hollow(drum: Dictionary) -> void:
	const SIDES := 32
	const RISE := 1.5
	var radius: float = drum.radius - SHELL
	var middle := Vector3(drum.at.x, 0, drum.at.y)
	_paint(0.42)
	_within(0.0, 0.0)
	var courses := ceili(drum.height / RISE)
	for course in courses:
		var y0 := course * RISE
		var y1 := minf(y0 + RISE, drum.height)
		_tone.r = 0.42 if course % 2 == 0 else 0.35 # Lifts of the slipform.
		for side in SIDES:
			var a := Vector3(sin(TAU * side / SIDES), 0, cos(TAU * side / SIDES))
			var b := Vector3(sin(TAU * (side + 1) / SIDES), 0, cos(TAU * (side + 1) / SIDES))
			_quad(middle + a * radius + Vector3(0, y0, 0), middle + b * radius + Vector3(0, y0, 0), middle + b * radius + Vector3(0, y1, 0), middle + a * radius + Vector3(0, y1, 0), -a)
	var level: float = drum.height * rng.randf_range(0.18, 0.3)
	_paint(0.6)
	for side in SIDES:
		var a := Vector3(sin(TAU * side / SIDES), 0, cos(TAU * side / SIDES)) * radius
		var b := Vector3(sin(TAU * (side + 1) / SIDES), 0, cos(TAU * (side + 1) / SIDES)) * radius
		for p: Vector3 in [Vector3(0, 3.5, 0), a, b]: _point(middle + p + Vector3(0, level, 0), Vector3.UP)

# --- Debris -----------------------------------------------------------------------

## Rubble over the heap's colliders: its surface stays within a hand of their steps.
func _heap(heap: Dictionary) -> void:
	const STEP := 0.55
	var foot: Rect2 = heap.foot.grow(1.6)
	var columns := ceili(foot.size.x / STEP)
	var rows := ceili(foot.size.y / STEP)
	var heights := PackedFloat32Array()
	for row in rows + 1:
		for column in columns + 1: heights.append(_heap_height(heap, foot.position + Vector2(column, row) * STEP))
	_paint(0.7)
	for row in rows:
		for column in columns:
			var a := row * (columns + 1) + column
			if maxf(maxf(heights[a], heights[a + 1]), maxf(heights[a + columns + 1], heights[a + columns + 2])) < 0.02: continue
			var p: Array[Vector3] = []
			for corner: Vector2i in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)]:
				var at := foot.position + Vector2(column + corner.x, row + corner.y) * STEP
				p.append(Vector3(at.x, heights[a + corner.x + corner.y * (columns + 1)] - 0.06, at.y))
			_quad(p[0], p[3], p[2], p[1], Vector3.UP)
	var tiers: Array = heap.tiers
	for tier: Dictionary in tiers:
		var count := roundi(tier.size.x * tier.size.z * 0.5) + 8
		for index in count:
			var spot := Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5)) * Vector3(tier.size)
			var at: Vector3 = tier.transform * spot
			_chunk(Vector3(at.x, _heap_height(heap, Vector2(at.x, at.z)), at.z), rng.randf_range(0.4, 1.0) * rng.randf_range(1.0, 1.7))
		# A floor plate or a facade panel lies tilted on each step.
		var side := rng.randf_range(-0.4, 0.4)
		var at: Vector3 = tier.transform * Vector3(side * tier.size.x, 0, rng.randf_range(-0.4, 0.4) * tier.size.z)
		at.y = _heap_height(heap, Vector2(at.x, at.z)) + 0.15
		_paint(1.02)
		_box(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf() * TAU, rng.randf_range(-0.4, 0.4))), at), Vector3(rng.randf_range(2.2, 3.6), 0.42, rng.randf_range(2.6, 4.4)))
	# Loose stones around the foot, low enough to step over.
	var first: Dictionary = tiers[0]
	for index in 80:
		var angle := rng.randf() * TAU
		var spot := Vector3(cos(angle) * first.size.x, 0, sin(angle) * first.size.z) * rng.randf_range(0.44, 0.62)
		var at: Vector3 = first.transform * spot
		_chunk(Vector3(at.x, _heap_height(heap, Vector2(at.x, at.z)) * 0.8, at.z), rng.randf_range(0.2, 0.55))

static func _heap_height(heap: Dictionary, at: Vector2) -> float:
	var top := 0.0
	for tier: Dictionary in heap.tiers:
		var local: Vector3 = tier.transform.affine_inverse() * Vector3(at.x, 0, at.y)
		var out := (Vector2(absf(local.x), absf(local.z)) - Vector2(tier.size.x, tier.size.z) * 0.5).max(Vector2.ZERO).length()
		top = maxf(top, tier.size.y * (1.0 - smoothstep(0.0, 1.0, out)))
	return top * (1.0 + 0.2 * RUIN.fracture(Vector3(at.x, 0, at.y) * 3.1)) if top > 0.0 else 0.0

func _chunk(at: Vector3, size: float) -> void:
	_paint(rng.randf_range(0.78, 1.05))
	var turn := Basis.from_euler(Vector3(rng.randf_range(-0.7, 0.7), rng.randf() * TAU, rng.randf_range(-0.7, 0.7)))
	_box(Transform3D(turn, at), Vector3(size * rng.randf_range(0.7, 1.5), size * rng.randf_range(0.5, 0.9), size * rng.randf_range(0.7, 1.6)))
	if size > 0.6 and rng.randf() < 0.35: _bar(at + turn.x * size * 0.4, turn.x, rng.randf_range(0.8, 1.8))

## What stayed on a lower roof, out of everyone's reach.
func _scree(at: Vector3, radius: float) -> void:
	for index in 46:
		var out := sqrt(rng.randf())
		var spot := Vector2.from_angle(rng.randf() * TAU) * out * radius
		_chunk(at + Vector3(spot.x, (1.0 - out) * 1.3, spot.y), rng.randf_range(0.4, 1.3))
	for index in 4:
		var spot := Vector2.from_angle(rng.randf() * TAU) * rng.randf() * radius * 0.6
		_paint(1.0)
		_box(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.5, 0.5), rng.randf() * TAU, rng.randf_range(-0.5, 0.5))), at + Vector3(spot.x, 1.0, spot.y)), Vector3(rng.randf_range(2.0, 3.2), 0.42, rng.randf_range(2.4, 4.0)))
