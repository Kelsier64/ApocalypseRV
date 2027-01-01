extends RefCounted
class_name RelayOpening
## A relay always has a graded road to its outpost. Every published arm joins
## that local network. Only reciprocal arms actually meet at the border.
## Limit the detour for the first drive, not the outward search for a pair.
const MAX_BORDERS := 4
static var _cache := {}
static var _lock := Mutex.new()


static func choose(field: WorldField) -> Array[Vector2i]:
	var p := field.profile
	var staged := p.opening_pair()
	if not staged.is_empty(): return staged
	# Independent scanners and terrain workers share only the immutable keys.
	var key := [field.world_seed, p.get_script(), p.region_size, p.relay_group_side, p.wilderness_share,
		p.trunk_share, p.connected_density, p.wild_density, p.biome_tag]
	_lock.lock()
	if not _cache.has(key):
		if _cache.size() >= SitePlanner.LIMIT: _cache.erase(_cache.keys()[0])
		_cache[key] = search(WorldField.new(field.world_seed, p))
	var pair: Array[Vector2i] = _cache[key]
	_lock.unlock()
	return pair


static func search(field: WorldField) -> Array[Vector2i]:
	var regions := field.regions
	var ring := 0
	while true:
		ring += 1
		for x in range(-ring, ring + 1):
			for y in range(-ring, ring + 1):
				if maxi(absi(x), absi(y)) != ring: continue
				var key := Vector2i(x, y)
				if regions.relay_key(key) != key: continue
				var home := field.locations.relay(regions.plan(key))
				# A broken drive reserves both the walk and the turning circle.
				# The tower has an unfogged halo and must be inside the initial window.
				var at := Vector2(home.building.origin.x, home.building.origin.z)
				if home.walk <= 0 or home.parking.distance_to(at) >= WorldField.DISPATCH.leave_radius: continue
				var candidates := RelayDirectory.stations(field, home.parking, SignalSurvey.RANGE)
				candidates.sort_custom(func(a, b): return home.parking.distance_squared_to(a.point) < home.parking.distance_squared_to(b.point))
				for station in candidates:
					if station.id == home.id or not receives(home.parking, station): continue
					var target: Vector2i = RelayDirectory.region_key(station.id)
					if not route(field, key, target).is_empty() and clear_signal(field, home, station): return [key, target]
	return []


static func receives(park: Vector2, station: Dictionary, sources := []) -> bool:
	var survey := SignalSurvey.new()
	survey.frequency = station.frequency
	survey.azimuth = snappedf(rad_to_deg(Vector2.UP.angle_to(station.point - park)), SignalSurvey.BEARING_STEP)
	var frame := survey.sample([station] if sources.is_empty() else sources, park, 0.0, "")
	return frame.locked and frame.followed == station.id


## Sample the occupied channel before assigning either role. Calling the
## dispatch network here would ask for the opening while we are choosing it.
static func clear_signal(field: WorldField, home: SitePlan, station: Dictionary) -> bool:
	var park := home.parking
	var sources := []
	for relay in RelayDirectory.stations(field, park, SignalSurvey.BROADCAST_RANGE):
		if absi(relay.frequency - station.frequency) > SignalSurvey.LOCK_TOLERANCE: continue
		if relay.id == home.id or (relay.id != station.id and RelayDemand.rolled_state(
				field.world_seed, relay.id, WorldField.DISPATCH, false) == RelayDemand.State.ONLINE):
			relay.range = SignalSurvey.BROADCAST_RANGE
		sources.append(relay)
	for site in field.locations.tuned_sites(park, station.frequency):
		var pos := site.building.origin
		sources.append({"point": Vector2(pos.x, pos.z), "frequency": SurveyAntenna.frequency_of(site), "id": site.id})
	return receives(park, station, sources)


## Regional roads are trees. Each branch ends on an existing sampled point,
## and reciprocal arms share their first point. Walk only the selected arms.
static func drive_length(field: WorldField) -> float:
	var path := route(field, RelayDirectory.region_key(field.opening.id), RelayDirectory.region_key(field.opening.second_id))
	var edges := {}
	for i in path.size():
		var network := field.locations.network(path[i])
		var links := network.local.duplicate()
		if i > 0: links.append(network.arms[path[i - 1]])
		if i + 1 < path.size(): links.append(network.arms[path[i + 1]])
		for link: OpenRoad in links:
			# The spline's final lerp can round a junction to a neighbouring
			# float. Rejoin the original centreline sample within two centimetres.
			var join := link.points[-1]
			if link != links[0] and not edges.has(join):
				for key: Vector2 in edges:
					if key.distance_to(join) < 0.02:
						join = key
						break
			for j in range(1, link.points.size()):
				var a := link.points[j - 1]
				var b := join if j == link.points.size() - 1 else link.points[j]
				if not edges.has(a): edges[a] = []
				if not edges.has(b): edges[b] = []
				edges[a].append(b)
				edges[b].append(a)
	var start: Vector2 = field.opening.plan.connection
	var end := field.locations.relay(field.regions.plan(path[-1])).connection
	var distance := {start: RelayGrounds.COURT} # Include the turn back onto the road.
	var queue := [start]
	for point: Vector2 in queue:
		if point == end: return distance[point]
		for next: Vector2 in edges[point]:
			if distance.has(next): continue
			distance[next] = distance[point] + point.distance_to(next)
			queue.append(next)
	push_error("Disconnected opening route")
	return INF


static func route(field: WorldField, start: Vector2i, target: Vector2i) -> Array[Vector2i]:
	var queue := [start]
	var depth := {start: 0}
	var parent := {}
	for key: Vector2i in queue:
		var steps: int = depth[key] + 1
		var roads := field.locations.network(key)
		for neighbour in roads.arms:
			if depth.has(neighbour): continue
			var gap := (target - neighbour).abs()
			if steps + gap.x + gap.y > MAX_BORDERS: continue
			if not field.locations.network(neighbour).arms.has(key): continue
			parent[neighbour] = key
			if neighbour == target:
				var path: Array[Vector2i] = [target]
				while path[0] != start: path.push_front(parent[path[0]])
				return path
			depth[neighbour] = steps
			queue.append(neighbour)
	return []
