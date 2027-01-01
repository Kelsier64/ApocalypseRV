extends RefCounted
## Locates open-world sites and road poses by identity or coordinates, for
## playgrounds and tests. Searches spiral outward from a tile.

## Tiles in rings around `center`, nearest ring first.
static func spiral(radius: int, center := Vector2i.ZERO) -> Array[Vector2i]:
	var result: Array[Vector2i] = [center]
	for ring in range(1, radius + 1):
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) == ring: result.append(center + Vector2i(x, y))
	return result

## The first site, nearest ring first, for which `accept(site)` is true. Each
## site is offered once, from its owning tile. The opening is skipped unless
## `with_opening` is set.
static func find(field: WorldField, accept: Callable, radius := 12, center := Vector2i.ZERO, with_opening := false) -> Dictionary:
	for key in spiral(radius, center):
		for site: Dictionary in field.locations.spawns(key, true):
			if site.id == field.opening.id and not with_opening: continue
			if accept.call(site): return site
	return {}

## The `index`th site (0 = nearest) whose definition id starts with `prefix`.
static func by_definition(field: WorldField, prefix: String, index := 0, radius := 16) -> Dictionary:
	var seen := [0]
	return find(field, func(site: Dictionary) -> bool:
		if not str(site.get("definition_id", "")).begins_with(prefix): return false
		seen[0] += 1
		return seen[0] > index, radius)

## The `index`th roadside bunker entrance (0 = nearest).
static func bunker(field: WorldField, index := 0, radius := 30) -> Dictionary:
	var seen := [0]
	return find(field, func(site: Dictionary) -> bool:
		if site.placement != "roadside" or str(site.definition_id) not in POIConfig.GENERATION_IDS: return false
		seen[0] += 1
		return seen[0] > index, radius)

## The site with this stable id, such as "region:0,0:slot:connected0".
static func by_id(field: WorldField, id: String, radius := 24) -> Dictionary:
	return find(field, func(site: Dictionary) -> bool: return site.id == id, radius, Vector2i.ZERO, true)

## A pose `distance` metres out in front of the site's parking strip, on the
## ground and facing the building. Roadside sites face their access road.
static func approach(field: WorldField, site: Dictionary, distance := 35.0) -> Transform3D:
	var plan: SitePlan = site.plan
	var point := plan.parking + plan.front * distance
	var origin := Vector3(point.x, field.height_at(point.x, point.y), point.y)
	return Transform3D(Basis.looking_at(Vector3(-plan.front.x, 0, -plan.front.y)), origin)

## The nearest road centreline pose to a world XZ point, looking along the road.
static func road_pose(field: WorldField, point: Vector2) -> Transform3D:
	var road := field.road_query(point.x, point.y)
	if not road.has("id"): return Transform3D(Basis.IDENTITY, Vector3(point.x, field.height_at(point.x, point.y), point.y))
	for link: OpenRoad in field.locations.roads_in(Rect2(point, Vector2.ZERO).grow(float(road.distance) + 30.0)):
		if link.id != road.id: continue
		var pose := link.pose_at(float(road.station))
		pose.origin.y = field.height_at(pose.origin.x, pose.origin.z)
		return pose
	return Transform3D(Basis.IDENTITY, Vector3(point.x, field.height_at(point.x, point.y), point.y))

## Whether a person gets from the end of the road to the court in front of the door.
static func walkable(site: SitePlan, field: WorldField, player: CharacterBody3D, rv: Chassis) -> bool:
	const CELL := 0.4
	const HALF_WIDTH := 14.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = CylinderShape3D.new()
	query.shape.radius = 0.45
	query.shape.height = 0.8
	query.exclude = [player.get_rid(), rv.get_rid()]
	var space := player.get_world_3d().direct_space_state
	var length := site.connection.distance_to(site.door_court)
	var ahead := site.connection.direction_to(site.door_court)
	var open: Array[Vector2i] = [Vector2i.ZERO]
	var seen: Dictionary = {}
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		if seen.has(cell) or absf(cell.x * CELL) > HALF_WIDTH or cell.y < 0: continue
		seen[cell] = true
		if cell.y * CELL >= length: return true
		var point := site.connection + ahead * cell.y * CELL + ahead.orthogonal() * cell.x * CELL
		var at := Vector3(point.x, field.height_at(point.x, point.y) + 1.0, point.y)
		query.transform = Transform3D(Basis.IDENTITY, at)
		if space.intersect_shape(query, 8).any(func(hit: Dictionary) -> bool: return not RVConnection.is_rv(RVConnection.resolve(hit.collider))): continue
		for step_to: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]: open.append(cell + step_to)
	return false
