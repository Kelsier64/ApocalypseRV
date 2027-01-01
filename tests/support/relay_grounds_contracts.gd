extends RefCounted
## Plants may reclaim a relay's clearing, but never the way in, the turning
## court or the drive. Runs from test_open_sites.gd.
const Sites := preload("res://tests/support/open_sites.gd")

static func run(check: Callable) -> void:
	_walks(check)
	_earth(check)
	_banks(check)
	_remains(check)
	_haze(check)
	_lines(check)
	_mixes(check)
	var field := WorldField.new(42)
	var dispatch := RelayDirectory.dispatch(field, WorldField.DISPATCH)
	var states := {}
	var sandy := 0
	for index in 5:
		var site := Sites.by_definition(field, "modular_megashelter", index, 30)
		var plan: SitePlan = site.plan
		var abandoned := field.relay_abandoned(site.id)
		var station := {"id": site.id, "point": Vector2(site.building.origin.x, site.building.origin.z)}
		check.call((dispatch.demand(station).state == RelayDemand.State.ABANDONED) == abandoned, "World generation and dispatch agree on a station's state")
		var sand := _sand(field, plan)
		if states.has([abandoned, sand]): continue
		states[[abandoned, sand]] = true
		sandy += int(sand)
		_station(field, plan, abandoned, sand, check)
	check.call(sandy > 0 and states.has([false, false]) and states.has([true, false]), "The sample holds online, abandoned and sand stations")

static func _walks(check: Callable) -> void:
	var soft := false
	var trees := 0
	var plants := 0
	var crossed := false
	for value in 32:
		var field := WorldField.new(value)
		var region := field.regions.plan(field.regions.relay_key(Vector2i.ZERO))
		var site := field.locations.relay(region)
		var grounds := field.grounds(site)
		var door := grounds.world(grounds.door)
		var court := grounds.world(grounds.court)
		if site.walk == 0.0:
			check.call(grounds.paving(grounds.local(site.connection)) < 0.0, "Direct station keeps the slab drive")
			continue
		check.call(absf(door.distance_to(site.connection) - site.walk) < 0.01 and court.distance_to(site.door_court) < 0.01, "Distance starts at the generated door")
		for center: Vector2 in [court, site.parking]:
			for i in 16:
				var point := center + Vector2.from_angle(TAU * i / 16.0) * RelayGrounds.COURT * 0.85
				var ground := field.surface(point.x, point.y)
				# A ruined door can have a sand bank across its right half.
				var offset := grounds.local(point) - grounds.door
				var bank := center == court and field.relay_abandoned(site.id) and offset.x > RelayGrounds.PATH_RIGHT and offset.y < RelayGrounds.PORTAL.y
				var tolerance := grounds.drift(grounds.local(point), true) + 0.01 if bank else 0.3
				check.call(ground.reserved and not ground.get("overgrown", false) and absf(ground.height - region.grade) < tolerance,
					"Both turning areas stay level and open")
		# Follow the centre of the gap, then the open half of the portal.
		var previous := region.grade
		for target: Vector2 in [court, door - site.right * 2.0]:
			var start := site.connection if target == court else court
			var steps := ceili(start.distance_to(target))
			for i in steps:
				var point := start.lerp(target, float(i) / steps)
				var ground := field.surface(point.x, point.y)
				# One step is a metre at most. Drifts lie at the door, not on the walk.
				var step := RelayEarth.LANE_SLOPE * 1.6 if target == court else 0.4
				check.call(not is_finite(ground.water_height) and absf(ground.height - previous) < step, "Dry slope to the door that a person walks and the RV climbs")
				previous = ground.height
				if target != court or grounds.soil_weight(point) < 0.99: continue
				check.call(ground.get("overgrown", false) and ground.gravel < 0.01 and OpenRoad.contact(ground.road, ground.height) == OpenRoad.Contact.NONE, "Natural earth in the gap")
				soft = soft or field.track_data(point, ground).g > 0.0
		if site.walk < SitePlanner.MAX_WALK * 0.65: continue
		var fresh := field.scanner_field()
		var box := AABB(site.building.origin, Vector3.ZERO).expand(Vector3(site.parking.x, region.grade, site.parking.y))
		var keys := field.tiles.covering(box.grow(RelayGrounds.COURT), field.profile)
		crossed = crossed or keys.size() > 1
		for key in keys:
			var tile := ChunkGenerator.plan(field, key)
			var again := ChunkGenerator.plan(fresh, key)
			check.call(tile.brush == again.brush and tile.scatter == again.scatter and field.trees(key) == fresh.trees(key), "Cross-tile walk scenery repeats")
			for tree in field.trees(key):
				var p := Vector2(tree.point.x, tree.point.z)
				check.call(grounds.turnaround(p) >= 0.0 and not grounds.blocks_walk(tree), "Turning area and foot passage clear of trunks")
				if grounds.soil_weight(p) > 0.0: trees += 1
			for pose: Transform3D in tile.brush:
				var p := Vector2(pose.origin.x, pose.origin.z)
				check.call(grounds.turnaround(p) >= 0.0, "Turning area clear of brush")
				if grounds.soil_weight(p) > 0.0: plants += 1
			for layer in ScatterCatalog.layers():
				for item: Dictionary in tile.scatter[layer.id]:
					var p := Vector2(item.pose.origin.x, item.pose.origin.z)
					if layer.solid:
						var radius: float = layer.radius * item.pose.basis.x.length()
						check.call(grounds.turnaround(p) >= 0.0 and site.walk_distance(p) >= radius + ForestStands.PLAYER_EXTENTS.x, "Foot passage and turning area clear of solid scatter")
					elif grounds.soil_weight(p) > 0.0: plants += 1
	check.call(crossed and soft and trees > 0 and plants > 0, "Walks cross seams and contain yielding soil, trees and undergrowth")

## The seed's hills come back around a station, and rises on a long walk hide the
## door, while everything that has to stay level does.
static func _earth(check: Callable) -> void:
	var hills := 0
	var hidden := 0
	var long := 0
	for value in 24:
		var field := WorldField.new(value)
		var region := field.regions.plan(field.regions.relay_key(Vector2i.ZERO))
		var site := field.locations.relay(region)
		var grounds := field.grounds(site)
		var fresh := field.scanner_field()
		var low := INF
		var high := -INF
		for i in 48:
			var p := region.station + Vector2.from_angle(TAU * i / 48.0) * RegionPlanner.RELAY_RADIUS
			var ground := field.surface(p.x, p.y)
			low = minf(low, ground.height)
			high = maxf(high, ground.height)
			check.call(ground.height == fresh.height_at(p.x, p.y), "Restored ground repeats from the seed")
			check.call(not is_finite(ground.water_height), "No river enters a station's yard")
		hills += int(high - low > 4.0)
		var lot: Rect2 = grounds.plan.footprint[0]
		lot = lot.grow(RelayGrounds.FACADE) # To the face of the walls. Under the floors, sand lies lower.
		for corner: Vector2 in [lot.position, lot.end, Vector2(lot.position.x, lot.end.y), Vector2(lot.end.x, lot.position.y)]:
			if grounds.wall(corner) < 0.0: continue # Inside the mass next to it.
			var p := grounds.world(corner)
			check.call(field.height_at(p.x, p.y) >= region.grade - 0.01, "Walls never stand over a hole")
		for road in field.locations.network(region.key).local:
			if not road.id.begins_with(site.id): continue
			for i in range(2, road.points.size() - 2):
				var ground := field.surface(road.points[i].x, road.points[i].y)
				check.call(absf(ground.height - road.levels[i]) < 0.3, "The station's own road stays on its grade")
		if site.walk < RelayEarth.SPACING.y + RelayGrounds.COURT * 3.0: continue
		long += 1
		var length := site.connection.distance_to(site.door_court)
		var eye := field.height_at(site.connection.x, site.connection.y) + 1.7
		var blocked := false
		for i in range(1, int(length)):
			var p := site.connection.lerp(site.door_court, i / length)
			blocked = blocked or field.height_at(p.x, p.y) > lerpf(eye, region.grade + 1.0, i / length)
		hidden += int(blocked)
	check.call(hills > 18, "Most stations stand in hilly country again")
	check.call(long > 8 and hidden > long * 0.75, "A rise hides the foot of the door from the end of most long roads (%d of %d)" % [hidden, long])

## The haze covers every walk and nothing else, closer in where sand blows.
static func _haze(check: Callable) -> void:
	var look: WorldAtmosphereProfile = preload("res://world/world_atmosphere_profile.tres")
	var haze := RelayHaze.new()
	var covered := true
	var clear := true
	var smooth := true
	var direct := 0
	var sandy := 0
	var misty := 0
	var leads: Array[Vector2] = []
	for value in 40:
		var field := WorldField.new(value)
		var site := field.locations.relay(field.regions.plan(field.regions.relay_key(Vector2i.ZERO)))
		if site.walk <= 0.0:
			direct += 1
			haze.sample(field, site.connection, look)
			clear = clear and haze.amount == 0.0
			continue
		var out := site.door_court.direction_to(site.connection)
		for i in 9:
			haze.sample(field, site.door_court.lerp(site.connection, i / 8.0), look)
			covered = covered and is_equal_approx(haze.amount, 1.0)
		var before := 1.0
		var span := RelayHaze.lead(site, look)
		leads.append(Vector2(site.walk, span))
		sandy += int(haze.air.sand)
		misty += int(not haze.air.sand)
		var behind := site.center - site.front * site.footprint.size.y * 0.4
		haze.sample(field, behind, look)
		covered = covered and is_equal_approx(haze.amount, 1.0)
		for i in ceili(span / 4.0) + 2:
			haze.sample(field, site.connection + out * i * 4.0, look)
			smooth = smooth and haze.amount <= before + 0.001 and before - haze.amount < 0.2
			before = haze.amount
		clear = clear and before == 0.0
	check.call(covered, "Haze fills a station's lot and its whole walk, and keeps one density there")
	leads.sort_custom(func(a: Vector2, b: Vector2) -> bool: return a.x < b.x)
	check.call(leads.front().y < leads.back().y and range(1, leads.size()).all(func(i: int) -> bool: return leads[i].y >= leads[i - 1].y), "A longer walk gathers its haze from farther out")
	check.call(sandy > 0 and misty > 0, "Both sandy and misty stations occur (%d, %d)" % [sandy, misty])
	var passing := 0.0
	var idle := 0
	for second in 1800:
		var wall := RelayHaze.wall(second, 0.37, look)
		passing = maxf(passing, wall)
		idle += int(wall == 0.0)
	check.call(passing > 0.99 and idle > 900, "Sand walls pass at full height and leave clear stretches between them")
	check.call(clear and direct > 0, "Haze ends before the open road, and a station with a drive to its door has none")
	check.call(smooth, "Haze closes in gradually on the way to the road end")
	for sand: bool in [false, true]:
		var reach := look.relay_sand_reach if sand else look.relay_mist_reach
		var sample := look.mist(Vector3.ZERO)
		var untouched := sample.duplicate()
		look.relay_mist(sample, 0.0, sand)
		check.call(sample == untouched, "Away from a walk the weather's haze is unchanged")
		look.relay_mist(sample, 1.0, sand)
		check.call(is_equal_approx(sample.depth_begin, reach.x) and is_equal_approx(sample.depth_end, reach.y), "On a walk the haze reaches its own distances")
		check.call(sample.depth_end > WhiteApparition.SPAWN_MIN, "The haze end stays beyond the white apparition's nearest spawn")
		look.relay_mist(sample, 1.0, sand, 1.0)
		check.call(is_equal_approx(sample.depth_end, look.relay_wall_reach.y), "A sand wall closes the view in further")
	check.call(look.relay_sand_reach.y < look.relay_mist_reach.y, "Blowing sand gets the nearer haze")
	for conditions: Vector3 in [Vector3.ZERO, Vector3(1, 0, 0), Vector3(0, 2, 0)]:
		var pale := look.relay_air_color(conditions, 0.0, Color.WHITE)
		check.call(pale.get_luminance() <= look.day_color(conditions).get_luminance() + 0.01, "A station's air is no brighter than the weather's own haze at %s" % conditions)
	var dense := look.mist(Vector3(0, 0, WorldWeather.FOG_HEAVY))
	var heavy: float = dense.depth_end
	look.relay_mist(dense, 1.0, false)
	check.call(is_equal_approx(dense.depth_end, heavy), "Dense weather fog stays the nearer limit")

## Earth banks shut in stretches of ordinary road, with ways out between them.
static func _banks(check: Callable) -> void:
	var shut := 0
	var open := 0
	for value in [4, 10]:
		var field := WorldField.new(value)
		for road in field.locations.roads_in(Rect2(-1500, -1500, 3000, 3000)):
			if road.use == OpenRoad.Use.TRAIL: continue
			for i in range(8, road.points.size() - 8, 5):
				if not road.clear_of_crossings(road.along[i], 20.0): continue
				var side: Vector2 = road.points[i - 1].direction_to(road.points[i + 1]).orthogonal()
				for sign: float in [-1.0, 1.0]:
					var edge: Vector2 = road.points[i] + side * sign * (OpenRoad.WIDTH[road.kind] * 0.5 + 2.0)
					check.call(field._verge_bank(edge, field.surface(edge.x, edge.y), field.tiles.at(Vector3(edge.x, 0, edge.y), field.profile)) == 0.0, "Banks keep off the road and its shoulder")
					var top: Vector2 = road.points[i] + side * sign * WorldField.BANK_CREST
					var bank: float = field._verge_bank(top, field.surface(top.x, top.y), field.tiles.at(Vector3(top.x, 0, top.y), field.profile))
					shut += int(bank > WorldField.BANK_HEIGHT * 0.6)
					open += int(bank < WorldField.BANK_HEIGHT * 0.2)
	check.call(shut > 40 and open > 40, "Roads run between banks and open ground (%d, %d)" % [shut, open])

## A power line beside the way in keeps out of the RV's lane, parts once and lays
## its live end beside the straight way to the door, never on it.
static func _lines(check: Callable) -> void:
	const SEEDS := 96
	var room := 0
	var kept := 0
	var opened := 0
	var built := 0
	for value in SEEDS:
		var field := WorldField.new(value)
		var site := field.locations.relay(field.regions.plan(field.regions.relay_key(Vector2i.ZERO)))
		var grounds := field.grounds(site)
		var line := grounds.line
		if site.walk > 0.0 and site.door_court.distance_to(site.connection) > RelayLine.FIRST + RelayLine.END + RelayLine.SPACING.y: room += 1
		if line.poles.is_empty():
			check.call(line.live.is_empty() and line.felled.is_empty(), "Nothing is left of a line that is gone")
			continue
		kept += 1
		for pole in line.poles: check.call(site.walk_distance(grounds.world(pole)) > RelayEarth.LANE and grounds.gap(pole) > 1.0, "Poles leave the RV's lane and both turning areas free")
		for i in 9: check.call(site.walk_distance(grounds.world(line.felled[0].lerp(line.felled[1], i / 8.0))) > 4.0, "The lying pole leaves room to drive past")
		for point in line.live: check.call(site.walk_distance(grounds.world(point)) > ForestStands.PLAYER_EXTENTS.x + LiveWire.REACH, "The live wire lies beside the straight way in")
		for breach in grounds.remains.breaches:
			for point in line.live: check.call(breach.distance_to(point) > RelayRemains.BREACH_CLEAR, "No breach leads onto the live wire")
		var under := grounds.remains.breaches.size() > 0 and RelayLine._off(grounds.remains.breaches[0], line.felled[0], line.felled[1]) < RelayRemains.SPAN
		opened += int(under)
		if kept > 5: continue
		var fresh := field.scanner_field()
		for key in _remain_tiles(field, site):
			var planned: Dictionary = ChunkGenerator.plan(field, key).remains
			check.call(planned.line == ChunkGenerator.plan(fresh, key).remains.line, "A station's power line repeats from the seed")
			for tree in field.trees(key):
				check.call(not line.blocks(grounds.local(Vector2(tree.point.x, tree.point.z)), tree.radius), "Trunks keep out of the line's cutting")
			if planned.line.is_empty() or planned.line.live.is_empty(): continue
			built += 1
			check.call(planned.line.live.id == site.id, "The live wire knows its station")
			for x: Array in planned.line.live.spill: check.call(x[1].y - field.height_at(x[1].x, x[1].z) > LiveWire.HIGH, "The other torn wires hang out of reach")
	check.call(kept > room * 0.3 and kept < room * 0.9, "Many of the longer walks kept a line, but not all (%d of %d)" % [kept, room])
	check.call(opened > 5 and built > 2, "Some lines came down on the fence, and wires get built (%d, %d)" % [opened, built])

## The seed mixes the obstacles: at least two kinds wherever two fit, in any combination, and wrecked cars
## that hide things without closing a way.
static func _mixes(check: Callable) -> void:
	const SEEDS := 96
	var sizes := {}
	var kinds := {}
	var pairs := {}
	var stories := {}
	var walks := 0
	var built := 0
	var stuck := 0
	var stocked := 0
	for value in SEEDS:
		var field := WorldField.new(value)
		var site := field.locations.relay(field.regions.plan(field.regions.relay_key(Vector2i.ZERO)))
		var grounds := field.grounds(site)
		var carried := grounds.carried()
		if site.walk <= 0.0:
			check.call(grounds.mix.kinds.is_empty() and grounds.wrecks.items.is_empty(), "A station with a drive to its door has no mix")
			continue
		walks += 1
		sizes[carried.size()] = true
		var room := RelayMix.room(site, field.relay_abandoned(site.id), grounds.barren)
		check.call(carried.size() >= mini(RelayMix.LEAST, room.size()), "A walk with the room mixes at least two kinds (seed %d: %s of %s)" % [value, carried, room])
		for kind in carried: kinds[kind] = kinds.get(kind, 0) + 1
		if RelayMix.Kind.LINE in carried and RelayMix.Kind.FRONT in carried: pairs[value] = true
		var fresh := field.scanner_field()
		var copy := fresh.grounds(fresh.locations.relay(fresh.regions.plan(fresh.regions.relay_key(Vector2i.ZERO))))
		check.call(copy.mix.kinds == grounds.mix.kinds and copy.wrecks.items == grounds.wrecks.items, "A walk's mix repeats from the seed")
		var line := grounds.line
		for i in grounds.front.way.size() - 1:
			for step in 11:
				var at := grounds.front.way[i].lerp(grounds.front.way[i + 1], step / 10.0)
				check.call(line.clearance(at) > RelayFront.ROOM, "The way without mines keeps off poles and the live wire (seed %d: %.2f)" % [value, line.clearance(at)])
				check.call(grounds.wrecks.clearance(at) >= RelayWrecks.LANE - 0.01, "No wreck stands on the way without mines (seed %d)" % value)
		for run in grounds.front.runs:
			for i in run.size() - 1:
				for step in 11: check.call(line.clearance(run[i].lerp(run[i + 1], step / 10.0)) > RelayFront.LIP, "No pole or wire hangs over a trench (seed %d)" % value)
		for item in grounds.wrecks.items:
			stories[item.story] = true
			stocked += int(not item.loot.is_empty())
			check.call(site.walk_distance(grounds.world(item.at)) >= RelayWrecks.LANE + RelayWrecks.RADIUS - 0.01, "A wreck stands beside the straight way in")
			for breach in grounds.remains.breaches: check.call(grounds.wrecks.clearance(breach) > RelayRemains.BREACH_CLEAR * 0.5, "No wreck stands in a breach")
			for mine in grounds.front.mines: check.call(grounds.wrecks.clearance(mine) > 0.5, "No mine lies under a wreck")
			for i in line.live.size(): check.call(grounds.wrecks.clearance(line.live[i]) > 0.5, "No wreck touches the live wire")
		if built > 5 or grounds.wrecks.items.is_empty(): continue
		for key in _remain_tiles(field, site):
			var tile := ChunkGenerator.plan(field, key)
			for tree in field.trees(key):
				check.call(not grounds.wrecks.blocks(grounds.local(Vector2(tree.point.x, tree.point.z)), tree.radius), "No trunk grows through a wreck")
			for entry: Dictionary in tile.remains.wrecks:
				built += 1
				check.call(entry in tile.roadside.events.wrecks, "The tile builds its wrecks with the road's")
				var body := RoadWreck.create(entry, field)
				check.call(body.freeze == entry.stuck and body.is_in_group(RecoveryWinch.ANCHORS), "A sunken wreck holds still and every wreck holds a hook")
				stuck += int(body.freeze)
				body.free()
	print("RELAY_MIX walks=%d kinds=%s both=%d stories=%s built=%d stocked=%d" % [walks, kinds, pairs.size(), stories.keys(), built, stocked])
	check.call(sizes.has(2) and sizes.has(3) and kinds.size() == RelayMix.Kind.size(), "Walks carry two or three kinds, and every kind occurs")
	check.call(pairs.size() > 3, "A power line and an old line share some walks (%d)" % pairs.size())
	check.call(kinds.get(RelayMix.Kind.WRECK, 0) < walks * 0.8 and stories.size() == RelayWrecks.Story.size() and built > 3 and stuck > 0 and stocked > 0, "Some walks have wrecks, stopped in every way")

## Remains of the perimeter leave a way through on foot, stop a person where they
## stand and yield to the RV.
static func _remains(check: Callable) -> void:
	const SEEDS := 96
	var fenced := 0
	var doubled := 0
	var counts := {}
	var crossings := 0
	var built := false
	for value in SEEDS:
		var field := WorldField.new(value)
		var region := field.regions.plan(field.regions.relay_key(Vector2i.ZERO))
		var site := field.locations.relay(region)
		var grounds := field.grounds(site)
		var remains := grounds.remains
		var again := WorldField.new(value)
		var copy := again.grounds(again.locations.relay(again.regions.plan(region.key))).remains
		check.call(copy.pieces == remains.pieces and copy.breaches == remains.breaches and copy.hedgehogs == remains.hedgehogs, "A station's remains repeat from the seed")
		fenced += int(not remains.pieces.is_empty())
		doubled += int(remains.breaches.size() == RelayRemains.BREACH * 2)
		counts[remains.hedgehogs.size()] = true
		check.call(remains.hedgehogs.size() <= RelayRemains.MAX_HEDGEHOGS, "Few hedgehogs per station")
		for item in remains.hedgehogs:
			check.call(grounds.gap(item.at) > 1.0 and site.walk_distance(grounds.world(item.at)) > 1.0 and remains.clearance(item.at) > 1.0, "Hedgehogs keep off the drive, the turns, the foot passage and breaches")
		if not remains.breaches.is_empty():
			var upright := remains.pieces.filter(func(piece: Dictionary) -> bool: return ScatterMeshes.POSTS.has(piece.mesh) and piece.mesh != &"chainlink_3")
			check.call(upright.size() >= 2, "Netting still stands beside a breach")
		if site.walk > 0.0 and not remains.breaches.is_empty() and crossings < 6:
			crossings += 1
			check.call(_passable(field, grounds), "A person gets from the road end to the court through the remains (seed %d)" % value)
		if not built and not remains.pieces.is_empty(): built = _yields(field, site, check)
	check.call(float(fenced) / SEEDS > RelayRemains.SHARE - 0.16 and fenced < SEEDS, "Most stations kept fence (%d of %d)" % [fenced, SEEDS])
	check.call(doubled > SEEDS * 0.15, "Two lines cross many of the longer walks (%d)" % doubled)
	check.call(counts.size() == RelayRemains.MAX_HEDGEHOGS + 1 and crossings > 2 and built, "The sample holds every hedgehog count, crossed fences and a built one")

static func _remain_tiles(field: WorldField, site: SitePlan) -> Array:
	var box := AABB(site.building.origin, Vector3.ZERO).expand(Vector3(site.parking.x, site.building.origin.y, site.parking.y))
	return field.tiles.covering(box.grow(60.0), field.profile)

## Floods the ground between the road end and the court with a person's width.
static func _passable(field: WorldField, grounds: RelayGrounds) -> bool:
	const CELL := 0.4
	var body := ForestStands.PLAYER_EXTENTS.x * 0.5
	var walls: Array = [] # [from, to, radius] in local ground coordinates.
	for key in _remain_tiles(field, grounds.site):
		var tile := ChunkGenerator.plan(field, key)
		for item: Dictionary in tile.remains.standing:
			var pose: Transform3D = item.pose
			var a := grounds.local(Vector2(pose.origin.x, pose.origin.z))
			var tip := pose * Vector3(0, 0, PerimeterMeshes.SPAN if item.mesh != &"chainlink_3" else 0.0)
			walls.append([a, grounds.local(Vector2(tip.x, tip.z)), 0.1])
		for pose: Transform3D in tile.remains.hedgehogs:
			var at := grounds.local(Vector2(pose.origin.x, pose.origin.z))
			walls.append([at, at, PerimeterMeshes.BEAM * 0.5])
		for tree in field.trees(key):
			var at := grounds.local(Vector2(tree.point.x, tree.point.z))
			walls.append([at, at, tree.radius])
		var line := grounds.line
		for pole in line.poles: walls.append([pole, pole, 0.2])
		for path: PackedVector2Array in [line.felled, line.live]:
			for i in path.size() - 1: walls.append([path[i], path[i + 1], LiveWire.REACH])
		for layer in ScatterCatalog.layers():
			if not layer.solid: continue
			for item: Dictionary in tile.scatter[layer.id]:
				var at := grounds.local(Vector2(item.pose.origin.x, item.pose.origin.z))
				walls.append([at, at, layer.radius * item.pose.basis.x.length()])
	for mine in grounds.front.mines: walls.append([mine, mine, MineField.TREAD])
	for item in grounds.wrecks.items: walls.append([item.at - item.nose * RelayWrecks.HALF, item.at + item.nose * RelayWrecks.HALF, RelayWrecks.RADIUS])
	var start := grounds.local(grounds.site.connection)
	var goal := grounds.court
	var low := start.min(goal) - Vector2(24, 4)
	var high := start.max(goal) + Vector2(24, 4)
	var seen := {}
	var open: Array[Vector2i] = [Vector2i.ZERO]
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		var at := start + Vector2(cell) * CELL
		if seen.has(cell) or at.x < low.x or at.y < low.y or at.x > high.x or at.y > high.y: continue
		seen[cell] = true
		if walls.any(func(wall: Array) -> bool: return at.distance_to(Geometry2D.get_closest_point_to_segment(at, wall[0], wall[1])) < wall[2] + body): continue
		if at.distance_to(goal) < RelayGrounds.COURT: return true
		for step: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
			# Try the way to the court first.
			if Vector2(step).dot(goal - start) < 0.0: open.push_front(cell + step)
			else: open.push_back(cell + step)
	return false

static func _yields(field: WorldField, site: SitePlan, check: Callable) -> bool:
	for key in _remain_tiles(field, site):
		var planned: Dictionary = ChunkGenerator.plan(field, key).remains
		if planned.standing.is_empty(): continue
		var chunk := ChunkGenerator.new()
		chunk.key = key
		chunk.field = field
		RelayRemains.build(chunk, planned)
		var fence := chunk.get_node("RelayFence") as BreakableProps
		var person: CharacterBody3D = preload("res://player/player.tscn").instantiate()
		check.call(fence.get_child_count() == planned.standing.size() and fence.collision_layer & person.collision_mask != 0, "Standing netting stops a person")
		person.free()
		check.call(fence.collision_layer & 1 == 0 and fence.collision_layer & TreeImpact.SHRUB_LAYER != 0, "Monsters step over the netting and the RV still meets it")
		check.call(fence.vehicle_speed_retained > TreeImpact.SPEED_RETAINED and fence.vehicle_speed_retained < BreakableProps.SPEED_RETAINED, "A span costs the RV more than a post and less than a tree")
		var id: String = fence.get_child(0).get_meta("tree_id")
		check.call(fence.vehicle_tree_impact(0, Vector3.FORWARD * 8.0) and field.destroyed_trees.has(id), "The RV knocks a span down for good")
		field.destroyed_trees.clear()
		chunk.free()
		return true
	return false

static func _sand(field: WorldField, plan: SitePlan) -> bool:
	return field.soil_at(plan.center, field.biomes.at(plan.center)).soil[EnvironmentField.Soil.SAND] > 0.6

static func _station(field: WorldField, plan: SitePlan, abandoned: bool, sand: bool, check: Callable) -> void:
	var label := ("abandoned" if abandoned else "online") + (" on sand" if sand else "")
	var grounds := field.grounds(plan)
	check.call(grounds.plan.ruin.is_empty() != abandoned, "Exactly the stations that start abandoned are ruins: " + label)
	var court := field.surface(grounds.world(grounds.court).x, grounds.world(grounds.court).y)
	check.call(court.reserved and not court.get("overgrown", false), "The court stays closed to plants: " + label)
	var sides := {}
	var screen := 0
	var fresh := WorldField.new(field.world_seed)
	for key in field.tiles.covering(plan.bounds, field.profile):
		var tile := ChunkGenerator.plan(field, key)
		var again := ChunkGenerator.plan(fresh, key)
		check.call(tile.brush == again.brush and tile.scatter == again.scatter, "Growth repeats from the seed: " + label)
		var roots: Array[Vector3] = []
		for tree in field.trees(key):
			var at := grounds.local(Vector2(tree.point.x, tree.point.z))
			check.call(grounds.paving(at) >= 2.49 and grounds.wall(at) >= 3.99, "Trunks clear the walls and the open ground: " + label)
			roots.append(tree.point)
		for pose: Transform3D in tile.brush:
			roots.append(pose.origin)
			if grounds.wall(grounds.local(Vector2(pose.origin.x, pose.origin.z))) < 34.0:
				check.call(not ScatterScenery.bare_soil(field, Vector2(pose.origin.x, pose.origin.z)), "No leafy shrub grows on sand or ash: " + label)
		for layer in ScatterCatalog.layers():
			if not layer.solid: continue
			for placement: Dictionary in tile.scatter[layer.id]: roots.append(placement.pose.origin)
		for root in roots:
			var at := grounds.local(Vector2(root.x, root.z))
			var offset := at - grounds.door
			if grounds.paving(at) < 0.0:
				# Only a dead station's door may be screened, and only on the right.
				check.call(abandoned and offset.x > RelayGrounds.PATH_RIGHT and offset.y < 11.0, "Nothing woody or solid grows on the open ground: " + label)
				screen += 1
			if grounds.wall(at) < 20.0:
				var spread := Vector2(at.x / float(grounds.plan.width), at.y / float(grounds.plan.depth))
				sides[Vector2i(int(signf(spread.x)), 0) if absf(spread.x) > absf(spread.y) else Vector2i(0, int(signf(spread.y)))] = true
	if sand:
		_buried(field, grounds, label, check)
		_swept(field, grounds, label, check)
	else: check.call(sides.size() >= 4, "Growth surrounds the building: " + label)
	check.call((screen > 0) == abandoned, "Only a dead station's door is screened: " + label)
	var raised := false
	for vertex in RelayApron.prepare(grounds, abandoned).vertices:
		if grounds.paving(Vector2(vertex.x, vertex.z)) < -0.2 and vertex.y > 0.05: raised = true
	check.call(not raised, "Paving on the open ground lies flat: " + label)

## The drawn and solid ground stays under the floors inside the walls, whatever lies outside.
static func _swept(field: WorldField, grounds: RelayGrounds, label: String, check: Callable) -> void:
	var level := grounds.site.building.origin.y
	var highest := -INF
	var probed := 0
	for key in field.tiles.covering(grounds.site.bounds, field.profile):
		var grid: TerrainGrid = ChunkGenerator.plan(field, key).grid
		for volume: AABB in grounds.plan.volumes:
			if volume.position.y > 0.01: continue
			for x in range(ceili(volume.position.x) + 1, floori(volume.end.x), 2):
				for z in range(ceili(volume.position.z) + 1, floori(volume.end.z), 2):
					var at := grounds.world(Vector2(x, z))
					if not grid.probe(at.x, at.y): continue
					highest = maxf(highest, grid.height - level)
					probed += 1
		if StationLayout.supports(grounds.plan): # Of silos: each drum holds a round room.
			for drum: Vector3 in grounds.plan.rounds:
				var reach := StationLayout.inside(drum.z)
				for x in range(-int(reach), int(reach) + 1, 2):
					for z in range(-int(reach), int(reach) + 1, 2):
						var at := grounds.world(Vector2(drum.x + x, drum.y + z))
						if Vector2(x, z).length() > reach or not grid.probe(at.x, at.y): continue
						highest = maxf(highest, grid.height - level)
						probed += 1
	check.call(probed > 100 and highest < StationLayout.LIFT, "Sand stays out of the rooms: %s (%.2f m)" % [label, highest])

## Sand banks against every wall but leaves the way in and the court drivable.
static func _buried(field: WorldField, grounds: RelayGrounds, label: String, check: Callable) -> void:
	var level := grounds.site.building.origin.y
	var half := Vector2(grounds.plan.width, grounds.plan.depth) * 0.5
	# Stepped plans set their masses back, so look for the ground beside them.
	var tops := {}
	for x in range(-int(half.x) - 4, int(half.x) + 5, 2):
		for y in range(-int(half.y) - 4, int(half.y) + 5, 2):
			var at := Vector2(x, y)
			if absf(grounds.wall(at)) > 1.5: continue
			var spread := at / half
			var side := Vector2i(int(signf(spread.x)), 0) if absf(spread.x) > absf(spread.y) else Vector2i(0, int(signf(spread.y)))
			var p := grounds.world(at)
			tops[side] = maxf(tops.get(side, 0.0), field.height_at(p.x, p.y) - level)
	check.call(tops.size() == 4 and tops.values().min() > 0.5, "Sand banks against each wall: " + label)
	for i in 24:
		var p := grounds.world(grounds.court + Vector2.from_angle(TAU * i / 24.0) * RelayGrounds.COURT * 0.6)
		check.call(absf(field.height_at(p.x, p.y) - level) < 0.1, "The court stays level under the sand: " + label)
	for z in 6:
		var p := grounds.world(grounds.door + Vector2(-2.0, 4.0 + z * 2.0))
		check.call(field.height_at(p.x, p.y) - level < 0.25, "Sand leaves the way in open: " + label)
