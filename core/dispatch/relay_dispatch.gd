extends RefCounted
class_name RelayDispatch
## Owns the quota and the derived demands for one world. Stations are
## {"id": String, "point": Vector2} records from RelayDirectory.
enum Bearing { N, NE, E, SE, S, SW, W, NW }
var world_seed: int
var origin: Vector2
var profile: DispatchProfile
var known_recipes: PackedStringArray
var second_id: String
var opening_id: String
var quota: DispatchQuota
var _demands: Dictionary[String, RelayDemand] = {}

func _init(seed_value: int, opening: Vector2, settings: DispatchProfile, recipes: PackedStringArray,
		second_station: String, home := "") -> void:
	world_seed = seed_value
	origin = opening
	profile = settings
	known_recipes = recipes
	second_id = second_station
	opening_id = home
	quota = DispatchQuota.new(settings, opening)

func authorized(recipe_id: String) -> bool:
	return quota.served() >= profile.unlocked_at(recipe_id)

## The recipe opened by the latest repair or delivery, made at this station, or "".
func just_unlocked(station_id: String) -> String:
	# A delivery after a repair does not count again.
	if quota.repaired.has(station_id) and quota.completed.has(station_id): return ""
	for id in profile.unlocks:
		if profile.unlocked_at(id) == quota.served(): return id
	return ""

## Whether a station has one of the extras that only some have, fixed by the seed.
func rolls(id: String, extra: String, chance: float) -> bool:
	return RelayDemand.random_for(world_seed, id, extra).randf() < chance

func demand(station: Dictionary) -> RelayDemand:
	var id: String = station.id
	if not _demands.has(id):
		_demands[id] = RelayDemand.create(world_seed, id, origin.distance_to(station.point),
			known_recipes, profile, id == second_id, id == opening_id)
	return _demands[id]

## North is -Z, matching RegionPlanner keys that grow east and north.
static func bearing(from: Vector2, to: Vector2) -> Bearing:
	var delta := to - from
	var angle := fposmod(atan2(delta.x, -delta.y), TAU)
	return (roundi(angle / (TAU / 8.0)) % 8) as Bearing

## Stage two places this one supply on the previous driver.
func opening_item() -> String:
	return demand({"id": opening_id, "point": origin}).item

## Stations the player has repaired or delivered to since leaving the opening one.
func reached() -> Array[String]:
	var ids: Array[String] = []
	for id: String in quota.completed.keys() + quota.repaired.keys():
		if id != opening_id and id not in ids: ids.append(id)
	return ids

## The supervisor's list: the nearest stations that still take a delivery. The second
## station leads it until the player has gone to another one instead.
func board(stations: Array[Dictionary], rv_point: Vector2) -> Array[Dictionary]:
	var second_first := reached().all(func(id: String) -> bool: return id == second_id)
	var open: Array[Dictionary] = []
	for station in stations:
		if quota.completed.has(station.id): continue
		var distance := rv_point.distance_to(station.point)
		if distance > profile.list_radius: continue
		open.append({"station": station, "distance": distance})
	open.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if second_first and (a.station.id == second_id) != (b.station.id == second_id): return a.station.id == second_id
		return a.distance < b.distance or (a.distance == b.distance and a.station.id < b.station.id))
	var result: Array[Dictionary] = []
	for entry in open.slice(0, profile.list_size):
		var station: Dictionary = entry.station
		var need := demand(station)
		var row := need.listed(quota.revealed.has(station.id), quota.repaired.has(station.id))
		row.merge({"id": station.id, "point": station.point, "distance": entry.distance,
			"bearing": bearing(rv_point, station.point)})
		result.append(row)
	return result
