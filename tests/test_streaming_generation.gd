extends SceneTree
## Slicing must preserve geometry and collision, including every forest trunk.
## Also covers opening profiles, profile rejection, seeds, streetlight faults and
## the full distant Slender Speaker spawn path on the open world.
const WAIT = preload("res://tests/support/test_wait.gd")
const TERRAIN_HOST = preload("res://tests/support/terrain_host.gd")
const FINGERPRINT = preload("res://tests/support/chunk_fingerprint.gd")
const STREETLIGHT_SCENE = preload("res://world/roadside_kit/streetlight.tscn")
var failures: Array[String] = []

class SiteLoadProbe extends ResourceFormatLoader:
	const PATH := "res://tests/streaming_load_probe.siteprobe"

	func _recognize_path(path: String, _type: StringName) -> bool:
		return path == PATH

	func _load(_path: String, _original_path: String, _use_sub_threads: bool, _cache_mode: int) -> Variant:
		var scene := PackedScene.new()
		scene.set_meta("loaded_on_main_thread", OS.get_thread_caller_id() == OS.get_main_thread_id())
		return scene

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

func run() -> void:
	await _check_headless_site_loading()
	await _check_tree_warmup_recovery()
	_check_opening_profiles()
	await _check_rejected_profiles()
	_check_signed_seeds()
	var world := TERRAIN_HOST.new()
	root.add_child(world)
	current_scene = world
	await _check_streetlight_flicker(world)
	# Cover both benchmark tiles and the separate relay facade worker.
	var field := WorldField.new(42)
	var region := field.regions.plan(field.regions.relay_key(Vector2i.ZERO))
	var relay := field.locations.relay(region)
	var relay_tile := field.tiles.at(relay.building.origin, field.profile)
	for key: Vector2i in [Vector2i.ZERO, Vector2i(3, 2), relay_tile]:
		if not await _check_tile(world, key, key == relay_tile):
			quit(1)
			return
	await _check_distant_speaker(world)
	world.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: sliced generation preserves geometry/collision; opening profiles, streetlight faults and distant encounters hold")
	quit(0 if failures.is_empty() else 1)

func _check_tile(world: Node3D, key: Vector2i, expect_relay: bool) -> bool:
	var reference: Dictionary = {}
	var settings := WorldProfile.new()
	for gradual: bool in [false, true]:
		var chunk := ChunkGenerator.new()
		chunk.set_meta("skip_actors", true)
		chunk.key = key
		world.add_child(chunk)
		await chunk.generate(WorldField.new(42, settings), POISpawner.new(), gradual)
		var body := chunk.get_node("ForestTrunks") as StaticBody3D
		for shape: CollisionShape3D in body.get_children():
			check(shape.shape is BoxShape3D and not shape.disabled, "Trunks retain active box collision")
		check(body.is_inside_tree() and body.collision_layer == 1, "Completed forest participates in physics")
		if not await WAIT.navigation_ready(self, [chunk]):
			check(false, "Navigation bake/publication timed out on %s (gradual=%s)" % [key, gradual])
			return false
		var snapshot := FINGERPRINT.capture(chunk)
		if key == Vector2i.ZERO:
			check(not chunk.sites.is_empty() and chunk.sites[0].plan is SitePlan, "Capture preserves the opening shelter plan")
		if expect_relay:
			check(chunk.get_children().any(func(node): return node is ModularMegashelter), "Relay tile includes the built facade")
		if gradual:
			for category in snapshot:
				check(snapshot[category] == reference[category], "Sliced and immediate generation produce identical %s on %s" % [category, key])
		else:
			reference = snapshot
		var field_ref: WeakRef = weakref(chunk.field)
		chunk.queue_free()
		await process_frame
		check(field_ref.get_ref() == null, "Unloading %s releases its world field and planning caches (gradual=%s)" % [key, gradual])
	return true

func _check_headless_site_loading() -> void:
	if DisplayServer.get_name() != "headless": return
	var loader := SiteLoadProbe.new()
	ResourceLoader.add_resource_format_loader(loader, true)
	var result := {}
	ChunkGenerator._load_site_scene(SiteLoadProbe.PATH, self, result)
	while result.is_empty(): await process_frame
	ResourceLoader.remove_resource_format_loader(loader)
	check(result.scene != null and result.scene.get_meta("loaded_on_main_thread", false),
		"Headless POI scenes load on the main thread to avoid concurrent dummy renderer allocations")

func _check_signed_seeds() -> void:
	const GENERATOR = preload("res://world/world_generator.gd")
	var generator := GENERATOR.new()
	generator.resolve_seed()
	var chosen := generator.world_seed
	generator.resolve_seed()
	check(chosen != -1 and chosen == generator.world_seed, "The automatic seed is resolved only once")
	for explicit: int in [-61, -1, 0, 42]:
		generator.world_seed = explicit
		generator.resolve_seed()
		check(generator.world_seed == explicit, "Explicit seed %d is retained" % explicit)
	generator.free()
	var world := (load("res://world/main_world.tscn") as PackedScene).instantiate()
	var actual := world.get_node("WorldGenerator")
	actual.world_seed = -61
	world._enter_tree()
	check(actual.world_seed == -61, "Production opening placement retains an explicit negative seed")
	world.free()

func _check_tree_warmup_recovery() -> void:
	var host := Node3D.new()
	root.add_child(host)
	TreeFall.prepare(host)
	await process_frame
	check(TreeFall.preparing, "The first tree warmup is still waiting")
	host.free()
	var next := Node3D.new()
	root.add_child(next)
	TreeFall.prepare(next)
	check(await WAIT.until(self, func() -> bool: return TreeFall.prepared and not TreeFall.preparing, 3000), "A new host can finish warmup after the first disappears")
	next.queue_free()
	await process_frame

func _check_streetlight_flicker(world: Node3D) -> void:
	var clock := WorldClock.new()
	clock.set_time(1, 12.0)
	var chunk := Node3D.new()
	world.add_child(chunk)
	var steady := _add_streetlight(chunk, clock, RoadsideStreetlight.Fault.STEADY)
	var dip := _add_streetlight(chunk, clock, RoadsideStreetlight.Fault.DIP)
	var burst := _add_streetlight(chunk, clock, RoadsideStreetlight.Fault.BURST)
	for lamp in [steady, dip, burst]:
		check(_streetlight_energy(lamp).is_zero_approx() and lamp._flicker == null, "Daytime streetlights have no beam, lens emission or scheduled fault")
	clock.set_time(1, 23.0)
	check(_streetlight_energy(steady).is_equal_approx(Vector2.ONE) and steady._flicker == null, "A steady streetlight switches on at night without a tween")
	var dip_events := _sample_streetlight(dip, 32.0)
	var burst_events := _sample_streetlight(burst, 55.0)
	check(_streetlight_energy(steady).is_equal_approx(Vector2.ONE), "Faulty streetlights do not change another lamp's beam or lens")
	check(dip_events.size() >= 2, "A dip streetlight dims and restores repeatedly")
	if dip_events.size() >= 2:
		check(dip_events[0].x >= 1.95 and dip_events[0].x <= 10.05, "Dip profile starts after its randomized delay")
		for event in dip_events:
			check(event.z >= 0.349 and event.z <= 0.601, "Dip profile dims to 35–60% and restores to full")
		var gap := dip_events[1].x - dip_events[0].y
		check(gap >= 6.95 and gap <= 18.05, "Dip profile waits 7–18 seconds between dips (%.2f s)" % gap)
	_check_streetlight_burst(burst_events)
	check(_advance_streetlight_to_dip(burst), "Dawn test reaches an active burst dip")
	var dusk_tweens: Array[Tween] = [dip._flicker, burst._flicker]
	clock.set_time(2, 6.0)
	for lamp in [steady, dip, burst]:
		check(_streetlight_energy(lamp).is_zero_approx() and lamp._flicker == null, "Dawn cancels pending faults and switches off beam and lens")
	for tween in dusk_tweens:
		check(tween != null and not tween.is_valid(), "Dawn kills the active flicker tween")
	clock.set_time(2, 23.0)
	var unload_tween: Tween = burst._flicker
	check(unload_tween != null and unload_tween.is_valid() and not dusk_tweens.has(unload_tween), "The next dusk starts a fresh fault schedule")
	check(_advance_streetlight_to_dip(burst), "Unload test reaches an active burst dip")
	chunk.queue_free()
	await process_frame
	await process_frame # The scene tree drops bound tweens on the frame after deletion.
	check(not is_instance_valid(burst) and unload_tween != null and not unload_tween.is_valid(), "Unloading a chunk frees its lights and their active flicker tweens")
	check(clock.minute_changed.get_connections().is_empty(), "Unloading streetlights releases their clock signal connections")
	clock.free()

func _add_streetlight(parent: Node3D, clock: WorldClock, fault: int) -> RoadsideStreetlight:
	var lamp := STREETLIGHT_SCENE.instantiate() as RoadsideStreetlight
	lamp.configure(clock, Color("ffd19e"), fault, 42)
	parent.add_child(lamp)
	return lamp

func _streetlight_full_energy() -> Vector2:
	var reference := STREETLIGHT_SCENE.instantiate()
	var beam := (reference.get_node("Light") as SpotLight3D).light_energy
	reference.free()
	return Vector2(beam, RoadsideStreetlight.LENS_ENERGY)

func _streetlight_energy(lamp: RoadsideStreetlight) -> Vector2:
	var light := lamp.get_node("Light") as SpotLight3D
	var lens := lamp.get_node("Lens") as MeshInstance3D
	var material := lens.material_override as StandardMaterial3D
	return Vector2(light.light_energy, material.emission_energy_multiplier) / _streetlight_full_energy()

func _advance_streetlight_to_dip(lamp: RoadsideStreetlight) -> bool:
	for step in range(1200):
		var tween := lamp._flicker
		if tween == null or not tween.is_valid(): return false
		tween.pause()
		tween.custom_step(0.025)
		var energy := _streetlight_energy(lamp).x
		if energy >= 0.15 and energy <= 0.45: return true
	return false

func _sample_streetlight(lamp: RoadsideStreetlight, duration: float) -> Array[Vector4]:
	const STEP := 0.025
	var events: Array[Vector4] = []
	var started := -1.0
	var lowest := 1.0
	var dark_duration := 0.0
	var last_dark := 0.0
	var synchronized := true
	for i in range(1, roundi(duration / STEP) + 1):
		var tween: Tween = lamp._flicker
		if tween == null or not tween.is_valid():
			break
		tween.pause()
		tween.custom_step(STEP)
		var energy := _streetlight_energy(lamp)
		synchronized = synchronized and is_equal_approx(energy.x, energy.y)
		var time := i * STEP
		if energy.x < 0.98:
			if started < 0.0:
				started = time
			lowest = minf(lowest, energy.x)
			if is_zero_approx(energy.x):
				dark_duration += STEP
				last_dark = time
		elif started >= 0.0:
			events.append(Vector4(started, time, lowest, dark_duration))
			if dark_duration > 0.0:
				check(time - last_dark >= 0.45 and time - last_dark <= 0.55, "The lamp restores over about half a second after blackout")
			started = -1.0
			lowest = 1.0
			dark_duration = 0.0
	check(synchronized, "A flickering streetlight keeps its beam and lens in sync")
	return events

func _check_streetlight_burst(events: Array[Vector4]) -> void:
	var blackout := -1
	for i in range(events.size()):
		if is_zero_approx(events[i].z):
			blackout = i
			break
	check(blackout == 3 or blackout == 4, "A burst gives three or four dips before complete blackout (%d)" % blackout)
	if blackout < 0:
		return
	check(events[0].x >= 2.95 and events[0].x <= 12.05, "Burst profile starts after its randomized delay")
	for i in range(blackout):
		check(events[i].z >= 0.149 and events[i].z <= 0.451, "Burst dips reach 15–45% brightness")
		var lit_gap := events[i + 1].x - events[i].y
		check(lit_gap >= 0.33 and lit_gap <= 0.68, "Burst dips are separated by about half a second of full light (%.2f s)" % lit_gap)
	check(events[blackout].w >= 0.975 and events[blackout].w <= 2.025, "The lamp stays completely dark for one to two seconds (%.2f s)" % events[blackout].w)
	check(events.size() > blackout + 1, "Burst profile starts another cycle after cooldown")
	if events.size() > blackout + 1:
		var cooldown := events[blackout + 1].x - events[blackout].y
		check(cooldown >= 13.95 and cooldown <= 28.10, "Burst profile cools down for 14–28 seconds (%.2f s)" % cooldown)

static func _scene_profile(scene: PackedScene) -> WorldProfile:
	var world := scene.instantiate()
	var generator := world.get_node("WorldGenerator")
	var profile: WorldProfile = generator.profile.duplicate() if generator.profile != null else WorldProfile.new()
	world.free()
	return profile

func _check_opening_profiles() -> void:
	var production := _scene_profile(load("res://world/main_world.tscn"))
	var sandbox := _scene_profile(load("res://world/cheat_test_world.tscn"))
	var demo := _scene_profile(load("res://world/demo_world.tscn"))
	for profile: WorldProfile in [production, sandbox, demo, WorldProfile.new()]:
		check(profile.generation_version == WorldProfile.CURRENT_GENERATION, "Playable scene profiles use the checkpoint generation")
		check(profile.validation_error().is_empty(), "Playable scene profiles and the default test/playground profile pass validation")
	var reference := WorldField.new(42, production)
	check(reference.opening.definition_id == "orientation_shelter" and reference.opening.building.origin == Vector3.ZERO,
		"The production profile opens at the orientation shelter on the origin")
	var field := WorldField.new(42, sandbox)
	var site := field.opening
	check(site.definition_id == "starting_shelter" and site.building.origin == Vector3.ZERO, "Sandbox puts the old garage at the open-world origin")
	for local: Vector3 in [Vector3(0, 0, -6), Vector3(0, 0, 30)]:
		var point: Vector3 = site.building * local
		var sample := field.surface(point.x, point.z)
		check(sample.reserved and is_equal_approx(sample.height, -0.08), "Old garage and apron retain recessed terrain backing")
	for point: Vector2 in [Vector2(0, -900), Vector2(1180, -1200), Vector2(-2230, 2100)]:
		check(_comparable(field.surface(point.x, point.y)) == _comparable(reference.surface(point.x, point.y)), "Sandbox outdoor terrain matches the production profile")
	check(field.locations.roads_in(Rect2(-1500, -1500, 3000, 3000)).size() == reference.locations.roads_in(Rect2(-1500, -1500, 3000, 3000)).size(),
		"Sandbox uses the production road network")

## A surface sample with its landform and biome blend objects replaced by their values.
static func _comparable(sample: Dictionary) -> Dictionary:
	var result := sample.duplicate()
	var mix: RegionPlanner.Blend = result.mix
	result.mix = [mix.kinds, mix.weights]
	var biome: BiomeMap.BiomeBlend = result.biome
	result.biome = [biome.ids, biome.weights]
	return result

func _check_rejected_profiles() -> void:
	for field_name: String in ["stream_radius", "region_size"]:
		var world := (load("res://world/main_world.tscn") as PackedScene).instantiate()
		var generator := world.get_node("WorldGenerator")
		var profile: WorldProfile = generator.profile.duplicate()
		generator.profile = profile
		generator.world_seed = 42
		if field_name == "stream_radius": profile.stream_radius = 0
		else: profile.region_size = 100
		check(profile.validation_error().begins_with(field_name), "Profile validation rejects " + field_name)
		var print_errors := Engine.print_error_messages
		Engine.print_error_messages = false
		root.add_child(world)
		Engine.print_error_messages = print_errors
		check(generator.profile_error.begins_with(field_name), "Startup reports the invalid profile field")
		check(generator.field == null and generator.active_chunks.is_empty(), "Rejected profile generates no terrain")
		check(not await world.wait_for_play(0) and not world.restore_result.ok, "Rejected profile leaves the world unplayable")
		world.free()

## The nearest rolled encounter cell with a forest candidate, searched outward.
static func _encounter_plan(field: WorldField) -> Dictionary:
	for radius in range(1, 8):
		for x in range(-radius, radius + 1):
			for y in range(-radius, radius + 1):
				if maxi(absi(x), absi(y)) != radius: continue
				var plan := SlenderSpeakerSpawns.plan(field, Vector2i(x, y))
				for point: Vector3 in plan.candidates:
					if SlenderSpeakerSpawns.forest_valid(field, point): return plan
	return {}

## On a clear night the same loaded ground belongs to the lighthouse giant, but
## never while a Slender Speaker walks it or relay coverage protects it.
func _check_lighthouse_turn(generator: WorldGenerator, clock: WorldClock, plan: Dictionary, anchor: Vector3) -> void:
	var speaker := get_first_node_in_group("slender_speaker") as SlenderSpeaker
	var night_plan := {"segment": plan.segment, "tile": plan.tile, "candidates": plan.candidates}
	var turn := func() -> Node:
		generator._lighthouse_night = LighthouseGiantSpawns.night_of(clock)
		generator._lighthouse_spent.clear()
		generator._lighthouse_plans[plan.segment] = night_plan
		generator._spawn_lighthouse(anchor)
		return get_first_node_in_group(LighthouseGiant.GROUP)
	check(turn.call() == null and generator._lighthouse_spent.is_empty(), "Fog spends no lighthouse roll")
	clock.weather.set_weather(Vector3.ZERO, true)
	check(turn.call() == null and generator._lighthouse_spent.is_empty(), "Daylight spends no lighthouse roll")
	clock.set_time(clock.day_number(), 23.0)
	check(turn.call() == null and generator._lighthouse_spent.has(plan.segment), "A living Slender Speaker keeps the lighthouse giant away")
	speaker.remove_from_group("slender_speaker")
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	var world := generator.get_parent()
	network.coverage.append(Vector2(speaker.global_position.x, speaker.global_position.z))
	world.add_child(network)
	check(turn.call() == null, "No lighthouse giant spawns inside relay coverage")
	world.remove_child(network)
	network.free()
	# The Speaker still stands on the only point, so give the lighthouse the space.
	var place := speaker.global_position
	speaker.global_position += Vector3.UP * 400.0
	PhysicsServer3D.body_set_state(speaker.get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM, speaker.global_transform)
	var lighthouse := turn.call() as LighthouseGiant
	check(lighthouse != null, "A clear night puts one lighthouse giant on the loaded ground")
	speaker.global_position = place
	speaker.add_to_group("slender_speaker")
	if lighthouse != null:
		check(lighthouse.giant_navigation_map == generator.giant_navigation_map, "It walks the giant ground")
		check(plan.tile in generator.protected_keys(anchor), "Its ground stays loaded")
		check(PressureSpawns.giant_present(generator), "It reserves the only giant slot")
		lighthouse.free()
	clock.set_time(1, 8.0)

func _check_distant_speaker(world: Node3D) -> void:
	var profile := WorldProfile.new()
	var field := WorldField.new(42, profile)
	var plan := _encounter_plan(field)
	if plan.is_empty():
		check(false, "The fixed seed provides a forest encounter fixture")
		return
	var layout := ChunkLayout.new()
	var candidate: Vector3 = plan.candidates.filter(func(point: Vector3) -> bool: return SlenderSpeakerSpawns.forest_valid(field, point))[0]
	var tile: Vector2i = plan.tile
	var segment: Vector2i = plan.segment
	# Approach from the origin side, midway through the spawn band.
	var toward := -Vector2(candidate.x, candidate.z).normalized()
	var reach := (SlenderSpeakerSpawns.FOREST_MIN_DISTANCE + SlenderSpeakerSpawns.FOREST_MAX_DISTANCE) * 0.5
	var anchor := candidate + Vector3(toward.x, 0, toward.y) * reach
	anchor.y = field.height_at(anchor.x, anchor.z)
	var current := layout.at(anchor, profile)
	var generator := preload("res://world/world_generator.gd").new()
	generator.profile = profile
	generator.world_seed = field.world_seed
	generator.restore_keys.assign(layout.corridor(current, tile))
	generator.restoring_entities = true
	world.add_child(generator)
	generator.set_process(false)
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.weather_running = false
	world.add_child(clock)
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT), true)
	if not await WAIT.generator_idle(self, generator):
		check(false, "The distant forest tiles publish their real giant navigation")
		return
	var tile_entry := func() -> Dictionary:
		var found: Array = generator.active_chunks.filter(func(entry): return entry.key == tile)
		return found[0] if not found.is_empty() else {}
	generator.restoring_entities = false
	clock.weather.set_weather(Vector3.ZERO, true)
	check(generator._preview_keys(anchor, current).is_empty(), "Clear weather needs no forest preview")
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_LIGHT), true)
	check(tile in generator._preview_keys(anchor, current), "Fog previews the approach to a planned encounter beyond ordinary streaming")
	check(tile not in generator.generated_keys and not tile_entry.call().is_empty() and tile_entry.call().node.actors_deferred,
		"A tile restored as a preview still reserves ordinary actors for the normal window")
	var too_far := candidate + Vector3(toward.x, 0, toward.y) * (SlenderSpeakerSpawns.FOREST_MAX_DISTANCE + 60.0)
	generator._spawn_giant_segments(too_far)
	check(segment not in generator.generated_giant_segments, "An out-of-range loaded tile does not consume its encounter")
	var forest_checks: Array[bool] = []
	for point: Vector3 in plan.candidates:
		forest_checks.append(SlenderSpeakerSpawns.forest_valid(generator.field, point))
	check(true in forest_checks, "The encounter fixture has a valid forest candidate")
	generator.field.forest_cache.clear()
	for index in range(forest_checks.size()):
		check(forest_checks[index] == SlenderSpeakerSpawns.forest_valid(generator.field, plan.candidates[index]),
			"Evicting forest plans leaves encounter clearance unchanged")
	var network := DispatchNetwork.new()
	network.name = "DispatchNetwork"
	network.set_process(false)
	network.coverage.append(Vector2(candidate.x, candidate.z))
	world.add_child(network)
	check(generator._preview_keys(anchor, current).is_empty(), "Relay coverage leaves no encounter to preview")
	generator._spawn_giant_segments(anchor)
	check(get_nodes_in_group("slender_speaker").is_empty(), "No giant spawns inside relay coverage")
	generator.generated_giant_segments.erase(segment)
	world.remove_child(network)
	network.free()
	generator._spawn_giant_segments(anchor)
	var giant := get_first_node_in_group("slender_speaker") as SlenderSpeaker
	check(giant != null and segment in generator.generated_giant_segments, "A real distant giant spawns once from the loaded forest tile")
	if giant == null: return
	var distance := sqrt(SlenderSpeakerSpawns.horizontal_distance_squared(anchor, giant.global_position))
	check(distance > RoadSpawns.SAFE_DISTANCE and distance <= SlenderSpeakerSpawns.FOREST_MAX_DISTANCE,
		"The early encounter starts at %.1f m beyond the ordinary monster cutoff" % distance)
	var ordinary := Node3D.new()
	ordinary.add_to_group(Groups.MONSTERS)
	ordinary.position = giant.global_position
	world.add_child(ordinary)
	generator._despawn_entities_behind(anchor)
	check(not giant.is_queued_for_deletion() and ordinary.is_queued_for_deletion() and tile in generator.protected_keys(anchor),
		"The giant keeps its ground beyond ordinary cleanup range while ordinary monsters keep their cutoff")
	_check_lighthouse_turn(generator, clock, plan, anchor)
	var player := Node3D.new()
	player.position = giant.global_position
	world.add_child(player)
	generator.player = player
	profile.stream_radius = 1
	generator._process(0.0)
	check(tile in generator.generated_keys and not tile_entry.call().node.actors_deferred,
		"The normal streaming window activates and records the previewed tile")
	var escaped := giant.global_position + Vector3.RIGHT * (SlenderSpeakerSpawns.ACTIVE_DISTANCE + 1.0)
	generator._despawn_entities_behind(escaped)
	check(giant.is_queued_for_deletion() and tile not in generator.protected_keys(escaped),
		"Leaving the horizontal giant range removes the giant and releases its tile")
