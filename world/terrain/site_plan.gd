extends RefCounted
class_name SitePlan
## Immutable after planning. The dictionary adapter ends at the shared highway
## spawner, actor and navigation APIs. No stage-3 randomness uses a row index.
const INTERIOR_VERSION := 1
const LOOT_VERSION := 1
const ENCOUNTER_VERSION := 1
const FLAT := 5.0 # also covers the diagonal of a 3 m terrain cell
const FADE := 14.0
var id: String
var world_seed: int
var definition: PoiDefinition
var access: PoiDefinition.Access
var state := &"intact"
var role: PoiDefinition.Role
var building: Transform3D
var footprint: Rect2
var center: Vector2
var right: Vector2
var front: Vector2
var parking: Vector2
var connection: Vector2
## A walk moves connection and parking to the road end, leaving the lot intact.
var walk := 0.0
var perimeter := {} ## What a staged scene picked for the way in to a relay, from WorldProfile.relay_perimeter.
var door_court: Vector2
var bounds: AABB
var family := -1 ## A relay's silhouette in MegashelterPlan.FAMILIES; the planner sets it.
var staged_seed := -1 ## Building seed a scene picked by hand, from WorldProfile.relay_seed.

static func random_for(seed_value: int, identity: String, domain: String, version: int) -> RandomNumberGenerator:
	var random := RandomNumberGenerator.new()
	random.seed = ("%d:%s:%s:%d" % [seed_value, identity, domain, version]).hash()
	return random

func rng(domain: String, version: int) -> RandomNumberGenerator:
	return random_for(world_seed, id, domain, version)

func _init(seed_value: int, identity: String, data: PoiDefinition, mode: PoiDefinition.Access,
		root: Vector2, facing: Vector2, grade: float) -> void:
	world_seed = seed_value
	id = identity
	definition = data
	role = data.role
	access = mode
	front = facing.normalized()
	right = Vector2(front.y, -front.x)
	building = Transform3D(Basis(Vector3(right.x, 0, right.y), Vector3.UP, Vector3(front.x, 0, front.y)),
		Vector3(root.x, grade, root.y))
	var lot := data.site_bounds
	# The last strip in front is clear for a parked RV and its approach.
	var end := maxf(lot.end.z, data.building_bounds.end.z + 18.0)
	if mode == PoiDefinition.Access.FIXED: end = lot.end.z
	lot.size.z = end - lot.position.z
	footprint = Rect2(lot.position.x, lot.position.z, lot.size.x, lot.size.z)
	center = root + right * footprint.get_center().x + front * footprint.get_center().y
	parking = root + front * (end - 9.0)
	connection = root + front * end
	bounds = (building * lot).grow(FLAT)

func distance_to(point: Vector2) -> float:
	var delta := point - center
	var d := Vector2(absf(delta.dot(right)), absf(delta.dot(front))) - footprint.size * 0.5
	return maxf(d.x, d.y)

func walk_distance(point: Vector2) -> float:
	if walk <= 0.0: return INF
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, door_court, connection))

## Separating axes of the two oriented lots. Never use the navigation AABB
## as a placement veto. The planner includes the earthwork margin explicitly.
func overlaps(other: SitePlan, margin := 0.0) -> bool:
	var a := footprint.size * 0.5 + Vector2.ONE * margin
	var b := other.footprint.size * 0.5 + Vector2.ONE * margin
	for axis: Vector2 in [right, front, other.right, other.front]:
		var span := absf(axis.dot(right)) * a.x + absf(axis.dot(front)) * a.y
		span += absf(axis.dot(other.right)) * b.x + absf(axis.dot(other.front)) * b.y
		if absf(axis.dot(other.center - center)) >= span: return false
	return true

## Height, interpolation weight and reservation flag. The opening keeps
## the authored slab recess rather than lifting the garage floor to zero.
func grade_at(point: Vector2, source: WorldField, raw: float) -> Vector3:
	if access == PoiDefinition.Access.FIXED:
		var apron := source._starting_shelter_surface(point.x, point.y, raw) if definition.definition_id == &"starting_shelter" else source._orientation_shelter_surface(point.x, point.y, raw)
		return Vector3(apron.height, 1.0, float(apron.reserved))
	var distance := distance_to(point)
	return Vector3(building.origin.y, 1.0 - smoothstep(FLAT, FADE, distance), float(distance < FLAT))

func spawn_data() -> Dictionary:
	var seed_value: int = rng("interior", INTERIOR_VERSION).randi()
	if staged_seed >= 0: seed_value = staged_seed
	elif family >= 0: seed_value = MegashelterPlan.seed_for(seed_value, family)
	return {"id": id, "definition_id": str(definition.definition_id), "plan": self,
		"kind": "walk_in" if definition.kind == PoiDefinition.Kind.WALK_IN else "entrance",
		"placement": "off_road" if access == PoiDefinition.Access.WILD else "roadside",
		"building": building, "bounds": bounds, "seed": seed_value}
