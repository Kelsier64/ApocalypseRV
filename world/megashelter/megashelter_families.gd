extends RefCounted
class_name MegashelterFamilies
## Massing of the four silhouettes besides the stepped growth in MegashelterPlan.
## Every box stands on the 4 m grid so the shell's cassettes fit it. A family sets
## what makes the building recognisable; the seed rolls its dimensions, its
## arrangement and the low annexes that grow from its sides and back.
const NAMES: Array[StringName] = [&"stepped", &"silo", &"flak", &"topheavy", &"twin"]
const CELL := 4.0
const FLOOR := 4.5
const FRONT := 24.0 ## The entrance wall; the lot reserves the court in front of it.
const DOOR := 27.0 ## Least height of the wall that carries the entrance and the station code.
const CODE := 6.4 ## Centre of the station code above the foot of its wall band.
## Grid cells a mass may occupy, inside the definition's building bounds.
const REACH := Rect2i(-9, -7, 18, 16)
const SILO_BLOCK := 16.0 ## Half the width of the block that carries the entrance of a silo.
const SILO_OUT := 4.0 ## The front drums bulge past the facade, so a burst one shows from the yard.
const SILO_WALL := 1.5 ## Between the round rooms of a drum and its face.
const OVERHANG := 12.0 ## Of a top-heavy block over its entrance.
const ANNEX_FRONT := 4 ## Cells: annexes stay this far back, behind the entrance wall.

var volumes: Array[AABB] = []
var drums: Array[Dictionary] = [] ## {center: Vector2, radius, height}
var prisms: Array[Dictionary] = [] ## Polygonal bodies: {center: Vector2, sides, apothem, low, high, faced}
var fittings: Array[Dictionary] = [] ## Family parts for MegashelterPlan._add: {kind, at, size, angle, variant, solid}
var struts: Array[Dictionary] = [] ## Leaning legs: {from: Vector2, to: Vector2, thick, height}
var anchors: Array[Rect2i] = [] ## Bodies annexes may grow from, in cells.
var annexes: Array[Dictionary] = [] ## {rect: Rect2i, height}
var code_at := Vector3(0, DOOR * 0.5 + CODE, FRONT)
var floor_area := 0.0
var rng: RandomNumberGenerator

func _init(family: int, random: RandomNumberGenerator, entry := 0.0) -> void:
	rng = random
	match NAMES[family]:
		&"silo": _silo(entry)
		&"flak": _flak()
		&"topheavy": _topheavy()
		&"twin": _twin()
	if floor_area == 0.0:
		for volume in volumes:
			if volume.position.y < 0.01: floor_area += volume.size.x * volume.size.z
	for annex in annexes: floor_area += annex.rect.get_area() * CELL * CELL

func _mass(x0: float, z0: float, x1: float, z1: float, y0: float, y1: float) -> AABB:
	var result := AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, y1 - y0, z1 - z0))
	volumes.append(result)
	return result

func _fit(kind: String, at: Vector3, size: Vector3, angle := 0.0, variant := 0, solid := true) -> void:
	fittings.append({"kind": kind, "at": at, "size": size, "angle": angle, "variant": variant, "solid": solid})

func _side() -> float:
	return 1.0 if rng.randf() < 0.5 else -1.0

static func _cells(volume: AABB) -> Rect2i:
	return Rect2i(roundi(volume.position.x / CELL), roundi(volume.position.z / CELL), roundi(volume.size.x / CELL), roundi(volume.size.z / CELL))

## Drums on both sides of a square entrance block, or in a battery on one side of it, with an
## elevator tower rising from the block. Drums share their walls with the block and with each
## other, so StationLayout can lead from one round room into the next.
func _silo(entry: float) -> void:
	var battery := absf(entry) > 8.0
	var left := entry - 16.0 # Of the block. The door stands off its middle, so the dispatch room fits beside the hall.
	var side := -1.0 # Of the first column, which the hall leads to.
	if fposmod(entry, 16.0) == 4.0:
		left -= 4.0
		side = 1.0
	var middle := left + SILO_BLOCK
	var inner := 8.0 if rng.randf() < 0.6 else 7.0
	var radius := inner + SILO_WALL
	var block := rng.randi_range(6, 7)
	_mass(left, 4, left + SILO_BLOCK * 2.0, FRONT, 0, block * FLOOR)
	var tall := rng.randi_range(block + 2, block + 4)
	var stepped := rng.randf() < 0.45
	# The second column stands beside the first one or across the block.
	var columns: Array[float] = [middle + side * (SILO_BLOCK - 1.0 + inner), middle + side * (SILO_BLOCK - 1.0 + inner * 3.0) if battery else middle - side * (SILO_BLOCK - 1.0 + inner)]
	var deep: Array[int] = [2, rng.randi_range(1, 2)]
	if battery and rng.randf() < 0.35: deep = [1, 2]
	var front := FRONT + SILO_OUT - 1.5 - radius
	for column in 2:
		for row in deep[column]:
			var top := (maxi(tall - column - row, block + 1) if stepped else tall) * FLOOR
			drums.append({"center": Vector2(columns[column], front - row * inner * 2.0), "radius": radius, "height": top})
	var x0 := left + rng.randi_range(0, 1) * CELL + (12.0 if side > 0.0 else 0.0)
	var deck := (tall + 1) * FLOOR
	var crown := (deck if not stepped else tall * FLOOR) + rng.randi_range(1, 2) * FLOOR
	_mass(x0, -4, x0 + 16.0, 4, 0, block * FLOOR) # Behind the block, which carries the rest of the tower.
	var tower := _mass(x0, -4, x0 + 16.0, 16, block * FLOOR, crown)
	if not stepped:
		# The conveyor gallery runs over the drums on short legs.
		for way: float in [side] if battery else [side, -side]:
			var outer := columns[1 if battery or way != side else 0]
			var far := clampf(snappedf(outer + way * 2.0, CELL), -36.0, 36.0)
			if way > 0.0: _mass(tower.end.x, 4, far, 16, deck, deck + FLOOR)
			else: _mass(far, 4, tower.position.x, 16, deck, deck + FLOOR)
			for drum in drums:
				if signf(drum.center.x - middle) == way and drum.center.y == front: _fit("pier", Vector3(drum.center.x, drum.height, 12.0), Vector3(1.8, FLOOR, 4.0))
	var house := x0 + rng.randi_range(0, 1) * CELL
	_mass(house, -4, house + 12.0, 8, crown, crown + FLOOR)
	code_at = Vector3(entry, DOOR * 0.5 + CODE, FRONT)
	floor_area = SILO_BLOCK * 2.0 * 20.0
	for drum in drums:
		floor_area += PI * radius * radius
		anchors.append(Rect2i(Vector2i((drum.center / CELL).round()) - Vector2i.ONE, Vector2i.ONE * 2))
	anchors.append(_cells(tower))
	_grow(rng.randi_range(2, 4), 3, 0.42 * tall * FLOOR)

## A squat gun tower: a wide deck overhangs the walls and carries angular nests.
func _flak() -> void:
	var shape := rng.randi_range(0, 2)
	var deck := 7 * FLOOR
	var upper := deck + FLOOR
	var roof := upper + rng.randi_range(2, 3) * FLOOR
	var crown := roof + rng.randi_range(1, 2) * FLOOR
	var center := Vector2.ZERO
	var reach := 0.0
	if shape == 0:
		var back := -12.0 - rng.randi_range(0, 1) * CELL
		_mass(-20, back, 20, FRONT, 0, deck)
		_mass(-24, back - 4.0, 24, FRONT + 4.0, deck, upper)
		_mass(-16, back + 4.0, 16, 20, upper, roof)
		_mass(-8, -8, 8, 4, roof, crown) # The stairs come out here, so the roof keeps its room in front.
		center = Vector2(0, (FRONT + back) * 0.5)
		for x: float in [-22.0, 22.0]:
			for z: float in [back - 2.0, FRONT + 2.0]: _nest(Vector2(x, z), deck)
		anchors.append(_cells(volumes[0]))
	else:
		# Eight or twelve facets of whole cassettes. Twelve leave no room for the
		# portal, so that one gets a square entrance block.
		var sides := 8 if shape == 1 else 12
		var facet := 16.0 if shape == 1 else 12.0
		var apothem := facet * 0.5 / tan(PI / sides)
		center = Vector2(0, (FRONT if shape == 1 else 20.0) - apothem)
		prisms.append({"center": center, "sides": sides, "apothem": apothem, "low": 0.0, "high": deck, "faced": true, "facet": facet})
		prisms.append({"center": center, "sides": sides, "apothem": apothem + 5.6, "low": deck, "high": upper, "faced": false})
		if shape == 2: _mass(-8, 12, 8, FRONT, 0, DOOR)
		var half := 12.0 if shape == 1 else 16.0
		var middle := snappedf(center.y, CELL)
		_mass(-half, middle - half, half, middle + half, upper, roof)
		_mass(-8, middle - half, 8, middle - half + 12.0, roof, crown)
		reach = apothem + 3.0
		for turn in 4: _nest(center + Vector2.from_angle(PI * (0.25 + turn * 0.5)) * reach, deck)
		floor_area = sides * facet * apothem * 0.5
		var inner := floori(apothem * 0.7 / CELL)
		var row := roundi(center.y / CELL)
		anchors.append(Rect2i(-inner, row - inner, inner * 2, inner * 2))
	_grow(rng.randi_range(2, 5), 3, 14.0)

func _nest(at: Vector2, deck: float) -> void:
	_fit("nest", Vector3(at.x, deck - 6.0, at.y + 6.5), Vector3(13.0, 15.0, 13.0))

## A stem just wide enough for the hall and its stairs, under a block far wider. The block
## reaches over the yard in front, where StationLayout puts a hoist above the entrance.
func _topheavy() -> void:
	var stem := rng.randi_range(8, 9) * CELL
	var back := FRONT - rng.randi_range(7, 8) * CELL
	var low := (6 + rng.randi_range(0, 1)) * FLOOR
	var form := rng.randi_range(0, 2)
	var side := _side()
	var out := FRONT + OVERHANG
	var x0 := -16.0 if side > 0.0 else 16.0 - stem
	if form == 2: x0 = 12.0 - stem if side > 0.0 else -12.0 # The legs stand beside it.
	_mass(x0, back, x0 + stem, FRONT, 0, low)
	anchors.append(_cells(volumes[0]))
	if form == 0:
		var half := rng.randi_range(7, 8) * CELL
		var head := _mass(-half, back - rng.randi_range(1, 2) * CELL, half, out, low, low + rng.randi_range(5, 7) * FLOOR)
		_brackets(volumes[0], head, low)
	elif form == 1:
		var y := low
		var steps := rng.randi_range(3, 4)
		for step in steps:
			var grown := (step + 1) * CELL
			var tall := (3 if step == 0 and steps == 3 else 2) * FLOOR
			_mass(maxf(x0 - grown, -36.0), back - grown, minf(x0 + stem + grown, 36.0), out, y, y + tall)
			y += tall
	else:
		# The block slides off its stem and rests on leaning legs.
		var near := side * (8.0 - stem)
		var far := side * 36.0
		var head := _mass(minf(near, far), back - CELL, maxf(near, far), out, low, low + rng.randi_range(5, 7) * FLOOR)
		for z: float in [head.position.z + 6.0, FRONT - 8.0]:
			struts.append({"from": Vector2(far - side * 15.0, z), "to": Vector2(far - side * 4.0, z), "thick": 4.6, "height": low - 1.1})
	code_at = Vector3(0, low + CODE + 0.4, out) # Clear of the loading bay below it.
	floor_area = 0.0
	for volume in volumes: floor_area = maxf(floor_area, volume.size.x * volume.size.z)
	# The stairs come out of a house on the roof, above the back of the stem.
	var spots: Array[float] = []
	for cell in roundi(stem / CELL) - 2:
		var x := x0 + cell * CELL
		if x + 7.0 <= 4.0 and x + 5.0 >= -10.0: spots.append(x) # Near the door, so the hall leaves a side free.
	var house := spots[rng.randi_range(0, spots.size() - 1)]
	var roof := volumes[-1].end.y
	_mass(house, back, house + 12.0, back + 12.0, roof, roof + FLOOR)
	_grow(rng.randi_range(1, 3), 2, 2 * FLOOR, true)

## Haunches carry the overhang back to the stem.
func _brackets(stem: AABB, head: AABB, low: float) -> void:
	var tall := 11.0
	var y := low - tall - 1.0
	var z := stem.position.z + 3.0
	while z <= stem.end.z - 1.0:
		for side: float in [-1.0, 1.0]:
			var face := stem.end.x if side > 0.0 else stem.position.x
			var depth := absf((head.end.x if side > 0.0 else head.position.x) - face) - 1.0
			if depth > 3.0: _fit("haunch", Vector3(face + side * depth, y, z), Vector3(2.2, tall, depth), side * PI * 0.5)
		z += 6.0
	for x: float in [-9.4, 9.4]:
		_fit("haunch", Vector3(x, y, head.end.z - 1.0), Vector3(2.2, tall, head.end.z - 1.0 - stem.end.z))

## Two slabs with the entrance between them and bridges overhead.
func _twin() -> void:
	var wide := rng.randi_range(4, 5) * CELL
	var front := FRONT + CELL
	var back := front - rng.randi_range(9, 12) * CELL
	var side := _side()
	var tall := rng.randi_range(13, 17) * FLOOR
	var other := maxf(tall - rng.randi_range(0, 3) * 2 * FLOOR, 11 * FLOOR)
	for pair: Array in [[side, tall], [-side, other]]:
		if pair[0] > 0.0: _mass(12, back, 12 + wide, front, 0, pair[1])
		else: _mass(-12 - wide, back, -12, front, 0, pair[1])
		anchors.append(_cells(volumes.back()))
	var link := DOOR
	_mass(-12, maxf(rng.randi_range(-2, 0) * CELL, back + CELL), 12, FRONT, 0, link) # Deep enough for the hall and what opens off it.
	# Bridges keep open air below and above them.
	var y := link + 2 * FLOOR
	var bridges := rng.randi_range(1, 3)
	while bridges > 0 and y + 3 * FLOOR <= other + 0.01:
		var thick := rng.randi_range(1, 2) * FLOOR
		var z := rng.randi_range(2, 4) * CELL
		_mass(-12, z, 12, z + 8.0, y, y + thick)
		y += thick + rng.randi_range(2, 3) * FLOOR
		bridges -= 1
	# The stairs of the higher tower come out of a house on its roof. StationLayout leads
	# them past the lowest bridge, so the house stands a little behind that.
	var over := volumes[3].position.z
	var spots: Array[float] = []
	for cell in range(-7, 7):
		if cell * CELL >= maxf(back, over - 26.0) and cell * CELL <= over - 10.0: spots.append(cell * CELL)
	var house := Vector2(volumes[0].position.x + rng.randi_range(0, roundi(wide / CELL) - 3) * CELL, spots[rng.randi_range(0, spots.size() - 1)])
	_mass(house.x, house.y, house.x + 12.0, house.y + 12.0, tall, tall + FLOOR)
	_grow(rng.randi_range(2, 4), 3, 0.35 * other)
	if rng.randf() < 0.5: return
	# Battered fins up both outer flanks.
	for pair: Array in [[side, tall], [-side, other]]:
		var z := back + 4.0
		while z < front - 1.0:
			var at := Vector3(pair[0] * (12.0 + wide + 2.1 + 5.6), 0, z)
			var clear := true
			for annex in annexes:
				var r: Rect2i = annex.rect
				if Rect2(Vector2(r.position) * CELL, Vector2(r.size) * CELL).grow(3.4).intersects(Rect2(minf(at.x, at.x - pair[0] * 5.6), z - 1.2, 5.6, 2.4)): clear = false
			if clear: _fit("fin", at, Vector3(2.4, pair[1] * 0.86, 5.6), pair[0] * PI * 0.5)
			z += 8.0

## Low annexes attach to a random face of the body or of an earlier annex, so
## one family still gives different footprints. They never fill the front.
func _grow(count: int, tallest: int, limit: float, behind := false) -> void:
	var taken: Array[Rect2i] = []
	for volume in volumes:
		if volume.position.y < 0.01: taken.append(_cells(volume))
	var parents := anchors.duplicate()
	for attempt in 160:
		if annexes.size() >= count: break
		var parent: Rect2i = parents[rng.randi_range(0, parents.size() - 1)]
		var size := Vector2i(rng.randi_range(3, 6), rng.randi_range(3, 5))
		var rect := Rect2i(Vector2i.ZERO, size)
		match rng.randi_range(0, 2):
			0: rect.position = Vector2i(parent.end.x, rng.randi_range(parent.position.y - size.y + 2, parent.end.y - 2))
			1: rect.position = Vector2i(parent.position.x - size.x, rng.randi_range(parent.position.y - size.y + 2, parent.end.y - 2))
			2: rect.position = Vector2i(rng.randi_range(parent.position.x - size.x + 2, parent.end.x - 2), parent.position.y - size.y)
		var height := minf(rng.randi_range(2, tallest + 1) * FLOOR, snappedf(limit - FLOOR * 0.5, FLOOR))
		if not REACH.encloses(rect) or rect.end.y > (2 if behind else ANNEX_FRONT): continue
		if not _emerges(rect) or taken.any(func(other: Rect2i) -> bool: return rect.intersects(other)): continue
		if not _open(taken, rect): continue
		if struts.any(func(leg: Dictionary) -> bool: return Rect2(Vector2(rect.position) * CELL, Vector2(rect.size) * CELL).grow(6.0).has_point(leg.from)): continue
		taken.append(rect)
		parents.append(rect)
		annexes.append({"rect": rect, "height": maxf(height, 2 * FLOOR)})
		volumes.append(AABB(Vector3(rect.position.x * CELL, 0, rect.position.y * CELL), Vector3(rect.size.x * CELL, maxf(height, 2 * FLOOR), rect.size.y * CELL)))

## An annex of a round body starts inside it; most of it has to stand outside.
func _emerges(rect: Rect2i) -> bool:
	if drums.is_empty() and prisms.is_empty(): return true
	var outside := 0
	for z in range(rect.position.y, rect.end.y):
		for x in range(rect.position.x, rect.end.x):
			var at := (Vector2(x, z) + Vector2.ONE * 0.5) * CELL
			var free := drums.all(func(drum: Dictionary) -> bool: return at.distance_to(drum.center) > drum.radius)
			if free and prisms.all(func(prism: Dictionary) -> bool: return prism.low > 0.0 or at.distance_to(prism.center) > prism.apothem): outside += 1
	return outside >= rect.get_area() * 0.6

## No 4 m slits and no corner-only contacts: two facades would not fit in them.
static func _open(taken: Array[Rect2i], candidate: Rect2i) -> bool:
	var mask := {}
	for rect: Rect2i in taken + [candidate]:
		for z in range(rect.position.y, rect.end.y):
			for x in range(rect.position.x, rect.end.x): mask[Vector2i(x, z)] = true
	for z in range(REACH.position.y - 1, REACH.end.y + 1):
		for x in range(REACH.position.x - 1, REACH.end.x + 1):
			var at := Vector2i(x, z)
			if mask.has(at): continue
			if mask.has(at + Vector2i.LEFT) and mask.has(at + Vector2i.RIGHT): return false
			if mask.has(at + Vector2i.UP) and mask.has(at + Vector2i.DOWN): return false
			for side: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT]:
				if mask.has(at + side) and mask.has(at + Vector2i.DOWN) and not mask.has(at + side + Vector2i.DOWN): return false
	return true
