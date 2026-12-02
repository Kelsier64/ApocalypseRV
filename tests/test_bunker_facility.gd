extends SceneTree

const Event := BunkerFacilityProp.Event
const SEED := 42
const WAIT := preload("res://tests/support/test_wait.gd")
const PLACEMENT := preload("res://world/instances/bunker_facility_placement.gd")

var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var bunker := await _build(viewport, SEED)
	if bunker != null:
		var original := _signature(bunker)
		var saved := bunker.snapshot()
		await _check_events(bunker, viewport)
		_check(bunker.snapshot() == saved, "Facility playback must not change the saved payload")
		bunker.free()
		for i in 16: randf()
		bunker = await _build(viewport, SEED + 1, saved)
		if bunker != null:
			_check(_signature(bunker) == original, "Restoring the same layout seed reproduces room faults and fixture poses")
	if is_instance_valid(bunker): bunker.free()
	_check_seed_variation()
	await _check_cache_drop_paths(viewport)
	root.get_node("Sfx").set_listener_viewport(root)
	viewport.free()
	if failures.is_empty(): print("PASS: Bunker facility determinism and visible event sources")
	quit(0 if failures.is_empty() else 1)


func _build(viewport: SubViewport, seed_value: int, saved := {}) -> PoiInterior:
	var bunker := PoiInterior.new()
	bunker.populate_content = false
	viewport.add_child(bunker)
	if not await bunker.build(seed_value, saved):
		_check(false, "Build stage 5 through PoiInterior")
		bunker.free()
		return null
	_check(bunker.facility != null, "One facility scheduler belongs to the bunker")
	return bunker


func _signature(bunker: PoiInterior) -> Dictionary:
	var rooms := {}
	for room in bunker.rooms:
		var dark: bool = room.get_meta(&"bunker_dark", false)
		var signature := []
		for light: Light3D in room.find_children("*", "Light3D", true, false):
			var faulty := light.has_meta(&"bunker_fault")
			_check(not dark or not (light.visible or faulty), "Dark room lights are off and never flicker")
			signature.append([light.name, faulty])
		for tube: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
			_check(not dark or tube.material_override == BunkerLighting.OFF_MATERIAL, "Dark room tubes do not emit")
		for fixture in room.get_node("Furnishings").get_children():
			if not fixture is BunkerFacilityProp and not fixture.has_meta(&"mount_height"): continue
			var screen := fixture.get_node_or_null("Display") as MeshInstance3D
			if screen != null:
				_check(screen.get_active_material(0).emission_enabled != dark, "Screens glow only in lit rooms")
			signature.append([fixture.scene_file_path, fixture.transform])
		rooms[room.name] = signature
	return rooms


func _check_seed_variation() -> void:
	var poses := {}
	var faulty := 0
	for seed_value in range(1, 13):
		var room := preload("res://world/poi_kit/rooms/bunker/v2/entry.tscn").instantiate() as PoiRoom
		root.add_child(room)
		BunkerLighting.add_faults(room, seed_value, "Room_00")
		for light: Light3D in room.find_children("*", "Light3D", true, false):
			if light.has_meta(&"bunker_fault"): faulty += 1
		for source in PLACEMENT.furnish(room, seed_value, "Room_00"):
			poses[source.transform] = true
		room.free()
	_check(poses.size() > 1, "Room placement varies with bunker seed")
	_check(faulty > 0 and faulty < 12, "Seed chooses both faulty and steady fixtures")


func _check_cache_drop_paths(viewport: SubViewport) -> void:
	for seed_value in [41, 47]:
		var bunker := PoiInterior.new()
		bunker.build_timeout_ms = 5000
		viewport.add_child(bunker)
		if not await bunker.build(seed_value):
			_check(false, "Build real bunker with caches for seed %d" % seed_value)
			bunker.free()
			continue
		var pipes := bunker.facility.sources.filter(func(source): return source.kind == BunkerFacilityProp.Kind.PIPE)
		_check(not pipes.is_empty() and not bunker.caches.is_empty(), "Seed %d supplies pipes and caches" % seed_value)
		for pipe: BunkerFacilityProp in pipes:
			var path := pipe.drop_clearance(pipe.global_transform)
			for marker in ["Outlet", "Impact"]:
				var point := pipe.get_node(marker) as Marker3D
				_check(path.grow(0.01).has_point(point.global_position), "Fixture clearance covers the pipe's %s" % marker)
			for cache in bunker.caches:
				var data := PoiFurniturePlacementRules.data_for(cache)
				_check(not path.intersects(cache.global_transform * data.bounds),
					"Seed %d: %s stays clear of the pipe drop path at %s" % [seed_value, cache.cache_id, pipe.get_path()])
		bunker.free()


func _check_events(bunker: PoiInterior, viewport: SubViewport) -> void:
	var facility := bunker.facility
	facility.automatic = false
	var camera := Camera3D.new()
	bunker.add_child(camera)
	camera.current = true
	var sfx := root.get_node("Sfx")
	sfx.set_listener_viewport(viewport, bunker.profile.reverb, bunker.profile.room_tone)
	var ambience := WorldAmbience.new()
	root.add_child(ambience)
	_check(not ambience.play_next() and sfx.room_tone() == null, "The bunker uses only its placed sources for ambience")
	ambience.free()
	var faulty: Light3D
	for light: Light3D in bunker.find_children("*", "Light3D", true, false):
		if light.has_meta(&"bunker_fault"):
			faulty = light
			break
	_check(faulty != null, "The test seed has at least one faulty light")
	if faulty != null:
		_check(await WAIT.until(self, func(): return not faulty.visible, 3500), "A faulty lamp visibly goes out")
		_check(await WAIT.until(self, func(): return faulty.visible, 3500), "The faulty lamp relights")
	for event: BunkerFacilityProp.Event in Event.values():
		var source: BunkerFacilityProp
		for candidate in facility.sources:
			if candidate.allows(event):
				source = candidate
				break
		_check(source != null, "Seed provides a placed source for %s" % Event.find_key(event))
		if source == null: continue
		_check(facility.trigger(event, source), "Scheduler triggers %s" % Event.find_key(event))
		match event:
			Event.FAN_START:
				var rotor := source.get_node("Rotor") as Node3D
				var angle := rotor.rotation.z
				_check(await WAIT.until(self, func(): return not is_equal_approx(rotor.rotation.z, angle), 1500), "Fan rotor accelerates")
				_check(await WAIT.until(self, func(): return source.allows(Event.FAN_STOP), 1500), "Fan finishes starting")
			Event.FAN_STOP:
				var rotor := source.get_node("Rotor") as Node3D
				_check(await WAIT.until(self, func(): return not source.is_processing(), 1500), "Fan rotor stops processing")
				var angle := rotor.rotation.z
				await process_frame
				_check(is_equal_approx(rotor.rotation.z, angle), "Fan rotor holds its angle when stopped")
			Event.PA_STATIC, Event.PA_BROADCAST:
				var activity := source.get_node("Activity") as Node3D
				_check(activity.visible, "PA shows activity during %s" % Event.find_key(event))
				_check(await WAIT.until(self, func(): return not activity.visible, 3500), "PA indicator clears after playback")
			Event.PIPE_KNOCK:
				var collar := source.get_node("Collar") as Node3D
				_check(not is_equal_approx(collar.position.y, 0.07), "Pipe collar jumps during a knock")
				_check(await WAIT.until(self, func(): return source.allows(Event.FALL), 1500), "Pipe finishes shaking")
			Event.FALL, Event.DRIP:
				var falling := source.get_node("Clamp" if event == Event.FALL else "Drop") as Node3D
				var start_y := falling.position.y
				_check(falling.visible, "The pipe releases a visible %s" % Event.find_key(event))
				_check(await WAIT.until(self, func(): return falling.position.y < start_y - 0.1, 1500), "The released object falls")
				_check(await WAIT.until(self, func(): return not falling.visible, 2000), "The falling object clears after impact")


func _check(ok: bool, detail: String) -> void:
	if ok: return
	failures.append(detail)
	push_error("FAIL: " + detail)
