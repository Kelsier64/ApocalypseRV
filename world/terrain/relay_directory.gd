extends RefCounted
class_name RelayDirectory
## Relay stations of a WorldField as plain records for RelayDispatch.

static func stations(field: WorldField, point: Vector2, radius: float) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for data in field.locations.relays(point, radius):
		var origin: Vector3 = (data.building as Transform3D).origin
		var at := Vector2(origin.x, origin.z)
		if at.distance_to(point) <= radius: result.append({"id": data.id, "point": at})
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
