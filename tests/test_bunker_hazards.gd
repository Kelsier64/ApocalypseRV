extends SceneTree

const WAIT := preload("res://tests/support/test_wait.gd")
const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const Kind := BunkerHazard.Kind
var failed := false
var stage: Node3D
var inside: PoiInterior
var player: CharacterBody3D
var events: Array[Vector3] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Environmental hazards")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	if await WAIT.until(self, func(): return stage.inspection_light != null, 30000):
		inside = stage.inside
		player = stage.player
		_layout_contract()
		_exercise()
		await _revisit()
	else: _check(false, "Hazards playground built")
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.free()
	await process_frame
	if not failed: print("PASS: bunker hazard placement, safe routes, exposure, floor power and playground visits")
	quit(int(failed))


func _layout_contract() -> void:
	var layout := inside.layout
	_check(layout.collapses.size() == 1, "Fixture includes a retired loop")
	var tree := InteriorLayout.generate(8, 2, inside.profile, 1)
	_check(tree.collapses.is_empty(), "A tree has no collapse")
	var closed: Dictionary = layout.collapses[0]
	_check(not closed in layout.links and not Vector2i(closed.a, closed.b) in layout.edges, "Closed socket pair is absent from both traversal lists")
	_check(not InteriorLayout.used(layout, closed.a, closed.sa) and not InteriorLayout.used(layout, closed.b, closed.sb), "Room connections drop both ends")
	var distances := InteriorLayout.distances(layout, closed.a)
	_check(not distances.has(INF) and distances[closed.b] > inside.rooms[closed.a].position.distance_to(inside.rooms[closed.b].position),
		"Depth calculation takes the surviving detour")
	var bad := layout.duplicate(true)
	bad.collapses = [layout.links[0]]
	_check(not InteriorLayout.validate(bad).is_empty(), "An active door cannot also be rubble")
	bad = layout.duplicate(true)
	bad.version -= 1
	_check(not InteriorLayout.validate(bad).is_empty(), "Obsolete bunker layout rejected")
	for hazard in inside.hazards:
		var data := PoiFurniturePlacementRules.data_for(hazard)
		_check(data != null and data.is_valid(), "Every hazard declares placement")
		if hazard.kind == Kind.COLLAPSE:
			var space := inside.get_world_3d().direct_space_state
			var ray := PhysicsRayQueryParameters3D.create(hazard.to_global(Vector3(0, 1, 1.6)), hazard.to_global(Vector3(0, 1, -1.6)), 1)
			var hit := space.intersect_ray(ray)
			_check(not hit.is_empty() and hazard.is_ancestor_of(hit.collider), "Rubble physically blocks the retired opening")
			continue
		var room := hazard.get_parent() as PoiRoom
		var area := hazard.transform * hazard.exposure
		var geometry := PoiFurniturePlacementRules.room_geometry(room)
		for door in geometry.doorways:
			_check(not (door.pose * door.volume(0)).intersects(area), "Door approach remains clear")
		var bypass := hazard.bypass_box(hazard.transform)
		_check(not geometry.obstacles.any(func(box: AABB): return box.intersects(bypass)), "Clear body-width path around the hazard")
		for slot in PoiFurniturePlacementRules.loot_slots(room):
			_check(not area.has_point(slot.pose.origin), "Loot point remains clear")
		if hazard.kind == Kind.WATER: _check(hazard.floor_index > 0, "Water only below B1")


func _exercise() -> void:
	var panel := VBoxContainer.new()
	stage.add_child(panel)
	stage.get_node("PlaygroundControls").build(panel)
	inside.noise.heard.connect(func(at: Vector3, _radius: float): events.append(at))
	for label: String in stage.HAZARD_VISITS:
		var kind: int = stage.HAZARD_VISITS[label]
		var matches := inside.hazards.filter(func(h): return h.kind == kind and (kind != Kind.WATER or h.floor_index == 1))
		if matches.is_empty():
			_check(false, label + " has a production source")
			continue
		var hazard: BunkerHazard = matches[0]
		var sound := hazard.get_node("Sound") as AudioStreamPlayer3D
		_check(sound.max_db <= sound.volume_db + SoundAttenuation.NEAR_BOOST_DB,
			"Proximity respects the authored level of " + label)
		var button := panel.find_children("*", "Button", true, false).filter(func(b): return b.text == label)
		_check(button.size() == 1, label + " is available")
		if button.is_empty(): continue
		button[0].pressed.emit()
		_check(player.global_position.distance_to(hazard.global_position) < 5, label + " reaches its source")
		var before: float = player.current_player_health
		player.damage_cooldown = 0
		var collider := player.get_node("CollisionShape3D") as CollisionShape3D
		var sole_offset := collider.position.y - (collider.shape as CapsuleShape3D).height/2
		match kind:
			Kind.STEAM:
				player.global_position = hazard.to_global(Vector3(0, -sole_offset - hazard.position.y, 0.95))
				_check(hazard.phase == BunkerHazard.Phase.WARNING and hazard.get_node("Sound").playing, "Warning hisses before the jet")
				_check(is_equal_approx(sound.stream.get_length(), hazard.remaining), "The audible warning spans the safe phase")
				hazard._physics_process(0)
				_check(player.current_player_health == before, "Warning is safe")
				hazard.advance()
				_check(sound.stream == hazard.VENT and is_equal_approx(sound.stream.get_length(), hazard.remaining),
					"The pressure sound gives way to the jet throughout venting")
				hazard._physics_process(0)
				_check(player.current_player_health == before - hazard.SETTINGS.burn_damage and events.has(hazard.get_node("Sound").global_position),
					"Venting uses player damage and indoor noise")
				hazard.advance()
				_check(hazard.phase == BunkerHazard.Phase.IDLE and not hazard.get_node("Particles").emitting, "Jet clears between cycles")
			Kind.WATER:
				player.global_position = hazard.to_global(Vector3(0, -sole_offset, 0.82))
				inside._start_floor_power(0)
				hazard._physics_process(0)
				_check(not hazard.powered and player.current_player_health == before and player.standing_water() == hazard, "Unpowered pool is wet and harmless after B1 starts")
				var steps := player.get_node("Footsteps")
				steps.step()
				_check(steps.last_surface == FootstepSurface.Kind.WATER, "Water contact selects the splashing footfall")
				_check(steps.EVENTS[steps.last_surface].samples.size() > 1, "Shallow footsteps have multiple splashes")
				Input.action_press("move_right")
				player._process_normal_movement(1.0 / Engine.physics_ticks_per_second)
				var wet_speed := player.velocity.slide(Vector3.UP).length()
				player.global_position = hazard.to_global(Vector3(0, -sole_offset, 2.2))
				player._process_normal_movement(1.0 / Engine.physics_ticks_per_second)
				var dry_speed := player.velocity.slide(Vector3.UP).length()
				Input.action_release("move_right")
				_check(dry_speed > 0 and is_equal_approx(wet_speed, dry_speed * hazard.SETTINGS.water_stride_scale),
					"Walking speed changes at the waterline")
				player.global_position = hazard.to_global(Vector3(0, -sole_offset, 0.82))
				inside._start_floor_power(1)
				hazard._physics_process(0)
				_check(hazard.powered and hazard.get_node("Flash").visible and hazard.get_node("Sound").playing
					and player.current_player_health == before - hazard.SETTINGS.shock_damage, "B2 arcs at the cable and shocks through player damage")
				player.global_position = hazard.to_global(Vector3(0, 0, 2.2))
				_check(player.standing_water() == null, "Leaving water restores dry footing immediately")
			Kind.WIRE:
				player.global_position = hazard.get_node("Sound").global_position - Vector3.UP
				hazard.cooldown = 0
				hazard._physics_process(0)
				_check(player.current_player_health < before, "Touching the hanging live end causes injury")
				if hazard.phase != BunkerHazard.Phase.FLASH: hazard.advance()
				_check(hazard.get_node("Flash").visible, "Spark lights the room")
				hazard._physics_process(hazard.SETTINGS.flash_seconds)
				_check(not hazard.get_node("Flash").visible, "Spark light expires")
			Kind.COLLAPSE:
				_check(events.has(hazard.get_node("Sound").global_position) and hazard.get_node("Particles").emitting, "Dust falls at its audible noise source")


func _revisit() -> void:
	var saved := inside.snapshot()
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	var built := await revisit.build(99, saved)
	_check(built and revisit.layout == inside.layout and revisit.hazards.size() == inside.hazards.size(), "Restore uses saved layout and hazard placements")
	if built and revisit.hazards.size() == inside.hazards.size():
		for i in revisit.hazards.size():
			var h := revisit.hazards[i]
			_check(h.kind == inside.hazards[i].kind and h.global_transform.is_equal_approx(inside.hazards[i].global_transform)
				and h.powered == inside.hazards[i].powered, "Saved floor power re-energizes the same puddles")
	viewport.free()


func _check(condition: bool, message: String) -> void:
	if not condition:
		failed = true
		push_error("FAIL: " + message)
