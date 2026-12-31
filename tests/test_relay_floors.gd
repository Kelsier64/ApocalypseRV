extends SceneTree
## Walk the player's actual capsule continuously through each type of shell.
const CHAIN := preload("res://tests/support/megashelter_chain_contracts.gd")
var failures: Array[String] = []
var actor: CharacterBody3D
var arena := Node3D.new()
var manager := PoiInstanceManager.new()

func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error("FAIL: " + message)


func _run() -> void:
	root.add_child(arena)
	current_scene = arena
	manager.name = "PoiInstances"
	arena.add_child(manager)
	actor = preload("res://player/player.tscn").instantiate()
	arena.add_child(actor)
	actor.set_physics_process(false)
	var kit := BuildingKit.new()
	kit.slab(Rect2(-80, -80, 160, 160), 0, &"slab")
	kit.build(arena, false)
	for family in MegashelterPlan.FAMILIES.size():
		await _visit(40 + family, true)
	await _visit(92, false)
	arena.free()
	if failures.is_empty(): print("PASS: relay floors, physical entrances, heights, breaches and underground round trip")
	quit(0 if failures.is_empty() else 1)


func _visit(seed_value: int, ruined: bool) -> void:
	var plan := MegashelterPlan.generate(seed_value, null, -1, ruined)
	var site := {"id": "relay-test-%d" % seed_value, "seed": seed_value, "definition_id": "modular_megashelter",
		"placement": "off_road", "building": Transform3D(Basis(Vector3.UP, 0.57), Vector3(10, 0, 10)), "exterior_plan": plan}
	var building := POISpawner.new().spawn_site(site, arena, false) as ModularMegashelter
	var floors := building.floors
	await physics_frame
	await physics_frame
	var label := "Relay %d " % seed_value
	check(floors.station != null and floors.levels >= 3, label + "has a physical dispatch room and upper floors")
	var loot := floors.loot()
	check(loot.size() >= floors.levels + 1 and loot == floors.loot(), label + "has stable stock placements")
	var route: Array[Vector3] = [Vector3(-3.85, 0, 5), Vector3(-3.85, 0, 0), Vector3(-2.9, 0, -3), Vector3(-2.9, 0, 0)]
	for level in range(1, floors.levels):
		var y := level * MegashelterFamilies.FLOOR
		var half := MegashelterFamilies.FLOOR / 2
		route.append_array([Vector3(2.3, y - half * 2, 0), Vector3(2.3, y - half, -6.48), Vector3(5.1, y - half, -6.48),
			Vector3(5.1, y, 0), Vector3(-2.9, y, 0), Vector3(-2.9, y, -3.7), Vector3(-2.9, y, 0)])
	actor.global_position = floors.to_global(route.front() + Vector3.UP * 0.1)
	for pass_index in 2:
		var walked := await _walk(floors, route)
		check(walked, label + ("ascent" if pass_index == 0 else "descent"))
		if not walked: break
		check(manager.active_id.is_empty() and WorldEntities.same_world(actor, building), label + "stays in the outdoor world")
		if pass_index == 0:
			var key := InputEventKey.new()
			key.pressed = true
			key.keycode = KEY_M
			floors._input(key)
			check(floors._map.visible and floors._map.floor_index == floors.levels - 1 and floors._map.seen.size() == floors.rooms.size(), label + "maps only the rooms visited on foot")
			key.keycode = KEY_PAGEDOWN
			floors._input(key)
			check(floors._map.floor_index == floors.levels - 2, label + "can page back down")
		else:
			check(not floors._map.visible, label + "hides the map outside")
		if pass_index == 0:
			var eye := floors.to_global(Vector3(-3.25, route.back().y + 1.6, 0))
			var space := arena.get_world_3d().direct_space_state
			var ray := PhysicsRayQueryParameters3D.create(eye, eye + building.global_basis.z * 8, 1, [actor.get_rid()])
			check(space.intersect_ray(ray).is_empty() == ruined, label + "has a clear view only through a broken facade")
		route.reverse()
	if ruined:
		# Repeat the final approach without turning back. A ray alone could
		# miss a waist-high collider that would keep the player inside.
		var edge := Vector3(-3.25, route.back().y, 0)
		actor.global_position = floors.to_global(edge + Vector3.UP * 0.1)
		for tick in 90:
			await physics_frame
			actor.velocity = building.global_basis.z * 4.0 + Vector3.DOWN * 3.0
			actor.move_and_slide()
		var feet: Vector3 = floors.to_local(actor.feet_position())
		check(feet.z > 3.0 and feet.y < edge.y - 1.0 and manager.active_id.is_empty(), label + "allows a fall through the breach")
	else:
		await CHAIN._interact_key(self, manager, actor, building.get_node("Entrance"), building.get_node("ReturnPoint").global_transform, true, check)
		check(manager.active_id == site.id + ":stairs" and manager.interior.profile_id == &"megashelter_stairwell", "The service door alone enters the underground route")
		await manager.leave()
		check(manager.active_id.is_empty() and floors.contains(actor.global_position), "The player returns to the physical landing")
		check(manager.saved_instances.has(site.id + ":stairs") and not manager.saved_instances.has(site.id), "Only the underground visit has a manifest")
	building.free()


func _walk(floors: Node3D, route: Array[Vector3]) -> bool:
	for target in route:
		var goal := floors.to_global(target)
		for tick in 200:
			await physics_frame
			var offset := goal - actor.global_position
			offset.y = 0
			actor.velocity = offset.limit_length(0.06) * Engine.physics_ticks_per_second + Vector3.DOWN * 2
			actor.move_and_slide()
			if actor.feet_position().distance_to(goal) < 0.18: break
			if tick == 199:
				print("Stopped at ", floors.to_local(actor.global_position), " heading for ", target)
				return false
	return true
