extends RefCounted
class_name StationLayout
## Where the rooms of a relay station stand inside its real shell. Rooms are
## rectangles on a 2 m grid, one metre behind the face of the masses; whatever
## the outline leaves over stays cast concrete. Every storey opens off a stair
## shaft. The last one ends on the roof or, where a large part is gone, in the ruin.
## Twin towers have a shaft each: the first ends at the bridge, the second starts there.
## Coordinates are the building's own, in metres.
const RISE := MegashelterFamilies.FLOOR
const LIFT := 0.06 ## Floors lie this much over the storey line, clear of the paving.
const GRID := 2
const WEST := -37 ## The grid lines are odd, so walls end up one metre thick.
const NORTH := -31
const COLUMNS := 37
const ROWS := 34
const SKIN := 1.0
const SHAFT := Vector2i(8, 10)
const CLEAR := 3.6
const HALL_CLEAR := 8.1 ## The hall takes two storeys.
const DOOR := Vector2(2.8, 3.0)
const ENTRY := Vector2(1.38, 2.7)
const ENTRY_X := -3.85 ## The pedestrian door of the portal, from its middle.
const PORTAL := 2.96 ## From the front of the mass out to the leaf in the portal.
const FACADE := 3.5 ## How far cassettes and piers stand out before a mass.
const ROOF := 0.26 ## Thickness of a roof slab on top of its mass.
const PARAPET := 0.73
const BALCONY := Vector3(5.0, 3.3, FACADE + 0.1) ## Open bay in the facade of a bridge, from the face of the mass.
const INNER := 13 ## The walls of twin towers that face each other, as grid lines.
const LINKED := 6 ## Storeys of the block between twin towers.
const BINS := 0.75 ## Share of whole silos with an empty drum.
const HOIST := Vector3(8.0, 3.3, 10.4) ## Loading bay of top-heavy stations, from the wall behind it out through the facade.
const HOIST_OUT := 2.4 ## It ends this far before the face of the mass, or its roof would hide the station code from below.
const HATCH := Rect2(-1.8, 3.6, 3.6, 3.6) ## The hole in its floor, over the yard, from the middle of that wall. The open leaves reach 1.4 m and a person has to get round them.
const DISPATCH := 6.8
const SOLITUDE := 3.5 ## Nothing may stand behind the other walls of the dispatch room.
const STEEL_DOOR := Vector2(1.06, 2.32) ## The way down to the underground.
const STEEL_PROUD := 0.28 ## Its leaf stands this far before the line of the wall.
const STEEL_BEHIND := 4 ## Metres of cast concrete behind it, for the stairs it leads to.
## Purposes of a storey: the large room at the stairs, then what opens off it.
const THEMES := {
	&"living": [&"sleeping", &"sanitary", &"canteen"],
	&"medical": [&"medical", &"sanitary", &"storage"],
	&"stores": [&"storage", &"storage", &"services"],
	&"plant": [&"services", &"storage", &"services"],
	&"mess": [&"canteen", &"storage", &"sanitary"],
}
enum Side { NORTH, EAST, SOUTH, WEST }

var plan: Dictionary
var rng := RandomNumberGenerator.new()
var stairs: Array[Dictionary] = [] ## {rect, low, high, doors: storeys with a door}, from the ground up.
var exit_level := 0
var torn: Array[int] = [] ## Storeys open to the sky.
var broken := {} ## The bite that opens them.
var bridge := {} ## Of twin towers: {level, z, torn}
var terrace := {} ## Of stepped blocks: {level, z: of the wall, x: {from, to} over the block}; then also at, the door to the roof of the front block.
var hoist := {} ## Of top-heavy stations: {level, x, z: of the wall the bay opens from}
var drums: Array[Dictionary] = [] ## Of silos: {at, inner, height, from and to: storeys with a round room, lost: the break runs through it}
var bin := {} ## The silo nobody filled: {drum, levels: with a gallery round it}
var balconies: Array[Vector3] = [] ## Middle of the floor at the face of the mass; they look out to +Z.
var rooms: Array[Dictionary] = [] ## {id, purpose, level, rect, clear, doors: [{side, at, leaf, up: metres over the floor}], torn, round: radius inside a drum, rect then being the square around it}
var passages: Array[Dictionary] = [] ## Ways through the shell: {at: inner end, size, hinge and reach: metres out to the door and the end of the cut, rise: of the floor on the way}
var steel := Transform3D.IDENTITY ## The steel door's threshold, +Z into the room. Its room has {side, at} under steel; without one it is on the lowest landing.
var supplies := {} ## Of the opening station: {kit, fuel}, the ids of the ground floor rooms that hold what the first repair needs.
var solids: Array[Dictionary] = [] ## What is left of the shell for the colliders: {pose, size} or {points}, and low, its underside.
var _masks := {}
var _themed := 0
var _entered: Array[int] = [] ## Whole storeys of silos below the gallery over the drums.
static var _guard := Mutex.new()

## The layout belongs to the plan: workers and the scene read the same one.
static func of(source: Dictionary) -> StationLayout:
	_guard.lock()
	if not source.has("station"): source.station = StationLayout.new(source)
	var layout: StationLayout = source.station
	_guard.unlock()
	return layout

func _init(source: Dictionary) -> void:
	plan = source
	rng.seed = ("station-layout:v1:%d" % plan.seed).hash()
	if MegashelterPlan.FAMILIES[plan.family] == &"twin":
		_place_towers()
		_ground()
		_cross()
	elif MegashelterPlan.FAMILIES[plan.family] == &"silo":
		_read_drums()
		_place_shaft()
		_silo_ground()
		_silo_storeys()
	else:
		_place_shaft()
		_ground()
		for level in _choose_levels(): _storey(level, stairs[0])
	_ways_out()
	_hollow()
	plan = {} # It holds this layout, and nothing below needs it.
	_masks.clear()

## Carving is slow where a break runs through the floors, so the worker that plans the tile does it.
func _hollow() -> void:
	var holes := voids()
	for room in rooms: holes.append_array(hollows_of(room))
	holes.append_array(cuts().slice(rooms.size()))
	for index in drums.size(): _hollow_drum(index, holes)
	for bounds: AABB in plan.collision_boxes + roof():
		for part in StationShellCut.carve(bounds, holes): solids.append({"pose": Transform3D(Basis.IDENTITY, part.get_center()), "size": part.size, "low": part.position.y})
	for turned: Dictionary in plan.turned_boxes:
		if turned.has("drum"): continue
		var bounds := MegashelterPlan._turned_bounds(turned)
		if not holes.any(func(hole: AABB) -> bool: return hole.intersects(bounds)):
			solids.append({"pose": turned.transform, "size": turned.size})
			continue
		for points in StationShellCut.carve_turned(turned, holes): solids.append({"points": points, "low": points[0].y})
	if torn.is_empty() and not bridge.get("torn", false): return
	var rooms_cut := cuts()
	for stump in MegashelterBreaks.stumps(plan, torn[0] * RISE + LIFT if not torn.is_empty() else INF):
		if not rooms_cut.any(func(hole: AABB) -> bool: return hole.grow(-0.3).intersects(stump)): solids.append({"pose": Transform3D(Basis.IDENTITY, stump.get_center()), "size": stump.size, "low": stump.position.y})

# --- Outline -------------------------------------------------------------------

## The mass that carries the stairs to the roof, and the roof they come out on.
func _place_shaft() -> void:
	var crown: AABB = plan.volumes[0]
	for volume: AABB in plan.volumes:
		if volume.end.y > crown.end.y: crown = volume
	var side := 0 if rng.randf() < 0.5 else 1
	if not plan.ruin.is_empty() and drums.is_empty(): # The stairs stand in the corner that is left.
		var lost := 0.0
		for bite: Dictionary in plan.ruin.bites: lost += signf(bite.at.x - crown.get_center().x) * bite.size.x
		side = 0 if lost > 0.0 else 1
	exit_level = roundi(crown.position.y / RISE)
	var top := exit_level
	if MegashelterPlan.FAMILIES[plan.family] == &"stepped":
		var block: AABB = plan.volumes[0]
		var tower: AABB = plan.volumes[1]
		top = roundi(block.end.y / RISE)
		terrace = {"level": top, "z": roundi(tower.end.z - SKIN), "from": maxf(block.position.x, tower.position.x) + 2.5, "to": minf(block.end.x, tower.end.x) - 2.5}
	if not drums.is_empty(): _find_burst()
	elif not plan.ruin.is_empty() and plan.ruin.heavy: _find_ruin(plan.ruin.bites[0], 2, top, Rect2(-50, -50, 100, 100))
	if not torn.is_empty(): terrace = {} # The climb ends below it.
	if MegashelterPlan.FAMILIES[plan.family] == &"topheavy": _find_hoist()
	stairs.append(_flight(_stair_in(crown, side), 0, exit_level))

## The lowest storey of the block has a loading bay over the entrance, unless the break took it.
func _find_hoist() -> void:
	var head: AABB = plan.volumes[1]
	var level := roundi(head.position.y / RISE)
	var x := rng.randi_range(-2, 2)
	var z := roundi(head.end.z + HOIST_OUT - HOIST.z - SKIN)
	if level in torn or level >= exit_level: return
	if not plan.ruin.is_empty():
		var bites: Array[Dictionary] = []
		bites.assign(plan.ruin.bites)
		if MegashelterRuin.reach(bites, AABB(Vector3(x - HOIST.x * 0.5, level * RISE, z), HOIST)) < 1.0 + MegashelterRuin.ROUGH: return
	hoist = {"level": level, "x": x, "z": z}

## The shaft in the corner of a house on the roof, on its left or right side.
static func _stair_in(house: AABB, side: int) -> Rect2i:
	return Rect2i(roundi(house.position.x + SKIN) + side * (roundi(house.size.x - 2 * SKIN) - SHAFT.x), roundi(house.position.z + SKIN), SHAFT.x, SHAFT.y)

static func _flight(rect: Rect2i, low: int, high: int) -> Dictionary:
	return {"rect": rect, "low": low, "high": high, "doors": [] as Array[int]}

## Twin towers: up in one, over the lowest bridge, and on up in the other. The way ends on
## the roof with the mast, or in the other tower where that has lost its top.
func _place_towers() -> void:
	var first: AABB = plan.volumes[1]
	var second: AABB = plan.volumes[0]
	var span: AABB
	var house: AABB
	for volume: AABB in plan.volumes:
		if volume.position.y < 0.01: continue
		if volume.position.x != -12.0: house = volume
		elif not span.has_volume(): span = volume
	bridge = {"level": roundi(span.position.y / RISE), "z": roundi(span.position.z + SKIN), "torn": false}
	exit_level = roundi(house.position.y / RISE)
	if not plan.ruin.is_empty():
		if plan.ruin.heavy:
			for bite: Dictionary in plan.ruin.bites:
				if first.grow(3.0).has_point(bite.at): _find_ruin(bite, bridge.level + 1, roundi(first.end.y / RISE), Rect2(first.position.x, first.position.z, first.size.x, first.size.z))
		for bite: Dictionary in plan.ruin.bites:
			if not span.has_point(bite.at): continue
			bridge.torn = true # Its roof and walls are gone, the deck still holds.
			bite.floor = bridge.level * RISE + LIFT
	var least := maxi(roundi(maxf(first.position.z + 1, plan.volumes[2].position.z - 9)), bridge.z - 16 - SHAFT.y)
	if not torn.is_empty():
		first = plan.volumes[0]
		second = plan.volumes[1]
	var most := mini(1, bridge.z - SHAFT.y)
	stairs.append(_flight(Rect2i(_inner(first), least + 2 * rng.randi_range(0, (most - least) / 2), SHAFT.x, SHAFT.y), 0, bridge.level))
	var rest := _stair_in(house, rng.randi_range(0, 1))
	if not torn.is_empty(): rest = Rect2i(_inner(second), _behind_break(second), SHAFT.x, SHAFT.y)
	stairs.append(_flight(rest, bridge.level, exit_level))

static func _inner(tower: AABB) -> int:
	return INNER if tower.position.x > 0.0 else -INNER - SHAFT.x

## As near to the bridge as the break allows.
func _behind_break(tower: AABB) -> int:
	var bites: Array[Dictionary] = []
	bites.assign(plan.ruin.bites)
	var least := maxi(roundi(tower.position.z + SKIN), bridge.z - 16 - SHAFT.y)
	var at: int = bridge.z - SHAFT.y
	while at > least and MegashelterRuin.reach(bites, AABB(Vector3(_inner(tower), (bridge.level + 1) * RISE, at), Vector3(SHAFT.x, 200.0, SHAFT.y))) < 1.1 + MegashelterRuin.ROUGH: at -= 2
	return at

## Storeys whose floor a bite takes a good part of, below the roof.
func _find_ruin(bite: Dictionary, low: int, top: int, within: Rect2) -> void:
	var bites: Array[Dictionary] = [bite]
	var lost := {}
	for level in range(low, top):
		var gone := 0
		for row in ROWS:
			for column in COLUMNS:
				if not _open(level, 1, column, row): continue
				var at := _point(column, row) + Vector2.ONE
				if not within.has_point(at): continue
				if MegashelterRuin.distance(bites, Vector3(at.x, level * RISE + 1.0, at.y)) < 0.0: gone += 1
		lost[level] = gone
	# A hall has to reach the break, so stepped blocks want more of it on every floor.
	for least: int in ([12, 8, 4] if MegashelterPlan.FAMILIES[plan.family] == &"stepped" else [6]):
		if torn.is_empty(): torn.assign(lost.keys().filter(func(level: int) -> bool: return lost[level] >= least))
	while torn.size() > 3: torn.remove_at(0) # The highest ones, next to each other.
	if torn.is_empty(): return
	exit_level = torn[-1]
	broken = bite
	# Deeper down the break would leave ledges nobody gets back from, so the collapse
	# stopped on the lowest floor that has a door to the stairs.
	for other: Dictionary in plan.ruin.bites:
		if absf(other.at.x - bite.at.x) < other.size.x + bite.size.x and absf(other.at.z - bite.at.z) < other.size.z + bite.size.z: other.floor = torn[0] * RISE + LIFT

static func _point(column: int, row: int) -> Vector2:
	return Vector2(WEST + column * GRID, NORTH + row * GRID)

## Grid rows as bit masks: cells with cast material all around, from this storey up.
func mask(level: int, storeys: int) -> PackedInt64Array:
	var key := Vector2i(level, storeys)
	if _masks.has(key): return _masks[key]
	var low := level * RISE + 0.1
	var high := (level + storeys) * RISE - 0.1
	var solids: Array[Rect2] = []
	for volume: AABB in plan.volumes:
		if volume.position.y < low and volume.end.y > high: solids.append(Rect2(volume.position.x, volume.position.z, volume.size.x, volume.size.z))
	var prisms: Array[Dictionary] = []
	for module: Dictionary in plan.modules:
		if module.kind == "polygon" and module.transform.origin.y < low and module.transform.origin.y + module.size.y > high:
			prisms.append({"at": Vector2(module.transform.origin.x, module.transform.origin.z - module.size.z * 0.5), "apothem": module.size.x * 0.5, "sides": int(module.variant)})
	# Corner points one metre further out have to be inside some mass as well.
	var inside := func(p: Vector2) -> bool:
		for solid in solids:
			if solid.grow(0.01).has_point(p): return true
		for prism in prisms:
			if MegashelterBreaks._facet(prism, Vector3(p.x, 0, p.y)) < 0.01: return true
		return false
	var result := PackedInt64Array()
	for row in ROWS:
		var bits := 0
		for column in COLUMNS:
			var at := _point(column, row)
			var whole := true
			for corner: Vector2 in [Vector2(-SKIN, -SKIN), Vector2(GRID + SKIN, -SKIN), Vector2(-SKIN, GRID + SKIN), Vector2(GRID + SKIN, GRID + SKIN), Vector2(1, 1)]:
				if not inside.call(at + corner):
					whole = false
					break
			if whole: bits |= 1 << column
		result.append(bits)
	_masks[key] = result
	return result

func _open(level: int, storeys: int, column: int, row: int) -> bool:
	return (mask(level, storeys)[row] >> column) & 1 == 1

static func _cells(rect: Rect2i) -> Rect2i:
	return Rect2i((rect.position - Vector2i(WEST, NORTH)) / GRID, rect.size / GRID)

static func _metres(cells: Rect2i) -> Rect2i:
	return Rect2i(cells.position * GRID + Vector2i(WEST, NORTH), cells.size * GRID)

static func _take(rows: PackedInt64Array, rect: Rect2i) -> void:
	var cells := _cells(rect).intersection(Rect2i(0, 0, COLUMNS, ROWS))
	if not cells.has_area(): return
	for row in range(cells.position.y, cells.end.y): rows[row] &= ~(((1 << cells.size.x) - 1) << cells.position.x)

## Free rectangles between two sizes, in metres. `fits` keeps or rejects one.
static func _options(rows: PackedInt64Array, least: Vector2i, most: Vector2i, fits: Callable) -> Array[Rect2i]:
	var result: Array[Rect2i] = []
	var low := least / GRID
	var high := most / GRID
	for top in ROWS:
		var free := -1
		for deep in range(1, high.y + 1):
			if top + deep > ROWS: break
			free &= rows[top + deep - 1]
			if free == 0: break
			if deep < low.y: continue
			for wide in range(low.x, high.x + 1):
				var bits := (1 << wide) - 1
				for left in COLUMNS - wide + 1:
					if (free >> left) & bits != bits: continue
					var rect := _metres(Rect2i(left, top, wide, deep))
					if fits.call(rect): result.append(rect)
	return result

## One of the largest few, so the seed decides without leaving space unused.
func _pick(options: Array[Rect2i], share := 0.8) -> Rect2i:
	var best := 0
	for option in options: best = maxi(best, option.get_area())
	var large := options.filter(func(option: Rect2i) -> bool: return option.get_area() >= best * share)
	return large[rng.randi_range(0, large.size() - 1)] if not large.is_empty() else Rect2i()

# --- Storeys --------------------------------------------------------------------

func _ground() -> void:
	var shaft: Rect2i = stairs[0].rect
	var rows := mask(0, 2).duplicate()
	_take(rows, shaft)
	var front := _front(rows)
	var middle := shaft.get_center().x
	var door := roundi(plan.access_point.x)
	var tight: bool = MegashelterPlan.FAMILIES[plan.family] != &"flak" or plan.get("opening", false)
	var halls := _options(rows, Vector2i(16, 12), Vector2i(30, 20) if not bridge.is_empty() else Vector2i(22, 16) if MegashelterPlan.FAMILIES[plan.family] == &"topheavy" else Vector2i(26, 20), func(rect: Rect2i) -> bool:
		var gap := front - rect.end.y
		return rect.position.y == shaft.end.y and rect.position.x <= middle - 3 and rect.end.x >= middle + 3 and rect.position.x <= door - 7 and rect.end.x >= door + 3 and (gap == 0 or gap >= 4))
	var chosen := _pick(halls)
	if tight:
		for attempt in 120: # Smaller halls leave more around them.
			var left := mask(0, 1).duplicate()
			_take(left, shaft)
			_take(left, chosen)
			if chosen.end.y < front: _take(left, Rect2i(door - 7, chosen.end.y, 10, front - chosen.end.y))
			if not _beside({"rect": chosen}, left).is_empty(): break
			halls.erase(chosen)
			if halls.is_empty(): break
			chosen = _pick(halls, maxf(0.8 - attempt * 0.05, 0.2))
	var hall := _add(&"common_hall", 0, chosen, HALL_CLEAR)
	_door_to_stairs(hall, stairs[0])
	rows = mask(0, 1).duplicate()
	_take(rows, shaft)
	_take(rows, hall.rect)
	if hall.rect.end.y < front:
		var porch := _add(&"reception", 0, Rect2i(door - 7, hall.rect.end.y, 10, front - hall.rect.end.y), CLEAR)
		_take(rows, porch.rect)
		_connect(porch, hall, false)
	var uses: Array = [&"sleeping", &"medical", &"storage", &"canteen", &"services", &"sanitary"]
	var first: StringName = uses[rng.randi_range(0, uses.size() - 1)]
	if plan.get("opening", false): first = &"services"
	var early := tight and _attach_beside(hall, first, rows)
	if early: uses.erase(rooms[-1].purpose)
	_dispatch(hall, rows)
	_shuffle(uses)
	uses.reverse()
	_put_first(uses)
	for index in rng.randi_range(2, 3) - int(early): _attach(hall, uses.pop_front(), rows)
	_name_supplies()
	_place_steel_door(rows)

## The opening station always has machinery with fuel, and a store where a second room fits.
func _put_first(uses: Array) -> void:
	if not plan.get("opening", false): return
	for purpose: StringName in [&"storage", &"services"]:
		if purpose not in uses: continue
		uses.erase(purpose)
		uses.push_front(purpose)

func _name_supplies() -> void:
	if not plan.get("opening", false): return
	for room in rooms:
		if room.purpose == &"services" and not supplies.has("fuel"): supplies.fuel = room.id
		elif room.purpose == &"storage" and not supplies.has("kit"): supplies.kit = room.id
	if not supplies.has("fuel"): push_error("No machinery in opening station %d" % plan.seed)
	elif not supplies.has("kit"): supplies.kit = supplies.fuel

## The seed picks a room of the ground floor or the lowest landing, then a place on its
## walls. `rows` is the concrete nothing was cut from. Its own stream leaves the rooms as they are.
func _place_steel_door(rows: PackedInt64Array) -> void:
	var own := RandomNumberGenerator.new()
	own.seed = ("station-steel-door:v1:%d" % plan.seed).hash()
	var spots: Array[Dictionary] = [{}]
	for room in rooms:
		if room.purpose in [&"dispatch", &"reception"]: continue
		var walls := _round_spots(room, rows) if room.has("round") else _steel_spots(room, rows)
		if not walls.is_empty(): spots.append({"room": room, "walls": walls})
	var chosen := spots[own.randi_range(0, spots.size() - 1)]
	var rect: Rect2i = stairs[0].rect
	var wall := {"side": Side.WEST, "at": -3.5}
	if not chosen.is_empty():
		rect = chosen.room.rect
		wall = chosen.walls[own.randi_range(0, chosen.walls.size() - 1)]
		chosen.room.steel = wall
	var middle := Rect2(rect).get_center()
	var half := (rect.size.y if int(wall.side) % 2 == 0 else rect.size.x) * 0.5
	steel.basis = Basis(Vector3.UP, -PI * 0.5 * int(wall.side))
	steel.origin = Vector3(middle.x, LIFT, middle.y) + steel.basis * Vector3(wall.at, 0, STEEL_PROUD - half)

## Every metre of wall clear of the corners and the doorways, with solid concrete behind.
static func _steel_spots(room: Dictionary, rows: PackedInt64Array) -> Array[Dictionary]:
	const CORNER := 2.5
	const DOORWAY := 3.0
	var result: Array[Dictionary] = []
	var rect: Rect2i = room.rect
	for side in 4:
		var along := side % 2 == 0
		var from := rect.position.x if along else rect.position.y
		var span := rect.size.x if along else rect.size.y
		for step in range(ceili(CORNER), floori(span - CORNER) + 1):
			var line := from + step
			var at := _along(rect, side, line)
			if room.doors.any(func(door: Dictionary) -> bool: return door.side == side and absf(door.at - at) < DOORWAY): continue
			var behind := Rect2i(line - 1, 0, 2, STEEL_BEHIND) if along else Rect2i(0, line - 1, STEEL_BEHIND, 2)
			match side:
				Side.NORTH: behind.position.y = rect.position.y - STEEL_BEHIND
				Side.EAST: behind.position.x = rect.end.x
				Side.SOUTH: behind.position.y = rect.end.y
				Side.WEST: behind.position.x = rect.position.x - STEEL_BEHIND
			if _solid(rows, behind): result.append({"side": side, "at": at})
	return result

## The flat walls of a round room without a door, where the block or a drum nobody enters is behind.
func _round_spots(room: Dictionary, rows: PackedInt64Array) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var middle: Vector2i = room.rect.get_center()
	for side in 4:
		if room.doors.any(func(door: Dictionary) -> bool: return door.side == side): continue
		var out: Vector2i = [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT][side]
		var next := middle + out * roundi(room.round * 2.0)
		var drum := drums.any(func(other: Dictionary) -> bool: return other.at == next) and not rooms.any(func(other: Dictionary) -> bool: return other.level == 0 and other.rect.has_point(next))
		var edge := middle + out * roundi(room.round)
		var across := Vector2i(out.y, out.x).abs()
		var behind := Rect2i(edge - across, across * 2 + out * STEEL_BEHIND).abs()
		if drum or _solid(rows, behind): result.append({"side": side, "at": 0.0})
	return result

static func _solid(rows: PackedInt64Array, rect: Rect2i) -> bool:
	var low := Vector2i(floori((rect.position.x - WEST) / float(GRID)), floori((rect.position.y - NORTH) / float(GRID)))
	var high := Vector2i(ceili((rect.end.x - WEST) / float(GRID)), ceili((rect.end.y - NORTH) / float(GRID)))
	if low.x < 0 or low.y < 0 or high.x > COLUMNS or high.y > ROWS: return false
	var bits := ((1 << (high.x - low.x)) - 1) << low.x
	for row in range(low.y, high.y):
		if rows[row] & bits != bits: return false
	return true

## The last free line behind the front wall, where the way in comes through.
func _front(rows: PackedInt64Array) -> int:
	var at := _cells(Rect2i(roundi(plan.access_point.x) - 5, NORTH, 2, 2)).position.x
	for row in range(ROWS - 1, -1, -1):
		if (rows[row] >> at) & 1 == 1: return NORTH + (row + 1) * GRID
	return 0

## Off a side wall of the hall, with cast concrete behind its three other walls.
func _dispatch(hall: Dictionary, rows: PackedInt64Array) -> void:
	var options := _dispatch_places(hall, rows)
	if options.is_empty():
		push_error("No place for the dispatch room of station %d" % plan.seed)
		return
	# Nearer to the door, so its light leads the way.
	options.sort_custom(func(a: Rect2i, b: Rect2i) -> bool: return a.get_center().y > b.get_center().y if a.get_center().y != b.get_center().y else a.position < b.position)
	var rect := options[rng.randi_range(0, mini(3, options.size() - 1))]
	var room := _add(&"dispatch", 0, rect, CLEAR)
	_connect(room, hall, false)
	_take(rows, _even(_reserve(rect, hall.rect)))

static func _dispatch_places(hall: Dictionary, rows: PackedInt64Array) -> Array[Rect2i]:
	var size := Vector2i(8, 8)
	var options := _options(rows, size, size, func(rect: Rect2i) -> bool: return not _shared(rect, hall.rect, 8).is_empty())
	return options.filter(func(rect: Rect2i) -> bool: return _reserve(rect, hall.rect).grow(-1).intersects(hall.rect) == false)

## In a narrow building the dispatch room could take the only place a function room has.
func _attach_beside(hall: Dictionary, purpose: StringName, rows: PackedInt64Array) -> bool:
	var place := {}
	for attempt in 12: # Each one tries other places.
		place = _beside(hall, rows)
		if not place.is_empty(): break
	if place.is_empty(): return false
	var room := _add(purpose, 0, place.rect, CLEAR)
	_connect(room, hall, true)
	_take(rows, room.rect)
	return true

## {rect} of a function room that leaves the dispatch room a place, or nothing.
func _beside(hall: Dictionary, rows: PackedInt64Array) -> Dictionary:
	var options := _options(rows, Vector2i(8, 8), Vector2i(20, 16), func(rect: Rect2i) -> bool: return not _shared(rect, hall.rect, 6).is_empty())
	options.sort_custom(func(a: Rect2i, b: Rect2i) -> bool: return a.get_area() > b.get_area() if a.get_area() != b.get_area() else Vector4i(a.position.x, a.position.y, a.size.x, a.size.y) < Vector4i(b.position.x, b.position.y, b.size.x, b.size.y))
	var from := 0
	for attempt in 12:
		if from >= options.size(): break
		var at := rng.randi_range(from, mini(from + options.size() / 12, options.size() - 1))
		from += maxi(1, options.size() / 12)
		var left := rows.duplicate()
		_take(left, options[at])
		if not _dispatch_places(hall, left).is_empty(): return {"rect": options[at]}
	return {}

static func _reserve(rect: Rect2i, hall: Rect2i) -> Rect2i:
	var side: int = _shared(rect, hall, 4).side
	var away := Vector2i([Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP, Vector2i.RIGHT][side])
	return rect.merge(Rect2i(rect.position + away * 4, rect.size)).grow_individual(0 if away.x else 4, 0 if away.y else 4, 0 if away.x else 4, 0 if away.y else 4)

static func _even(rect: Rect2i) -> Rect2i:
	return _metres(_cells(rect))

func _choose_levels() -> Array[int]:
	var free: Array[int] = []
	for level in range(2, exit_level):
		if level not in torn and level not in [terrace.get("level", -1), hoist.get("level", -1)]: free.append(level)
	var wanted := mini(rng.randi_range(2, 4) - (1 if torn.size() > 1 or not terrace.is_empty() else 0), free.size())
	if not hoist.is_empty(): wanted = clampi(wanted - 1, 1 if not torn.is_empty() else 2, 3)
	var chosen: Array[int] = []
	for stop: Dictionary in [terrace, hoist]:
		if not stop.is_empty(): chosen.append(stop.level)
	# Spread over the climb, one from every stretch of it.
	for index in wanted:
		var from := index * free.size() / wanted
		chosen.append(free[rng.randi_range(from, maxi(from, (index + 1) * free.size() / wanted - 1))])
	chosen.append_array(torn)
	return chosen

## The storeys on the way through twin towers, and the bridge between them.
func _cross() -> void:
	var over := Rect2i(-INNER, bridge.z, INNER * 2, 6)
	var lower := range(2, bridge.level)
	if rng.randf() < 0.5: _storey(lower[rng.randi_range(0, lower.size() - 1)], stairs[0])
	var ends: Array[Dictionary] = []
	for flight in stairs: ends.append(_storey(bridge.level, flight, over))
	var span := _add(&"bridge", bridge.level, over, CLEAR)
	span.torn = bridge.torn
	for hall in ends:
		if hall.is_empty(): push_error("The bridge of station %d leads nowhere" % plan.seed)
		else: _connect(hall, span, true)
	var free: Array[int] = []
	for level in range(bridge.level + 1, exit_level):
		if level not in torn: free.append(level)
	var wanted := mini(rng.randi_range(1, 2) if torn.is_empty() else rng.randi_range(0, 1) if torn.size() < 3 else 0, free.size())
	for index in wanted:
		var from := index * free.size() / wanted
		_storey(free[rng.randi_range(from, maxi(from, (index + 1) * free.size() / wanted - 1))], stairs[1])
	for level in torn: _storey(level, stairs[1])

## Lays out one storey off these stairs and returns its hall. `over` is a bridge it has to meet.
func _storey(level: int, flight: Dictionary, over := Rect2i()) -> Dictionary:
	var shaft: Rect2i = flight.rect
	var rows := mask(level, 1).duplicate()
	for other in stairs:
		if level >= other.low and level <= other.high: _take(rows, other.rect)
	if not bridge.is_empty() and level >= LINKED: _take(rows, Rect2i(-INNER, NORTH, INNER * 2, ROWS * GRID))
	var open := level in torn
	if not open and not plan.ruin.is_empty(): _leave_broken(rows, level, over.has_area() or level == hoist.get("level", -1))
	var loading: bool = level == hoist.get("level", -1)
	if loading: _take(rows, Rect2i(-7, hoist.z, 14, 14)) # The bay stands there.
	var theme: Array = THEMES.stores if loading else THEMES.values()[_theme()]
	var middle := shaft.get_center().x
	var target := Vector2.ZERO
	if open: target = Vector2(broken.at.x, broken.at.z)
	var deep := open and MegashelterPlan.FAMILIES[plan.family] in [&"stepped", &"topheavy"] # From the stairs to the front wall.
	var halls := _options(rows, Vector2i(10, 8), Vector2i(28, 28) if deep else Vector2i(26, 24) if loading else Vector2i(26, 22) if open or over.has_area() else Vector2i(24, 20), func(rect: Rect2i) -> bool:
		if over.has_area() and (_shared(rect, over, over.size.y).is_empty()): return false
		if level == terrace.get("level", -1) and (rect.end.y != terrace.z or _terrace_doors(rect).is_empty()): return false
		if loading and (rect.end.y != hoist.z or rect.position.x > hoist.x - 3 or rect.end.x < hoist.x + 3): return false
		return rect.position.y == shaft.end.y and rect.position.x <= middle - 3 and rect.end.x >= middle + 3)
	if halls.is_empty(): return {}
	var rect: Rect2i
	if open:
		# The corner nearest to the break, then the larger room. One that runs to the front wall is large enough.
		var worth := -0.002 if deep else 0.002
		halls.sort_custom(func(a: Rect2i, b: Rect2i) -> bool: return _reach(a, target, worth) < _reach(b, target, worth))
		rect = halls[0]
	else: rect = _pick(halls)
	var hall := _add(theme[0], level, rect, CLEAR)
	hall.torn = open
	if level == terrace.get("level", -1):
		var doors := _terrace_doors(rect)
		terrace.at = Vector3(doors[rng.randi_range(0, doors.size() - 1)], level * RISE, terrace.z)
	_door_to_stairs(hall, flight)
	_take(rows, rect)
	if open: return hall
	for index in rng.randi_range(1, 2): _attach(hall, theme[index + 1], rows)
	return hall

## Where a hall of the tower can open onto the roof of the front block: clear of its plant
## and of higher wings beside it.
func _terrace_doors(rect: Rect2i) -> Array[int]:
	var result: Array[int] = []
	for x in range(ceili(maxf(terrace.from, rect.position.x + 2.5)), floori(minf(terrace.to, rect.end.x - 2.5)) + 1):
		var way := AABB(Vector3(x - 1.4, terrace.level * RISE + 0.5, terrace.z + SKIN + 0.1), Vector3(2.8, 2.0, FACADE + 3.0))
		if plan.volumes.any(func(volume: AABB) -> bool: return volume != plan.volumes[1] and volume.grow(FACADE).intersects(way) and volume.end.y > way.position.y): continue
		if plan.modules.any(func(module: Dictionary) -> bool: return module.kind == "roof_plant" and MegashelterPlan.module_bounds(module).intersects(way)): continue
		result.append(x)
	return result

## Whole rooms keep off what the bites took, and off the brittle edge around it.
## `below` allows them under a floor where the collapse stopped.
func _leave_broken(rows: PackedInt64Array, level: int, below := false) -> void:
	var bites: Array[Dictionary] = []
	bites.assign(plan.ruin.bites.filter(func(bite: Dictionary) -> bool: return not below or bite.get("floor", MegashelterRuin.WHOLE) < (level + 1) * RISE))
	for row in ROWS:
		for column in COLUMNS:
			if (rows[row] >> column) & 1 == 0: continue
			var at := _point(column, row) + Vector2.ONE
			if MegashelterRuin.distance(bites, Vector3(at.x, level * RISE + CLEAR * 0.5, at.y)) < 0.3: rows[row] &= ~(1 << column)

## What the bites took around the torn storeys, as boxes for the colliders.
func voids() -> Array[AABB]:
	var result: Array[AABB] = []
	if plan.ruin.is_empty(): return result
	var bites: Array[Dictionary] = []
	bites.assign(plan.ruin.bites)
	for bite in bites:
		if torn.is_empty() and not bite.has("floor"): continue
		var one: Array[Dictionary] = [bite]
		var wide := ceili(bite.size.x * 1.2)
		for level in range(maxi(1, floori((bite.at.y - bite.size.y) / RISE)), ceili((bite.at.y + bite.size.y) / RISE) + 1):
			for z: int in range(floori(bite.at.z) - ceili(bite.size.z * 1.2), floori(bite.at.z) + ceili(bite.size.z * 1.2), 2):
				var from := [INF, INF] # Of the storey, and of the floor under it.
				for x: int in range(floori(bite.at.x) - wide, floori(bite.at.x) + wide + 2, 2):
					var gone := MegashelterRuin.distance(one, Vector3(x + 1.0, (level + 0.5) * RISE, z + 1.0)) < 0.0
					var open: Array[bool] = [gone, gone and MegashelterRuin.distance(one, Vector3(x + 1.0, (level - 0.5) * RISE, z + 1.0)) < 0.0]
					for part in 2:
						if open[part] and from[part] == INF: from[part] = x
						elif not open[part] and from[part] != INF:
							var low := level * RISE + (LIFT if part == 0 else -0.19)
							result.append(AABB(Vector3(from[part], low, z), Vector3(x - from[part], (RISE - LIFT - 0.19) if part == 0 else (LIFT + 0.19), 2.0)))
							from[part] = INF
	return result

static func _reach(rect: Rect2i, target: Vector2, worth: float) -> float:
	var corner := target.clamp(Vector2(rect.position), Vector2(rect.end))
	return corner.distance_to(target) - rect.get_area() * worth

func _theme() -> int:
	if not has_meta(&"themes"):
		var order: Array = range(THEMES.size())
		if not hoist.is_empty(): order.erase(THEMES.keys().find(&"stores")) # Behind the loading bay.
		_shuffle(order)
		set_meta(&"themes", order)
	var themes: Array = get_meta(&"themes")
	return themes[_themed % themes.size()]

func _attach(hall: Dictionary, purpose: StringName, rows: PackedInt64Array) -> void:
	var options := _options(rows, Vector2i(8, 8), Vector2i(20, 16), func(rect: Rect2i) -> bool: return not _shared(rect, hall.rect, 6).is_empty())
	options.append_array(_options(rows, Vector2i(8, 8), Vector2i(16, 20), func(rect: Rect2i) -> bool: return rect.size.y > 16 and not _shared(rect, hall.rect, 6).is_empty()))
	if options.is_empty(): return
	var room := _add(purpose, hall.level, _pick(options, 0.7), CLEAR)
	_connect(room, hall, true)
	_take(rows, room.rect)

func _add(purpose: StringName, level: int, rect: Rect2i, clear: float) -> Dictionary:
	var room := {"id": "L%d_%s_%d" % [level, purpose, rooms.size()], "purpose": purpose, "level": level, "rect": rect, "clear": clear, "doors": [] as Array[Dictionary], "torn": false}
	rooms.append(room)
	return room

func _door_to_stairs(room: Dictionary, flight: Dictionary) -> void:
	flight.doors.append(room.level)
	if room.level > 0: _themed += 1
	room.doors.append({"side": Side.NORTH, "at": flight.rect.get_center().x - Rect2(room.rect).get_center().x, "leaf": false, "stairs": true})

## The wall two rectangles share: {side: of the first, from, to}, or nothing.
static func _shared(a: Rect2i, b: Rect2i, least: int) -> Dictionary:
	var x := Vector2i(maxi(a.position.x, b.position.x), mini(a.end.x, b.end.x))
	var z := Vector2i(maxi(a.position.y, b.position.y), mini(a.end.y, b.end.y))
	if x.y - x.x >= least:
		if a.position.y == b.end.y: return {"side": Side.NORTH, "from": x.x, "to": x.y}
		if a.end.y == b.position.y: return {"side": Side.SOUTH, "from": x.x, "to": x.y}
	if z.y - z.x >= least:
		if a.end.x == b.position.x: return {"side": Side.EAST, "from": z.x, "to": z.y}
		if a.position.x == b.end.x: return {"side": Side.WEST, "from": z.x, "to": z.y}
	return {}

func _connect(room: Dictionary, hall: Dictionary, leaf: bool) -> void:
	var wall := _shared(room.rect, hall.rect, 4)
	var at: float = (wall.from + wall.to) * 0.5
	if room.purpose != &"dispatch":
		var play := maxf((wall.to - wall.from) * 0.5 - 3.0, 0.0)
		at += roundf(rng.randf_range(-play, play))
	room.doors.append({"side": wall.side, "at": _along(room.rect, wall.side, at), "leaf": leaf})
	var other := posmod(wall.side + 2, 4)
	hall.doors.append({"side": other, "at": _along(hall.rect, other, at), "leaf": false})

## A point on a wall, measured from its middle toward the right as seen from inside the room.
static func _along(rect: Rect2i, side: int, at: float) -> float:
	var middle := Rect2(rect).get_center()
	match side:
		Side.NORTH: return at - middle.x
		Side.EAST: return at - middle.y
		Side.SOUTH: return middle.x - at
	return middle.y - at

func _shuffle(values: Array) -> void:
	for index in range(values.size() - 1, 0, -1):
		var other := rng.randi_range(0, index)
		var value: Variant = values[index]
		values[index] = values[other]
		values[other] = value

# --- Silos ------------------------------------------------------------------------

func _read_drums() -> void:
	for body: Vector3 in plan.rounds: drums.append({"at": Vector2i(roundi(body.x), roundi(body.y)), "inner": roundi(inside(body.z)), "lost": false})
	for turned: Dictionary in plan.turned_boxes:
		if turned.has("drum"): drums[turned.drum - 1].height = turned.size.y

func _block_top() -> int:
	return roundi(plan.volumes[0].end.y / RISE)

static func _square(drum: Dictionary) -> Rect2i:
	return Rect2i(drum.at - Vector2i.ONE * int(drum.inner), Vector2i.ONE * int(drum.inner) * 2)

## The storeys on which a burst drum stands open.
func _find_burst() -> void:
	if not plan.ruin.has("burst"): return
	var drum := drums[plan.ruin.burst]
	var bites: Array[Dictionary] = [plan.ruin.bites[0]]
	for level in range(2, _block_top()):
		var gone := 0
		for x in range(-drum.inner, drum.inner):
			for z in range(-drum.inner, drum.inner):
				var at := Vector2(x + 0.5, z + 0.5)
				if at.length() < drum.inner and MegashelterRuin.distance(bites, Vector3(drum.at.x + at.x, level * RISE + 1.0, drum.at.y + at.y)) < 0.0: gone += 1
		if gone >= 16: torn.append(level)
	while torn.size() > 3: torn.remove_at(0)
	if torn.is_empty(): return
	drum.lost = true
	exit_level = torn[-1]
	broken = plan.ruin.bites[0]
	broken.floor = torn[0] * RISE + LIFT

## Drums whose round room shares a wall with this rectangle or round room on this storey.
func _beside_drums(room: Rect2i, level: int, used: Array[int]) -> Array[int]:
	var result: Array[int] = []
	for index in drums.size():
		if index in used or not _whole(index, level): continue
		var square := _square(drums[index])
		var wall := _shared(square, room, 6)
		if wall.is_empty(): continue
		var middle: int = square.get_center().x if int(wall.side) % 2 == 0 else square.get_center().y
		if middle - 2 >= wall.from and middle + 2 <= wall.to: result.append(index)
	return result

## Whether a round room fits into the drum here, or the break opens one.
func _whole(index: int, level: int) -> bool:
	var drum := drums[index]
	if (level + 1) * RISE > float(drum.height) + 0.1: return false
	if not bin.is_empty() and bin.drum == index: return level == 0 or level in bin.levels
	if drum.lost: return level < torn[0] or level in torn
	if plan.ruin.is_empty(): return true
	var square := _square(drum)
	var bites: Array[Dictionary] = []
	bites.assign(plan.ruin.bites)
	return MegashelterRuin.reach(bites, AABB(Vector3(square.position.x, level * RISE, square.position.y), Vector3(square.size.x, RISE, square.size.y))) > 1.0 + MegashelterRuin.ROUGH or MegashelterRuin.distance(bites, Vector3(drum.at.x, (level + 1) * RISE, drum.at.y)) > 1.0

func _round_room(index: int, purpose: StringName, level: int, from: Dictionary) -> Dictionary:
	var drum := drums[index]
	var room := _add(purpose, level, _square(drum), CLEAR)
	room.round = float(drum.inner)
	room.torn = drum.lost and level in torn
	_open_round(room, from, 0.0)
	return room

## A door on the axis of a round room. `up` leads onto the gallery round a deep one.
func _open_round(room: Dictionary, from: Dictionary, up: float) -> void:
	var wall := _shared(room.rect, from.rect, 6)
	var deep: bool = from.has("round")
	var square: Rect2i = room.rect
	var at: float = square.get_center().x if int(wall.side) % 2 == 0 else square.get_center().y
	room.doors.append({"side": wall.side, "at": 0.0, "leaf": true, "up": up})
	var other := posmod(wall.side + 2, 4)
	from.doors.append({"side": other, "at": 0.0 if deep else _along(from.rect, other, at), "leaf": false, "up": room.level * RISE if from.purpose == &"bin" else 0.0})

## Lets the seed lead on from one round room into the next.
func _chain(from: Dictionary, level: int, used: Array[int], purposes: Array, count: int) -> void:
	for turn in count:
		var next := _beside_drums(from.rect, level, used)
		if next.is_empty(): return
		var index := next[rng.randi_range(0, next.size() - 1)]
		used.append(index)
		from = _enter(index, level, from, purposes)

## The round room of this drum, or the gallery of the deep one.
func _enter(index: int, level: int, from: Dictionary, purposes: Array) -> Dictionary:
	if bin.is_empty() or bin.drum != index: return _round_room(index, purposes.pop_front(), level, from)
	for room in rooms:
		if room.purpose != &"bin": continue
		_open_round(room, from, level * RISE)
		return room
	var made := _add(&"bin", 0, _square(drums[index]), bin.levels.max() * RISE + CLEAR)
	made.round = float(drums[index].inner)
	_open_round(made, from, 0.0)
	return made

func _silo_ground() -> void:
	var top := _block_top()
	# The drum the hall leads to can stand empty, with galleries high up inside. In a battery
	# they are the way to all the others, so every storey gets one.
	var battery := drums.all(func(drum: Dictionary) -> bool: return signi(drum.at.x - roundi(plan.volumes[0].get_center().x)) == signi(drums[0].at.x - roundi(plan.volumes[0].get_center().x)))
	var free: Array[int] = []
	for level in range(2, torn[0] if not torn.is_empty() else top):
		if _whole(0, level): free.append(level)
	var wanted := mini(rng.randi_range(2, 3) if torn.size() < 2 else 1, free.size())
	for index in wanted:
		var from := index * free.size() / wanted
		_entered.append(free[rng.randi_range(from, maxi(from, (index + 1) * free.size() / wanted - 1))])
	if not drums[0].lost and wanted > 0 and rng.randf() < BINS: bin = {"drum": 0, "levels": _entered.duplicate() if battery else [_entered[-1]]}
	var shaft: Rect2i = stairs[0].rect
	var rows := mask(0, 2).duplicate()
	_take(rows, shaft)
	var front := _front(rows)
	var middle := shaft.get_center().x
	var door := roundi(plan.access_point.x)
	var none: Array[int] = []
	var halls := _options(rows, Vector2i(16, 12), Vector2i(20, 16), func(rect: Rect2i) -> bool:
		var gap := front - rect.end.y
		if rect.position.y != shaft.end.y or rect.position.x > middle - 3 or rect.end.x < middle + 3 or rect.position.x > door - 7 or rect.end.x < door + 3 or gap != 0 and gap < 4: return false
		var beside := _beside_drums(rect, 0, none)
		return not beside.is_empty() and (bin.is_empty() or bin.drum in beside))
	var hall := {}
	while hall.is_empty() and not halls.is_empty():
		var chosen := _pick(halls, 0.7)
		var left := mask(0, 1).duplicate()
		_take(left, shaft)
		_take(left, chosen)
		if chosen.end.y < front: _take(left, Rect2i(door - 7, chosen.end.y, 10, front - chosen.end.y))
		if _dispatch_places({"rect": chosen}, left).is_empty(): halls.erase(chosen)
		else: hall = _add(&"common_hall", 0, chosen, HALL_CLEAR)
	if hall.is_empty():
		push_error("No place for the hall of station %d" % plan.seed)
		return
	_door_to_stairs(hall, stairs[0])
	rows = mask(0, 1).duplicate()
	_take(rows, shaft)
	_take(rows, hall.rect)
	if hall.rect.end.y < front:
		var porch := _add(&"reception", 0, Rect2i(door - 7, hall.rect.end.y, 10, front - hall.rect.end.y), CLEAR)
		_take(rows, porch.rect)
		_connect(porch, hall, false)
	_dispatch(hall, rows)
	var uses: Array = [&"sleeping", &"medical", &"storage", &"canteen", &"services"]
	_shuffle(uses)
	_put_first(uses)
	var used: Array[int] = []
	_chain(hall, 0, used, uses, rng.randi_range(2, 3))
	_name_supplies()
	_place_steel_door(rows)

func _silo_storeys() -> void:
	for level in _entered + torn: _silo_storey(level)
	# The conveyor gallery over the drums, where the building has one.
	for level in range(_block_top(), exit_level):
		if not torn.is_empty(): break
		var rows := mask(level, 1).duplicate()
		_take(rows, stairs[0].rect)
		var halls := _options(rows, Vector2i(20, 8), Vector2i(70, 8), func(rect: Rect2i) -> bool: return rect.position.y == stairs[0].rect.end.y and rect.intersects(stairs[0].rect.grow(1)))
		if halls.is_empty(): continue
		_door_to_stairs(_add(&"storage", level, _pick(halls, 0.95), CLEAR), stairs[0])
		break

func _silo_storey(level: int) -> void:
	var shaft: Rect2i = stairs[0].rect
	var rows := mask(level, 1).duplicate()
	_take(rows, shaft)
	var middle := shaft.get_center().x
	var need := -1
	if level in torn: need = plan.ruin.burst
	elif not bin.is_empty() and level in bin.levels: need = bin.drum
	var none: Array[int] = []
	var halls := _options(rows, Vector2i(12, 8), Vector2i(30, 16), func(rect: Rect2i) -> bool:
		if rect.position.y != shaft.end.y or rect.position.x > middle - 3 or rect.end.x < middle + 3: return false
		var beside := _beside_drums(rect, level, none)
		return not beside.is_empty() and (need < 0 or need in beside))
	if halls.is_empty():
		push_error("Storey %d of station %d leads to no silo" % [level, plan.seed])
		return
	var theme: Array = THEMES.values()[_theme()].duplicate()
	var others: Array = [&"sleeping", &"medical", &"storage", &"canteen", &"services"].filter(func(purpose: StringName) -> bool: return purpose not in theme)
	_shuffle(others)
	for index in range(1, theme.size()): # Rooms in a drum have no washroom.
		if theme[index] == &"sanitary": theme[index] = others.pop_front()
	var hall := _add(theme.pop_front(), level, _pick(halls, 0.55), CLEAR)
	_door_to_stairs(hall, stairs[0])
	_take(rows, hall.rect)
	theme.append(others.pop_front())
	var used: Array[int] = []
	var beside := _beside_drums(hall.rect, level, used)
	if need >= 0: # First the one this storey is there for.
		beside.erase(need)
		beside.push_front(need)
	for index in beside.slice(0, 2):
		used.append(index)
		var room := _enter(index, level, hall, theme)
		if not room.torn and used.size() < 3 and theme.size() > 0 and (room.purpose == &"bin" or rng.randf() < 0.6): _chain(room, level, used, theme, 1)
	if used.size() == 1 and level not in torn: _attach(hall, theme.pop_front(), rows)

## The body of a drum without its rooms, for the colliders: solid storeys, and a ring where a room is.
func _hollow_drum(index: int, holes: Array[AABB]) -> void:
	const SIDES := 16
	var drum := drums[index]
	var middle := Vector2(drum.at)
	var radius: float = (drum.inner + MegashelterFamilies.SILO_WALL) * 0.985
	var edges: Array[float] = [0.0, drum.height]
	var hollow: Array[AABB] = []
	for room in rooms:
		if not room.has("round") or room.rect != _square(drum): continue
		var box := box_of(room)
		hollow.append(box)
		edges.append_array([maxf(box.position.y, 0.0), box.end.y])
	edges.sort()
	var outline := PackedVector2Array()
	for side in SIDES: outline.append(middle + Vector2.from_angle(TAU * (side + 0.5) / SIDES) * radius / cos(PI / SIDES))
	for step in edges.size() - 1:
		var low := edges[step]
		var high := edges[step + 1]
		if high - low < 0.01: continue
		var shapes: Array[PackedVector2Array] = [outline]
		if hollow.any(func(box: AABB) -> bool: return box.position.y < high - 0.01 and box.end.y > low + 0.01):
			shapes = []
			for side in SIDES:
				var ring := PackedVector2Array()
				for corner: Vector2 in [Vector2(-0.5, drum.inner), Vector2(0.5, drum.inner), Vector2(0.5, radius), Vector2(-0.5, radius)]:
					ring.append(middle + Vector2.from_angle(TAU * (side + corner.x) / SIDES) * corner.y / cos(PI / SIDES))
				shapes.append(ring)
		for shape in shapes:
			for points in StationShellCut.carve_outline(shape, low, high, holes): solids.append({"points": points, "low": points[0].y})

# --- Ways through the shell -------------------------------------------------------

func _ways_out() -> void:
	var front := float(plan.depth) * 0.5
	var x: float = plan.access_point.x + ENTRY_X
	var inner := -100
	for room in rooms:
		if room.level == 0 and room.rect.has_point(Vector2i(floori(x), room.rect.end.y - 1)): inner = maxi(inner, room.rect.end.y)
	for room in rooms:
		if room.level == 0 and room.rect.end.y == inner and room.rect.has_point(Vector2i(floori(x), inner - 1)):
			room.doors.append({"side": Side.SOUTH, "at": _along(room.rect, Side.SOUTH, x), "leaf": false, "size": ENTRY})
			break
	passages.append({"at": Vector3(x, 0, inner), "size": Vector3(ENTRY.x, ENTRY.y, front + PORTAL - inner), "hinge": front + PORTAL - inner, "reach": front + PORTAL + 0.6 - inner})
	if not bridge.is_empty() and not bridge.torn:
		# A bay in the facade of the bridge looks out over the front yard.
		var at := Vector3(rng.randi_range(-1, 1) * 4.0, bridge.level * RISE, bridge.z + 6)
		for room in rooms:
			if room.purpose == &"bridge": room.doors.append({"side": Side.SOUTH, "at": _along(room.rect, Side.SOUTH, at.x), "leaf": false, "size": Vector2(1.6, 2.6)})
		passages.append({"at": at, "size": Vector3(1.6, 2.6, SKIN), "hinge": SKIN - 0.06, "reach": SKIN})
		balconies.append(at + Vector3(0, 0, SKIN))
	if not hoist.is_empty():
		var at := Vector3(hoist.x, hoist.level * RISE, hoist.z)
		for room in rooms:
			if room.level == hoist.level and room.rect.has_point(Vector2i(hoist.x, hoist.z - 1)):
				room.doors.append({"side": Side.SOUTH, "at": _along(room.rect, Side.SOUTH, at.x), "leaf": false})
		passages.append({"at": at, "size": Vector3(DOOR.x, DOOR.y, SKIN), "hinge": SKIN - 0.06, "reach": SKIN})
	if terrace.has("at"):
		for room in rooms:
			if room.level == terrace.level and room.rect.has_point(Vector2i(floori(terrace.at.x), terrace.z - 1)):
				room.doors.append({"side": Side.SOUTH, "at": _along(room.rect, Side.SOUTH, terrace.at.x), "leaf": false, "size": Vector2(1.6, 2.6)})
		passages.append({"at": terrace.at, "size": Vector3(1.6, 2.6, SKIN + 2.6), "hinge": SKIN + 2.4, "reach": SKIN + FACADE, "rise": ROOF - LIFT})
	if torn.is_empty():
		var shaft: Rect2i = stairs[-1].rect
		stairs[-1].doors.append(exit_level)
		passages.append({"at": Vector3(shaft.get_center().x, exit_level * RISE, shaft.end.y), "size": Vector3(1.6, 2.6, SKIN + 2.6), "hinge": SKIN + 2.4, "reach": SKIN + FACADE, "rise": ROOF - LIFT})

## Everything hollow inside the shell, torn rooms first. The same boxes cut its meshes and its colliders.
func cuts() -> Array[AABB]:
	var result: Array[AABB] = []
	for open: bool in [true, false]:
		for room in rooms:
			if room.torn == open: result.append(box_of(room))
	for flight in stairs: result.append(shaft_box(flight))
	for at in balconies: result.append(AABB(at - Vector3(BALCONY.x * 0.5, 0.19, 0.001), Vector3(BALCONY.x, BALCONY.y + 0.19, BALCONY.z + 1.0)))
	if not hoist.is_empty():
		var at := bay()
		result.append(AABB(at - Vector3(HOIST.x * 0.5, 0.19, 0.001), HOIST + Vector3(0, 0.19, 1.0)))
		result.append(AABB(at + Vector3(HATCH.position.x, -2.0, HATCH.position.y), Vector3(HATCH.size.x, 2.0, HATCH.size.y)))
	for passage in passages:
		var box := AABB(passage.at - Vector3(passage.size.x * 0.5, 0.1, 0), Vector3(passage.size.x, passage.size.y + 0.2, passage.reach))
		if passage.has("rise"): # The roof goes on right behind the door.
			result.append(AABB(box.position + Vector3(0, 0.1 + ROOF, passage.size.z), Vector3(box.size.x, passage.size.y, passage.reach - passage.size.z)))
			box.size.z = passage.size.z
		result.append(box)
	return result

## The middle of the loading bay's floor at the wall it opens from.
func bay() -> Vector3:
	return Vector3(hoist.x, hoist.level * RISE, hoist.z + SKIN)

## The roofs the stairs lead to or the break opens to, with their parapets, as boxes for the colliders.
func roof() -> Array[AABB]:
	var result: Array[AABB] = []
	for volume: AABB in plan.volumes:
		# Next to a break every roof from its lowest floor up can be walked on.
		if volume.end.y < torn[0] * RISE - 0.1 if not torn.is_empty() else absf(volume.end.y - exit_level * RISE) > 0.1 and absf(volume.end.y - terrace.get("level", exit_level) * RISE) > 0.1: continue
		var at := Vector3(volume.position.x, volume.end.y, volume.position.z)
		result.append(AABB(at, Vector3(volume.size.x, ROOF, volume.size.z)))
		for far in 2:
			result.append(AABB(at + Vector3(far * (volume.size.x - 0.36), ROOF, 0), Vector3(0.36, PARAPET - ROOF, volume.size.z)))
			result.append(AABB(at + Vector3(0, ROOF, far * (volume.size.z - 0.36)), Vector3(volume.size.x, PARAPET - ROOF, 0.36)))
	return result

## Which cuts are round, in their order.
func round_cuts() -> PackedInt32Array:
	var result := PackedInt32Array()
	for open: bool in [true, false]:
		for room in rooms:
			if room.torn == open: result.append(int(room.has("round")))
	return result

static func inside(radius: float) -> float:
	return radius - MegashelterFamilies.SILO_WALL

## A room as boxes for the colliders. Those of a round one end inside the wall of its drum.
static func hollows_of(room: Dictionary) -> Array[AABB]:
	var box := box_of(room)
	if not room.has("round"): return [box]
	var result: Array[AABB] = []
	var r := int(room.round)
	var middle := box.get_center()
	for z in range(-r, r):
		var near := float(z if z >= 0 else -z - 1)
		var half := sqrt(r * r - near * near)
		result.append(AABB(Vector3(middle.x - half, box.position.y, middle.z + z), Vector3(half * 2.0, box.size.y, 1.0)))
	return result

static func box_of(room: Dictionary) -> AABB:
	return AABB(Vector3(room.rect.position.x, room.level * RISE - 0.19, room.rect.position.y), Vector3(room.rect.size.x, float(room.clear) + 0.49, room.rect.size.y))

static func shaft_box(flight: Dictionary) -> AABB:
	var rect: Rect2i = flight.rect
	return AABB(Vector3(rect.position.x, flight.low * RISE - 0.19, rect.position.y), Vector3(rect.size.x, (flight.high - flight.low) * RISE + CLEAR + 0.49, rect.size.y))
