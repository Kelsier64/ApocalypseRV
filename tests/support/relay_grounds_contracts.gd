extends RefCounted
## Plants may reclaim a relay's clearing, but never the way in, the turning
## court or the drive. Runs from test_open_sites.gd.
const Sites := preload("res://tests/support/open_sites.gd")

static func run(check: Callable) -> void:
	var field := WorldField.new(42)
	var dispatch := RelayDirectory.dispatch(field, WorldField.DISPATCH)
	var states := {}
	for index in 5:
		var site := Sites.by_definition(field, "modular_megashelter", index, 30)
		var plan: SitePlan = site.plan
		var abandoned := field.relay_abandoned(site.id)
		var station := {"id": site.id, "point": Vector2(site.building.origin.x, site.building.origin.z)}
		check.call((dispatch.demand(station).state == RelayDemand.State.ABANDONED) == abandoned, "World generation and dispatch agree on a station's state")
		if states.has(abandoned): continue
		states[abandoned] = true
		_station(field, plan, abandoned, check)
	check.call(states.size() == 2, "The sample holds an online and an abandoned station")

static func _station(field: WorldField, plan: SitePlan, abandoned: bool, check: Callable) -> void:
	var label := "abandoned" if abandoned else "online"
	var grounds := field.grounds(plan)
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
		for pose: Transform3D in tile.brush: roots.append(pose.origin)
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
	check.call(sides.size() >= 4, "Growth surrounds the building: " + label)
	check.call((screen > 0) == abandoned, "Only a dead station's door is screened: " + label)
	var raised := false
	for vertex in RelayApron.prepare(grounds, abandoned).vertices:
		if grounds.paving(Vector2(vertex.x, vertex.z)) < -0.2 and vertex.y > 0.05: raised = true
	check.call(not raised, "Paving on the open ground lies flat: " + label)
