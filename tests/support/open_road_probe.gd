extends RefCounted
## Seeded road frames for tests that once read the highway at a distance.
## A frame looks along the road; basis.x points across it.

## A frame on the longest bridge-free road of `kind` near the origin, where
## the ground `clear` metres to the side is at least `clear` / 2 from any road.
static func frame(field: WorldField, clear := 0.0, kind := OpenRoad.Kind.TRUNK, reach := 2400.0) -> Transform3D:
	var roads := field.locations.roads_in(Rect2(-reach, -reach, reach * 2.0, reach * 2.0))
	roads = roads.filter(func(road: OpenRoad) -> bool: return road.kind == kind)
	roads.sort_custom(func(a: OpenRoad, b: OpenRoad) -> bool: return a.along[-1] > b.along[-1])
	for road: OpenRoad in roads:
		var length: float = road.along[-1]
		for step in range(1, 20):
			var s := length * step / 20.0
			if not road.clear_of_crossings(s, 30.0): continue
			var pose := road.pose_at(s)
			pose.origin.y = field.height_at(pose.origin.x, pose.origin.z)
			if clear <= 0.0: return pose
			var open := true
			for side in [-1.0, 1.0]:
				var point: Vector3 = pose.origin + pose.basis.x * clear * side
				if float(field.road_query(point.x, point.z).distance) < clear * 0.5: open = false
			if open: return pose
	return Transform3D(Basis.IDENTITY, Vector3.INF)
