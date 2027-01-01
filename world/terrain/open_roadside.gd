extends RefCounted
class_name OpenRoadside
## Stations belong to the complete link. Tile membership is decided only
## after computing the final pose, including the lateral offset.
const Kind := OpenRoad.Kind
const BLOCK := 150.0
const POST := 25.0
# A long RV swings its front corner past the shoulder on a tight turn.
const JUNCTION_CLEARANCE := 22.0
const POLE_TOP := 8.5
const CABLE := Color("3d3f3d")
const LAMP_SCENE := preload("res://world/roadside_kit/streetlight.tscn")
const WARM_WHITE := Color("ffe3bc")

## `planned` is the tile's own scatter and brush, reused when a closed road needs a way around.
static func plan(world: WorldField, cell: Vector2i, grid: TerrainGrid, planned := {}) -> Dictionary:
	var bounds := world.tiles.rect(cell, world.profile)
	var markers: Array[Dictionary] = []
	var result := {"markers": markers, "poles": [], "lamps": [],
		"events": {"wrecks": [], "strips": [], "barrels": [], "monsters": [], "monster_scenes": [], "monster_yaws": [],
			"blockades": [], "spills": [], "loot": []}}
	var roads := world.locations.roads_in(bounds.grow(10.0)).filter(func(road: OpenRoad) -> bool: return road.use != OpenRoad.Use.TRAIL)
	for road: OpenRoad in roads: _furniture(world, road, cell, result)
	for road: OpenRoad in roads:
		var places := _blockades(world, road, cell, grid, result, planned)
		for block in ceili(road.along[-1] / BLOCK):
			_events(world, road, block, bounds, grid, result.events, places)
	return result

## Every blockade near the tile by its station, so the other events leave it room. Composes those the tile owns.
static func _blockades(world: WorldField, road: OpenRoad, cell: Vector2i, grid: TerrainGrid, result: Dictionary, planned: Dictionary) -> Array[float]:
	var places: Array[float] = []
	var near := world.tiles.rect(cell, world.profile).grow(RoadBlockades.SPAN * 0.5 + RoadBlockades.QUIET)
	for span in ceili(road.along[-1] / RoadBlockades.SPAN):
		var middle := road.pose_at((span + 0.5) * RoadBlockades.SPAN).origin
		if not near.has_point(Vector2(middle.x, middle.z)): continue
		var place := RoadBlockades.slot(world, road, span)
		if place.is_empty(): continue
		places.append(place.s)
		if world.tiles.at(road.pose_at(place.s).origin, world.profile) != cell: continue
		var made := RoadBlockades.compose(world, road, place, grid, _cover.bind(world, cell, grid, result, planned))
		if made.is_empty(): continue
		var events: Dictionary = result.events
		events.wrecks.append_array(made.wrecks)
		events.spills.append_array(made.spills)
		events.loot.append_array(made.loot)
		events.blockades.append(made)
		# Whoever left these vehicles here took the marker posts along.
		var lane := RoadBlockades.sweep(made.line, RoadBlockades.MARGIN)
		var posts: Array[Dictionary] = result.markers
		for i in range(posts.size() - 1, -1, -1):
			var at: Vector3 = posts[i].pose.origin
			var post := RoadBlockades._box(Vector2(at.x, at.z), Vector2.UP, Vector2.ONE * 0.4)
			if RoadBlockades._hits(post, lane) or made.wrecks.any(func(wreck: Dictionary) -> bool: return RoadSpawns._footprints_overlap(post, wreck.footprint)):
				posts.remove_at(i)
	return places

## Everything solid beside the road near a point: trees, shrubs, rocks and logs, poles and lamps.
static func _cover(at: Vector2, reach: float, world: WorldField, cell: Vector2i, grid: TerrainGrid, result: Dictionary, planned: Dictionary) -> Array[Vector3]:
	var found: Array[Vector3] = []
	var add := func(point: Vector3, radius: float) -> void:
		if at.distance_to(Vector2(point.x, point.z)) < reach + radius: found.append(Vector3(point.x, point.z, radius))
	for key in [cell] + world.tiles.neighbours(cell):
		for tree in world.trees(key, grid if key == cell else null): add.call(tree.point, tree.radius)
	var brush: Array[Transform3D] = planned.get("brush", [] as Array[Transform3D])
	var scatter: Dictionary = planned.get("scatter", {})
	if scatter.is_empty(): scatter = ScatterScenery.plan_tile(world, cell, grid, brush)
	for pose in brush: add.call(pose.origin, 0.4)
	for layer in ScatterCatalog.layers():
		if not layer.solid: continue
		for entry: Dictionary in scatter[layer.id]: add.call(entry.pose.origin, layer.radius * entry.pose.basis.get_scale().x)
	for pair: Array in result.poles: add.call(pair[0].origin, 0.3)
	for lamp: Transform3D in result.lamps: add.call(lamp.origin, 0.4)
	return found

static func _events(world: WorldField, road: OpenRoad, block: int, bounds: Rect2, grid: TerrainGrid, events: Dictionary, blockades: Array[float]) -> void:
	var id := "road:%d:%s:%d" % [world.world_seed, road.id, block]
	var wrecks := RoadSpawns._wreck_count(SitePlan.random_for(world.world_seed, id, "wrecks", 1).randf())
	var slots := ["strip", "barrel"]
	var chances := [RoadSpawns.STRIP_CHANCE, RoadSpawns.BARREL_CHANCE]
	for i in wrecks:
		slots.append("wreck%d" % i)
		chances.append(1.0)
	# Seven disjoint slots keep the same longitudinal clearance even when
	# another tile owns the preceding wreck. No retry can move a later slot.
	for i in slots.size():
		var rng := SitePlan.random_for(world.world_seed, id, slots[i], 1)
		if rng.randf() >= chances[i]: continue
		# Station 2 stays empty. Wrecks start at 3.
		var station := i if i < 2 else i + 1
		var s := block * BLOCK + 15.0 + ((station * 3 + block) % 7) * 20.0 + rng.randf_range(-3.0, 3.0)
		if s < 45 or s > road.along[-1] - 45 or not road.clear_of_crossings(s, 38): continue
		if blockades.any(func(place: float) -> bool: return absf(place - s) < RoadBlockades.QUIET): continue
		var pose := road.pose_at(s)
		var half: float = OpenRoad.WIDTH[road.kind] * 0.5
		var reach := half - (2.45 if i >= 2 else 1.3)
		var offset := rng.randf_range(-reach, reach)
		if slots[i] == "barrel" and rng.randf() >= RoadSpawns.BARREL_ON_ROAD_SHARE:
			reach = half + OpenRoad.SHOULDER
			offset = (half + OpenRoad.SHOULDER * 0.5 + rng.randf_range(-1.0, 1.0) * RoadSpawns.BARREL_SHOULDER_JITTER) * (1.0 if rng.randf() < 0.5 else -1.0)
		pose.origin += pose.basis.x * offset
		var p := Vector2(pose.origin.x, pose.origin.z)
		if not bounds.grow(-RoadSpawns.SEAM_MARGIN).has_point(p): continue
		if p.length() < RoadSpawns.SAFE_DISTANCE or not grid.probe(p.x, p.y) or grid.occupied: continue
		var q := world.locations.nearest(p)
		if q.get("id") != road.id or q.other_distance < 21.0 or q.distance > reach: continue
		pose.origin.y = grid.height
		var right := pose.basis.x.slide(grid.normal).normalized()
		pose.basis = Basis(right, grid.normal, right.cross(grid.normal))
		match slots[i]:
			"strip":
				pose.origin += grid.normal * 0.04
				events.strips.append({"transform": pose})
			"barrel":
				# Its own stream, so a harder level only turns more of the same barrels into Barrel Men.
				if SitePlan.random_for(world.world_seed, id, "barrel_man", 1).randf() < Difficulty.barrel_man_share():
					events.monsters.append(pose.origin + Vector3.UP * 0.5)
					events.monster_scenes.append(RoadSpawns.BARREL_MAN_SCENE)
					events.monster_yaws.append(rng.randf_range(-PI, PI))
				else:
					pose.origin += grid.normal * 0.5
					events.barrels.append({"transform": pose, "scene": RoadSpawns.OIL_BARREL_SCENE, "id": id + ":barrel"})
			_:
				pose.origin += grid.normal * 0.08
				pose.basis *= Basis(Vector3.UP, rng.randf_range(-0.65, 0.65))
				var fits := true
				for corner in RoadSpawns._wreck_footprint(pose):
					var edge := world.locations.nearest(corner)
					if edge.get("id") != road.id or edge.distance > edge.width * 0.5: fits = false
				if fits: events.wrecks.append({"transform": pose, "scene": RoadWreck.SCENES[RoadWreck.Kind.CAR], "id": "%s:%s" % [id, slots[i]],
					"burnt": SitePlan.random_for(world.world_seed, id, slots[i] + ":looks", 1).randf() < 0.2})

static func _verge(world: WorldField, road: OpenRoad, s: float, offset: float) -> Transform3D:
	if road.broken_start and s < 2.0 * RelayGrounds.COURT and road.id.begins_with(world.opening.id + "/") and world.profile.opening_pair().is_empty(): return Transform3D.IDENTITY
	if s < 20 or s > road.along[-1] - 20 or not road.clear_of_crossings(s, 12): return Transform3D.IDENTITY
	var at := road.pose_at(s)
	at.origin += at.basis.x * offset
	var sample := world.surface(at.origin.x, at.origin.z)
	if sample.occupied or is_finite(sample.water_height) or sample.road.get("id") != road.id: return Transform3D.IDENTITY
	if sample.road.other_distance < JUNCTION_CLEARANCE or sample.road.distance < absf(offset) - 0.45: return Transform3D.IDENTITY
	at.origin.y = sample.height
	return at

static func _furniture(world: WorldField, road: OpenRoad, cell: Vector2i, result: Dictionary) -> void:
	var bounds := world.tiles.rect(cell, world.profile).grow(10.0)
	var half: float = OpenRoad.WIDTH[road.kind] * 0.5
	var utility := road.kind == Kind.TRUNK or (road.kind == Kind.COUNTY and SitePlan.random_for(world.world_seed, road.id, "poles", 1).randf() < 0.55)
	for index in range(1, ceili(road.along[-1] / POST)):
		var s := index * POST
		var center := road.pose_at(s).origin
		if not bounds.has_point(Vector2(center.x, center.z)): continue
		if utility and index % 2 == 0:
			var pole := _verge(world, road, s, half + 3.8)
			if pole != Transform3D.IDENTITY and world.tiles.at(pole.origin, world.profile) == cell:
				result.poles.append([pole, _verge(world, road, s + POST * 2, half + 3.8)])
		if road.kind == Kind.TRUNK and index % 2 == 1:
			var lamp := _verge(world, road, s, -half - 3.2)
			if lamp != Transform3D.IDENTITY and world.tiles.at(lamp.origin, world.profile) == cell:
				lamp.basis = Basis.looking_at(lamp.basis.x)
				result.lamps.append(lamp)
		if index % (1 + road.kind) != 0: continue
		for side: float in [-1.0, 1.0]:
			var at := _verge(world, road, s, side * (half + 2.1))
			if at == Transform3D.IDENTITY or world.tiles.at(at.origin, world.profile) != cell: continue
			if side < 0: at.basis *= Basis(Vector3.UP, PI)
			result.markers.append({"mesh": &"marker_1" if road.kind == Kind.DIRT else &"marker_0", "pose": at})

static func build(chunk: ChunkGenerator, plan_data: Dictionary) -> void:
	BreakableProps.build(chunk, "RoadFurniture", plan_data.markers)
	var lines := PropMesh.new()
	for pair in plan_data.poles:
		var pole := RoadsideKit.instantiate_module("pole")
		pole.transform = pair[0]
		chunk.add_child(pole)
		if pair[1] == Transform3D.IDENTITY: continue
		for x: float in [-1.1, 0.0, 1.1]:
			var top := Vector3(x, POLE_TOP, 0)
			lines.wire(pair[0] * top, pair[1] * top, 1.2, 0.055, CABLE, 9)
	if not lines.is_empty():
		var wires := lines.instance(chunk, "PowerLines", Transform3D.IDENTITY) as MeshInstance3D
		wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var clock := chunk.get_parent().get_parent().get_node_or_null("WorldClock") as WorldClock
	for pose: Transform3D in plan_data.lamps:
		var lamp := LAMP_SCENE.instantiate() as RoadsideStreetlight
		lamp.transform = pose
		lamp.configure(clock, WARM_WHITE, RoadsideStreetlight.Fault.STEADY, hash(pose.origin))
		chunk.add_child(lamp)
