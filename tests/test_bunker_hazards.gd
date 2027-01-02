extends SceneTree

const WAIT := preload("res://tests/support/test_wait.gd")
const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const Kind := BunkerHazard.Kind
const SWEPT_SEEDS: Array[int] = [9, 39, 57, 97, 268]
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
	stage.free()
	await process_frame
	await _flooding()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	if not failed: print("PASS: bunker hazard placement, safe routes, exposure, floor power, flooding, drowning and playground visits")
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
		_check_bypass(hazard)
		for slot in PoiFurniturePlacementRules.loot_slots(room):
			_check(not area.has_point(slot.pose.origin), "Loot point remains clear")
		if hazard.kind == Kind.WATER: _check(hazard.floor_index > 0, "Water only below B1")


func _exercise() -> void:
	var panel := VBoxContainer.new()
	stage.add_child(panel)
	stage.get_node("PlaygroundControls").build(panel)
	inside.noise.heard.connect(func(at: Vector3, radius: float):
		_check(inside.noise.from_building != (radius == inside.noise.rules.generator_loudness), "A hazard sounds as the building's own noise, a started generator does not")
		events.append(at))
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
				var mate: CharacterBody3D = preload("res://player/player.tscn").instantiate()
				mate.controls = RemoteControls.new()
				inside.add_child(mate)
				mate.global_position = player.global_position
				player.damage_cooldown = 0
				before = player.current_player_health
				hazard.cooldown = 0
				hazard._physics_process(0)
				_check(player.current_player_health == before - hazard.SETTINGS.burn_damage and mate.current_player_health == mate.max_player_health - hazard.SETTINGS.burn_damage,
					"One jet burns everyone in it")
				inside._sample_time = 1.0
				inside._process(0)
				var marked := inside.current_room
				var far: int = inside.layout.rooms.find_custom(func(room: Dictionary) -> bool: return room.id not in inside.explored)
				mate.global_position = inside.navigation_anchor(far) + Vector3.UP * 0.1
				inside._sample_time = 1.0
				inside._process(0)
				_check(far >= 0 and inside.layout.rooms[far].id in inside.explored and inside.current_room == marked, "A teammate's rooms join the map, which still marks the local player's")
				mate.remove_from_group(Groups.PLAYER)
				mate.queue_free()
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
				var last := sound.stream
				seed(7710)
				var expected := randi()
				seed(7710)
				hazard._play_arc(sound)
				_check(randi() == expected, "Choosing a spark leaves the gameplay RNG sequence intact")
				_check(sound.playing and sound.stream != last, "Consecutive sparks use different takes")
			Kind.COLLAPSE:
				_check(events.has(hazard.get_node("Sound").global_position) and hazard.get_node("Particles").emitting, "Dust falls at its audible noise source")


## Only colliders count: a fixture's empty use space and flat debris can be walked over.
func _check_bypass(hazard: BunkerHazard) -> void:
	var bypass := hazard.bypass_box(hazard.transform)
	var room := hazard.get_parent() as PoiRoom
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = bypass.size - Vector3(0.004, 0.0, 0.004)
	query.shape = shape
	query.transform = room.global_transform * Transform3D(Basis.IDENTITY, bypass.get_center())
	query.collision_mask = 1
	var solid := room.get_world_3d().direct_space_state.intersect_shape(query, 64).filter(
		func(hit: Dictionary): return not hazard.is_ancestor_of(hit.collider))
	_check(solid.is_empty(), "Clear body-width path around the hazard in %s" % room.name)


func _check_door_lines(flood: BunkerFlood) -> void:
	var body := (player.get_node("CollisionShape3D") as CollisionShape3D).shape as CapsuleShape3D
	var hole := flood.pit_clearance(0.0).grow(body.radius)
	var doors := PoiFurniturePlacementRules.room_geometry(flood.room).doorways
	for i in doors.size():
		for j in range(i + 1, doors.size()):
			var from := doors[i].pose.origin * Vector3(1, 0, 1)
			var to := doors[j].pose.origin * Vector3(1, 0, 1)
			_check(hole.intersects_segment(from, to) == null, "The straight line between two doors stays shallow")


## Seeds that used to put a pit across the line between two offset doors, or
## rubble in a hazard's walking strip, or a use space in it.
func _swept_seeds() -> void:
	var pits := 0
	for seed_value: int in SWEPT_SEEDS:
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		root.add_child(viewport)
		var built := PoiInterior.new()
		built.populate_content = false
		viewport.add_child(built)
		if await built.build(seed_value):
			await physics_frame
			await physics_frame
			for hazard in built.hazards:
				if hazard.kind != Kind.COLLAPSE: _check_bypass(hazard)
			for flood in built.floods:
				if not flood.pit.has_area(): continue
				pits += 1
				_check_door_lines(flood)
		else: _check(false, "Bunker %d built" % seed_value)
		viewport.free()
		await process_frame
	_check(pits > 0, "Keeping door lines clear still leaves pits")


func _flooding() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Flooded rooms")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	if not await WAIT.until(self, func(): return stage.inspection_light != null, 30000):
		_check(false, "Flooding playground built")
		stage.free()
		return
	inside = stage.inside
	player = stage.player
	var map := inside.navigation.get_navigation_map()
	for flood in inside.floods:
		var room := flood.room
		_check(inside.floor_at(room.global_position) > 0, "Flooding only below B1")
		_check(not inside.hazards.any(func(h): return room.is_ancestor_of(h) and h.kind != Kind.COLLAPSE), "A flooded room has no live wiring or steam")
		if not flood.pit.has_area(): continue
		var hole := flood.pit_clearance(0.0)
		var geometry := PoiFurniturePlacementRules.room_geometry(room)
		for lane in preload("res://world/instances/bunker_room_furniture.gd").walking_lanes(room, geometry):
			_check(not lane.intersects(hole), "Walking lanes between doors stay shallow")
		_check_door_lines(flood)
		var around := flood.pit_clearance(flood.SETTINGS.pit_margin)
		around.position.y = 0.03
		around.size.y = 1.9
		var ring := PhysicsShapeQueryParameters3D.new()
		ring.shape = BoxShape3D.new()
		ring.shape.size = around.size
		ring.transform = room.global_transform * Transform3D(Basis.IDENTITY, around.get_center())
		ring.collision_mask = 1
		_check(inside.get_world_3d().direct_space_state.intersect_shape(ring).is_empty(), "A pit can be walked around on every side")
		var middle := flood.to_global(hole.get_center())
		_check(not flood.over_pit(flood.to_local(NavigationServer3D.map_get_closest_point(map, middle))), "Navigation avoids the pit")
	_check(stage._visit_flood(true), "The deep-water visit has a target")
	var deep := inside.flood_at(player.global_position)
	_check(await WAIT.until(self, func(): return player.is_on_floor(), 2000), "The visit lands on the flooded floor")
	_check(player.standing_water() == deep, "The whole room wets the feet")
	for flood in inside.floods:
		_check(inside.leaks.any(func(leak): return leak.get_parent() == flood.room), "Every flooded room has a leak (%s)" % flood.name)
	for hazard in inside.hazards:
		if hazard.kind != Kind.WATER: continue
		var above := inside.leaks.filter(func(leak): return leak.get_parent() == hazard.get_parent())
		_check(above.size() == 1 and hazard.wets(hazard.to_local(above[0].to_global(Vector3.DOWN * above[0].drop))), "A leak feeds each live pool")
	_check(await WAIT.until(self, func(): return deep._drips.count(Vector4.ZERO) < deep.DRIP_SLOTS, 15000), "Drops ring the flooded surface")
	var dripped := deep._drips[0]
	_check(deep.parting(Vector3(dripped.x, 0, dripped.y)) > 0.5, "A drop opens the skin where it lands")
	var steps := player.get_node("Footsteps")
	var quiet: PackedVector4Array = deep._water.get_shader_parameter("bubbles")
	_check(quiet.count(Vector4.ZERO) == quiet.size(), "Entering water without a footfall releases no bubbles")
	var first := deep._next_ripple
	steps.step()
	_check(steps.last_surface == FootstepSurface.Kind.WATER and steps.last_event == steps.MIRE, "Flooded floors suck at the boots")
	# The shader parameter shares the room's buffer. Snapshot it before the next step.
	var bubbles: PackedVector4Array = deep._water.get_shader_parameter("bubbles").duplicate()
	var released := bubbles.size() - bubbles.count(Vector4.ZERO)
	_check(released > 0 and released <= 2, "A fresh footfall can release at most two small bubbles")
	var second := deep._next_ripple
	steps.step()
	var rings: PackedVector4Array = deep._water.get_shader_parameter("ripples")
	var left := rings[first]
	var right := rings[second]
	_check(left.w > 0 and right.w > 0 and Vector2(left.x, left.y) != Vector2(right.x, right.y), "Alternating boots disturb different spots")
	for bubble in bubbles:
		if bubble.w == 0: continue
		var offset := Vector2(bubble.x - left.x, bubble.y - left.y)
		_check(offset.length() + bubble.w < deep.TREAD_RADIUS, "The bubbles stay inside the boot tear")
	var stood := deep.to_local(player.feet_position())
	_check(await WAIT.until(self, func(): return deep.parting(stood) > 0.5, 2000), "Standing in the water parts its skin")
	var after_steps: PackedVector4Array = deep._water.get_shader_parameter("bubbles").duplicate()
	var resting := deep._next_ripple
	for i in int(Engine.physics_ticks_per_second * deep.SETTINGS.skin_close_seconds * 0.15): await physics_frame
	_check(deep._next_ripple == resting and deep._water.get_shader_parameter("bubbles") == after_steps, "Standing still sends no waves or bubbles")
	_check(deep._spray == null, "Stationary contacts kick no water forward")
	steps.step()
	_check(deep._water.get_shader_parameter("bubbles") == after_steps, "A boot crossing its fresh tear releases no more bubbles")
	Input.action_press("move_right")
	player._process_normal_movement(1.0 / Engine.physics_ticks_per_second)
	Input.action_release("move_right")
	_check(is_equal_approx(player.velocity.slide(Vector3.UP).length(), player.SPEED * deep.SETTINGS.water_stride_scale), "Flooded floors slow walking")
	var locomotion := player.get_node("Visuals/Locomotion")
	_check(is_equal_approx(locomotion.GAIT_SPEEDS.wade, player.SPEED * deep.SETTINGS.water_stride_scale)
		and is_equal_approx(locomotion.GAIT_SPEEDS.wade_run, player.SPRINT_SPEED * deep.SETTINGS.water_stride_scale), "The wading clips are authored at the speeds water allows")
	locomotion._update_gait(1.0 / Engine.physics_ticks_per_second)
	_check(locomotion.current_clip == "wade_right", "Flooded floors use the wading stride")
	var moving_step := deep._next_ripple
	steps.step(0.0, 1)
	var landed := deep.to_local(locomotion.foot_position(1))
	_check(Vector2(deep._ripples[moving_step].x, deep._ripples[moving_step].y).distance_to(Vector2(landed.x, landed.z)) < 0.01, "The wave starts under the boot that landed")
	var pushes: PackedVector2Array = deep._water.get_shader_parameter("pushes")
	var local_velocity := deep.global_basis.inverse() * player.velocity
	_check(pushes[moving_step].is_equal_approx(Vector2(local_velocity.x, local_velocity.z)), "A moving boot pushes water in the direction of travel")
	_check(pushes[first].is_zero_approx() and pushes[second].is_zero_approx(), "Stationary steps have no forward push")
	var impacts: PackedVector4Array = deep._water.get_shader_parameter("impacts")
	var boot := deep._ripples[moving_step]
	_check(impacts.count(Vector4.ZERO) < impacts.size(), "A walking step kicks up spray")
	var last_hit := deep._clock
	for slot in impacts.size():
		var hit := impacts[slot]
		if hit.w == 0: continue
		var travel := Vector2(hit.x - boot.x, hit.y - boot.y)
		_check(hit.z > boot.z and travel.dot(pushes[moving_step]) > 0.0, "Drops return later, ahead of the moving boot")
		_check(deep.contains(Vector3(hit.x, 0, hit.y)), "Spray returns inside the flooded room")
		var takeoff := deep._drops[slot]
		var apex := deep._drop_pose(takeoff, hit, (takeoff.z + hit.z) * 0.5)
		var landing := deep._drop_pose(takeoff, hit, hit.z)
		_check(apex.origin.y > 0.0 and landing.origin.is_equal_approx(Vector3(hit.x, 0.0, hit.y)), "Spray arcs back to the centre of its ripple")
		last_hit = maxf(last_hit, hit.z)
	_check(deep._spray.visible_instance_count > 0, "A moving boot shows spray")
	_check(await WAIT.until(self, func(): return deep._clock > last_hit, 2000), "The spray lands")
	_check(deep._spray.visible_instance_count == 0, "All drops have returned once their rings start")
	_check(not player.drowning.active, "Shallow water is harmless")

	# Walk in from the room side, as a player would.
	var centre := deep.to_global(Vector3(deep.pit.get_center().x, player.global_position.y - deep.global_position.y, deep.pit.get_center().y))
	player.look_at(centre)
	Input.action_press("move_forward")
	var fell := await WAIT.until(self, func(): return player.drowning.active, 8000)
	Input.action_release("move_forward")
	_check(fell, "Walking over the edge starts drowning")
	if fell:
		_check(player.is_gameplay_input_blocked() and not player.is_player_dead and player.current_player_health > 0, "Sinking takes control before it kills")
		var ticks := 0
		while not player.is_player_dead and ticks < Engine.physics_ticks_per_second * 5:
			await physics_frame
			ticks += 1
		_check(absf(float(ticks) / Engine.physics_ticks_per_second - deep.SETTINGS.drown_seconds) < 0.1, "The player drowns after the authored delay")
		_check(deep.submerged(deep.to_local(player.camera.global_position)), "The view has gone under by then")
		_check(player.drowning._choke.playing, "The player chokes while sinking")
		var revived := await WAIT.until(self, func(): return not player.is_player_dead, 20000)
		_check(revived, "A death without a print bed still revives")
		for i in 30: await physics_frame
		_check(not deep.over_pit(deep.to_local(player.global_position)) and player.is_on_floor() and not player.drowning.active and not player.is_player_dead and not player.drowning._choke.playing,
			"Revival stands beside the pit, not in it")
		var corpses := inside.entities.get_children().filter(func(actor): return actor is CorpseProp)
		_check(corpses.size() == 1, "The drowned body stays behind")
	for protected in [true, false]:
		player.god_mode = protected
		player.global_position = centre + Vector3.DOWN
		player.velocity = Vector3.ZERO
		await physics_frame
		await physics_frame
		if not protected:
			_check(player.drowning.active, "Protection can start mid-drowning")
			player.god_mode = true
		_check(await WAIT.until(self, func(): return not deep.over_pit(deep.to_local(player.global_position)) and player.is_on_floor(), 3000), "Protection returns a sinking player to shore")
		_check(not player.drowning.active and not player.is_gameplay_input_blocked() and not player.is_player_dead, "The pit releases control")
	player.god_mode = false
	player.global_position = deep.room.to_global(Vector3.UP * (deep.room.clear_height + 5.0))
	player.set_physics_process(false)
	_check(await WAIT.until(self, func(): return is_zero_approx(deep.parting(stood)), 30000), "The skin closes again once nobody treads there")
	var raker := preload("res://enemies/raker.tscn").instantiate() as Raker
	inside.entities.add_child(raker)
	raker.global_position = deep.to_global(Vector3(deep.pit.get_center().x, -1.0, deep.pit.get_center().y))
	for i in 3: await physics_frame
	_check(not is_instance_valid(raker) or raker.is_dead, "A monster in deep water drowns too")

	# Loot placement keeps supplies visible and out of the pit.
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var stocked := PoiInterior.new()
	viewport.add_child(stocked)
	_check(await stocked.build(int(inside.layout.seed)), "Flooded bunker builds with contents")
	_check(stocked.floods.map(func(f): return [f.room_index, f.pit]) == inside.floods.map(func(f): return [f.room_index, f.pit]), "One seed always floods the same rooms")
	for actor: Node3D in stocked.entities.get_children():
		var flood := stocked.flood_at(actor.global_position)
		if flood == null: continue
		_check(not flood.over_pit(flood.to_local(actor.global_position)), "Contents stay out of the pit")
		if actor is Item:
			var top: float = (flood.global_transform.affine_inverse() * actor.global_transform * actor.get_placement_bounds()).end.y
			_check(top > flood.SETTINGS.flood_depth, "Supplies show above the water")
	viewport.free()
	await _swept_seeds()
	stage.free()
	await process_frame


func _revisit() -> void:
	var saved := inside.snapshot()
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	var built := await revisit.build(98, saved)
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
