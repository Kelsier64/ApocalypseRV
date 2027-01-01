class_name PlayerNavigation
extends RefCounted
## What each Field Terminal in the backpack knows about the way back. It runs while the
## terminal is stowed too, so walking with a flashlight leaves no gap in the trail.

## The RV's position and surveyed ground reach a terminal within this distance of it.
const LINK := SurveyTablet.LINK
const SAMPLE_SECONDS := 0.25
const TRAIL_STEP := 3.0
const TRAIL_LIMIT := 1500
## A longer jump between samples is a new body or another carrier, not a walk.
const TRAIL_BREAK := 40.0
## Driving this far ends the walk the trail belongs to.
const DEPARTED := 20.0

class Record:
	var rv := Vector2.INF
	var rv_heading := 0.0
	var live := false ## The RV is in range, so its marker is current.
	var terrain := {} ## The receiver's tiles. Read only, shared with its tablets.
	var trail := PackedVector2Array()
	var revision := 0
	var _parked := Vector2.INF

	func sync(vehicle: Chassis) -> void:
		var linked := vehicle != null
		if linked != live: revision += 1
		live = linked
		if not linked: return
		var at := PlayerNavigation.flat(vehicle.global_position)
		var heading := PlayerNavigation.heading_of(vehicle)
		if not rv.is_finite() or rv.distance_to(at) > 0.1 or absf(angle_difference(rv_heading, heading)) > 0.01:
			rv = at
			rv_heading = heading
			revision += 1
		var ground := PlayerNavigation.surveyed(vehicle)
		if not ground.is_empty() and not is_same(ground, terrain):
			terrain = ground
			revision += 1

	func walk(at: Vector2) -> void:
		var gap := INF if trail.is_empty() else trail[-1].distance_to(at)
		if gap < TRAIL_STEP: return
		if gap > TRAIL_BREAK:
			trail.clear()
			_parked = rv
		if trail.size() >= TRAIL_LIMIT: trail.remove_at(0)
		trail.append(at)
		revision += 1

	func ride(at: Vector2) -> void:
		if not _parked.is_finite(): _parked = at
		if trail.is_empty() or at.distance_to(_parked) <= DEPARTED: return
		trail.clear()
		_parked = Vector2.INF
		revision += 1

## The last outdoor pose. An interior is another world, so the map waits at its entrance.
var at := Vector2.INF
var heading := 0.0
var outdoors := false
var aboard := false
var _records := {}
var _wait := 0.0

static func flat(point: Vector3) -> Vector2:
	return Vector2(point.x, point.z)

## Clockwise from north, like the tablet.
static func heading_of(node: Node3D) -> float:
	var front := -node.global_basis.z
	return Vector2.UP.angle_to(Vector2(front.x, front.z))

static func surveyed(vehicle: Chassis) -> Dictionary:
	for device in vehicle.get_equipment():
		if device is SurveyAntenna and not device.terrain.is_empty(): return device.terrain
	return {}

func record(id: String) -> Record:
	return _records.get_or_add(id, Record.new())

func refresh() -> void:
	_wait = 0.0

func advance(actor: CharacterBody3D, delta: float) -> void:
	outdoors = not actor.get_parent() is PoiInterior
	if outdoors:
		at = flat(actor.global_position)
		heading = heading_of(actor)
	_wait -= delta
	if _wait > 0.0: return
	_wait = SAMPLE_SECONDS
	var carried: Array[Record] = []
	for item: Dictionary in actor.inventory.items:
		if item.get("scene_path", "") == FieldTerminal.SCENE: carried.append(record(item.state.id))
	if carried.is_empty(): return
	var vehicle := _vehicle_near(actor) if outdoors else null
	var carrier := PlayerSanity.vehicle_around(actor) if outdoors else null
	aboard = carrier != null
	for known in carried:
		known.sync(vehicle)
		if not outdoors: continue
		if aboard: known.ride(flat(carrier.global_position))
		else: known.walk(at)

static func _vehicle_near(actor: CharacterBody3D) -> Chassis:
	var found: Chassis
	var distance := LINK
	for rv in actor.get_tree().get_nodes_in_group(Groups.RV):
		if not rv is Chassis or not WorldEntities.same_world(actor, rv): continue
		var gap := actor.global_position.distance_to(rv.global_position)
		if gap > distance: continue
		found = rv
		distance = gap
	return found
