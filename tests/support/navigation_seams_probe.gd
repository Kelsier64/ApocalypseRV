extends RefCounted
## Samples every loaded tile border for ground that is walkable on both sides
## but cut, or joined only by a detour, on a navigation map.
const Route := preload("res://enemies/slender_speaker/slender_speaker_route.gd")
## Distance to either side of the border, and between samples along it.
const REACH := 0.7
const SPACING := 2
const DETOUR := 5.0

static func measure(generator: WorldGenerator, map: RID) -> Dictionary:
	var side := generator.profile.chunk_length
	var result := {"crossings": 0, "cut": 0, "first": Vector3.INF}
	for entry in generator.active_chunks:
		for step: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
			if not generator.active_chunks.any(func(other): return other.key == entry.key + step): continue
			var rect: Rect2 = entry.bounds
			for along in range(4, int(side) - 3, SPACING):
				var border := Vector3(rect.end.x, 0, rect.position.y + along) if step.x else Vector3(rect.position.x + along, 0, rect.position.y)
				var across := Vector3.RIGHT if step.x else Vector3.FORWARD
				var ends: Array[Vector3] = []
				for offset: float in [-REACH, REACH]:
					var point := border + across * offset
					point.y = generator.field.height_at(point.x, point.z)
					var surface := Route.surface(map, point)
					if (surface - point).slide(Vector3.UP).length() < 0.05: ends.append(surface)
				if ends.size() < 2: continue
				result.crossings += 1
				var path := NavigationServer3D.map_get_path(map, ends[0], ends[1], true)
				var length := 0.0
				for i in range(1, path.size()): length += (path[i] - path[i - 1]).slide(Vector3.UP).length()
				if path.is_empty() or path[-1].distance_to(ends[1]) > 0.5 or length > DETOUR:
					result.cut += 1
					if result.cut == 1: result.first = border
	return result
