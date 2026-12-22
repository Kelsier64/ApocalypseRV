extends RefCounted
class_name RelayGrounds
## What stays open around one relay station: the building, a turning court at
## the door and the drive to the road. Plants reclaim the rest of its clearing.
## Local coordinates are the site's: x along the facade, y (Vector2) out of the
## door. Grading, road routing and spawn exclusions never read this.

## Clear radius in front of the door, enough for the RV to turn around.
const COURT := 15.0
const DRIVE := 8.0
## Distance from the station within which its reserved ground may be planted.
const REACH := 150.0
## Facade cassettes, piers and ground equipment project this far off the mass.
const FACADE := 2.4
## Clear strip in front of the door, spanning the portal.
const PORTAL := Vector2(14.0, 16.0)
## Right-hand limit, from the middle of the door, of the way in that growth
## over a dead station's door must leave open.
const PATH_RIGHT := 1.0

var site: SitePlan
var plan: Dictionary
## Middle of the door on the front face of the building.
var door: Vector2
var court: Vector2
var _walls: Array[Rect2] = []

func _init(data: SitePlan) -> void:
	site = data
	plan = MegashelterPlan.generate(site.spawn_data().seed)
	door = Vector2(plan.access_point.x, float(plan.depth) * 0.5)
	court = door + Vector2(0, COURT + 4.0)
	for volume: AABB in plan.volumes:
		_walls.append(Rect2(volume.position.x, volume.position.z, volume.size.x, volume.size.z))

func local(point: Vector2) -> Vector2:
	var delta := point - Vector2(site.building.origin.x, site.building.origin.z)
	return Vector2(delta.dot(site.right), delta.dot(site.front))

func world(at: Vector2) -> Vector2:
	return Vector2(site.building.origin.x, site.building.origin.z) + site.right * at.x + site.front * at.y

## Metres from the facade; negative inside the building.
func wall(at: Vector2) -> float:
	var best := INF
	for rect in _walls: best = minf(best, _outside(rect, at))
	return best - FACADE

## Metres from the paved court and drive; negative on them.
func paving(at: Vector2) -> float:
	var exit := Vector2(0, site.footprint.end.y)
	var drive := at.distance_to(Geometry2D.get_closest_point_to_segment(at, court, exit)) - DRIVE * 0.5
	var portal := _outside(Rect2(door.x - PORTAL.x * 0.5, door.y, PORTAL.x, PORTAL.y), at)
	return minf(minf(at.distance_to(court) - COURT, drive), portal)

## Metres from anything that stays open; negative inside it.
func gap(at: Vector2) -> float:
	return minf(wall(at), paving(at))

func fits(point: Vector2, margin: float, wall_margin: float) -> bool:
	var at := local(point)
	return paving(at) >= margin and wall(at) >= wall_margin

## Young growth against the walls, full-sized forest further out.
func vigor(point: Vector2) -> float:
	return lerpf(0.42, 1.0, smoothstep(4.0, 15.0, wall(local(point))))

## Extra undergrowth that hides the clearing even where the biome is bare.
func thicket(at: Vector2) -> float:
	return maxf(1.0 - smoothstep(6.0, 28.0, wall(at)), 0.75 * (1.0 - smoothstep(1.0, 14.0, paving(at))))

static func _outside(rect: Rect2, at: Vector2) -> float:
	var delta := (at - rect.get_center()).abs() - rect.size * 0.5
	return maxf(delta.x, delta.y) if maxf(delta.x, delta.y) <= 0.0 else delta.max(Vector2.ZERO).length()
