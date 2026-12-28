extends RefCounted
class_name RelayHaze
## Haze that lies where the road to a relay station ends, so the walk to the door
## never shows the building from afar. It belongs to the place: the weather, its
## fog level, the generated world and the saves know nothing of it.

## A camera this far from the last lookup asks the planner again.
const LOOKUP := 16.0
## Samples along the walk and to either side of it that decide how wooded it is.
const STEPS := 5
const SIDE := 24.0

## 0 away from every walk, 1 on it, at the last sampled point.
var amount := 0.0
## 0 on open ground, 1 where trees already break up the view.
var forest := 0.0
var _field: WorldField
var _from := Vector2.INF
var _sites: Array[SitePlan] = []
var _wooded: Dictionary[String, float] = {}

func clear() -> void:
	amount = 0.0
	forest = 0.0

func sample(field: WorldField, point: Vector2, profile: WorldAtmosphereProfile) -> void:
	clear()
	var reach := maxf(profile.relay_fade.x, profile.relay_fade.y)
	if field != _field:
		_field = field
		_from = Vector2.INF
		_wooded.clear()
	if _from.distance_to(point) > LOOKUP or not _from.is_finite():
		_from = point
		_sites.clear()
		for station in field.locations.relays(point, reach + SitePlanner.MAX_WALK + LOOKUP):
			var site: SitePlan = station.plan
			if site.walk > 0.0 and site.walk_distance(point) < reach + LOOKUP: _sites.append(site)
	for site in _sites:
		var near := 1.0 - smoothstep(profile.relay_fade.x, reach, site.walk_distance(point))
		if near <= amount: continue
		amount = near
		if not _wooded.has(site.id): _wooded[site.id] = trees_along(field, site)
		forest = smoothstep(profile.relay_forest_trees.x, profile.relay_forest_trees.y, _wooded[site.id])

## Mean chance of a trunk around a station's walk. One value per station, so the
## haze does not breathe while the player passes from a stand into a clearing.
static func trees_along(field: WorldField, site: SitePlan) -> float:
	var side := site.door_court.direction_to(site.connection).orthogonal() * SIDE
	var sum := 0.0
	for i in STEPS:
		var middle := site.door_court.lerp(site.connection, float(i) / (STEPS - 1))
		for at: Vector2 in [middle - side, middle, middle + side]: sum += field.tree_chance(at)
	return sum / (STEPS * 3)
