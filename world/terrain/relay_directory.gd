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
