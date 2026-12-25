extends RefCounted
## Plants may reclaim a relay's clearing, but never the way in, the turning
## court or the drive. Runs from test_open_sites.gd.
const Sites := preload("res://tests/support/open_sites.gd")

static func run(check: Callable) -> void:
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
	if sand: _buried(field, grounds, label, check)
	else: check.call(sides.size() >= 4, "Growth surrounds the building: " + label)
	check.call((screen > 0) == abandoned, "Only a dead station's door is screened: " + label)
	var raised := false
	for vertex in RelayApron.prepare(grounds, abandoned).vertices:
		if grounds.paving(Vector2(vertex.x, vertex.z)) < -0.2 and vertex.y > 0.05: raised = true
	check.call(not raised, "Paving on the open ground lies flat: " + label)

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
