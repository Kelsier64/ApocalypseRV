extends SceneTree
var failures: Array[String] = []
var fixture_path := "res://.godot/test-checkpoint-failures-%d.save" % OS.get_process_id()
const WAIT = preload("res://tests/support/test_wait.gd")
const ROAD_PROBE = preload("res://tests/support/open_road_probe.gd")

class FaultFiles extends CheckpointFiles:
	var fault := ""
	var padded_size := 0
	func open_file(path: String, mode: int) -> FileAccess:
		if fault == "open": return null
		return super.open_file(path, mode)
	func store(file: FileAccess, data: Dictionary) -> Error:
		if fault == "write": return ERR_FILE_CANT_WRITE
		if fault == "corrupt": return super.store(file, {})
		var error := super.store(file, data)
		if error == OK and padded_size > file.get_length():
			file.seek(padded_size - 1)
			file.store_8(0)
			file.flush()
			error = file.get_error()
		return error
	func copy_file(source: String, target: String) -> Error:
		if fault == "backup": return ERR_FILE_CANT_WRITE
		return super.copy_file(source, target)
	func rename_file(source: String, target: String) -> Error:
		if fault == "rename" and not target.ends_with(".bak"): return ERR_FILE_CANT_WRITE
		return super.rename_file(source, target)

class FailedInterior extends PoiInterior:
	func build(_seed: int, _saved: Dictionary = {}) -> bool:
		return false

class SlowInterior extends PoiInterior:
	func build(_seed: int, _saved: Dictionary = {}) -> bool:
		while not cancelled:
			await get_tree().process_frame
		return false

func _init() -> void:
	_run.call_deferred()

func check(ok: bool, detail: String) -> void:
	if not ok:
		failures.append(detail)
		push_error("FAIL: " + detail)

func _run() -> void:
	var world: Node3D = load("res://world/main_world.tscn").instantiate()
	# Disk faults and transactional rollback do not require 25 terrain tiles
	# on every staged load. Keep real terrain/navigation with a fixed fixture.
	var fixture_generator: Node = world.get_node("WorldGenerator")
	fixture_generator.world_seed = 42
	fixture_generator.profile = WorldProfile.new()
	fixture_generator.profile.stream_radius = 1
	root.add_child(world)
	current_scene = world
	check(await world.wait_for_play(), "Production world becomes ready")
	world.play_ready = false
	check(not await world.wait_for_play(20), "Never-ready state times out instead of passing by frame count")
	world.play_ready = true
	var checkpoint: Node = root.get_node("Checkpoint")
	checkpoint.checkpoint_path = fixture_path
	_test_pressure_resampling(checkpoint, world)
	_test_rejected_save_does_not_spawn(checkpoint, world)
	world.get_node("Player").survival.restore({"hunger": 0.0, "starvation_elapsed": 3.25, "san": -47.5})
	var materials := RecipeCatalog.find("battery").costs.duplicate()
	materials[ItemNames.RUBBER_PLASTIC] = RecipeCatalog.find("wheel").costs[ItemNames.RUBBER_PLASTIC]
	var opening_rv: Chassis = world.get_node("NewRv/Chassis")
	var opening_clock := world.get_node("WorldClock") as WorldClock
	opening_clock.weather.set_weather(Vector3(0.0, 2.0, 0.0), true)
	check(opening_rv.deposit_materials(materials), "Chassis accepts the new recipe materials")
	var opening_slots := opening_rv.get_node("StructureSlots") as RVStructureSlots
	var opening_door := opening_slots.panel("rear") as RVDoor
	opening_door.restore_angles([-deg_to_rad(100.0), 0.0])
	var encounter := world.get_node("CrawlerEncounter") as CrawlerEncounter
	var start: Vector3 = world.get_node("Player").global_position + Vector3(12, 0, -10)
	encounter._begin(PackedVector3Array([start, start + Vector3.RIGHT]), 1, false)
	var orphan := WorldActorSnapshot.capture(encounter.crawler)
	check(not orphan.is_empty(), "The encounter owns a live crawler when F6 captures the world")
	var captured: Dictionary = checkpoint.capture_world(world)
	check(not captured.is_empty() and captured.actors.all(func(record): return record.scene != orphan.get("scene")), "F6 leaves the transient crawler with its controller")
	_press_checkpoint_key(KEY_F6)
	check(checkpoint.message == "Checkpoint saved", "F6 writes the isolated production fixture")
	var feed = world.get_node("Player").health_bar.feed
	check(feed.lines.back().source == "SYS" and feed.lines.back().text == checkpoint.message and checkpoint.label.text.is_empty(), "F6 posts once to the player's feed")
	encounter._clear()
	opening_door.restore_angles([0.0, 0.0])
	var saved: Dictionary = checkpoint.read_checkpoint(fixture_path)
	check(not saved.is_empty(), "Valid fixture reads")
	if saved.is_empty(): quit(1); return
	check(saved.actors.all(func(record): return record.scene != orphan.get("scene")), "The F6 file excludes the live encounter actor")
	for key in materials:
		check(saved.vehicles[0].materials.get(key) == materials[key], "Checkpoint round trip preserves " + key)
	check(saved.player.get("body") == world.get_node("Player").body_state.capture(), "Checkpoint captures authoritative player body state")
	_test_file_size(checkpoint, saved)
	_test_survival_checkpoint(checkpoint, saved)
	await _test_megashelter_checkpoint(checkpoint, saved)
	var interior_checkpoint := await _test_bunker_service_checkpoint(checkpoint, saved)
	var flying_player: CharacterBody3D = world.get_node("Player")
	check(flying_player.set_cheat_flying(true), "Player can enable session flight")
	check(checkpoint.capture_world(world).is_empty() and checkpoint.last_error.get("field") == "player", "Checkpoint rejects a collision-free flight position")
	flying_player.restore_checkpoint_state(saved.player)
	check(not flying_player.is_cheat_flying() and not flying_player.body_collision_shape.disabled, "Restoring checkpoint clears flight and restores the saved body")
	_test_orientation_generation(checkpoint, saved)
	await _test_crouch_checkpoint(checkpoint, world, saved)
	var wounded := saved.duplicate(true)
	wounded.player.body.present.left_leg = false
	wounded.player.body.present.right_arm = false
	check(checkpoint.write_checkpoint(fixture_path + ".body", wounded), "Dismembered checkpoint fixture writes")
	var wounded_roundtrip: Dictionary = checkpoint.read_checkpoint(fixture_path + ".body")
	check(not wounded_roundtrip.is_empty() and wounded_roundtrip.player.body == wounded.player.body, "Player limb state survives checkpoint serialization")
	var legacy_body := saved.duplicate(true)
	legacy_body.player.erase("body")
	check(checkpoint.validation_error(legacy_body) == "player.body", "Current checkpoint requires authoritative body state")
	for kind in ["missing_part", "unknown_part", "part_type", "body_version", "headless_alive"]:
		var bad_body := saved.duplicate(true)
		match kind:
			"missing_part": bad_body.player.body.present.erase("right_leg")
			"unknown_part": bad_body.player.body.present["tail"] = true
			"part_type": bad_body.player.body.present.left_arm = 1
			"body_version": bad_body.player.body.version = 2
			"headless_alive": bad_body.player.body.present.head = false
		check(checkpoint.validation_error(bad_body).begins_with("player.body"), "Reject malformed body " + kind + " before mutation")
	var headless_dead := saved.duplicate(true)
	headless_dead.player.health = 0.0
	headless_dead.player.body.present.head = false
	check(checkpoint.validation_error(headless_dead).is_empty(), "Dead headless player body is valid")
	var retired := saved.duplicate(true)
	var retired_scene := "res://enemies/retired_monster.tscn"
	retired.actors.append({"kind": "monster", "scene": retired_scene, "transform": Transform3D.IDENTITY, "health": 40.0})
	var old_layout := InteriorLayout.generate(42, 12)
	var old_content := {"version": 1, "cargo_id": "", "cargo_room": ""}
	retired.poi["retired-test"] = {"layout": old_layout, "actors": [{"id": "retired-poi", "scene": retired_scene, "transform": Transform3D.IDENTITY, "health": 30.0}], "explored": [], "content": old_content}
	var station: PoiDefinition = POIConfig.definition(&"orbit_plaza")
	retired.outdoor_sites["retired-test"] = {"definition_id": "orbit_plaza", "content_version": station.content_version, "loaded": false,
		"actors": [{"kind": "monster", "scene": retired_scene, "transform": Transform3D.IDENTITY, "health": 20.0}]}
	check(checkpoint.write_checkpoint(fixture_path + ".retired", retired), "Retired-monster fixture writes")
	check(checkpoint.read_checkpoint(fixture_path + ".retired").is_empty(), "Unknown retired scenes are rejected without migration")
	var bad_missing_prop := saved.duplicate(true)
	bad_missing_prop.actors[0].scene = "res://props/retired_prop.tscn"
	check(checkpoint.write_checkpoint(fixture_path + ".missing-prop", bad_missing_prop), "Missing-prop fixture writes")
	check(checkpoint.read_checkpoint(fixture_path + ".missing-prop").is_empty(), "Current schema rejects an unrelated missing Item")
	for kind in ["non_scene", "wrong_kind", "device_type", "nan", "singular", "slot", "profile", "physics", "poi", "service"]:
		var bad := saved.duplicate(true)
		match kind:
			"non_scene": bad.actors[0].scene = "res://project.godot"
			"wrong_kind": bad.actors[0].kind = "monster"
			"device_type": bad.vehicles[0].mounted_items[0].scene = "res://equipment/rv_side_panel.tscn"
			"nan": bad.player.transform.origin.x = NAN
			"singular": bad.player.transform.basis = Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
			"slot": bad.player.slot = 6
			"profile": bad.profile.region_size = "broken"
			"physics": bad.vehicles[0].mounted_items[0].physics = {"mode": 0}
			"poi": bad.poi = {"visited": {"actors": [42]}}
			"service": bad.vehicles[0].mounted_items[0].state.service["charging"] = 42
		check(not checkpoint.validation_error(bad).is_empty(), "Reject " + kind + " before mutation")
	var tiny_regions := saved.duplicate(true)
	tiny_regions.profile.region_size = 100
	check(checkpoint.validation_error(tiny_regions).begins_with("profile."),
		"Checkpoint rejects a region size the planner cannot lay out before staging a world")
	var overflow := saved.duplicate(true)
	overflow.vehicles[0].materials[ItemNames.METAL_PARTS] = 10000
	check(checkpoint.validation_error(overflow).is_empty(), "Preserve legal material overflow")
	var empty := saved.duplicate(true)
	empty.player.items = []
	empty.player.slot = PlayerInventory.MAX_SLOTS - 1
	check(checkpoint.validation_error(empty).is_empty(), "Empty hotbar slot remains legal")
	for i in PlayerInventory.MAX_SLOTS:
		empty.player.items.append({"name": "Scrap", "is_large": false, "scene_path": "res://props/scrap.tscn",
			"state": {"id": "inventory-capacity-%d" % i, "condition": 100.0}})
	empty.player.items[0].is_large = true
	check(checkpoint.validation_error(empty).is_empty(), "A full backpack can contain one large item")
	empty.player.items[1].is_large = true
	check(checkpoint.validation_error(empty) == "player.items.capacity", "Checkpoint rejects two large items")
	empty.player.items[1].is_large = false
	var extra_item: Dictionary = empty.player.items[1].duplicate(true)
	extra_item.state.id += "-overflow"
	empty.player.items.append(extra_item)
	check(checkpoint.validation_error(empty) == "player.items.capacity", "Checkpoint rejects a backpack larger than the hotbar")
	var malformed_legacy := saved.duplicate(true)
	malformed_legacy.version = 1
	malformed_legacy.vehicles = [{"version": 3}]
	check(checkpoint.write_checkpoint(fixture_path + ".legacy", malformed_legacy), "Malformed legacy fixture writes")
	check(checkpoint.read_checkpoint(fixture_path + ".legacy").is_empty(), "Older checkpoint rejected without attempting migration")
	var bytes := FileAccess.get_file_as_bytes(fixture_path)
	var files := FaultFiles.new()
	checkpoint.file_operations = files
	for fault in ["open", "write", "rename", "backup", "corrupt"]:
		files.fault = fault
		check(not checkpoint.write_checkpoint(fixture_path, saved), fault + " failure reported")
		check(checkpoint.last_error.code == ("write" if fault == "corrupt" else fault), fault + " failure distinguished")
		check(FileAccess.get_file_as_bytes(fixture_path) == bytes, fault + " keeps previous save")
		check(not FileAccess.file_exists(fixture_path + ".tmp"), fault + " cleans temporary file")
	checkpoint.file_operations = CheckpointFiles.new()
	check(checkpoint.write_checkpoint(fixture_path, saved), "Successful replacement")
	check(FileAccess.get_file_as_bytes(fixture_path + ".bak") == bytes, "Previous valid save backed up")
	var second := saved.duplicate(true)
	var extra: Dictionary = second.vehicles[0].duplicate(true)
	extra.id += "-second"
	extra.engine_item = {}
	extra.items = []
	var replacements := {}
	for device in extra.mounted_items:
		replacements[device.state.id] = device.state.id + "-second"
	for device in extra.mounted_items:
		device.state.id = replacements[device.state.id]
		if device.support.kind == "item": device.support.id = replacements.get(device.support.id, device.support.id)
		elif device.support.kind in ["chassis", "structure"]: device.support.rv = extra.id
		if device.state.service.has("battery") and not device.state.service.battery.is_empty(): device.state.service.battery.id += "-second"
	for wheel in extra.wheels: wheel.id += "-second"
	second.vehicles.append(extra)
	var original: Chassis = world.get_node("NewRv/Chassis")
	original.unlimited_materials = true
	original.unlimited_fuel = true
	original.unlimited_power = true
	var player: Node = world.get_node("Player")
	player.survival.restore({"hunger": 71.5, "starvation_elapsed": 0.0})
	var original_survival: Dictionary = player.survival.capture()
	var player_pose: Transform3D = player.global_transform
	checkpoint.vehicle_applier = func(rv: Node3D, data: Dictionary) -> bool:
		return false if data.id.ends_with("-second") else VehicleSnapshot.apply(rv, data)
	checkpoint.pending = second
	var result: Dictionary = checkpoint.restore_world(world)
	check(not result.ok and checkpoint.last_error.field == "vehicles[1]", "Second vehicle failure is identified")
	check(is_instance_valid(original) and original.is_inside_tree(), "Failed restore keeps original vehicle")
	check(original.unlimited_materials and original.unlimited_fuel and original.unlimited_power, "Failed vehicle restore preserves original session cheats")
	check(player.global_transform == player_pose and player.is_physics_processing(), "Failed restore keeps player and input")
	check(player.survival.capture() == original_survival, "Failed vehicle restore preserves original hunger state")
	check(get_nodes_in_group(Groups.CHASSIS).size() == 1, "Failed staging leaks no vehicles")
	check(checkpoint.write_checkpoint(fixture_path + ".two", second), "Two vehicle fixture writes")
	check(not await checkpoint.load_world(world, fixture_path + ".two"), "Full load rejects failed second vehicle")
	check(current_scene == world and world.process_mode != Node.PROCESS_MODE_DISABLED, "Full load rollback restores old world")
	check(original.unlimited_materials and original.unlimited_fuel and original.unlimited_power, "Failed full load preserves original session cheats")
	check(player.survival.capture() == original_survival, "Failed full load preserves original hunger state")
	await process_frame
	check(get_nodes_in_group(Groups.CHASSIS).size() == 1, "Full load rollback frees staging groups")
	checkpoint.vehicle_applier = VehicleSnapshot.apply
	checkpoint.world_timeout_ms = 0
	var old_time: Dictionary = world.get_node("WorldClock").capture()
	check(not await checkpoint.load_world(world, fixture_path), "World readiness timeout aborts loading")
	check(current_scene == world and not checkpoint.loading, "Timed-out world leaves original playable")
	check(world.get_node("WorldClock").capture() == old_time, "Failed load does not advance original clock")
	check(player.survival.capture() == original_survival, "Readiness timeout preserves original hunger state")
	check(original.unlimited_materials and original.unlimited_fuel and original.unlimited_power, "Readiness timeout preserves original session cheats")
	checkpoint.world_timeout_ms = 60000
	var manager: PoiInstanceManager = world.get_node("PoiInstances")
	var building := Node3D.new()
	var return_point := Marker3D.new()
	return_point.name = "ReturnPoint"
	building.add_child(return_point)
	world.add_child(building)
	manager.interior_factory = func(): return FailedInterior.new()
	print("FAULT TEST: enter failed build")
	await manager.enter(player, building, "failure", 42)
	print("FAULT TEST: failed build returned")
	check(not manager.busy and manager.active_id.is_empty() and not player.in_ui_mode, "Build failure unlocks player")
	manager.interior_factory = func(): return SlowInterior.new()
	manager.transition_timeout_ms = 20
	print("FAULT TEST: enter timeout")
	await manager.enter(player, building, "timeout", 42)
	print("FAULT TEST: timeout returned")
	check(not manager.busy and manager.state == PoiInstanceManager.State.FAILED and not player.in_ui_mode, "Build timeout clears state")
	manager.transition_timeout_ms = 60000
	manager.enter(player, building, "cancel", 42)
	var first_operation := manager.operation
	manager.enter(player, building, "duplicate", 42)
	check(manager.operation == first_operation, "Repeated entry cannot start a second transition")
	await process_frame
	manager.cancel_transition()
	await process_frame
	check(not manager.busy and player.get_parent() == world and not player.in_ui_mode, "Explicit cancellation restores outdoor player")
	var health: float = player.current_player_health
	player.set_physics_process(false)
	player.current_player_health = 0
	await manager.enter(player, building, "death", 42)
	check(not manager.busy and not player.in_ui_mode, "Player death cancels entry")
	player.current_player_health = health
	player.set_physics_process(true)
	await process_frame
	check(not manager.get_children().any(func(child): return child is SubViewport), "Cancelled transitions release all viewports")
	var sfx := root.get_node("Sfx")
	var sound := SoundEvent.new()
	var stream := AudioStreamWAV.new()
	stream.mix_rate = 8000
	var silence := PackedByteArray()
	silence.resize(stream.mix_rate * 8)
	stream.data = silence
	sound.samples = [stream]
	sound.occlusion_by_position = false
	sound.bus = &"Exterior"
	sound.outdoor_echo_db = -12.0
	checkpoint.vehicle_applier = func(rv: Node3D, data: Dictionary) -> bool:
		var applied := VehicleSnapshot.apply(rv, data)
		check(sfx.play(sound, player), "Old world starts a one-shot immediately before F9 commits")
		check(sfx._echoes.any(func(voice): return voice.stream == stream and voice.playing), "The old world's echo is playing before commit")
		return applied
	var previous_crawler_save := saved.duplicate(true)
	previous_crawler_save.actors.append(orphan)
	previous_crawler_save.poi = interior_checkpoint
	checkpoint.checkpoint_path = fixture_path + ".previous-crawler"
	check(checkpoint.write_checkpoint(checkpoint.checkpoint_path, previous_crawler_save), "Checkpoint with an old encounter record writes")
	var blocked_bytes := FileAccess.get_file_as_bytes(checkpoint.checkpoint_path)
	var menu: Node = player.get_node("SettingsMenu")
	menu.open_menu()
	check(player.settings_open, "Settings menu activates the input gate")
	_press_checkpoint_key(KEY_F6)
	_press_checkpoint_key(KEY_F9)
	await process_frame
	check(not checkpoint.loading and current_scene == world and FileAccess.get_file_as_bytes(checkpoint.checkpoint_path) == blocked_bytes,
		"Settings intercepts both checkpoint keys")
	menu.close_menu()
	var old_world_id := world.get_instance_id()
	_press_checkpoint_key(KEY_F9)
	if not await WAIT.until(self, func() -> bool: return current_scene.get_instance_id() != old_world_id and not checkpoint.loading):
		check(false, "F9 commits the world even with an old encounter record")
		quit(1)
		return
	checkpoint.vehicle_applier = VehicleSnapshot.apply
	check(not (sfx._voices + sfx._echoes).any(func(voice): return voice.stream == stream and voice.playing),
		"Successful F9 stops old-world one-shots and echoes")
	check(current_scene.get_node("PoiInstances").saved_instances == interior_checkpoint, "F9 restores the exact interior content, including preplaced apparitions")
	check(current_scene != world and current_scene.play_ready, "Only completed world becomes current")
	var new_encounter := current_scene.get_node("CrawlerEncounter") as CrawlerEncounter
	check(not is_instance_valid(new_encounter.crawler) and WorldEntities.get_container(current_scene).get_children().all(func(actor): return actor.scene_file_path != orphan.get("scene")),
		"F9 starts with a fresh encounter and no unowned Reverse Crawler")
	check(current_scene.get_node("WorldClock").capture() == saved.clock, "Staged world does not advance the saved clock")
	check(current_scene.get_node("Player").survival.capture() == saved.player.survival, "Successful load restores hunger, starvation remainder, and SAN debt")
	for vehicle in get_nodes_in_group(Groups.CHASSIS):
		if not current_scene.is_ancestor_of(vehicle): continue
		check(not vehicle.unlimited_materials and not vehicle.unlimited_fuel and not vehicle.unlimited_power, "Successful world load resets every vehicle session cheat")
		var restored := VehicleSnapshot.capture(vehicle)
		check(restored.materials == saved.vehicles[0].materials, "World transfer does not refund materials")
		check(restored.mounted_items.size() == saved.vehicles[0].mounted_items.size(), "World transfer retains equipment registry")
		for device in restored.mounted_items:
			var source: Array = saved.vehicles[0].mounted_items.filter(func(entry): return entry.state.id == device.state.id)
			check(source.size() == 1 and device.state.service == source[0].state.service, "World transfer preserves device service " + device.state.id)
	var restored_clock := current_scene.get_node("WorldClock") as WorldClock
	var rain := restored_clock.get_node("WeatherRain") as WeatherRain
	await process_frame
	check(restored_clock.weather.sample().y > 0.0 and not rain.voices.is_empty() and rain.voices.all(func(voice: AudioStreamPlayer) -> bool: return voice.playing), "Rain loops resume in the rainy checkpoint world")
	var dust := restored_clock.get_node("WeatherDust") as WeatherDust
	var restored_rv: Chassis
	for vehicle in get_nodes_in_group(Groups.CHASSIS):
		if current_scene.is_ancestor_of(vehicle) and vehicle.persistent_id == saved.vehicles[0].id:
			restored_rv = vehicle
			break
	check(restored_rv != null, "The saved RV is present in the restored world")
	if restored_rv == null:
		quit(1)
		return
	rain._update_roofs(restored_rv.global_position)
	var roofs_before_move: Array[Transform3D] = rain.roof_transforms.duplicate()
	check(not roofs_before_move.is_empty() and not dust.materials.is_empty(), "Restored fixture has roof shelter and dust materials")
	restored_rv.global_position += restored_rv.global_basis.x * 2.0
	rain._update_roofs(restored_rv.global_position)
	check(rain.roof_transforms != roofs_before_move, "Moving the restored RV moves its shelter")
	for material in dust.materials:
		check(rain.shelter_materials.count(material) == 1, "Restored dust material registers exactly once")
		check(material.get_shader_parameter("roof_count") == rain.roof_transforms.size() and material.get_shader_parameter("roof_origin") == rain.materials[0].get_shader_parameter("roof_origin"), "Dust receives the moved RV roof geometry")
	restored_rv.global_position -= restored_rv.global_basis.x * 2.0
	await _test_restored_door(restored_rv)
	check(FileAccess.get_file_as_bytes(fixture_path) == bytes, "Loading never rewrites source")
	_test_manual_at_retired_site(current_scene)
	# Finish navigation work before destroying the restored procedural world.
	# A successful behavior check must also be able to shut down cleanly.
	if not await WAIT.retired_candidates(self, checkpoint):
		check(false, "Failed checkpoint staging retirement timed out within 60 seconds")
		quit(1)
		return
	var generator: Node = current_scene.get_node("WorldGenerator")
	generator.set_process(false)
	if not await WAIT.until(self, func() -> bool: return not generator.building):
		check(false, "Restored checkpoint terrain build timed out within 60 seconds")
		quit(1)
		return
	if not await WAIT.navigation_bakes_finished(self, current_scene):
		check(false, "Restored checkpoint navigation bake timed out within 60 seconds")
		quit(1)
		return
	await physics_frame
	await process_frame
	current_scene.free()
	await process_frame
	if failures.is_empty(): print("PASS: checkpoint schema, disk faults, second-vehicle rollback, full-world commit and POI failure recovery")
	quit(0 if failures.is_empty() else 1)

func _test_manual_at_retired_site(world: Node3D) -> void:
	var generator: Node = world.get_node("WorldGenerator")
	var tutorial := world.get_node("StartRun/Tutorial") as OrientationController
	var terminal := tutorial.designated_terminal()
	check(terminal != null, "Restored tutorial has its designated terminal")
	if terminal == null: return
	var site: Dictionary = {}
	for key in generator.layout.span(Vector2i.ZERO, Vector2i.ZERO, 6):
		for candidate in generator.field.locations.spawns(key, true):
			if candidate.kind == "walk_in" and candidate.id != generator.field.opening.id and site.is_empty(): site = candidate
	check(not site.is_empty(), "Seed 42 supplies a walk-in site near the opening")
	if site.is_empty(): return
	var identity := terminal.persistent_id
	terminal.detach_from_support()
	terminal.global_position = site.bounds.get_center()
	generator.outdoor_sites[site.id] = {"loaded": true, "actors": []}
	WalkInSites.deactivate(generator, site)
	check(not is_instance_valid(terminal), "Retiring the open site stores the designated terminal")
	check(tutorial.skip_tutorial(), "Skip the tutorial while its terminal is dormant at the open site")
	WalkInSites.activate(generator, site, null)
	var revisited := tutorial.designated_terminal()
	check(revisited != null and revisited.persistent_id == identity and revisited.boot_state().completion == "skipped",
		"Revisiting the open site restores the same terminal with its field manual unlocked")

func _press_checkpoint_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	root.push_input(release)

func _test_rejected_save_does_not_spawn(checkpoint: Node, world: Node3D) -> void:
	var generator: Node = world.get_node("WorldGenerator")
	var player: CharacterBody3D = world.get_node("Player")
	var entry: Dictionary = generator.active_chunks[0]
	var chunk: ChunkGenerator = entry.node
	var original_band: int = entry.key.y
	var original_ready := chunk.giant_navigation_ready
	var segment := 1
	var band := ceili(SlenderSpeakerSpawns.SEGMENT_LENGTH / generator.profile.chunk_length)
	entry.key.y = band
	chunk.giant_navigation_ready = true
	# An eligible plan without a spawn location still consumes the segment.
	generator._giant_plans[segment] = {"band": band, "segment": segment, "candidates": []}
	var ledger: Array = generator.generated_giant_segments.duplicate()
	var actors := get_nodes_in_group(Groups.MONSTERS)
	check(NavigationServer3D.map_get_iteration_id(generator.giant_navigation_map) > 0, "Giant navigation is published for the eligible segment fixture")
	check(player.enter_ui_mode(true), "The rejected checkpoint has a player interaction in progress")
	check(checkpoint.capture_world(world).is_empty() and checkpoint.last_error.code == "state", "Capture rejects the active interaction")
	check(generator.generated_giant_segments == ledger and get_nodes_in_group(Groups.MONSTERS) == actors,
		"Rejected capture leaves the encounter ledger and actors untouched")
	player.exit_ui_mode()
	entry.key.y = original_band
	chunk.giant_navigation_ready = original_ready
	generator.generated_giant_segments.assign(ledger)
	generator._giant_plans.erase(segment)

func _test_restored_door(rv: Chassis) -> void:
	var slots := rv.get_node("StructureSlots") as RVStructureSlots
	var door := slots.panel("rear") as RVDoor
	var leaf := door.get_node("LeafCollision0") as CollisionShape3D
	var open_pose := door.transform * leaf.transform
	var proxy: CollisionShape3D
	for shape: CollisionShape3D in rv._hull._parts["rear"].shapes:
		if shape.transform.is_equal_approx(open_pose):
			proxy = shape
			break
	check(door.open_requested[0] and proxy != null and proxy.disabled, "Open F9 door has a disabled hull proxy")
	if proxy == null: return
	# Lift the frozen RV clear of the shelter so the closing sweep has room.
	var saved_position := rv.global_position
	var was_frozen := rv.freeze
	rv.freeze = true
	rv.global_position += Vector3.UP * 30.0
	await physics_frame
	await physics_frame
	check(door.toggle_leaf(0) == "Door closing", "Restored rear door closes through its normal control")
	for step in 2 * Engine.physics_ticks_per_second:
		await physics_frame
		if is_zero_approx(door.angles[0]): break
	await physics_frame
	await physics_frame
	check(is_zero_approx(door.angles[0]) and not proxy.disabled and proxy.transform.is_equal_approx(door.transform * leaf.transform), "Closed hull proxy matches the real door leaf")
	var old_center := rv.to_global(open_pose.origin)
	var ray := PhysicsRayQueryParameters3D.create(old_center - rv.global_basis.x * 0.3, old_center + rv.global_basis.x * 0.3, 1)
	ray.exclude = [door.get_rid()]
	check(rv.get_world_3d().direct_space_state.intersect_ray(ray).get("collider") != rv, "The chassis leaves no leaf collision at the old open position")
	rv.global_position = saved_position
	rv.freeze = was_frozen

func _test_file_size(checkpoint: Node, saved: Dictionary) -> void:
	var path := fixture_path + ".size"
	var files := FaultFiles.new()
	checkpoint.file_operations = files
	files.padded_size = CheckpointSchema.MAX_BYTES
	check(checkpoint.write_checkpoint(path, saved), "Writer accepts the exact file size limit")
	check(not checkpoint.read_checkpoint(path).is_empty(), "Reader accepts the exact file size limit")
	files.padded_size += 1
	check(not checkpoint.write_checkpoint(path, saved), "Writer rejects a file one byte over the read limit")
	check(not checkpoint.read_checkpoint(path).is_empty(), "An oversized write preserves the readable checkpoint")
	check(not FileAccess.file_exists(path + ".tmp"), "An oversized write removes the temporary file")
	checkpoint.file_operations = CheckpointFiles.new()
	for suffix in ["", ".bak"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path + suffix))

func _test_pressure_resampling(checkpoint: Node, world: Node3D) -> void:
	var pressure := world.get_node("DeviationPressure") as DeviationPressure
	var player := world.get_node("Player") as Node3D
	var field: WorldField = world.get_node("WorldGenerator").field
	var start := world.get_node("StartRun") as StartRun
	var tutorial := start.get_node("Tutorial") as OrientationController
	var original_start := start.capture()
	var original_pose := player.global_transform
	var original_pressure := pressure.capture()
	check(not pressure.enabled and is_equal_approx(pressure.signal_strength_at(player.global_position + Vector3.RIGHT * RoutePressureState.FOREST_START * 4.0), 1.0),
		"The production world ships with route pressure off and full dispatch signal off the road")
	pressure.enabled = true
	var road := ROAD_PROBE.frame(field, RoutePressureState.FOREST_START * 2.0)
	var delta := 1.0 / Engine.physics_ticks_per_second
	start.phase = "started"
	tutorial.status = "skipped"
	tutorial.departure_authorized = true
	tutorial.entry_snapshot = {}
	pressure.restore({})
	player.global_position = road.origin
	pressure._physics_process(delta)
	player.global_position += road.basis.x * RoutePressureState.FOREST_START * 2.0
	var sample := RoutePressureSample.sample(field, player.global_position)
	check(sample.forest_offset > RoutePressureState.FOREST_START and not sample.exempt and pressure._sample_timer > delta,
		"Cross the forest threshold between route samples")
	var path := fixture_path + ".pressure"
	var wrote: bool = checkpoint.save_world(world, path)
	check(wrote, "Save after crossing the forest threshold (%s)" % checkpoint.last_error)
	if wrote:
		var saved: Dictionary = checkpoint.read_checkpoint(path)
		if not saved.is_empty():
			# Reserve the giant slot so its due frame can be measured without spawning an actor.
			var giant_slot := Node3D.new()
			world.add_child(giant_slot)
			giant_slot.add_to_group("slender_speaker")
			var continued := _pressure_timing(pressure, delta)
			player.global_transform = saved.player.transform
			check(pressure.restore(saved.route_pressure), "Restore pressure from the on-disk checkpoint")
			var restored := _pressure_timing(pressure, delta)
			check(restored.x > 0.0 and restored.y > 0.0 and restored.z > restored.y, "Replay reaches entry, fog and giant timing")
			check(continued.is_equal_approx(restored), "Checkpoint replay preserves first-tick entry elapsed, first fog and giant due frames (%s vs %s)" % [continued, restored])
			giant_slot.free()
		else:
			check(false, "Read the forest threshold checkpoint")
		DirAccess.remove_absolute(path)
	player.global_transform = original_pose
	pressure.restore(original_pressure)
	pressure.enabled = false
	start.phase = original_start.phase
	tutorial.status = original_start.tutorial.status
	tutorial.departure_authorized = original_start.tutorial.departure_started
	tutorial.entry_snapshot = original_start.tutorial.get("entry_snapshot", {})

func _pressure_timing(pressure: DeviationPressure, delta: float) -> Vector3:
	pressure._physics_process(delta)
	var entry_elapsed := pressure.state.entry_elapsed
	var fog_tick := 0
	var max_ticks := ceili((RoutePressureState.ENTRY_SECONDS + RoutePressureState.GIANT_SECONDS + 1.0) / delta)
	for tick in range(2, max_ticks + 1):
		pressure._physics_process(delta)
		if fog_tick == 0 and pressure.state.fog > 0.0: fog_tick = tick
		if pressure.state.giant_done: return Vector3(entry_elapsed, fog_tick, tick)
	return Vector3(entry_elapsed, fog_tick, 0)

func _test_survival_checkpoint(checkpoint: Node, saved: Dictionary) -> void:
	check(saved.version == checkpoint.VERSION and saved.vehicles[0].version == VehicleSnapshot.VERSION, "Checkpoint and vehicle records use current versions")
	check(saved.player.get("survival") == {"hunger": 0.0, "starvation_elapsed": 3.25, "san": -47.5}, "Checkpoint disk roundtrip retains starvation remainder and SAN debt")
	for kind in ["missing", "type", "hunger_type", "nan", "infinity", "negative", "overflow", "elapsed_missing", "elapsed_type", "elapsed_nan", "elapsed_infinity", "elapsed_negative", "elapsed_boundary", "fed_remainder", "san_type", "san_nan", "san_infinity", "san_overflow"]:
		var malformed := saved.duplicate(true)
		match kind:
			"missing": malformed.player.erase("survival")
			"type": malformed.player.survival = []
			"hunger_type": malformed.player.survival.hunger = "0"
			"nan": malformed.player.survival.hunger = NAN
			"infinity": malformed.player.survival.hunger = INF
			"negative": malformed.player.survival.hunger = -1.0
			"overflow": malformed.player.survival.hunger = 101.0
			"elapsed_missing": malformed.player.survival.erase("starvation_elapsed")
			"elapsed_type": malformed.player.survival.starvation_elapsed = false
			"elapsed_nan": malformed.player.survival.starvation_elapsed = NAN
			"elapsed_infinity": malformed.player.survival.starvation_elapsed = INF
			"elapsed_negative": malformed.player.survival.starvation_elapsed = -0.01
			"elapsed_boundary": malformed.player.survival.starvation_elapsed = 5.0
			"fed_remainder": malformed.player.survival.hunger = 1.0
			"san_type": malformed.player.survival.san = "0"
			"san_nan": malformed.player.survival.san = NAN
			"san_infinity": malformed.player.survival.san = -INF
			"san_overflow": malformed.player.survival.san = 100.01
		check(checkpoint.validation_error(malformed) == "player.survival", "Reject malformed survival " + kind + " before mutation")
	var before_san := saved.duplicate(true)
	before_san.player.survival.erase("san")
	check(checkpoint.validation_error(before_san).is_empty(), "Current checkpoint format accepts snapshots saved before SAN")
	var restored := PlayerSurvival.new()
	restored.san = -47.5
	restored.restore(before_san.player.survival)
	check(restored.san == 100.0, "Restoring a snapshot saved before SAN uses a full meter")
	var previous := saved.duplicate(true)
	previous.version = 6
	check(checkpoint.validation_error(previous) == "version", "Previous checkpoint version is rejected without migration")

func _test_megashelter_checkpoint(checkpoint: Node, saved: Dictionary) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var inside := PoiInterior.new()
	inside.profile_id = &"megashelter"
	inside.exterior_area = 800.0
	inside.instance_id = "checkpoint-megashelter"
	viewport.add_child(inside)
	var built: bool = await inside.build(913)
	check(built, "Small real megashelter builds a complete checkpoint fixture")
	if built:
		inside.explored.assign([str(inside.layout.rooms[0].id)])
		var snapshot := inside.snapshot()
		var fixture := saved.duplicate(true)
		fixture.poi[inside.instance_id] = snapshot
		check(checkpoint.validation_error(fixture).is_empty(), "Full checkpoint accepts the megashelter layout and loose actors")
		check(checkpoint.write_checkpoint(fixture_path + ".megashelter", fixture), "Megashelter checkpoint writes to disk")
		var restored: Dictionary = checkpoint.read_checkpoint(fixture_path + ".megashelter")
		check(not restored.is_empty() and restored == fixture, "Checkpoint disk roundtrip preserves the exact megashelter manifest, exploration and supplies")
		check(not restored.is_empty() and CheckpointSchema.poi_error(restored.poi).is_empty(), "Disk-restored megashelter remains valid under profile dispatch")
	viewport.queue_free()
	await process_frame

func _test_bunker_service_checkpoint(checkpoint: Node, saved: Dictionary) -> Dictionary:
	var fixture := saved.duplicate(true)
	var id := "checkpoint-service-route"
	var stairs_seed := "bunker-link:v1:44:bunker_stairwell".sha256_text().substr(0, 15).hex_to_int()
	var hall_seed := ("bunker-link:v1:%d:bunker_dark_column_hall" % stairs_seed).sha256_text().substr(0, 15).hex_to_int()
	for route in [
		[&"bunker", "", 44],
		[&"bunker_stairwell", ":liminal-stairs", stairs_seed],
		[&"bunker_dark_column_hall", ":liminal-stairs:column-hall", hall_seed],
		[&"bunker", ":apparitions", 2],
	]:
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		root.add_child(viewport)
		var inside := PoiInterior.new()
		inside.profile_id = route[0]
		inside.instance_id = id + route[1]
		viewport.add_child(inside)
		var built: bool = await inside.build(route[2])
		check(built, "Build real checkpoint fixture for " + str(route[0]))
		if built:
			inside.explored.assign([str(inside.layout.rooms[0].id)])
			fixture.poi[inside.instance_id] = inside.snapshot()
			if inside.profile_id == &"bunker": _check_bunker_loot(inside)
		viewport.queue_free()
		await process_frame
		if not built: return {}
	check(fixture.poi[id].layout.has("stair_access"), "Disk fixture includes a committed bunker service access")
	check(fixture.poi[id + ":liminal-stairs"].layout.get("stair_destination") == "bunker_dark_column_hall", "Disk fixture includes the committed stair destination")
	var invalid := fixture.duplicate(true)
	invalid.poi[id + ":liminal-stairs"].layout.stair_destination = "unknown_room"
	check(not checkpoint.validation_error(invalid).is_empty(), "Checkpoint rejects an invalid saved stair destination")
	check(checkpoint.validation_error(fixture).is_empty(), "Full checkpoint accepts all service route profiles")
	var path := fixture_path + ".service-route"
	check(checkpoint.write_checkpoint(path, fixture), "Bunker service route checkpoint writes to disk")
	var restored: Dictionary = checkpoint.read_checkpoint(path)
	check(not restored.is_empty() and restored == fixture, "Disk roundtrip preserves bunker service access, both child layouts and exploration")
	check(fixture.poi[id + ":apparitions"].actors.any(func(actor): return actor.scene == BlackApparition.SCENE_PATH),
		"Full checkpoint includes a preplaced Black Apparition")
	return fixture.poi


func _check_bunker_loot(inside: PoiInterior) -> void:
	var distances := InteriorLayout.distances(inside.layout)
	var farthest := 0.0
	for index in InteriorContentGenerator.eligible_rooms(inside.layout, inside.profile):
		farthest = maxf(farthest, distances[index])
	var jackpot := inside.entities.get_children().filter(func(item): return item is Item and item.persistent_id == inside.content.cargo_id)
	check(jackpot.size() == 1, "Bunker contains exactly one jackpot")
	if jackpot.size() != 1: return
	var room_index: int = inside.layout.rooms.find_custom(func(room): return room.id == inside.content.cargo_room)
	check(room_index >= 0 and is_equal_approx(distances[room_index], farthest), "Jackpot occupies the deepest eligible room")
	var item: Item = jackpot[0]
	var jackpot_table := inside.profile.content_rules.jackpot
	check(jackpot_table.scenes().any(func(scene: PackedScene): return scene.resource_path == item.scene_file_path), "Jackpot is drawn from the configured pool")
	check(not inside.snapshot().has("caches"), "Bunker snapshot omits indoor crates")
	var retired := inside.snapshot()
	retired.content.version -= 1
	check(CheckpointSchema.poi_error({"bunker": retired}).ends_with(".content.version"), "Bunker rejects the retired content version")
	for actor in inside.entities.get_children():
		if actor is Item and actor.scene_file_path == ScavengeLoot.CIRCUIT_BOARD_RACK:
			check(":band:2:" in actor.persistent_id, "Circuit Board Rack spawns on the floor in the deep bunker band")

func _test_orientation_generation(checkpoint: Node, saved: Dictionary) -> void:
	check(saved.version == checkpoint.VERSION and saved.generation_version == WorldProfile.CURRENT_GENERATION and saved.world_id == "shelter", "Production capture uses the current checkpoint and terrain identity")
	var orientation := saved.duplicate(true)
	orientation.start_state.tutorial.erase("entry_snapshot")
	orientation.start_state.tutorial.entry_snapshot = orientation.duplicate(true)
	check(checkpoint.validation_error(orientation).is_empty(), "Current orientation retry entry validates")
	check(checkpoint.write_checkpoint(fixture_path + ".orientation", orientation), "Current shelter checkpoint writes")
	var roundtrip: Dictionary = checkpoint.read_checkpoint(fixture_path + ".orientation")
	check(not roundtrip.is_empty() and roundtrip == orientation, "Current course and retry entry survive disk serialization unchanged")
	if not roundtrip.is_empty():
		# Verify prepare wiring off-tree, without another terrain/navigation build.
		var candidate: Node3D = load("res://world/main_world.tscn").instantiate()
		checkpoint.pending = roundtrip
		checkpoint.prepare_world(candidate)
		checkpoint.pending = {}
		var generator: Node = candidate.get_node("WorldGenerator")
		var start_run: StartRun = candidate.get_node("StartRun")
		check(generator.profile.generation_version == WorldProfile.CURRENT_GENERATION and generator.profile.stream_radius == roundtrip.profile.stream_radius, "Preparation retains the current terrain identity")
		check(start_run.is_orientation_shelter() and start_run.bay_gate_count() == 1, "Preparation restores the one-gate orientation shelter")
		check(start_run.get_node("Tutorial").capture() == roundtrip.start_state.tutorial, "Preparation restores the complete current course and retry entry")
		candidate.free()
	for field in ["chunk_keys", "generated_keys"]:
		var invalid := saved.duplicate(true)
		invalid[field] = [Vector2i(-1, 2)]
		check(checkpoint.validation_error(invalid).is_empty(), "Accept any grid tile in " + field)
		invalid[field] = [Vector2i(ChunkLayout.KEY_LIMIT + 1, 0)]
		check(checkpoint.validation_error(invalid) == field, "Reject an out-of-range tile in " + field)
		invalid[field] = [Vector2i.ZERO, Vector2i.ZERO]
		check(checkpoint.validation_error(invalid) == field, "Reject repeated chunk in " + field)
	var dormant := saved.duplicate(true)
	dormant.dormant_items[Vector2i.ZERO] = []
	check(checkpoint.validation_error(dormant).is_empty(), "Dormant items accept a grid key")
	dormant.dormant_items[Vector2i(-1, 3)] = []
	check(checkpoint.validation_error(dormant).is_empty(), "Dormant items accept a negative grid key")
	dormant.dormant_items[Vector2i(0, -ChunkLayout.KEY_LIMIT - 1)] = []
	check(checkpoint.validation_error(dormant) == "dormant_items.key", "Reject out-of-range dormant items")
	for version in [2, 6, 10, 14, 18, 19, 20]:
		var unsupported := saved.duplicate(true)
		unsupported.generation_version = version
		check(checkpoint.validation_error(unsupported) == "generation_version", "Reject unsupported terrain identity v%d" % version)
		unsupported.generation_version = WorldProfile.CURRENT_GENERATION
		unsupported.profile.generation_version = version
		check(checkpoint.validation_error(unsupported) == "profile.generation_version", "Reject unsupported terrain profile v%d" % version)
	for identity in ["legacy", "unknown", "res://world/test_world.tscn"]:
		var unsupported := saved.duplicate(true)
		unsupported.world_id = identity
		check(checkpoint.validation_error(unsupported) == "world_id", "Reject unsupported world identity " + identity)
	for key in ["world_id", "profile", "generation_version", "start_state", "clock", "weather", "generated_keys", "generated_giant_segments", "route_pressure", "destroyed_trees", "dormant_items", "outdoor_sites"]:
		var incomplete := saved.duplicate(true)
		incomplete.erase(key)
		check(checkpoint.validation_error(incomplete) == "data.fields", "Require current capture field " + key)
	for key in saved.profile:
		var incomplete := saved.duplicate(true)
		incomplete.profile.erase(key)
		check(checkpoint.validation_error(incomplete) == "profile.fields", "Require current profile field " + key)
	var wrong_opening := saved.duplicate(true)
	wrong_opening.profile.opening_shelter = "starting_shelter"
	check(checkpoint.validation_error(wrong_opening) == "profile.opening_shelter", "Orientation checkpoints reject a different opening shelter")
	var missing_course := saved.duplicate(true)
	missing_course.start_state.erase("tutorial")
	check(checkpoint.validation_error(missing_course) == "start_state.tutorial", "Current checkpoint requires its orientation course")
	var wrong_gates := saved.duplicate(true)
	wrong_gates.start_state.bay_gates = [false, false, false, false, false, false, false, false]
	check(checkpoint.validation_error(wrong_gates) == "start_state.bay_gates", "Reject the old eight-gate course")
	for version in [1, 2, 3]:
		var old_course := saved.duplicate(true)
		old_course.start_state.tutorial.version = version
		check(not checkpoint.validation_error(old_course).is_empty(), "Reject older orientation course v%d" % version)
	check(not roundtrip.is_empty() and saved.start_state.tutorial.workshop.version == 3 and roundtrip.start_state.tutorial.workshop == saved.start_state.tutorial.workshop, "Complete current Workshop v3 survives roundtrip")
	for version in [1, 2]:
		var old_workshop := saved.duplicate(true)
		old_workshop.start_state.tutorial.workshop.version = version
		check(not checkpoint.validation_error(old_workshop).is_empty(), "Reject old workshop v%d" % version)
	var migration := saved.duplicate(true)
	migration.start_state.tutorial.workshop["migration_pending"] = true
	check(not checkpoint.validation_error(migration).is_empty(), "Reject retired workshop migration flags")
	var nested := orientation.duplicate(true)
	nested.start_state.tutorial.entry_snapshot.start_state.tutorial.entry_snapshot = saved.duplicate(true)
	check(checkpoint.validation_error(nested) == "start_state.tutorial.entry_snapshot.start_state.tutorial.entry_snapshot.nested", "Reject recursive retry ownership")
	var wrong_terminal := saved.duplicate(true)
	wrong_terminal.start_state.tutorial.erase("entry_snapshot")
	var wrong_terminal_actor: Dictionary = saved.actors.filter(func(actor): return actor.kind == "item" and actor.scene != "res://equipment/training_terminal.tscn")[0].duplicate(true)
	wrong_terminal_actor.state.id = "checkpoint-wrong-terminal-item"
	wrong_terminal.actors.append(wrong_terminal_actor)
	wrong_terminal.start_state.tutorial.terminal_id = wrong_terminal_actor.state.id
	check(checkpoint.validation_error(wrong_terminal) == "start_state.tutorial.terminal_id", "Retain orientation Item identity validation")

func _test_crouch_checkpoint(checkpoint: Node, world: Node3D, saved: Dictionary) -> void:
	var actor: CharacterBody3D = world.get_node("Player")
	actor.set_physics_process(false)
	actor.crouching = true
	actor._apply_body_collision()
	check(checkpoint.save_world(world, fixture_path + ".crouch"), "Crouched production player checkpoint writes")
	var crouched: Dictionary = checkpoint.read_checkpoint(fixture_path + ".crouch")
	check(not crouched.is_empty() and crouched.player.get("crouching") == true, "Crouched posture survives disk serialization")
	if not crouched.is_empty():
		# Place the roof between the shortened and full controller heights.
		var ceiling := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(2, .15, 2)
		collision.shape = box
		ceiling.add_child(collision)
		world.add_child(ceiling)
		ceiling.global_position = crouched.player.transform.origin + Vector3.UP * 1.425
		await physics_frame
		actor.restore_checkpoint_state(crouched.player)
		check(actor.is_crouching() and is_equal_approx(actor.body_collision_shape.shape.height, actor.CROUCH_HEIGHT), "Restore immediately installs saved crouch capsule under a low ceiling")
		check(not actor._crouch_standing_volume_clear(), "Saved crouched location rejects standing through its ceiling")
		ceiling.free()
	for key in ["crouching", "stamina", "stamina_exhausted"]:
		var incomplete := saved.duplicate(true)
		incomplete.player.erase(key)
		check(checkpoint.validation_error(incomplete) == "player." + key, "Current checkpoint requires player " + key)
	actor.restore_checkpoint_state(saved.player)
	check(not actor.is_crouching() and is_equal_approx(actor.body_collision_shape.shape.height, actor.standing_collision_shape.height), "Current standing checkpoint restores the standing capsule")
	var injured: Dictionary = saved.player.duplicate(true)
	injured["crouching"] = true
	injured.body.present.left_leg = false
	actor.restore_checkpoint_state(injured)
	check(actor.is_crawling() and not actor.is_crouching() and absf(actor.body_collision_shape.basis.y.dot(Vector3.UP)) < .001, "Saved crouching never overrides injury crawling")
	for value: Variant in [1, "true", null]:
		var malformed := saved.duplicate(true)
		malformed.player["crouching"] = value
		check(checkpoint.validation_error(malformed) == "player.crouching", "Checkpoint rejects nonboolean crouching before mutation")
	actor.restore_checkpoint_state(saved.player)
	actor.set_physics_process(true)
