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

static func plan(world: WorldField, cell: Vector2i, grid: TerrainGrid) -> Dictionary:
	var bounds := world.tiles.rect(cell, world.profile)
	var markers: Array[Dictionary] = []
	var result := {"markers": markers, "poles": [], "lamps": [],
		"events": {"wrecks": [], "strips": [], "barrels": [], "monsters": [], "monster_scenes": [], "monster_yaws": []}}
	for road in world.locations.roads_in(bounds.grow(10.0)):
		if road.use == OpenRoad.Use.TRAIL: continue
		_furniture(world, road, cell, result)
		for block in ceili(road.along[-1] / BLOCK):
			_events(world, road, block, bounds, grid, result.events)
	return result

static func _events(world: WorldField, road: OpenRoad, block: int, bounds: Rect2, grid: TerrainGrid, events: Dictionary) -> void:
	var id := "road:%d:%s:%d" % [world.world_seed, road.id, block]
	var wrecks := RoadSpawns._wreck_count(SitePlan.random_for(world.world_seed, id, "wrecks", 1).randf())
	var slots := ["strip", "barrel", "man"]
	var chances := [RoadSpawns.STRIP_CHANCE, Difficulty.loot_chance(RoadSpawns.BARREL_CHANCE),
		Difficulty.monster_chance(RoadSpawns.BARREL_MAN_CHANCE)]
	for i in wrecks:
		slots.append("wreck%d" % i)
		chances.append(1.0)
	# Seven disjoint slots keep the same longitudinal clearance even when
	# another tile owns the preceding wreck. No retry can move a later slot.
	for i in slots.size():
		var rng := SitePlan.random_for(world.world_seed, id, slots[i], 1)
		if rng.randf() >= chances[i]: continue
		var s := block * BLOCK + 15.0 + ((i * 3 + block) % 7) * 20.0 + rng.randf_range(-3.0, 3.0)
		if s < 45 or s > road.along[-1] - 45 or not road.clear_of_crossings(s, 38): continue
		var pose := road.pose_at(s)
		var margin := 2.45 if i >= 3 else 1.3
		var offset: float = OpenRoad.WIDTH[road.kind] * 0.5 - margin
		pose.origin += pose.basis.x * rng.randf_range(-offset, offset)
		var p := Vector2(pose.origin.x, pose.origin.z)
		if not bounds.grow(-RoadSpawns.SEAM_MARGIN).has_point(p): continue
		if p.length() < RoadSpawns.SAFE_DISTANCE or not grid.probe(p.x, p.y) or grid.occupied: continue
		var q := world.locations.nearest(p)
		if q.get("id") != road.id or q.other_distance < 21.0 or q.distance > q.width * 0.5 - margin: continue
		pose.origin.y = grid.height
		var right := pose.basis.x.slide(grid.normal).normalized()
		pose.basis = Basis(right, grid.normal, right.cross(grid.normal))
		match slots[i]:
			"strip":
				pose.origin += grid.normal * 0.04
				events.strips.append({"transform": pose})
			"barrel":
				pose.origin += grid.normal * 0.5
				events.barrels.append({"transform": pose, "scene": RoadSpawns.OIL_BARREL_SCENE, "id": id + ":barrel"})
			"man":
				events.monsters.append(pose.origin + Vector3.UP * 0.5)
				events.monster_scenes.append(RoadSpawns.BARREL_MAN_SCENE)
				events.monster_yaws.append(rng.randf_range(-PI, PI))
			_:
				pose.origin += grid.normal * 0.08
				pose.basis *= Basis(Vector3.UP, rng.randf_range(-0.65, 0.65) - RoadSpawns.WRECK_MODEL_YAW)
				var fits := true
				for corner in RoadSpawns._wreck_footprint(pose):
					var edge := world.locations.nearest(corner)
					if edge.get("id") != road.id or edge.distance > edge.width * 0.5: fits = false
				if fits: events.wrecks.append({"transform": pose, "scene": RoadSpawns.WRECK_SCENE})

static func _verge(world: WorldField, road: OpenRoad, s: float, offset: float) -> Transform3D:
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
