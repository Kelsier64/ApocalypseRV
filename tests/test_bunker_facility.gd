extends SceneTree

const Event := BunkerFacilityProp.Event
const SEED := 42
const WAIT := preload("res://tests/support/test_wait.gd")
const PLACEMENT := preload("res://world/instances/bunker_facility_placement.gd")
const HANGING_WIRE := preload("res://world/poi_kit/hazards/hanging_wire.tscn")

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
	await _check_supply_drop_paths(viewport)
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
	var announcement := bunker.facility._events[BunkerFacilityProp.Event.PA_BROADCAST].samples[0] as AudioStreamWAV
	var ident := SupervisorVoice.IDENT.data
	_check(announcement.data.size() > ident.size() and announcement.data.slice(0, ident.size()) == ident, "The bunker's broadcast opens with the network ident")
	return bunker


func _signature(bunker: PoiInterior) -> Dictionary:
	var rooms := {}
	for room in bunker.rooms:
		var dark: bool = room.get_meta(&"bunker_dark", false)
		var signature := []
		var visuals := room.get_node("Visuals")
		for light: Light3D in visuals.find_children("*", "Light3D", true, false):
			var faulty := light.has_meta(&"bunker_fault")
			_check(not dark or not (light.visible or faulty), "Dark room lamps are off and never flicker (%s)" % light.get_path())
			_check(light.has_node("ClearAir") == ForestFog.supported(), "Haze stays clear of the lamp core (%s)" % light.get_path())
			signature.append([light.name, faulty, light.position, light.light_color])
		for tube: MeshInstance3D in room.find_children("LampTube*", "MeshInstance3D", true, false):
			_check(not dark or tube.material_override == BunkerLighting.OFF_MATERIAL, "Dark room tubes do not emit")
		for fixture in room.get_node("Furnishings").get_children():
			if not fixture is BunkerFacilityProp and not fixture.has_meta(&"mount_height"): continue
			var screen := fixture.get_node_or_null("Display") as MeshInstance3D
			if screen != null:
				_check(screen.get_active_material(0).emission_enabled != dark, "Screens glow only in lit rooms")
			signature.append([fixture.scene_file_path, fixture.transform])
		signature.append_array(_check_services(room))
		signature.append_array(_check_dressing(room))
		rooms[room.name] = signature
	return rooms


func _check_dressing(room: PoiRoom) -> Array:
	const DRESSING := preload("res://world/instances/bunker_room_dressing.gd")
	var signature := []
	var raker := preload("res://enemies/raker.tscn").instantiate()
	var tallest: float = raker.get_node("CollisionShape").shape.height
	raker.free()
	_check(DRESSING.HEADROOM > tallest, "Overhead services clear a standing Raker")
	for part in room.get_node("Visuals").get_children():
		var title := str(part.name)
		if not title.begins_with("Overhead") and not title.begins_with("Debris"): continue
		var bounds: AABB = part.get_aabb()
		signature.append([title, bounds])
		if title.begins_with("Debris"): _check(bounds.end.y < 0.25, "Unsolid debris stays ankle high (%s)" % room.name)
		elif title.begins_with("OverheadCable"): _check(bounds.position.y >= DRESSING.CABLE_LOW, "Loose cables stay overhead (%s)" % room.name)
		else: _check(bounds.position.y > tallest, "Ceiling ribs and services leave headroom (%s)" % room.name)
	return signature


func _check_services(room: PoiRoom) -> Array:
	var signature := []
	var geometry := PoiFurniturePlacementRules.room_geometry(room)
	var sources := room.get_node("Furnishings").get_children().filter(
		func(node): return node.has_meta(&"mount_height") or node is BunkerGenerator)
	for hazard in room.get_children():
		if hazard is BunkerHazard and hazard.kind in [BunkerHazard.Kind.STEAM, BunkerHazard.Kind.WATER]:
			sources.append(hazard)
	for source in sources:
		var run := room.get_node_or_null("Services_" + source.name) as MeshInstance3D
		_check(run != null and run.mesh != null, "Fitted services at %s" % source.get_path())
		if run == null or run.mesh == null: continue
		_check(run.global_transform.is_equal_approx(source.global_transform), "Services align with %s" % source.name)
		var casing := PoiFurniturePlacementRules.data_for(source).bounds
		var bounds := run.get_aabb()
		_check(bounds.intersects(casing), "Connection touches %s" % source.name)
		if (source is BunkerFacilityProp and source.kind == BunkerFacilityProp.Kind.PIPE) or (source is BunkerHazard and source.kind == BunkerHazard.Kind.STEAM):
			_check(bounds.position.x < casing.position.x and bounds.end.x > casing.end.x, "Both pipe ends connect")
		else:
			_check(bounds.end.y > casing.end.y, "A feed or duct extends above %s" % source.get_path())
		for piece: MeshInstance3D in [run] + run.get_children():
			var pose := room.global_transform.affine_inverse() * piece.global_transform
			var volume := pose * piece.get_aabb()
			_check(room.occupancy().grow(0.001).encloses(volume) and volume.end.y <= room.clear_height + 0.001,
				"Services fit inside %s" % piece.get_path())
			var vertices: PackedVector3Array = piece.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			signature.append([piece.name, pose, hash(vertices)])
			for door in geometry.doorways:
				var clearance := door.pose * door.volume(0.01)
				if not volume.intersects(clearance): continue
				for point in vertices:
					if clearance.has_point(pose * point):
						_check(false, "%s intrudes on %s" % [piece.get_path(), door.id])
						break
	return signature


func _check_seed_variation() -> void:
	var poses := {}
	var faulty := 0
	for seed_value in range(1, 13):
		var room := preload("res://world/poi_kit/rooms/bunker/v2/entry.tscn").instantiate() as PoiRoom
		root.add_child(room)
		var wire := HANGING_WIRE.instantiate() as BunkerHazard
		room.add_child(wire)
		wire.advance()
		BunkerLighting.add_faults(room, seed_value, "Room_00")
		_check(not wire.get_node("Flash").has_meta(&"bunker_fault"), "Lamp faults skip a live hazard flash (seed %d)" % seed_value)
		for light: Light3D in room.get_node("Visuals").find_children("*", "Light3D", true, false):
			if light.has_meta(&"bunker_fault"): faulty += 1
		for source in PLACEMENT.furnish(room, seed_value, "Room_00"):
			poses[source.transform] = true
		room.free()
	_check(poses.size() > 1, "Room placement varies with bunker seed")
	_check(faulty > 0 and faulty < 12, "Seed chooses both faulty and steady fixtures")


func _check_supply_drop_paths(viewport: SubViewport) -> void:
	for seed_value in [41, 47]:
		var bunker := PoiInterior.new()
		viewport.add_child(bunker)
		if not await bunker.build(seed_value):
			_check(false, "Build bunker with loose supplies for seed %d" % seed_value)
			bunker.free()
			continue
		var pipes := bunker.facility.sources.filter(func(source): return source.kind == BunkerFacilityProp.Kind.PIPE)
		for room in bunker.rooms: _check_services(room)
		var supplies := bunker.entities.get_children().filter(func(actor): return actor is Item)
		_check(not pipes.is_empty() and not supplies.is_empty(), "Seed %d supplies pipes and loose items" % seed_value)
		for pipe: BunkerFacilityProp in pipes:
			var path := pipe.drop_clearance(pipe.global_transform)
			for marker in ["Outlet", "Impact"]:
				var point := pipe.get_node(marker) as Marker3D
				_check(path.grow(0.01).has_point(point.global_position), "Fixture clearance covers the pipe's %s" % marker)
			for item: Item in supplies:
				_check(not path.intersects(item.global_transform * item.get_placement_bounds()),
					"Seed %d: %s stays clear of the drop path at %s" % [seed_value, item.persistent_id, pipe.get_path()])
		bunker.free()


func _check_events(bunker: PoiInterior, viewport: SubViewport) -> void:
	var facility := bunker.facility
	facility.automatic = false
	var camera := Camera3D.new()
	bunker.add_child(camera)
	camera.current = true
	var sfx := root.get_node("Sfx")
	sfx.set_listener_viewport(viewport, bunker.profile.reverb, bunker.profile.room_tone, bunker.profile.stray_sounds)
	var ambience := WorldAmbience.new()
	root.add_child(ambience)
	_check(sfx.room_tone() != null and not ambience.play_next(), "The bunker hums, and only its placed sources drip and creak")
	ambience.free()
	await _check_flicker(bunker, viewport)
	for event: BunkerFacilityProp.Event in Event.values():
		var source: BunkerFacilityProp
		for candidate in facility.sources:
			if candidate.allows(event):
				source = candidate
				break
		_check(source != null, "Seed provides a placed source for %s" % Event.find_key(event))
		if source == null: continue
		var collar := source.get_node_or_null("Collar") as Node3D
		var collar_rest_y := collar.position.y if collar != null else 0.0
		_check(facility.trigger(event, source), "Scheduler triggers %s" % Event.find_key(event))
		match event:
			Event.FAN_START:
				var rotor := source.get_node("Rotor") as Node3D
				var angle := rotor.rotation.z
				_check(await WAIT.until(self, func(): return not is_equal_approx(rotor.rotation.z, angle), 1500), "Fan rotor accelerates")
				_check(await WAIT.until(self, func(): return source.allows(Event.FAN_STOP), roundi(source.SPIN_UP * 1000.0) + 1500), "Fan finishes starting")
				_check(source._motor != null and source._motor.playing and source._motor.bus == &"Exterior", "Running fan has a local motor in the room")
			Event.FAN_STOP:
				var rotor := source.get_node("Rotor") as Node3D
				_check(await WAIT.until(self, func(): return not source.is_processing(), roundi(source.SPIN_DOWN * 1000.0) + 1500), "Fan rotor stops processing")
				_check(source._motor == null or not source._motor.playing, "Stopped rotor silences its motor")
				var angle := rotor.rotation.z
				await process_frame
				_check(is_equal_approx(rotor.rotation.z, angle), "Fan rotor holds its angle when stopped")
			Event.PA_STATIC, Event.PA_BROADCAST:
				var activity := source.get_node("Activity") as Node3D
				_check(activity.visible, "PA shows activity during %s" % Event.find_key(event))
				_check(await WAIT.until(self, func(): return not activity.visible, 3500), "PA indicator clears after playback")
			Event.PIPE_KNOCK:
				_check(not is_equal_approx(collar.position.y, collar_rest_y), "Pipe collar jumps during a knock")
				_check(await WAIT.until(self, func(): return source.allows(Event.FALL), 1500), "Pipe finishes shaking")
			Event.FALL:
				var falling := source.get_node("Clamp") as Node3D
				var start_y := falling.position.y
				_check(falling.visible, "The pipe releases a visible %s" % Event.find_key(event))
				_check(await WAIT.until(self, func(): return falling.position.y < start_y - 0.1, 1500), "The released object falls")
				_check(await WAIT.until(self, func(): return not falling.visible, 2000), "The falling object clears after impact")

	await _check_leaks(bunker, camera)
	await _check_automatic(facility, camera, viewport)


func _check_leaks(bunker: PoiInterior, camera: Camera3D) -> void:
	var pipe: BunkerFacilityProp
	for source in bunker.facility.sources:
		if source.kind == BunkerFacilityProp.Kind.PIPE: pipe = source
	_check(pipe != null and pipe.leak != null, "A leaking pipe drips on its own")
	for leak: BunkerDrip in bunker.leaks + ([pipe.leak] if pipe != null else []):
		var ground := leak.to_global(Vector3.DOWN * leak.drop)
		var puddle := (pipe.get_node("Puddle") if leak == pipe.leak else leak.get_node_or_null("Puddle")) as BunkerPuddle
		var room := leak.get_parent() as PoiRoom
		if room != null:
			var level := room.to_local(ground).y
			var flooded := bunker.flood_in(bunker.rooms.find(room)) != null
			_check(is_equal_approx(level, BunkerFlood.SETTINGS.flood_depth if flooded else 0.0), "Drops land on the surface below (%s)" % leak.get_path())
			_check(leak.position.y <= room.clear_height + 0.05 and leak.position.y > 2.0, "Leaks start overhead (%s)" % leak.get_path())
		if puddle == null: continue
		camera.global_position = ground + Vector3.UP
		_check(await WAIT.until(self, func(): return puddle._drips.count(Vector4.ZERO) < puddle.SLOTS, 15000), "Falling drops ring the puddle (%s)" % leak.get_path())
		var hit := puddle._drips[0]
		_check(Vector2(hit.x, hit.y).length() < puddle.reach.length(), "The ring starts inside the puddle")


func _check_flicker(bunker: PoiInterior, viewport: SubViewport) -> void:
	for index in bunker.rooms.size():
		var room := bunker.rooms[index]
		if not room.find_children("*", "Light3D", true, false).any(func(light): return light.has_meta(&"bunker_fault")):
			continue
		var data: Dictionary = bunker.layout.rooms[index]
		var definition := InteriorLayout.definition(bunker.layout, index, bunker.profile)
		var fixture := definition.scene.instantiate() as PoiRoom
		viewport.add_child(fixture)
		BunkerLighting.apply(fixture, definition, false)
		BunkerLighting.add_faults(fixture, int(bunker.layout.seed), str(data.id))
		var faults := fixture.find_children("*", "Light3D", true, false).filter(func(light): return light.has_meta(&"bunker_fault"))
		_check(not faults.is_empty(), "Fresh fixture reproduces the selected fault")
		if not faults.is_empty():
			var light := faults[0] as Light3D
			_check(light.visible, "Fault starts from a lit fixture")
			# The first wait can be seven seconds, followed by up to four dips.
			_check(await WAIT.until(self, func(): return not light.visible, 12000), "A fresh faulty lamp visibly goes out in its first cycle")
			_check(await WAIT.until(self, func(): return light.visible, 3500), "The faulty lamp relights in that cycle")
		fixture.free()
		return
	_check(false, "The test seed has at least one faulty light")


func _check_automatic(facility: BunkerFacility, camera: Camera3D, viewport: SubViewport) -> void:
	var fan: BunkerFacilityProp
	for source in facility.sources:
		if source.kind == BunkerFacilityProp.Kind.FAN:
			fan = source
			break
	_check(fan != null and fan.prepare_fan(false), "Automatic scheduler test starts with a stopped fan")
	if fan == null: return
	facility.sources.assign([fan])
	facility.settings = facility.settings.duplicate()
	var interval := 0.12
	facility.settings.interval_seconds = Vector2.ONE * interval
	facility._remaining = interval
	var sfx := root.get_node("Sfx")
	var other := SubViewport.new()
	other.own_world_3d = true
	root.add_child(other)
	var other_camera := Camera3D.new()
	other.add_child(other_camera)
	other_camera.current = true
	camera.global_position = fan.global_position
	other_camera.global_position = fan.global_position
	sfx.set_listener_viewport(other)
	facility.automatic = true
	await create_timer(interval * 2.0).timeout
	_check(not fan.fan_running and is_equal_approx(facility._remaining, interval),
		"Another viewport cannot schedule a nearby fan")
	camera.global_position = fan.global_position + Vector3.RIGHT * facility.settings.source_radius * 2.0
	sfx.set_listener_viewport(viewport)
	await create_timer(interval * 2.0).timeout
	_check(not fan.fan_running, "The same viewport does not schedule an out-of-range fan")
	camera.global_position = fan.global_position
	_check(await WAIT.until(self, func(): return fan.fan_running, 2000), "The same viewport automatically starts a nearby fan")
	facility.automatic = false
	sfx.set_listener_viewport(viewport)
	other.free()


func _check(ok: bool, detail: String) -> void:
	if ok: return
	failures.append(detail)
	push_error("FAIL: " + detail)
