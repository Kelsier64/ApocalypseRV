extends SceneTree
## F6/F9 in the real open main world. A checkpoint snapshot moves the player to
## a walk-in site at negative X and Z, one generated loot Item is taken, then the
## world is saved to disk and loaded back. The site must not restock, and the
## player and RV must arrive where they were saved.
const SHUTDOWN_GUARD = preload("res://tests/support/godot_472_shutdown.gd")
const WAIT = preload("res://tests/support/test_wait.gd")
const OPEN_SITES = preload("res://tests/support/open_sites.gd")
const SAVE_PATH := "user://open_checkpoint_test.save"
var failures: Array[String] = []
var world: Node3D

func _init() -> void:
	SHUTDOWN_GUARD.retain_item_base()
	run.call_deferred()

func check(ok: bool, note: String) -> bool:
	if not ok:
		failures.append(note)
		push_error("FAIL: " + note)
	return ok

func run() -> void:
	world = load("res://world/main_world.tscn").instantiate()
	var generator: Node = world.get_node("WorldGenerator")
	generator.profile = generator.profile.duplicate()
	generator.profile.stream_radius = 1
	generator.world_seed = 42
	root.add_child(world)
	current_scene = world
	if not check(await world.wait_for_play() and await WAIT.generator_idle(self, generator), "The open main world becomes playable"):
		await finish(); return
	var checkpoint: Node = root.get_node("Checkpoint")
	var field: WorldField = generator.field
	var site := OPEN_SITES.find(field, func(candidate: Dictionary) -> bool:
		if candidate.kind != "walk_in" or candidate.building.origin.x > -100.0 or candidate.building.origin.z > -100.0: return false
		var definition := POIConfig.definition_for_site(candidate)
		return definition != null and not definition.barrel_decoy, 20)
	if not check(not site.is_empty(), "Seed 42 has a walk-in site at negative X and Z"):
		await finish(); return
	# Arrive by snapshot, the same path F9 takes, after a skipped tutorial.
	var data: Dictionary = checkpoint.capture_world(world, false)
	if not check(not data.is_empty(), "Capture the opening world (%s)" % checkpoint.last_error):
		await finish(); return
	data.start_state.phase = "started"
	data.start_state.tutorial.status = "skipped"
	data.start_state.tutorial.departure_started = true
	var stand := OPEN_SITES.approach(field, site, 10.0)
	var parking := OPEN_SITES.approach(field, site, 30.0)
	data.player.transform = stand.translated(Vector3.UP * 1.2)
	data.vehicles[0].transform = parking.translated(Vector3.UP * 1.8)
	var keys: Array[Vector2i] = generator.layout.window(generator.layout.at(stand.origin, generator.profile), generator.profile)
	for key in generator.layout.covering(site.bounds, generator.profile):
		if key not in keys: keys.append(key)
	data.chunk_keys.assign(keys)
	# generated_keys stays as captured: these tiles are a first visit.
	if not check(await checkpoint.load_snapshot(world, data), "Move to the site through a staged snapshot (%s)" % checkpoint.last_error):
		await finish(); return
	if not await settle(checkpoint): await finish(); return
	generator = world.get_node("WorldGenerator")
	var loot := site_loot(site)
	check(generator.outdoor_sites.has(site.id) and generator.outdoor_sites[site.id].loaded, "Loading the site tile activates it once")
	if not check(not loot.is_empty(), "The walk-in site %s spawns generated loot" % site.id):
		await finish(); return
	# Take one Item, the way a looted shelf ends up.
	var taken_id: String = loot.keys()[0]
	var taken: Item = loot[taken_id]
	taken.begin_world_transfer()
	taken.free()
	await process_frame
	var remaining := site_loot(site).keys()
	remaining.sort()
	var player := world.get_node("Player") as CharacterBody3D
	var saved_position := player.global_position
	# Streaming may still be finishing tiles around the player's settled pose.
	check(await WAIT.generator_idle(self, world.get_node("WorldGenerator")), "Streaming finishes before F6")
	if not check(checkpoint.save_world(world, SAVE_PATH), "F6 saves at negative coordinates (%s)" % checkpoint.last_error):
		await finish(); return
	var on_disk: Dictionary = checkpoint.read_checkpoint(SAVE_PATH)
	check(not on_disk.is_empty() and on_disk.outdoor_sites.has(site.id), "The saved file records the visited site")
	if not check(await checkpoint.load_world(world, SAVE_PATH), "F9 loads the saved file (%s)" % checkpoint.last_error):
		await finish(); return
	if not await settle(checkpoint): await finish(); return
	generator = world.get_node("WorldGenerator")
	player = world.get_node("Player") as CharacterBody3D
	var restored := site_loot(site).keys()
	restored.sort()
	check(taken_id not in restored, "The taken Item does not come back")
	check(restored == remaining, "The site keeps exactly the loot left behind and does not restock (%d left)" % remaining.size())
	var flat := func(point: Vector3) -> Vector2: return Vector2(point.x, point.z)
	check(flat.call(player.global_position).distance_to(flat.call(saved_position)) < 0.5 and player.global_position.x < 0.0 and player.global_position.z < 0.0,
		"The player arrives at the saved negative coordinates")
	var rv: Chassis = get_nodes_in_group(Groups.CHASSIS).filter(func(node: Node) -> bool: return world.is_ancestor_of(node))[0]
	check(Vector2(rv.global_position.x, rv.global_position.z).distance_to(Vector2(parking.origin.x, parking.origin.z)) < 3.0, "The RV stays parked at the site")
	check(generator.outdoor_sites[site.id].loaded and generator.layout.at(player.global_position, generator.profile) in generator.active_chunks.map(func(entry: Dictionary) -> Vector2i: return entry.key),
		"The loaded world streams the site tile around the player")
	await finish()

## Loose Items inside the site bounds, keyed by scene and horizontal position
## to the decimetre (loot captured mid-settle may drop onto its shelf after a
## load). Sites own loot spatially, the same rule WalkInSites saves by.
func site_loot(site: Dictionary) -> Dictionary:
	var result := {}
	for actor in WorldEntities.get_container(world).get_children():
		if not actor is Item or actor.is_queued_for_deletion() or not site.bounds.has_point(actor.global_position): continue
		var at := (Vector2(actor.global_position.x, actor.global_position.z) * 10.0).round()
		result["%s@%s" % [actor.scene_file_path, at]] = actor
	return result

func settle(checkpoint: Node) -> bool:
	world = current_scene
	return check(await world.wait_for_play() and await WAIT.generator_idle(self, world.get_node("WorldGenerator"))
		and await WAIT.retired_candidates(self, checkpoint), "The loaded world settles")

func finish() -> void:
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE_PATH))
	if is_instance_valid(world):
		world.queue_free()
		await process_frame
	if failures.is_empty(): print("PASS: open-world F6/F9 at negative coordinates keeps a looted site looted")
	quit(0 if failures.is_empty() else 1)
