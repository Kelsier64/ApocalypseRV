extends SceneTree

var failures: Array[String] = []
var world := Node3D.new()
var player: CharacterBody3D
var rv: Chassis
var station: CraftingStation
var recipe := RecipeCatalog.find("printed_player")

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)

func frames(count: int) -> void:
	for i in count: await physics_frame

func seconds(duration: float) -> void:
	await frames(ceili(duration * Engine.physics_ticks_per_second))

func until(predicate: Callable, limit: float) -> bool:
	for i in ceili(limit * Engine.physics_ticks_per_second):
		if predicate.call(): return true
		await physics_frame
	return predicate.call()

func _run() -> void:
	root.add_child(world)
	current_scene = world
	world.set_meta("entity_domain", true)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	world.add_child(floor_body)
	var shell := preload("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	rv = shell.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	station = rv.get_node("CraftingStation")
	player = preload("res://player/player.tscn").instantiate()
	player.position = Vector3(12, 1, 0)
	world.add_child(player)
	await frames(5)
	rv.inventory.clear()
	var settings := root.get_node("GameSettings")
	var master := AudioServer.get_bus_index("Master")
	settings.set_setting(&"master_volume", 0.75, false)
	var bed := preload("res://equipment/bed.tscn").instantiate() as Bed
	bed.is_fixed = true
	bed.freeze = true
	bed.position = Vector3(13, 0, 0)
	world.add_child(bed)
	await frames(60)
	var rest_result: String = player.begin_rest(bed)
	check(rest_result.is_empty(), "Player rests before a fatal hit (%s)" % rest_result)
	var resting_at := player.global_position
	player.take_damage(player.current_player_health)
	check(not player.sleep.active() and bed.occupant == null and player.global_position.is_equal_approx(resting_at),
		"Lethal damage releases the bed and hands off the current body position")
	bed.queue_free()
	check(player.is_player_dead and not player.recovery.shade.visible and not AudioServer.is_bus_mute(master), "An ordinary fatal hit starts with an open view and no hard mute")
	await seconds(player.recovery.FALL_SECONDS * 0.8)
	check(not player.recovery.shade.visible and player.camera.current, "The view stays open while the body falls")
	await seconds(player.recovery.FALL_SECONDS * 0.2 + player.recovery.DEATH_FADE_SECONDS * 0.5)
	var closure: float = player.recovery.shade.material.get_shader_parameter("closure")
	check(player.recovery.shade.visible and closure > 0.0 and closure < 1.0, "An ordinary death gradually closes the view")
	check(player.is_player_dead, "Recovery near the remains waits for the view to close")
	await until(func() -> bool: return not player.is_player_dead, player.recovery.DEATH_FADE_SECONDS + 1.0)
	check(player.recovery.record.story == null, "No approval is filed without a print")
	check(not player.is_player_dead and station.jobs.is_empty() and player.position.x > 8 and player.global_basis.y.is_equal_approx(Vector3.UP),
		"Missing materials allow upright recovery near the remains")
	var remains := WorldEntities.get_container(player).get_children().filter(func(item): return item is CorpseProp and item.kind == "player")
	check(remains.size() == 1 and remains[0].scrap_yields[ItemNames.UNKNOWN_MATERIAL].x >= recipe.costs[ItemNames.UNKNOWN_MATERIAL], "Recycling player remains covers the next body's anomalous material")
	check(not AudioServer.is_bus_mute(master), "Ordinary revival keeps audio available")
	await frames(95)
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	var raker := preload("res://enemies/raker.tscn").instantiate() as Raker
	raker.position = player.global_position + Vector3.BACK * raker.detection_range * 0.25
	world.add_child(raker)
	raker.set_physics_process(false)
	raker.target_player = raker._find_nearest_player()
	var live_target := raker._build_combat_target(raker.target_player, "player")
	check(live_target.get("node") == player, "Raker acquires the living controller before death")
	raker.current_combat_target = live_target
	raker._last_seen_target = player
	player.sever_part(&"head")
	check(player.is_player_dead and player.recovery.shade.visible and player.recovery.shade.material.get_shader_parameter("closure") == 1.0, "Decapitation closes the view before the next frame")
	check(AudioServer.is_bus_mute(master), "Decapitation immediately mutes the Master bus")
	settings.set_setting(&"master_volume", 0.5, false)
	await frames(1)
	check(AudioServer.is_bus_mute(master), "Changing the volume during the blackout preserves the mute")
	await seconds(player.recovery.SUDDEN_HOLD + player.recovery.RECORD_SECONDS * 0.8)
	var console: DeathConsole = player.recovery.record
	check(console.visible and console.shows(DeathLog.APPROVED), "The console shows the approval")
	var printed := PackedStringArray()
	var widest := 0
	for line in console.story.lines:
		var text := ""
		for part: Array in line.parts: text += part[0]
		widest = maxi(widest, text.length())
		printed.append(text)
	check("\n".join(printed).contains("unit%d: lost" % DispatchNetwork.unit) and console.story.lines[-1].at < console.story.length, "The record files the loss and prints its last line in time")
	check(widest * DeathConsole.GLYPH.x <= DeathConsole.DRAFT.x, "Every line fits the narrowest console (%d characters)" % widest)
	var late := DeathLog.reprint(1, 1, 1, player.recovery.RECORD_SECONDS, "", 0.0, true)
	var refused := DeathLog.reprint(1, 1, 1, player.recovery.RECORD_SECONDS, "", 0.0, false, true)
	check(refused.lines[-1].at < refused.length, "A refused reprint still prints its last line in time (%.2f of %.2f s)" % [refused.lines[-1].at, refused.length])
	check(refused.lines.all(func(line: DeathLog.Line) -> bool: return "".join(line.parts.map(func(part: Array) -> String: return part[0])).length() * DeathConsole.GLYPH.x <= DeathConsole.DRAFT.x), "and fits the narrowest console")
	check(late.lines[-1].at < late.length and late.length > console.story.length, "A record that waits a day still prints its last line in time")
	check(AudioServer.is_bus_mute(master) and station.jobs.is_empty() and rv.has_materials(recipe.costs), "The record is silent and printing has not started")
	check(await until(player.recovery.awaiting_print, player.recovery.RECORD_SECONDS), "The order follows the record")
	check(station.jobs.size() == 1 and station.jobs[0].remaining > recipe.duration * 0.98, "Death places one body order and shows it from the first layer")
	check(not rv.has_materials(recipe.costs) and not player.recovery.record.visible, "The order is paid for and the record is gone")
	await frames(3)
	check(raker._get_current_combat_target_node() == null and not raker._collect_player_candidates().has(player),
		"A player awaiting printing is no longer a cached target or candidate")
	raker._process_sight_search(0.0)
	check(raker._last_seen_target == null, "Raker discards sight memory of the dead controller")
	raker._execute_attack_on_target(live_target)
	raker._physics_process(1.0 / Engine.physics_ticks_per_second)
	check(raker.target_player != player and raker.strike_target.get("node") != player,
		"Raker clears dead-player tracking and cannot start a claw strike on it")
	check(not AudioServer.is_bus_mute(master) and is_equal_approx(db_to_linear(AudioServer.get_bus_volume_db(master)), 0.5), "Watching the print restores the configured volume after decapitation")
	rv.current_power = 0
	station.step_work(.5)
	await frames(3)
	check(player.recovery.stalled and player.recovery.status.text.contains("battery"), "Loss of power explains the stall")
	var interact := InputEventAction.new()
	interact.action = "interact"
	interact.pressed = true
	root.push_input(interact, true)
	await frames(75)
	check(not player.is_player_dead and station.jobs.is_empty() and rv.has_materials(recipe.costs), "Cancelling refunds this order and revives at the corpse")
	raker._refresh_combat_target(false, raker.detection_range)
	check(raker._get_current_combat_target_node() == player, "Raker can acquire the same controller after revival")
	raker.queue_free()
	await frames(95)
	await _interior_revival()
	settings.set_setting(&"master_volume", 0.0, false)
	player.sever_part(&"head")
	await frames(2)
	player.free()
	check(AudioServer.is_bus_mute(master), "Removing a dead player preserves a zero-volume preference")
	settings.set_setting(&"master_volume", 1.0, false)
	check(not AudioServer.is_bus_mute(master), "Removing a dead player releases its temporary mute")
	world.queue_free()
	await process_frame
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: ordinary death and decapitation, funded, unavailable, stalled and underground body recovery")
	quit(0 if failures.is_empty() else 1)

func _interior_revival() -> void:
	# Use the production viewport transition, corpse snapshot and installed cabin.
	var manager := PoiInstanceManager.new()
	world.add_child(manager)
	var entrance := Node3D.new()
	var marker := Marker3D.new()
	marker.name = "ReturnPoint"
	entrance.add_child(marker)
	world.add_child(entrance)
	manager.interior_factory = func() -> PoiInterior:
		var room := PoiInterior.new()
		room.room_count = 2
		room.target_floors = 1
		room.populate_content = false
		return room
	await manager.enter(player, entrance, "recovery-test", 42)
	if manager.state != PoiInstanceManager.State.INDOOR:
		check(false, "Recovery fixture entered the bunker")
		return
	player.drop_backpack_on_death = true
	player.add_item("Scrap", false, "res://props/scrap.tscn", {"id": "bunker-backpack"})
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	var prior := station.queue_recipe(recipe.recipe_id)
	player.kill()
	await seconds(player.ragdoll_control.RESPAWN_DELAY + 0.5)
	check(player.is_player_dead, "The recovery timer waits for the record")
	await until(player.recovery.awaiting_print, player.recovery.FALL_SECONDS + player.recovery.DEATH_FADE_SECONDS + player.recovery.RECORD_SECONDS)
	await frames(3)
	check(player.is_player_dead and station.jobs.size() == 2 and player.recovery.job_id != prior, "Queued revival suppresses the old timer and preserves queue order")
	if not player.recovery.awaiting_print(): return
	check(root.get_camera_3d() == player.recovery.observer and not manager._display.visible, "An indoor death shows the exterior bed camera")
	station.step_work(recipe.duration)
	check(player.is_player_dead and station.jobs.size() == 1, "A previous body delivery cannot revive this death")
	await frames(2)
	station.step_work(recipe.duration)
	await frames(2)
	check(player.is_player_dead and player.recovery.stalled, "Occupied bed prevents handoff at full progress")
	_check_print_ceiling_clearance()
	for output in WorldEntities.get_container(station).get_children():
		if output is PrintedPlayerBody: output.free()
	await frames(2)
	station.step_work(.1)
	await frames(2)
	check(not player.is_player_dead and player.recovery.waking_in_printed_body and player.camera.current, "Completed body owns the waking first-person view")
	check(manager.state == PoiInstanceManager.State.OUTDOOR and player.get_parent() == world and player.global_position.distance_to(station.spawn_marker.global_position) < 1, "Bunker revival returns to the exterior bed")
	check(player.inventory.items.is_empty() and player.current_player_health == player.max_player_health, "The new body has full health and an empty backpack")
	var corpses := 0
	for actor in manager.saved_instances.get("recovery-test", {}).get("actors", []):
		if actor.scene == "res://props/corpse.tscn": corpses += 1
	check(corpses == 1 and station.jobs.is_empty(), "The interior snapshot retains exactly one corpse")
	check(player.is_gameplay_input_blocked(), "Opening eyes precedes control")
	await frames(100)
	check(not player.is_gameplay_input_blocked() and not player.recovery.visible, "Normal input and HUD return after waking")
	check(player.health_bar.feed.lines.any(func(line): return line.source == "LNK"), "Waking in the printed body posts a link notice")
	await manager.enter(player, entrance, "recovery-test", 42)
	check(manager.state == PoiInstanceManager.State.INDOOR and WorldEntities.get_container(player).get_children().any(
		func(item: Node) -> bool: return item is Item and item.persistent_id == "bunker-backpack"),
		"The backpack prop is still in the bunker on return")
	if manager.state == PoiInstanceManager.State.INDOOR: await manager.leave()

func _check_print_ceiling_clearance() -> void:
	var roof: CollisionShape3D = rv.get_node("RoofMiddle/CollisionRear")
	var roof_box := roof.shape as BoxShape3D
	var to_cabin := rv.global_transform.affine_inverse()
	var roof_underside := (to_cabin * roof.global_transform).origin.y - roof_box.size.y * 0.5
	var highest_mesh := -INF
	for node in station.get_node("Details").find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.is_visible_in_tree(): continue
		var cabin_bounds: AABB = to_cabin * mesh.global_transform * mesh.get_aabb()
		highest_mesh = maxf(highest_mesh, cabin_bounds.end.y)
	check(station.print_visual.progress == 1.0 and highest_mesh < roof_underside,
		"The fabricator fits below the cabin roof at the full Body print height")
