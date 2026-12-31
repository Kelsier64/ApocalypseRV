class_name OpeningSupplies
## Reserve repair supplies before rolling ordinary loot. The interior saves both
## as ordinary actors, including their item IDs, states and support poses.
const Placement := preload("res://world/instances/interior_content_placement.gd")
const Furniture := preload("res://world/instances/megashelter_room_furniture.gd")
const CRUISE := 12.0 ## m/s, including bends and junctions
const MARGIN := 1.25


static func cans(rv: Chassis, length: float) -> int:
	var seconds := length / CRUISE * MARGIN
	var drive := (rv.fuel_idle_burn_per_second + rv.fuel_drive_burn_per_second) * EngineState.definition_for("standard").fuel_multiplier
	# Even with continuous charging the final reserve burns at drive rate alone.
	var reserve_time := minf(seconds, rv.energy.fuel_reserve / drive)
	var fuel := seconds * drive + (seconds - reserve_time) * rv.energy.fuel_consumption_per_second
	return ceili(fuel / rv.fuel_per_gas_can)


static func stock(inside: PoiInterior, placement: Placement, prefix: String) -> bool:
	var opening := inside.network.get_parent().get_node("Opening") as OpeningRun
	var rng := (opening.field.opening.plan as SitePlan).rng("repair_supplies", 1)
	var count := cans(opening.rv, RelayOpening.drive_length(opening.field))
	var supplies := Placement.new(inside, rng)
	supplies.occupied = placement.occupied
	var station := inside.station.room
	var cell := preload("res://props/battery.tscn").instantiate() as Item
	var placed := false
	for step in 10:
		var point := station.wall.to_global(Vector3(station.hand * rng.randf_range(0.68, 1.1), 0, 2.65 + step * 0.12))
		if _put(supplies, cell, station.global_basis, point, prefix + "opening:battery"):
			placed = true
			break
	if not placed:
		cell.free()
		push_error("No clear spot beside the supervisor")
		return false
	for room in inside.rooms:
		if str(room.room_id).begins_with("storage") and not _kit(supplies, room, prefix): return false
		if str(room.room_id).begins_with("services") and not _fuel(supplies, room, prefix, count): return false
	return true


static func _kit(placement: Placement, room: PoiRoom, prefix: String) -> bool:
	var kit := preload("res://props/engine_repair_kit.tscn").instantiate() as Item
	var slots := PoiFurniturePlacementRules.loot_slots(room).filter(func(slot):
		return slot.furniture.scene_file_path == Furniture.SHELF.resource_path and slot.pose.origin.y > 0.8)
	while not slots.is_empty():
		var slot: PoiFurniturePlacementRules.LootSlot = slots.pop_at(placement.rng.randi_range(0, slots.size() - 1))
		var surface := room.global_transform * slot.pose
		if _put(placement, kit, surface.basis, surface.origin, prefix + "opening:kit", slot.furniture): return true
	kit.free()
	push_error("No reachable storage shelf")
	return false


static func _fuel(placement: Placement, room: PoiRoom, prefix: String, count: int) -> bool:
	var machines := room.get_node("Furnishings").get_children().filter(func(node):
		return node.scene_file_path == Furniture.GENERATOR.resource_path)
	if placement.rng.randf() < 0.5: machines.reverse()
	var can := preload("res://props/gas_can.tscn").instantiate() as Item
	var size := can.get_placement_bounds().size
	var pitch := size.x + 0.04
	var side := -1.0 if placement.rng.randf() < 0.5 else 1.0
	var placed := 0
	for row in 5:
		for machine: Node3D in machines:
			var bounds := PoiFurniturePlacementRules.data_for(machine).bounds
			var width := floori(bounds.size.x / pitch)
			var z := bounds.end.z + (row + 0.5) * (size.z + 0.08)
			for i in width + row * 2:
				var x := side * (i - (width - 1) * 0.5 - row) * pitch
				var spot := machine.to_global(Vector3(x, 0, z))
				if not room.occupancy().has_point(room.to_local(spot) + Vector3.UP * 0.1): continue
				if not _put(placement, can, machine.global_basis, spot, prefix + "opening:gas:%d" % placed): continue
				placed += 1
				if placed == count: return true
				can = preload("res://props/gas_can.tscn").instantiate()
	can.free()
	push_error("Only %d of %d fuel cans fit beside the generator" % [placed, count])
	return false


static func _put(placement: Placement, item: Item, basis: Basis, point: Vector3, id: String, shelf: Node3D = null) -> bool:
	var height := placement._support_height(point, shelf)
	if not is_finite(height): return false
	var bounds := item.get_placement_bounds()
	point.y = height + Placement.CONTACT_GAP - bounds.position.y
	var pose := Transform3D(basis, point)
	if not placement._clear(pose, bounds): return false
	var approach := Vector3(point.x, height, point.z)
	if shelf != null:
		approach += shelf.global_basis.z * 0.9
		approach.y = shelf.global_position.y
	if not placement.can_approach(approach, 0.85): return false
	item.freeze = true
	placement.inside.entities.add_child(item)
	var state := item.capture_item_state()
	ItemState.set_identity(state, id)
	item.restore_item_state(state)
	item.global_transform = pose
	placement.reserve(pose, bounds)
	return true
