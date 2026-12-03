extends SceneTree

const PLAYER := preload("res://player/player.tscn")
const SCRAP := preload("res://props/scrap.tscn")
const MEGASHELTER := preload("res://tests/support/megashelter_interior_contracts.gd")
const CHAIN := preload("res://tests/support/megashelter_chain_contracts.gd")

class SmallInterior extends PoiInterior:
	func _init() -> void:
		room_count = 2
		target_floors = 1
		populate_content = false

class SeedSource extends Node:
	var field: WorldField

var failures: Array[String] = []
var arena: Node3D
var manager: PoiInstanceManager
var player: CharacterBody3D
var building: Node3D

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)

func _add_scrap(label: String) -> Item:
	var item := SCRAP.instantiate() as Item
	item.item_name = label
	item.freeze = true
	manager.interior.entities.add_child(item)
	item.transform = Transform3D(Basis.IDENTITY, Vector3(0, 1, 2))
	return item

func _effects_reverb() -> AudioEffectReverb:
	var bus := AudioServer.get_bus_index(&"Effects")
	for index in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, index) is AudioEffectReverb: return AudioServer.get_bus_effect(bus, index)
	return null

func _enter(id: String, seed_value := 913) -> bool:
	var survival: Dictionary = player.survival.capture()
	await manager.enter(player, building, id, seed_value)
	var ok: bool = manager.state == PoiInstanceManager.State.INDOOR and manager.interior != null and player.get_parent() == manager.interior
	check(ok, id + " enters a complete real interior: " + manager.last_error)
	if ok: check(manager._status.text.is_empty(), id + " clears transition text while playing indoors")
	if ok: check(_effects_reverb() == InteriorProfiles.get_profile(manager.interior.profile_id).reverb and _effects_reverb() != null,
		id + " plays world sound through its interior profile's reverb")
	if ok: check(root.get_node("Sfx").room_tone() == InteriorProfiles.get_profile(manager.interior.profile_id).room_tone and not root.get_node("Sfx").listening_outdoors(),
		id + " swaps the outdoor ambience for its interior profile's room tone")
	if ok: check(manager.interior.find_children("*", "Label3D", true, false).is_empty(), id + " bunker has no model text labels")
	check(player.survival.capture() == survival, id + " entry retains physical hunger state")
	return ok

func _check_local_black_apparition() -> void:
	# Exercise the real interior build and camera in a full-size, single-floor
	# bunker. Keep the player alive and sensed, but stationary during attempts.
	var factory := func():
		var room := PoiInterior.new()
		room.room_count = 12
		room.target_floors = 1
		room.populate_content = false
		return room
	var generator := SeedSource.new()
	generator.name = "WorldGenerator"
	arena.add_child(generator)
	var runs: Array[Array] = []
	for world_seed in [42, 42, 45]:
		# The first run already visited other sites with the same interior seed.
		# A fresh manager must still replay this site's own entry sequence.
		if not runs.is_empty():
			manager.free()
			manager = PoiInstanceManager.new()
			manager.name = "PoiInstances"
			arena.add_child(manager)
		manager.interior_factory = factory
		generator.field = WorldField.new(world_seed)
		var first := await _visit_black_apparition(runs.is_empty())
		var second := await _visit_black_apparition()
		runs.append([first, second])
	generator.free()
	check(runs[0][0].delay != runs[0][1].delay, "Re-entering the same bunker rolls a different first delay")
	check(runs[0] == runs[1], "The same world seed reproduces the delay and position for each bunker entry")
	check(runs[0][0].delay != runs[2][0].delay and runs[0][0].point != runs[2][0].point,
		"Changing the world seed varies the indoor apparition delay and position for the same interior")

func _visit_black_apparition(check_captions := false) -> Dictionary:
	var id := "black-apparition-transition"
	var sample := {"delay": NAN, "point": Vector3.INF}
	if not await _enter(id): return sample
	var inside := manager.interior
	if check_captions: _check_caption_composition()
	var encounter := inside.get_node_or_null("BlackApparitionEncounter") as BlackApparitionEncounter
	check(encounter != null, "A real bunker entry attaches its local black apparition encounter")
	var actor: BlackApparition
	if encounter != null:
		encounter.set_physics_process(false)
		player.process_mode = Node.PROCESS_MODE_INHERIT
		player.set_physics_process(false)
		sample = await _sample_local_black_apparition(inside, encounter)
		actor = encounter._actor
		check(is_instance_valid(actor), "Bunker can refresh a black apparition through its normal delay")
		if is_instance_valid(actor):
			check(actor.get_parent() == encounter and WorldEntities.same_world(inside, actor), "Black apparition belongs to the bunker's local World3D")
	player.process_mode = Node.PROCESS_MODE_DISABLED
	await manager.leave()
	await _retired("black apparition interior exit")
	check(manager.state == PoiInstanceManager.State.OUTDOOR and not is_instance_valid(encounter) and not is_instance_valid(actor), "Leaving the bunker retires the encounter and its apparition")
	var saved: Dictionary = manager.saved_instances.get(id, {})
	check(not saved.is_empty() and saved.actors.is_empty(), "The transient apparition is absent from the bunker save")
	return sample

func _sample_local_black_apparition(inside: PoiInterior, encounter: BlackApparitionEncounter) -> Dictionary:
	encounter._physics_process(0.0)
	var delay := encounter._delay
	var camera := player.get_node("Camera3D") as Camera3D
	for room_index in inside.rooms.size():
		player.global_position = inside.navigation_anchor(room_index)
		for heading: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK, Vector3.LEFT]:
			camera.look_at(camera.global_position + heading)
			await physics_frame
			encounter._physics_process(encounter._delay)
			if is_instance_valid(encounter._actor):
				return {"delay": delay, "point": encounter._actor.global_position}
	return {"delay": delay, "point": Vector3.INF}

func _check_caption_composition() -> void:
	var settings := root.get_node("GameSettings")
	var saved: bool = settings.get_setting(&"captions")
	settings.set_setting(&"captions", true, false)
	var voice := AudioStreamPlayer3D.new()
	voice.stream = preload("res://assets/audio/dispatch_voice/word_bank.tres").words[&"unit"]
	player.add_child(voice)
	voice.play()
	BroadcastCaptions.show_for(voice, "Unit Kilo 47.")
	var captions := root.get_node(NodePath(BroadcastCaptions.NODE_NAME)) as BroadcastCaptions
	check(captions._panel.visible and manager._display.visible and manager._display.texture == manager.viewport.get_texture(), "Bunker and enabled caption both submit visible canvas items")
	check(captions.layer > manager._layer.layer, "The radio caption is composited over the opaque bunker view")
	voice.free()
	settings.set_setting(&"captions", saved, false)

func _check_exploration_map() -> void:
	var inside := manager.interior
	var map := inside._map
	check(not map.visible and map.get_parent().find_children("*", "Label", true, false).is_empty(), "Interior starts without passive room, objective or control text")
	var original := player.global_transform
	player.global_position = inside.navigation_anchor(1)
	inside._process(0.25)
	check(inside.current_room == 1 and str(inside.layout.rooms[1].id) in inside.explored, "Exploration still records the occupied room without a room HUD")
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_M
	inside._input(key)
	check(map.visible and map.floor_index == inside.current_floor, "Requested map opens on the player's floor")
	inside._input(key)
	check(not map.visible, "Map closes without leaving text on screen")
	player.global_transform = original

func _retired(label: String) -> void:
	var deadline := Time.get_ticks_msec() + 10000
	while manager.get_children().any(func(child: Node): return child is SubViewport) and Time.get_ticks_msec() < deadline:
		await process_frame
	check(not manager.get_children().any(func(child: Node): return child is SubViewport), label + " retires viewport")

func _interrupt_exit(mode: String, label: String) -> void:
	var survival: Dictionary = player.survival.capture()
	manager.transition_timeout_ms = 60000
	if mode == "timeout": manager.transition_timeout_ms = 0
	manager.leave()
	check(manager.state == PoiInstanceManager.State.LEAVING, label + " starts leave")
	match mode:
		"cancel": manager.cancel_transition("Injected exit cancellation")
		"death":
			player.current_player_health = 0
			manager._process(0)
		"timeout": manager._process(0)
	await process_frame
	player.current_player_health = player.max_player_health
	check(manager.state == PoiInstanceManager.State.FAILED and not manager.busy and manager.active_id.is_empty(), label + " releases transition")
	check(player.get_parent() == arena and not player.in_ui_mode, label + " restores player and controls")
	check(player.survival.capture() == survival, label + " retains hunger and starvation remainder")
	await _retired(label)
	manager.transition_timeout_ms = 60000

func _case(mode: String) -> void:
	var id := "exit-" + mode
	player.survival.restore({"hunger": 0.0, "starvation_elapsed": 2.75, "san": -13.5})
	if not await _enter(id): return
	var room := manager.interior
	var picked := _add_scrap(id + "-picked-first")
	var remaining := _add_scrap(id + "-remaining-first")
	var remaining_id: String = remaining.persistent_id
	check(picked.interact(player).begins_with("Picked up "), id + " first visit picks up a real prop")
	if mode == "cancel": _eat_interior_food()
	await process_frame
	check(player.inventory.items.size() > 0 and room.entities.get_child_count() == 1, id + " inventory and room reflect pickup")
	var first_room_id: String = room.layout.rooms[0].id
	if first_room_id not in room.explored: room.explored.append(first_room_id)
	var first_inventory: int = player.inventory.items.size()
	await _interrupt_exit(mode, id + " first visit")
	var first: Dictionary = manager.saved_instances.get(id, {})
	check(not first.is_empty() and first.actors.size() == 1 and first.actors[0].state.id == remaining_id, id + " first exit commits the unpicked prop")
	check(first.get("explored", []).has(first_room_id) and player.inventory.items.size() == first_inventory, id + " first exit commits exploration with inventory")
	if not await _enter(id): return
	room = manager.interior
	check(room.entities.get_child_count() == 1, id + " revisit does not duplicate picked prop")
	var restored: Item
	if room.entities.get_child_count() == 1: restored = room.entities.get_child(0) as Item
	check(restored != null and restored.persistent_id == remaining_id, id + " revisit restores surviving prop identity")
	if restored != null:
		check(restored.interact(player).begins_with("Picked up "), id + " revisit picks up the restored prop")
	var next := _add_scrap(id + "-remaining-second")
	var next_id: String = next.persistent_id
	var revisited_room_id: String = room.layout.rooms[1].id
	if revisited_room_id not in room.explored: room.explored.append(revisited_room_id)
	await process_frame
	var second_inventory: int = player.inventory.items.size()
	await _interrupt_exit(mode, id + " revisit")
	var second: Dictionary = manager.saved_instances.get(id, {})
	check(not second.is_empty() and second.actors.size() == 1 and second.actors[0].state.id == next_id, id + " revisit commits current actors, not previous manifest")
	check(second.get("explored", []).has(revisited_room_id) and player.inventory.items.size() == second_inventory, id + " revisit commits exploration with inventory")

func _eat_interior_food() -> void:
	var food := load("res://props/food/canned_food.tscn").instantiate() as Item
	food.freeze = true
	manager.interior.entities.add_child(food)
	var identity := food.persistent_id
	var count: int = player.inventory.items.size()
	food.interact(player)
	player._set_active_slot(player.inventory.items.size() - 1)
	player.process_mode = Node.PROCESS_MODE_INHERIT
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	player.consumables.handle_input(player, press)
	player.consumables.advance(player, 2.0)
	press.pressed = false
	player.consumables.handle_input(player, press)
	player.process_mode = Node.PROCESS_MODE_DISABLED
	check(player.inventory.items.size() == count and not player.inventory.items.any(func(record): return record.state.id == identity), "POI food is consumed exactly once through the real eating path")
	check(player.survival.capture() == {"hunger": 40.0, "starvation_elapsed": 0.0, "san": -13.5}, "Eating inside POI restores hunger and clears starvation while preserving SAN debt")

func _check_cache_support() -> void:
	var id := "cache-mount"
	manager.interior_factory = func(): return PoiInterior.new()
	if not await _enter(id, 42): return
	var inside := manager.interior
	check(inside.caches.size() >= 2, "Seed 42 provides a second cache")
	if inside.caches.size() < 2:
		await manager.leave()
		return
	var cache := inside.caches[1] as BunkerCache
	var cache_id := cache.cache_id
	var path := inside.get_path_to(cache)
	var item := _add_scrap("cache-mounted")
	var item_id := item.persistent_id
	var collider := cache.get_node("Collision") as CollisionShape3D
	var top: float = collider.position.y + collider.shape.size.y * 0.5
	var pose := cache.global_transform * Transform3D(Basis.IDENTITY, Vector3.UP * (top - item.get_placement_bounds().position.y))
	item.confirm_placement(pose, cache)
	await manager.leave()
	for legacy in [false, true]:
		if legacy:
			var saved: Dictionary = manager.saved_instances[id]
			for record in saved.actors:
				if record.kind == "item" and record.state.id == item_id:
					record.support.path = "%s/@StaticBody3D@999" % path.get_name(0)
		if not await _enter(id, 42): return
		inside = manager.interior
		var support := inside.get_node_or_null(path) as BunkerCache
		check(support != null and support.cache_id == cache_id, "Second cache keeps its support path across a revisit")
		var found := false
		for candidate in inside.entities.get_children():
			if candidate is Item and candidate.persistent_id == item_id:
				found = true
				check(candidate.is_fixed and candidate.mount_support == support and support != null,
					"Revisit preserves the item mounted on the second cache (legacy path: %s)" % legacy)
				break
		check(found, "Revisit restores the cache-mounted item")
		await manager.leave()


func _box(center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collider.shape = shape
	body.add_child(collider)
	body.position = center
	arena.add_child(body)
	return body


func _check_blocked_return() -> void:
	manager.interior_factory = func(): return SmallInterior.new()
	if not await _enter("blocked-return"): return
	var marker := building.get_node("ReturnPoint") as Marker3D
	var block := _box(marker.position + Vector3.UP * 3.0, Vector3(2, 6.0, 12))
	await physics_frame
	await physics_frame
	manager.leave()
	manager.cancel_transition("Injected blocked exit cancellation")
	await process_frame
	check(manager.state == PoiInstanceManager.State.INDOOR and player.get_parent() == manager.interior and not player.in_ui_mode,
		"Cancellation also resumes the original interior when its exterior landing is blocked")
	await manager.leave()
	await physics_frame
	check(manager.state == PoiInstanceManager.State.INDOOR and player.get_parent() == manager.interior and not player.in_ui_mode,
		"Blocked return keeps the indoor player in control on the first physics step")
	block.queue_free()
	await physics_frame
	await physics_frame
	await manager.leave()
	await physics_frame
	check(player.get_parent() == arena, "Exit can be retried after the return landing clears")
	var collider := player.get_node("CollisionShape3D") as CollisionShape3D
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = collider.shape
	query.transform = collider.global_transform
	query.exclude = [player.get_rid()]
	check(arena.get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty(),
		"First physics step after leaving has player collision clearance")


func _run() -> void:
	arena = Node3D.new()
	arena.name = "PoiTransitionArena"
	manager = PoiInstanceManager.new()
	manager.name = "PoiInstances"
	manager.interior_factory = func(): return SmallInterior.new()
	arena.add_child(manager)
	player = PLAYER.instantiate()
	player.name = "Player"
	arena.add_child(player)
	building = Node3D.new()
	building.name = "EntranceBuilding"
	var return_point := Marker3D.new()
	return_point.name = "ReturnPoint"
	building.add_child(return_point)
	arena.add_child(building)
	root.add_child(arena)
	current_scene = arena
	_box(Vector3(175, -0.5, 0), Vector3(420, 1, 200))
	await physics_frame
	await physics_frame
	player.set_physics_process(false)
	# Transitions re-enable physics; keep this persistence fixture deterministic.
	player.process_mode = Node.PROCESS_MODE_DISABLED
	for mode in ["cancel", "death", "timeout"]:
		await _case(mode)
	if await _enter("exit-cancel"):
		_check_exploration_map()
		await manager.leave()
		check(manager.state == PoiInstanceManager.State.OUTDOOR and player.get_parent() == arena, "Normal exit returns the player")
		check(_effects_reverb() == null, "Leaving the interior removes its room reverb")
		check(root.get_node("Sfx").room_tone() == null and root.get_node("Sfx").listening_outdoors(), "Leaving the interior brings back the outdoor ambience")
		await _retired("normal exit")
	# Entering failure must not overwrite a previously committed visit.
	var preserved: Dictionary = manager.saved_instances["exit-cancel"].duplicate(true)
	manager.interior_factory = func(): return PoiInterior.new()
	manager.transition_timeout_ms = 0
	await manager.enter(player, building, "exit-cancel", 913)
	check(manager.saved_instances["exit-cancel"] == preserved, "Failed entry keeps the prior saved interior")
	await _retired("failed entry")
	manager.transition_timeout_ms = 60000
	await _check_cache_support()
	await _check_blocked_return()
	await _check_local_black_apparition()
	await MEGASHELTER.run(self, arena, manager, player, check)
	await _retired("megashelter exit")
	await CHAIN.run(self, arena, manager, player, check)
	await _retired("chained shelter exit")
	await CHAIN.run_bunker_service_route(self, manager, player, building, check)
	await _retired("bunker service route exit")
	if failures.is_empty(): print("PASS: POI transition persistence, megashelter chain and bunker service route")
	quit(0 if failures.is_empty() else 1)
