extends RefCounted
class_name OverprintBed
## Finds where a bunker's Overprint sleeps at first: on the deepest floor, with its whole
## body clear of every doorway, and as far out of sight as the rooms allow from the
## doorway the player arrives through. Hiding matters more than finding a dark room,
## because PoiInterior.hide_bed() puts out the lamps of a lit one.

const Placement := preload("res://world/instances/interior_content_placement.gd")
## No part of the sleeping body lies closer than this to the middle of a doorway in use.
## Where no room allows that, at least the line down its middle keeps the distance.
const DOOR_GAP := 2.5
## Where someone looks in from: distances in front of a doorway, and steps to its sides.
const LOOK_FROM: Array[float] = [1.0, 2.5, 5.0]
const LOOK_ASIDE: Array[float] = [-0.9, 0.0, 0.9]
const EYE_HEIGHT := 1.6
const BODY_HEIGHT := 1.2
## What being seen from the room's other doorways counts, against the one they arrive through.
const OTHER_DOORS := 0.25
## Beds this close in how much they show are equally good, so the seed decides.
const VARIETY := 0.1
const LIT := 0.05
const CRAMPED := 0.05
## Beds whose body is laid out before the best of them is taken.
const TRIES := 40

var _interior: PoiInterior
var _space: PhysicsDirectSpaceState3D
var _walls := PhysicsRayQueryParameters3D.new()
var _spine := OverprintSpine.new()

func _init(interior: PoiInterior) -> void:
	_interior = interior
	_space = interior.get_world_3d().direct_space_state
	# Furniture has gaps and low tops, so only walls count as cover.
	var furniture: Array[RID] = []
	for body in Overprint.furniture(interior): furniture.append(body.get_rid())
	_walls.collision_mask = 1
	_walls.exclude = furniture
	_spine.set_probe(1, [], furniture)
	var solid := OverprintVisual.end_of(Overprint.first_size(int(interior.layout.seed), preload("res://enemies/overprint/overprint_settings.tres").largest_start))
	_spine.doorways = Overprint.doorway_middles(Overprint.doorways(interior))
	_spine.set_length(solid, OverprintVisual.trail_of(solid))

## The bed for this layout seed, or null where the deepest floor has no room for one.
func find() -> Variant:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("overprint:bed:%d" % int(_interior.layout.seed)).hash()
	var placement := Placement.new(_interior, rng)
	var deepest := InteriorLayout.floor_count(_interior.layout) - 1
	var choices: Array[Dictionary] = []
	for index in range(1, _interior.rooms.size()):
		var room := _interior.rooms[index]
		if _interior.floor_at(room.global_position) != deepest or _interior.flood_in(index) != null or room.room_id == &"stairs": continue
		var doors := doorways_into(index)
		if doors.is_empty(): continue
		for bounds: AABB in [Overprint.BED, Overprint.TIGHT_BED]:
			var cost := (0.0 if BunkerLighting.is_dark(room) else LIT) + (CRAMPED if bounds == Overprint.TIGHT_BED else 0.0)
			for quarter in 4:
				var turn := Transform3D(Basis(Vector3.UP, quarter * PI / 2.0), Vector3.ZERO)
				for pose in placement.floor_poses(index, turn * bounds):
					var bed := pose * turn
					var body := _corners(bed * bounds, room.global_position.y)
					if gap(body, doors) < DOOR_GAP: continue
					choices.append({"bed": bed, "doors": doors, "cost": cost, "rank": shown(body, doors) + cost + rng.randf() * VARIETY})
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank < b.rank)
	# The body is longer than its bed and coils up in it, so it is laid out in full before it counts.
	var clear: Array[Dictionary] = []
	var close: Array[Dictionary] = []
	for i in choices.size():
		if i >= TRIES and not clear.is_empty(): break
		var choice := choices[i]
		_spine.lay(_space, choice.bed.origin, -choice.bed.basis.z)
		var body := _spine.outline()
		var beds := clear if gap(body, choice.doors) >= DOOR_GAP else close
		if beds == close and gap(_spine.points, choice.doors) < DOOR_GAP: continue
		if not placement.can_approach(choice.bed.origin, 0.55): continue
		# In a cramped room the way in matters more than the view.
		choice.rank = shown(body, choice.doors) + choice.cost if beds == clear else -gap(body, choice.doors)
		beds.append(choice)
	for beds: Array[Dictionary] in [clear, close]:
		beds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.rank < b.rank)
		for choice in beds:
			_spine.reset(_space, choice.bed.origin, -choice.bed.basis.z)
			if gap(_spine.outline() if beds == clear else _spine.points, choice.doors) >= DOOR_GAP: return choice.bed
	return null

## The doorways in use of a room, the one on the way from the entrance first, each with
## its middle and the places outside from which someone can look in.
func doorways_into(index: int) -> Array[Dictionary]:
	var room := _interior.rooms[index]
	var doors: Array[Dictionary] = []
	for socket: PoiDoorSocket in room.get_node("DoorSockets").get_children():
		if not InteriorLayout.used(_interior.layout, index, str(socket.socket_id)): continue
		var pose := room.global_transform * room.socket_transform(socket)
		var eyes := PackedVector3Array()
		for aside in LOOK_ASIDE:
			var threshold := pose * Vector3(aside, 0.0, 0.0)
			threshold.y = room.global_position.y + EYE_HEIGHT
			for distance in LOOK_FROM:
				var eye := threshold - pose.basis.z.normalized() * distance
				if _sees(threshold, eye): eyes.append(eye)
		doors.append({"at": pose.origin, "eyes": eyes})
	var map := _interior.navigation.get_navigation_map()
	var way := NavigationServer3D.map_get_path(map, _interior.navigation_anchor(0), _interior.navigation_anchor(index), true)
	var entered := _entry(way, index)
	doors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.at.distance_squared_to(entered) < b.at.distance_squared_to(entered))
	return doors

## Where a route last comes into the room it ends in.
func _entry(way: PackedVector3Array, index: int) -> Vector3:
	for i in range(way.size() - 1, 0, -1):
		var steps := maxi(1, ceili(way[i].distance_to(way[i - 1]) / 0.25))
		for step in range(1, steps + 1):
			var point := way[i].lerp(way[i - 1], float(step) / steps)
			if not _interior.room_contains(index, point + Vector3.UP * 0.3): return point
	return way[0] if not way.is_empty() else _interior.navigation_anchor(0)

## The shortest way over the floor from any of these points to the middle of a doorway.
static func gap(body: PackedVector3Array, doors: Array[Dictionary]) -> float:
	var least := INF
	for door in doors:
		for point in body: least = minf(least, (point - door.at).slide(Vector3.UP).length())
	return least

## How much of a body shows from outside the room, from 0 for nothing.
func shown(body: PackedVector3Array, doors: Array[Dictionary]) -> float:
	var others := 0.0
	for i in range(1, doors.size()): others = maxf(others, seen_from(body, doors[i]))
	return seen_from(body, doors[0]) + others * OTHER_DOORS

## Share of these points in sight of someone in front of a doorway.
func seen_from(body: PackedVector3Array, door: Dictionary) -> float:
	var hits := 0
	for point in body:
		for eye: Vector3 in door.eyes:
			if not _sees(eye, point + Vector3.UP * BODY_HEIGHT): continue
			hits += 1
			break
	return float(hits) / body.size()

func _sees(from: Vector3, to: Vector3) -> bool:
	_walls.from = from
	_walls.to = to
	return _space.intersect_ray(_walls).is_empty()

func _corners(area: AABB, ground: float) -> PackedVector3Array:
	var points := PackedVector3Array()
	for x: float in [0.1, 0.5, 0.9]:
		for z: float in [0.1, 0.5, 0.9]:
			points.append(Vector3(area.position.x + area.size.x * x, ground, area.position.z + area.size.z * z))
	return points
