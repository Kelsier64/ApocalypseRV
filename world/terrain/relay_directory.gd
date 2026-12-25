extends RefCounted
class_name RelayDirectory
## Relay stations of a WorldField as plain records for RelayDispatch.

static func stations(field: WorldField, point: Vector2, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for data in field.locations.relays(point, radius):
		var origin: Vector3 = (data.building as Transform3D).origin
		var at := Vector2(origin.x, origin.z)
		if at.distance_to(point) <= radius: result.append({"id": data.id, "point": at, "frequency": SurveyAntenna.frequency_of(data.plan)})
	return result

## One relay by its id, or an empty record for any other site.
static func station(field: WorldField, id: String) -> Dictionary:
	var key: Variant = region_key(id)
	if key == null: return {}
	var plan := field.locations.relay(field.regions.plan(key))
	if plan == null: return {}
	return {"id": id, "point": Vector2(plan.building.origin.x, plan.building.origin.z), "frequency": SurveyAntenna.frequency_of(plan)}

static func region_key(id: String) -> Variant:
	var parts := id.split(":")
	if parts.size() != 4 or parts[0] != "region" or parts[3] != "relay": return null
	var xy := parts[1].split(",")
	return Vector2i(xy[0].to_int(), xy[1].to_int()) if xy.size() == 2 else null

## The letter and digit the network calls a station by. They repeat only every
## 24 by 10 relay groups, so no two stations on one list share a code.
const LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ"
static func code(id: String, profile: WorldProfile) -> String:
	var key: Variant = region_key(id)
	if key == null: return ""
	var group := Vector2i((Vector2(key) / profile.relay_group_side).floor())
	return "%s%d" % [LETTERS[posmod(group.x * 7 + 9, LETTERS.length())], posmod(group.y * 3 + 7, 10)]

## The building family of a station. Families are dealt over the relay groups so
## that none of a group's eight neighbours repeats it; the world seed deals them.
static func silhouette(world_seed: int, key: Vector2i, profile: WorldProfile) -> int:
	var group := Vector2i((Vector2(key) / profile.relay_group_side).floor())
	var random := RandomNumberGenerator.new()
	random.seed = ("%d:relay:silhouette" % world_seed).hash()
	var order := range(MegashelterPlan.FAMILIES.size())
	for index in range(order.size() - 1, 0, -1):
		var other := random.randi_range(0, index)
		var swap: int = order[index]
		order[index] = order[other]
		order[other] = swap
	return order[posmod(group.x + group.y * 2, order.size())]

## The old survey record a repaired station still holds: {id, point, name} of sites around it.
## Every place exists; the kind on file is sometimes wrong. Empty when the station has none.
static func survey_record(field: WorldField, id: String, profile: DispatchProfile) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var station := station(field, id)
	var random := RelayDemand.random_for(field.world_seed, id, "record")
	if station.is_empty() or random.randf() >= profile.record_chance: return result
	var reach := Vector2.ONE * profile.record_radius
	var a := field.regions.at(station.point - reach)
	var b := field.regions.at(station.point + reach)
	var kinds := PackedStringArray()
	for x in range(mini(a.x, b.x), maxi(a.x, b.x) + 1):
		for y in range(mini(a.y, b.y), maxi(a.y, b.y) + 1):
			for site in field.locations.plan(Vector2i(x, y)):
				var at := Vector2(site.building.origin.x, site.building.origin.z)
				if site.definition.survey_name.is_empty() or at.distance_to(station.point) > profile.record_radius: continue
				result.append({"id": site.id, "point": at, "name": site.definition.survey_name})
				if site.definition.survey_name not in kinds: kinds.append(site.definition.survey_name)
	result.sort_custom(func(one: Dictionary, two: Dictionary) -> bool: return one.id < two.id)
	kinds.sort()
	while result.size() > profile.record_sites: result.remove_at(random.randi_range(0, result.size() - 1))
	for entry in result:
		var wrong := random.randf() < profile.record_error
		var step := random.randi_range(1, maxi(1, kinds.size() - 1))
		if wrong: entry.name = kinds[(kinds.find(entry.name) + step) % kinds.size()]
	return result

static func opening_point(field: WorldField) -> Vector2:
	return (field.opening.plan as SitePlan).center

## The relay nearest the opening, which starts abandoned so the first quota
## teaches crafting a battery, direction finding and repair.
static func tutorial_id(field: WorldField, profile: DispatchProfile) -> String:
	var opening := opening_point(field)
	var best := ""
	var best_distance := INF
	for station in stations(field, opening, profile.tutorial_radius):
		var distance := opening.distance_to(station.point)
		if distance < best_distance:
			best = station.id
			best_distance = distance
	return best

static func known_recipes() -> PackedStringArray:
	var result := PackedStringArray()
	for recipe in RecipeCatalog.all(): result.append(recipe.recipe_id)
	return result

static func dispatch(field: WorldField, profile: DispatchProfile) -> RelayDispatch:
	return RelayDispatch.new(field.world_seed, opening_point(field), profile, known_recipes(),
		tutorial_id(field, profile))
