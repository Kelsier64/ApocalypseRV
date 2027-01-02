class_name OpeningSupplies
## What the first repair needs, laid out in the opening station before its ordinary loot:
## a charged battery beside the supervisor, a kit on an open shelf and fuel by the generator.
## Runs off the scene tree, on the worker that builds the rooms.
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const BATTERY := "res://props/battery.tscn"
const KIT := "res://props/engine_repair_kit.tscn"
const CAN := "res://props/gas_can.tscn"
const CRUISE := 12.0 ## m/s, including bends and junctions
const MARGIN := 1.25
const POOL := 8 ## Places for cans. The drive decides how many of them are used.
const ROWS := 6
const LIFT := 0.01
const DOOR_ROOM := Vector2(0.7, 2.8) ## Free floor beside and behind a doorway, for its leaves and whoever comes in.


static func cans(rv: Chassis, length: float) -> int:
	var seconds := length / CRUISE * MARGIN
	var drive := (rv.fuel_idle_burn_per_second + rv.fuel_drive_burn_per_second) * EngineState.definition_for("standard").fuel_multiplier
	# Even with continuous charging the final reserve burns at drive rate alone.
	var reserve_time := minf(seconds, rv.energy.fuel_reserve / drive)
	var fuel := seconds * drive + (seconds - reserve_time) * rv.energy.fuel_consumption_per_second
	return ceili(fuel / rv.fuel_per_gas_can)


## {scene, id, transform in the building}: the battery, the kit, then the cans, nearest to the generator first.
static func lay(seed_value: int, dispatch: PoiRoom, store: PoiRoom, machinery: PoiRoom) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("opening-supplies:v1:%d" % seed_value).hash()
	var result: Array[Dictionary] = []
	var hand := -1.0 if DispatchRoom.mirrored(seed_value) else 1.0
	var beside := Vector3(hand * rng.randf_range(0.68, 1.1), 0, DispatchRoom.CONCRETE - dispatch.footprint.y * 0.5 + rng.randf_range(2.65, 2.9))
	_put(result, BATTERY, "battery", dispatch, Transform3D(Basis.IDENTITY, beside))
	var taken: Array[AABB] = []
	_lay_kit(result, store, rng, taken)
	_lay_fuel(result, machinery, rng, taken if store == machinery else ([] as Array[AABB]))
	return result


static func _put(result: Array[Dictionary], scene: String, id: String, room: PoiRoom, at: Transform3D) -> AABB:
	var item := (load(scene) as PackedScene).instantiate() as Item
	var bounds := item.get_placement_bounds()
	item.free()
	at.origin.y += LIFT - bounds.position.y
	var pose := room.transform * at
	result.append({"scene": scene, "id": "opening:" + id, "transform": pose})
	var box := at * bounds
	if room.has_meta(&"geometry"): (room.get_meta(&"geometry") as Rules.RoomGeometry).obstacles.append(box)
	return box


static func _lay_kit(result: Array[Dictionary], room: PoiRoom, rng: RandomNumberGenerator, taken: Array[AABB]) -> void:
	var slots := Rules.loot_slots(room).filter(func(slot: Rules.LootSlot) -> bool:
		return slot.furniture.scene_file_path == Furniture.SHELF.resource_path and slot.pose.origin.y > 0.8)
	if slots.is_empty():
		push_error("No shelf in %s" % room.name)
		return
	var slot: Rules.LootSlot = slots[rng.randi_range(0, slots.size() - 1)]
	slot.furniture.set_meta(StringName("taken_%d" % slot.index), true)
	_put(result, KIT, "kit", room, slot.pose)
	# Nothing stands between the shelf and whoever reaches for it.
	var shelf := Rules.data_for(slot.furniture).bounds
	var pose := (room.get_node("Furnishings") as Node3D).transform * slot.furniture.transform
	taken.append(pose * AABB(Vector3(shelf.position.x, 0, shelf.end.z), Vector3(shelf.size.x, 1.8, 1.1)))


static func _lay_fuel(result: Array[Dictionary], room: PoiRoom, rng: RandomNumberGenerator, taken: Array[AABB]) -> void:
	var furnishings := room.get_node("Furnishings") as Node3D
	var machines := furnishings.get_children().filter(func(node: Node) -> bool: return node.scene_file_path == Furniture.GENERATOR.resource_path)
	if rng.randf() < 0.5: machines.reverse()
	var geometry: Rules.RoomGeometry = room.get_meta(&"geometry")
	var solids: Array[AABB] = geometry.walls.duplicate()
	if "fittings" in room: solids.append_array(room.fittings)
	solids.append_array(taken)
	for piece: Node3D in furnishings.get_children(): solids.append(furnishings.transform * piece.transform * Rules.data_for(piece).bounds)
	var can := (load(CAN) as PackedScene).instantiate() as Item
	var bounds := can.get_placement_bounds()
	can.free()
	var side := -1.0 if rng.randf() < 0.5 else 1.0
	var placed := 0
	for row in ROWS:
		for machine: Node3D in machines:
			var front := Rules.data_for(machine).bounds
			var pose := furnishings.transform * machine.transform
			var width := floori(front.size.x / (bounds.size.x + 0.04))
			for index in width + row * 2:
				if placed == POOL: return
				var x := side * (index - (width - 1) * 0.5 - row) * (bounds.size.x + 0.04)
				var at := pose * Transform3D(Basis.IDENTITY, Vector3(x, 0, front.end.z + (row + 0.5) * (bounds.size.z + 0.08)))
				at.origin.y = 0.0
				if not _free(room, geometry, solids, at, bounds): continue
				solids.append(_put(result, CAN, "gas:%d" % placed, room, at))
				placed += 1
	push_error("Only %d cans fit in %s" % [placed, room.name])


static func _free(room: PoiRoom, geometry: Rules.RoomGeometry, solids: Array[AABB], at: Transform3D, bounds: AABB) -> bool:
	var box := at * bounds
	box.position.y += 0.1 - bounds.position.y # Clear of the floor it stands on.
	if solids.any(func(solid: AABB) -> bool: return solid.intersects(box.grow(0.02))): return false
	var reach: Vector2 = room.footprint * 0.5
	var out := Vector2(absf(at.origin.x), absf(at.origin.z)) + Vector2(box.size.x, box.size.z) * 0.5
	if "radius" in room:
		if out.length() > room.radius - 0.4: return false
	elif out.x > reach.x - 0.3 or out.y > reach.y - 0.3: return false
	for door in geometry.doorways:
		var local := door.pose.affine_inverse() * at.origin
		if absf(local.x) < door.opening.x * 0.5 + DOOR_ROOM.x and local.z > -0.3 and local.z < DOOR_ROOM.y: return false
	return true
