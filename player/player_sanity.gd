class_name PlayerSanity
extends RefCounted
## Works out where the controlled player is and moves SAN by the rates that apply there.
## The bed has its own recovery and the white apparition its own loss.

const RATES: SanRates = preload("res://player/san_rates.tres")
const Perception := preload("res://core/apparition_perception.gd")
const SAMPLE_SECONDS := 0.25
## The daylight from which a corpse outdoors shows without a lamp.
const SEEING_DAYLIGHT := 0.3
## Above the pelvis of a body on the floor, clear of its own limbs.
const CORPSE_POINT := Vector3(0, 0.35, 0)

## What moves SAN now, as [reason, points per minute]. Falling is negative.
var causes: Array[Array] = []
var chased := false
var _wait := 0.0
var _seen := {}
var _fixtures := {} ## Whether a room has lamps of its own, by instance ID. Read only on a floor without power.

static func ceiling() -> float:
	return PlayerSurvival.MAX_SAN * RATES.safe_share

## Factor for random scares that are not monsters' own doing: 1 above zero SAN, higher from there down.
static func strange_event_rate(player: Node) -> float:
	var survival: PlayerSurvival = player.get("survival") if is_instance_valid(player) else null
	if survival == null or survival.san > 0.0: return 1.0
	return RATES.at_debt(RATES.strange_events, survival.san)

## Points per minute that apply now, with recovery stopped at its ceiling.
func rate(san: float) -> float:
	var total := 0.0
	for cause in causes:
		if cause[1] < 0.0 or san < ceiling(): total += cause[1]
	return total

func refresh() -> void:
	_wait = 0.0

func advance(actor: CharacterBody3D, delta: float) -> void:
	if not is_finite(delta) or delta <= 0.0: return
	_wait -= delta
	if _wait <= 0.0:
		_wait = SAMPLE_SECONDS
		assess(actor)
		_notice_corpses(actor)
	var survival: PlayerSurvival = actor.survival
	for cause in causes:
		var points: float = cause[1] * delta / 60.0
		if points > 0.0:
			if survival.san < ceiling(): actor.recover_san(minf(points, ceiling() - survival.san))
		elif cause[0] == "Chased":
			survival.drain_san(-points)
		elif survival.san > 0.0:
			# A place empties SAN and no more. Shocks go on into debt.
			survival.san = maxf(0.0, survival.san + points)

func assess(actor: CharacterBody3D) -> void:
	causes.clear()
	chased = _is_chased(actor)
	var place: Array = ["Rest chair", RATES.chair] if actor.sitting.active() else _place(actor)
	if place[1] <= 0.0 or not chased: causes.append(place)
	if chased: causes.append(["Chased", -RATES.chase])

func _place(actor: CharacterBody3D) -> Array:
	var interior := actor.get_parent() as PoiInterior
	if interior != null: return _indoors(actor, interior)
	var floors := ModularMegashelter.enclosing(actor)
	if floors != null and floors.station != null:
		if floors.station.room.shelters(actor.global_position): return _safe(actor, "Dispatch room")
		if floors.station.powered(): return ["Station with power", -RATES.calm]
		return ["Unlit station", -(RATES.bunker_dark if has_light(actor) else RATES.bunker_blind)]
	var clock := PlayerSleep.owning_clock(actor)
	var night := 1.0 - clock.daylight() if clock != null else 0.0
	var rv := vehicle_around(actor)
	if rv != null: return _in_vehicle(actor, rv, night)
	if night <= 0.0: return ["Daylight", -RATES.day]
	var lit := has_light(actor)
	return ["Night, with light" if lit else "Night, no light", -lerpf(RATES.day, RATES.night_lit if lit else RATES.night_dark, night)]

func _in_vehicle(actor: CharacterBody3D, rv: Chassis, night: float) -> Array:
	if is_instance_valid(actor.seated_in) and rv.road_speed() >= RATES.driving_speed:
		var lamps := rv.headlights_requested and rv.lamps_powered
		return ["Driving" if night <= 0.0 else ("Night drive" if lamps else "Night drive, lights off"),
			-lerpf(RATES.calm, RATES.night_drive if lamps else RATES.night_drive_dark, night)]
	if not cabin_lit(rv): return ["RV, cabin lights off", -lerpf(RATES.calm, RATES.night_cabin_dark, night)]
	if not shell_whole(rv): return ["RV, shell broken", -RATES.calm]
	return _safe(actor, "Lit RV")

## Restores up to the ceiling. Above it the place costs next to nothing.
func _safe(actor: CharacterBody3D, reason: String) -> Array:
	return [reason, RATES.safe_place if actor.survival.san < ceiling() else -RATES.calm]

func _indoors(actor: CharacterBody3D, interior: PoiInterior) -> Array:
	if interior.station != null and interior.station.powered():
		if interior.station.room.shelters(actor.global_position): return _safe(actor, "Dispatch room")
		return ["Station with power", -RATES.calm]
	var level := interior.floor_at(actor.global_position)
	var bunker := interior.profile_id == &"bunker"
	if bunker and level in interior.content.powered_floors: return ["Floor with power", -RATES.calm]
	var room := _room_at(actor, interior)
	if interior.station == null and room != null and not BunkerLighting.is_dark(room) and _has_fixtures(room):
		if not bunker: return ["Lit interior", -RATES.calm]
		return ["Lit room, floor without power", -RATES.bunker_lit_room]
	var lit := has_light(actor)
	return ["Unlit interior" if lit else "Unlit interior, no light",
		-(RATES.bunker_dark if lit else RATES.bunker_blind) - RATES.bunker_per_floor * level]

func _room_at(actor: CharacterBody3D, interior: PoiInterior) -> PoiRoom:
	var point := actor.global_position + Vector3.UP * 0.5
	for index in interior.rooms.size():
		if interior.room_contains(index, point): return interior.rooms[index]
	return null

func _has_fixtures(room: PoiRoom) -> bool:
	var key := room.get_instance_id()
	if not _fixtures.has(key):
		_fixtures[key] = room.find_children("*", "Light3D", true, false).any(func(light: Light3D) -> bool:
			return light.visible or light.has_meta(&"bunker_fault"))
	return _fixtures[key]

## The RV whose seat or cabin holds the player.
static func vehicle_around(actor: CharacterBody3D) -> Chassis:
	if is_instance_valid(actor.seated_in): return ClimbMath.find_rv_ancestor(actor.seated_in) as Chassis
	for rv in actor.get_tree().get_nodes_in_group(Groups.RV):
		if not rv is Chassis or not WorldEntities.same_world(actor, rv): continue
		var sound: Node = rv.get_node_or_null("Audio")
		if sound != null and sound.contains_cabin_point(actor.global_position + Vector3.UP * 0.5): return rv
	return null

static func cabin_lit(rv: Chassis) -> bool:
	return rv.interior_powered.cabin and rv.has_usable_power()

## No body panel is missing. Doors may stand open.
static func shell_whole(rv: Chassis) -> bool:
	var slots := rv.get_node_or_null("StructureSlots") as RVStructureSlots
	return slots != null and RVStructureSlots.layout().all(func(slot: Dictionary) -> bool: return slots.occupant(slot.id) != null)

## A burning light in hand, or light from a lamp or flare that reaches the player.
static func has_light(actor: CharacterBody3D) -> bool:
	if actor.held_item_node is Flashlight and actor.held_item_node.switched_on: return true
	var points := PackedVector3Array([actor.global_position + Vector3.UP * 1.5, actor.global_position + Vector3.UP * 0.9])
	return ApparitionLightExposure.is_exposed(actor, points, ApparitionLightExposure.active_lights(actor))

static func _is_chased(actor: CharacterBody3D) -> bool:
	return actor.get_tree().get_nodes_in_group(Groups.PURSUERS).any(func(hunter: Node) -> bool:
		return hunter is Node3D and WorldEntities.same_world(actor, hunter) and hunter.is_pursuing(actor))

func _notice_corpses(actor: CharacterBody3D) -> void:
	var camera: Camera3D
	for body in actor.get_tree().get_nodes_in_group(Groups.CORPSES):
		var corpse := body as CorpseProp
		if corpse == null or corpse.presentation_only or _seen.has(corpse.persistent_id) or not WorldEntities.same_world(actor, corpse): continue
		if camera == null: camera = Perception.player_camera(actor, actor)
		if camera == null: return
		if not _sees(actor, camera, corpse): continue
		_seen[corpse.persistent_id] = true
		actor.drain_san(RATES.corpse)

func _sees(actor: CharacterBody3D, camera: Camera3D, corpse: CorpseProp) -> bool:
	var point := corpse.global_position + CORPSE_POINT
	if camera.global_position.distance_to(point) > RATES.corpse_distance: return false
	if not Perception.point_in_frame(camera, point, Rect2(0, 0, 1, 1)): return false
	# Walls and fixed equipment hide a body. Loose bones and props do not.
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1, [actor.get_rid()])
	if not actor.get_world_3d().direct_space_state.intersect_ray(query).is_empty(): return false
	var clock := PlayerSleep.owning_clock(actor)
	if not actor.get_parent() is PoiInterior and (clock == null or clock.daylight() >= SEEING_DAYLIGHT): return true
	return ApparitionLightExposure.is_exposed(corpse, PackedVector3Array([point]), ApparitionLightExposure.active_lights(actor))
