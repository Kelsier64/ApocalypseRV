extends SceneTree
## Shared staging and action checks for the promo world and trailer tests.

const SCENE := "res://tests/playgrounds/promo/promo_world.tscn"
const Perception := preload("res://core/apparition_perception.gd")
var failures: Array[String] = []

func _check(value: bool, message: String) -> void:
	if not value: failures.append(message)

func _wait_for_take(id: String, previous: Node = null) -> Node:
	var deadline := Time.get_ticks_msec() + 65000
	while Time.get_ticks_msec() < deadline:
		var world := current_scene
		if world != null and (not is_instance_valid(previous) or world != previous) and world.shot_id == id and world.take_ready:
			return world
		await process_frame
	_check(false, id + " became ready")
	return null

func _finish(success: String) -> void:
	unload_current_scene()
	await process_frame
	await process_frame
	if failures.is_empty(): print("PASS: " + success)
	for failure in failures: push_error(failure)
	quit(0 if failures.is_empty() else 1)

func _check_takes(ids: Array) -> void:
	for id in ids:
		if id in ["B2", "R2"]: continue
		var previous := current_scene
		if previous == null:
			var world_script: Script = load(SCENE.get_basename() + ".gd")
			world_script.next_shot = id
			change_scene_to_file(SCENE)
		else:
			previous.reload_take(id)
		var world := await _wait_for_take(id, previous)
		if world == null: return
		var clock := world.get_node("WorldClock") as WorldClock
		var weather := Vector3(float(world.shot.weather[0]), float(world.shot.weather[1]), float(world.shot.weather[2]))
		_check(world.actor.is_on_floor() or is_instance_valid(world.actor.seated_in), id + " has a grounded or seated operator")
		_check(is_equal_approx(clock.hour_of_day(), world.shot.hour) and clock.weather.sample().is_equal_approx(weather), id + " starts with configured lighting and weather")
		if world.shot.get("chase_take", "") == "collision":
			var launch_pose: Transform3D = world.rv.global_transform
			for frame in int(Engine.physics_ticks_per_second * 0.5):
				await physics_frame
			_check(world.rv.freeze and world.rv.global_transform == launch_pose, id + " holds its launch pose while waiting for F3")
		if world.shot.get("live_only", false):
			_check(not world.trigger_take(), id + " leaves the take under live player control")
		else:
			_check(world.trigger_take(), id + " F3 performs the configured action")
		await _verify_action(world)
		print("PROMO TEST: ", id)

func _verify_action(world: Node) -> void:
	if world.shot.has("timeline"):
		await _verify_timeline(world)
		return
	match world.shot_id:
		"B1":
			var cache: BunkerCache = world.staged[0]
			world.actor.global_position = cache.global_position + Vector3.BACK * 1.2
			_check(cache.interact_hold(world.actor).begins_with("Collected"), "B1 cache is searchable")
		"B3", "B4", "O1":
			for frame in 180:
				await physics_frame
				if not is_instance_valid(world.subject): break
				if world.shot_id == "B3" and world.actor.is_grabbed(): break
				if world.subject is BarrelMan and world.subject.phase >= BarrelMan.Phase.CHASE: break
			_check(world.actor.is_grabbed() if world.shot_id == "B3" else not is_instance_valid(world.subject) or world.subject.phase >= BarrelMan.Phase.CHASE, world.shot_id + " performs a real approach to the player")
		"B5", "W1", "W2", "W3":
			_check(world.director.rail.size() >= 2 and is_instance_valid(world.director.view), world.shot_id + " plays an authored or generated rail")
			if world.shot_id == "W3":
				var clock := world.get_node("WorldClock") as WorldClock
				var start := clock.elapsed_seconds
				for frame in 60: await physics_frame
				_check(clock.elapsed_seconds - start > 3600.0, "W3 advances time faster than a normal take")
		"B6":
			_check(is_instance_valid(world.actor.held_item_node), "B6 carries the real upgraded engine")
		"O3":
			if not is_instance_valid(world.subject): return
			_check(world.director.use_free_camera() and Perception.player_camera(world.subject, world.actor) == world.actor.camera, "O3 keeps player perception during detached filming")
			var san: float = world.actor.survival.san
			for frame in 150:
				world._aim_at(world.subject.global_position + WhiteApparition.CHEST)
				await physics_frame
				if world.actor.survival.san < san: break
			_check(world.actor.survival.san < san, "O3 real white apparition confirms gaze and drains SAN")
		"O6":
			await _verify_forest_crawler(world)
		"O7":
			await _verify_compass_walk(world)
		"O4", "O5":
			_check(world.subject is SlenderSpeaker and world.subject.giant_navigation_map.is_valid(), world.shot_id + " stages the giant on production navigation")
		"O2", "D1", "D2", "D3":
			_check(world.rv.energy.engine_running and not world.rv.handbrake, world.shot_id + " starts a driveable RV")
			if world.shot_id != "D3": await _verify_road_contact(world)
		"D4":
			_check(not world.rv.freeze and world.actor.get_active_item_name() == "Recovery Jack", "D4 releases the RV and supplies the recovery jack")
		"D5":
			var mark: Vector3 = world.rv.global_position
			for frame in 240:
				await physics_frame
				if world.rv.global_position.distance_to(mark) >= 1.0: break
			_check(world.rv.global_position.distance_to(mark) >= 1.0 and not world.rv.energy.engine_running, "D5 free RV rolls under gravity")
		"R1":
			var recycler: Node = world.stage.recycler
			var inventory: Dictionary = world.rv.inventory.duplicate(true)
			for frame in 360:
				await physics_frame
				if world.rv.inventory != inventory: break
			_check(world.rv.inventory != inventory, "R1 production hopper converts staged scrap into materials")
		"R3":
			var tablet: Node = world.rv.get_node("TabletScreen")
			await process_frame
			await process_frame
			var slots: RVStructureSlots = world.rv.get_node("StructureSlots")
			var roof := slots.panel("roof_0")
			var health := roof.current_health
			_check(tablet.ui_instance.current_page == "structure" and slots.panel("right_2").is_destroyed, "R3 opens Structure with staged damage")
			tablet.ui_instance._begin_structure("repair")
			var construction: RVStructureConstruction = slots.construction
			if construction.is_building(): construction._physics_process(float(construction.job.duration) + 0.01)
			_check(roof.current_health > health, "R3 production repair restores roof durability")
			tablet.ui_instance.select_slot("right_2")
			tablet.ui_instance._begin_structure("rebuild")
			if construction.is_building(): construction._physics_process(float(construction.job.duration) + 0.01)
			_check(not slots.panel("right_2").is_destroyed, "R3 production rebuild replaces the missing panel")
			await process_frame
			await process_frame
			tablet._close_ui()
			_check(world.actor.enter_equipment_placement(), "R3 starts the production equipment preview")
			await physics_frame
			world.actor.placement.update_ghost(world.actor)
			_check(world.actor.placement.commit(world.actor), "R3 mount mark accepts installation of the staged item box")

func _verify_compass_walk(world: Node) -> void:
	var director: Node = world.director
	var stage: RefCounted = world.stage
	var locations: Array[Dictionary] = stage.locations
	var actor: CharacterBody3D = world.actor
	var generator := world.get_node("WorldGenerator")
	var field: WorldField = generator.field
	var compass := actor.held_item_node as ElectronicCompass
	_check(compass != null and compass.target_site.get("id", "") == locations[0].id,
		"O7 starts equipped with a compass that has found the forest Megashelter")
	if compass == null: return
	director.set_time_of_day(540)
	director.set_weather_preset("medium_fog")
	director.set_clean(true)
	var weather: Vector3 = director.clock.weather.sample()
	var hour: float = director.clock.hour_of_day()
	var terrain: Dictionary = {}
	# Visit all approaches, including the original after its bands have retired.
	for pick in range(1, locations.size() + 1):
		var index := pick % locations.size()
		var destination := locations[index]
		director.open_panel()
		var panel: Control = director._panel
		_check(paused and panel.visible and panel._location_controls.visible and not panel._trigger_button.visible
			and panel._location.item_count == locations.size() and panel._location.selected == stage.current_location,
			"O7 exposes live location controls in the paused F2 panel")
		panel._location.select(index)
		panel._teleport_button.pressed.emit()
		_check(not paused and not panel.visible and not world.take_ready, "Teleport closes the panel and waits for terrain")
		if await _wait_for_take("O7") == null: return
		var point := actor.global_position
		terrain[field.landforms.kind_at(-point.z)] = true
		_check(current_scene == world and generator.field == field and stage.current_location == index
			and point.distance_to(destination.pose.origin) < 4.0 and actor.is_on_floor()
			and is_instance_valid(world._outdoor_entrance(destination.id)),
			"O7 lands at the streamed %s approach in the same world" % destination.label)
		_check(actor.held_item_node == compass and compass.target_site.get("id", "") == destination.id,
			"The held compass now points to the %s Megashelter" % destination.label)
		_check(director.clean and actor.camera.is_current() and not actor.camera_locked
			and director.clock.weather.sample() == weather and is_equal_approx(director.clock.hour_of_day(), hour),
			"O7 keeps the shooting settings and returns control to the player camera")
	_check(terrain.size() == locations.size(), "O7 jumps between distinct production landforms")
	var before := actor.global_position
	Input.action_press("move_forward")
	for frame in 30: await physics_frame
	Input.action_release("move_forward")
	_check((actor.global_position - before).dot(-actor.global_basis.z) > 0.5, "O7 can walk immediately after teleporting")

func _verify_forest_crawler(world: Node) -> void:
	var encounter: CrawlerEncounter = world.get_node("CrawlerEncounter")
	_check(world.actor.held_item_node is Flashlight and world.actor._active_flashlight_state().get("on", false),
		"O6 equips a lit flashlight")
	var director: Node = world.director
	var panel: Control = director._panel
	var fill: DirectionalLight3D = world.get_node_or_null("NightForestFill")
	_check(is_instance_valid(fill), "O6 stages the forest fill light")
	if is_instance_valid(fill):
		var initial_energy := fill.light_energy
		director.open_panel()
		_check(panel._fill_row.visible and panel._fill_energy.editable and is_equal_approx(panel._fill_energy.value, initial_energy),
			"O6 shows the current fill light energy in the director panel")
		panel._fill_energy.value = 0.0
		_check(paused and is_zero_approx(fill.light_energy) and encounter._active_flashlight_beam(world.actor) != null,
			"O6 can disable the fill while paused with the flashlight still lit")
		director.close_panel_and(func(): pass)
		director.open_panel()
		_check(is_zero_approx(panel._fill_energy.value), "Reopening O6 shows the adjusted fill energy")
		panel._fill_energy.value = initial_energy
		director.close_panel_and(func(): pass)
	_check(not world.trigger_take() and not is_instance_valid(encounter.crawler), "O6 queues a single crossing and waits for walking")
	Input.action_press("move_forward")
	for frame in 12 * Engine.physics_ticks_per_second:
		await physics_frame
		if encounter._witnessed: break
	Input.action_release("move_forward")
	_check(encounter._witnessed and world.subject is Crawler and world.subject.monster_name == "Reverse Crawler",
		"O6 stages a witnessed production crossing in the night forest")
	var engine: Item = world.staged[0] if not world.staged.is_empty() else null
	_check(is_instance_valid(engine) and engine.is_large and not engine.is_fixed, "O6 stages a loose engine")
	if is_instance_valid(engine):
		engine.interact(world.actor)
		_check(world.actor.inventory.active_item().get("scene_path") == engine.scene_file_path,
			"O6 engine can be picked up in both hands")

func _verify_timeline(world: Node) -> void:
	var stage = world.stage
	var speaker: DispatchSpeaker = stage.broadcast.speaker
	var first_line := -1.0
	for cue in world.shot.timeline:
		if cue.do == "line":
			first_line = float(cue.at)
			break
	_check(speaker.schedule.process_mode == Node.PROCESS_MODE_DISABLED, world.shot_id + " keeps in-game broadcasts off the speaker")
	if world.shot_id == "W4":
		await _verify_weather_drive(world, speaker)
		return
	if world.shot.has("chase_take"):
		await _verify_chase_take(world)
		return
	if first_line >= 0.0:
		var ticks := int((first_line + 1.0) * Engine.physics_ticks_per_second)
		var heard_ident := false
		var silent_driving := 0.0
		for frame in ticks:
			await physics_frame
			if not speaker.speaker.playing:
				if world.shot_id == "T1" and not heard_ident and not stage._lid_rect.visible and world.rv.linear_velocity.length() > 0.5:
					silent_driving += 1.0 / Engine.physics_ticks_per_second
				continue
			if stage.timeline.clock >= first_line and speaker.speaker.stream != stage.DISPATCH_IDENT: break
			if speaker.speaker.stream == stage.DISPATCH_IDENT: heard_ident = true
		_check(speaker.speaker.playing and speaker.speaker.stream is AudioStreamWAV, world.shot_id + " plays its narration through the RV's dispatch speaker")
		_check(stage.timeline.clock >= first_line and world.rv.linear_velocity.length() > 0.5, world.shot_id + " is moving when its narration starts")
		if world.shot_id == "T1":
			var reveal: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(world.SHOT_PATH % "T2"))
			var forest := WorldEntities.get_container(world).get_node_or_null("PromoForest") as Node3D
			var forest_end: Transform3D = stage._road_mark(world.field, float(reveal.distance) + float(reveal.dress.to), 0.0)
			_check(is_instance_valid(forest) and forest.global_position.is_equal_approx(forest_end.origin),
				"T1 plants the T2 forest at its original road coordinates")
			_check(silent_driving >= 2.0, "T1 drives for at least two seconds with eyes open before the radio starts")
			_check(heard_ident, "T1 plays the dispatch ident before line 1")
			_check(not stage._lid_rect.visible, "T1's eyes are open when line 1 starts")
			while stage.timeline.running:
				await physics_frame
			_check(stage._lids.get_shader_parameter("closure") == 1.0, "T1 closes its eyelids at the briefing cut")
	if world.shot.has("prone"):
		await _verify_execution(world)
		return
	if world.shot.get("live_controls", false):
		await _verify_scripted_drive(world)
		return
	if world.shot.has("wreck"):
		var chassis: Node = stage.wreck.get_node("Chassis")
		_check(stage.wreck.process_mode == Node.PROCESS_MODE_DISABLED and not chassis.is_in_group(Groups.RV),
			world.shot_id + " stages the wreck as scenery, outside the RV group")
	if world.shot.timeline.any(func(cue: Dictionary) -> bool: return cue.do == "giant_wake"): await _verify_chase(world)

func _verify_weather_drive(world: Node, speaker: DispatchSpeaker) -> void:
	var clock := world.get_node("WorldClock") as WorldClock
	var timeline = world.stage.timeline
	var view: Camera3D = world.director.view
	var start := 0.0
	var targets: Array[Vector3] = []
	for cue in world.shot.timeline:
		if cue.do == "marker" and cue.name == "weather_start": start = float(cue.at)
		if cue.do == "weather": targets.append(Vector3(cue.to[0], cue.to[1], cue.to[2]))
	var previous := clock.weather.sample()
	var reached := 0
	var has_blend := false
	var slowest_forward := INF
	var in_frame := true
	var radio_silent := true
	_check(clock.running and not clock.weather_running, "W4 advances the wind without rerolling weather")
	_check(is_instance_valid(view) and view.follow_target == world.rv, "W4 follows the moving RV")
	while timeline.running:
		await physics_frame
		if timeline.clock < start: continue
		slowest_forward = minf(slowest_forward, -world.rv.linear_velocity.z)
		radio_silent = radio_silent and not speaker.speaker.playing and not speaker.noise.playing
		if DisplayServer.get_name() != "headless" and is_instance_valid(view):
			in_frame = in_frame and view.is_position_in_frustum(world.rv.global_position)
		if reached >= targets.size(): continue
		var sample := clock.weather.sample()
		if sample.is_equal_approx(targets[reached]):
			_check(has_blend, "W4 blends into weather state %d" % (reached + 1))
			previous = sample
			reached += 1
			has_blend = false
		elif not sample.is_equal_approx(previous):
			has_blend = true
	_check(slowest_forward > 2.5, "W4 drives forward throughout the clip (minimum %.2f m/s along the road)" % slowest_forward)
	_check(in_frame and radio_silent, "W4 keeps the RV framed and dispatch silent")
	_check(reached == targets.size() and clock.haze_dust > 0.0, "W4 reaches every weather target and raises dust on the canyon road")
	_check(world.stage._lids.get_shader_parameter("closure") == 1.0, "W4 closes its eyelids at the handoff")

func _verify_chase_take(world: Node) -> void:
	var stage = world.stage
	stage.unattended = true
	var slots: RVStructureSlots = world.rv.get_node("StructureSlots")
	var exterior: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(world.SHOT_PATH % "T4"))
	var roof_slot := str(exterior.roof.slot)
	if world.shot.chase_take != "exterior":
		_check(slots.occupant(roof_slot) == null, world.shot_id + " starts with the roof opening carried over from T4")
	if world.shot.chase_take == "cabin":
		_check(world.actor.rv_support.surface == world.rv, "T6 begins supported by the crashed RV's floor")
		var staged: Dictionary = stage._sample_crash_state(world)
		_check(staged.panels == world.shot.panels, "T6 applies its staged panel damage")
		await _verify_execution(world)
		_check(float(stage._marked_phases.get("roof_open", INF)) < float(stage._marked_phases.get(SlenderSpeaker.Phase.GRAB, -INF)),
			"T6 grabs through the opening in the crashed RV")
		return
	var framed := 0
	while stage.timeline.running:
		await physics_frame
		if world.shot.chase_take != "exterior" or not is_instance_valid(stage.giant): continue
		var view: Camera3D = world.director.view
		if (view != null and view.is_position_in_frustum(world.rv.global_position)
				and view.is_position_in_frustum(stage._giant_point(0.0))
				and view.is_position_in_frustum(stage._giant_point(0.95))):
			framed += 1
	_check(stage.autoplay_error(world).is_empty(), world.shot_id + " completes the configured chase action: " + stage.autoplay_error(world))
	if world.shot.chase_take == "exterior":
		_check(slots.occupant(roof_slot) == null, "T4 leaves the hit roof slot physically open")
		var camera: Camera3D = world.director.view
		_check(is_instance_valid(camera) and camera.follow_target == world.rv and camera.follow_companion == stage.giant,
			"T4 follows both the RV and the giant")
		if DisplayServer.get_name() != "headless":
			_check(framed >= Engine.physics_ticks_per_second, "T4 keeps the RV and the giant's whole height in frame for at least a second")
		return
	if stage.crash_state.is_empty(): return
	var cabin: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(world.SHOT_PATH % "T6"))
	var stop: Dictionary = stage.crash_state
	for key in ["s", "lateral", "height"]:
		_check(absf(float(stop[key]) - float(cabin.start[key])) < 0.2, "T6 reuses the collision's final " + key)
	for axis in 3:
		_check(absf(float(stop.rotation[axis]) - float(cabin.start.rotation[axis])) < 1.0, "T6 reuses the collision's final rotation")
	_check(stop.panels.keys().size() == cabin.panels.keys().size(), "T6 restores every damaged panel from the collision")
	for panel in stop.panels:
		_check(is_equal_approx(float(stop.panels[panel]), float(cabin.panels.get(panel, -1.0))), "T6 restores collision damage on " + panel)

## T2, unattended: the driver looks as they pass the wreck, then hears the giant before seeing it.
func _verify_chase(world: Node) -> void:
	var stage = world.stage
	var speaker: DispatchSpeaker = stage.broadcast.speaker
	var camera: Camera3D = world.actor.seated_in.seat_camera
	var clock := world.get_node("WorldClock") as WorldClock
	var forest := WorldEntities.get_container(world).get_node_or_null("PromoForest")
	var trunks := forest.get_node_or_null("ForestTrunks") as ForestTrunks if forest != null else null
	stage.unattended = true
	var wake := 0.0
	for cue in world.shot.timeline:
		if cue.do == "giant_wake": wake = float(cue.at)
	var road_yaw := camera.rotation.y
	var framed_wreck := false
	var furthest_wreck_yaw := 0.0
	var returned_to_road := false
	var hidden_at_handoff := false
	var still := false
	var trees_felled_before_wake := false
	while stage.timeline.running:
		await physics_frame
		var look: Dictionary = stage._look
		if look.get("subject") == stage.wreck and look.time >= look.seconds:
			var wreck_offset: Vector3 = world.rv.to_local(stage.wreck.global_position)
			framed_wreck = framed_wreck or (wreck_offset.z < 0.0 and camera.is_position_in_frustum(stage.wreck.global_position))
			furthest_wreck_yaw = maxf(furthest_wreck_yaw, absf(angle_difference(road_yaw, camera.rotation.y)))
		if framed_wreck and not is_instance_valid(stage.giant) and look.is_empty():
			returned_to_road = returned_to_road or is_zero_approx(angle_difference(road_yaw, camera.rotation.y))
		if not still and is_instance_valid(stage.giant):
			var giant_depth := -camera.to_local(stage.giant.global_position).z
			hidden_at_handoff = giant_depth > clock.environment.fog_depth_end and not speaker.speaker.playing and not speaker.noise.playing
		if stage.timeline.clock < wake - 0.2 and is_instance_valid(stage.giant):
			still = not stage.giant.is_physics_processing() and stage.giant.patrol_music.playing
		if stage.timeline.clock < wake and trunks != null:
			trees_felled_before_wake = not trunks.broken.is_empty()
	_check(framed_wreck, world.shot_id + " turns toward the wreck before passing it")
	_check(furthest_wreck_yaw < PI * 0.5 and returned_to_road,
		world.shot_id + " releases the wreck glance before looking behind and returns to the road")
	_check(hidden_at_handoff, world.shot_id + " hands off from dispatch to music while the giant is still behind the fog")
	_check(still, world.shot_id + " places a still giant whose loudspeaker plays before it wakes")
	_check(stage._marked_phases.has("chase") and float(stage._marked_phases.chase) - wake < 1.0,
		world.shot_id + " giant chases the RV on its own after waking (%s)" % stage._marked_phases)
	var debris := forest.get_node_or_null("TreeDebris") if forest != null else null
	var removed := false
	if trunks != null:
		for trunk: CollisionShape3D in trunks.broken:
			if not trunk.disabled: continue
			removed = true
			# The headless rendering server has no instance transforms to read back.
			if DisplayServer.get_name() != "headless":
				var entry: Dictionary = trunks.visuals[trunk.get_meta("tree_point")]
				var mesh_pose: Transform3D = entry.node.multimesh.get_instance_transform(entry.index)
				_check(mesh_pose.basis.get_scale().is_zero_approx(), world.shot_id + " hides each felled tree's standing mesh")
	_check(not trees_felled_before_wake and removed and debris != null and debris.get_child_count() > 0,
		world.shot_id + " the chase disables planted trunks and spawns debris")
	_check(not speaker.speaker.playing and not speaker.noise.playing, world.shot_id + " leaves the cab speaker silent after radio_off")

## Memory shots leave driving to the player live; the unattended script must still run.
func _verify_scripted_drive(world: Node) -> void:
	var stage = world.stage
	stage.unattended = true
	var target := 0.0
	for cue in world.shot.timeline:
		if cue.do == "drive": target = float(cue.get("lateral", target))
	for frame in int((stage.timeline.length() + 0.5) * Engine.physics_ticks_per_second):
		await physics_frame
		if not stage.timeline.running: break
	var road: Dictionary = world.field.road_query(world.rv.global_position.x, world.rv.global_position.z)
	var offset: float = (road.frame as Transform3D).basis.x.dot(world.rv.global_position - (road.frame as Transform3D).origin)
	_check(absf(offset - target) < 6.0, world.shot_id + " leaves the road for lateral %.0f m (at %.1f m)" % [target, offset])

## T3, unattended: the giant smashes the roof, grabs the prone survivor and executes them.
## The take stays in the survivor's eyes until the hand closes, then never returns to
## them, and the survivor stands upright in the giant's grip.
func _verify_execution(world: Node) -> void:
	var stage = world.stage
	stage.unattended = true
	_check(world.actor.is_crawling() and world.actor.body_state.has_part(&"left_leg") and world.actor.body_state.has_part(&"right_leg"),
		world.shot_id + " lies in the crawl posture with every limb")
	var contact_chest := -1.0
	var held_chest := -1.0
	var early_cut := ""
	var pov_during_execution := ""
	# Judge the view each frame is drawn with: sample after every node's own _process,
	# where the filming camera takes the picture back from a grab in the physics step.
	var sampler := Node.new()
	var sampler_script := GDScript.new()
	sampler_script.source_code = "extends Node\nsignal sampled\nfunc _process(_delta: float) -> void:\n\tsampled.emit()\n"
	sampler_script.reload()
	sampler.set_script(sampler_script)
	sampler.process_priority = 1 << 30
	root.add_child(sampler)
	while stage.timeline.running:
		await sampler.sampled
		if not is_instance_valid(stage.giant): continue
		var view: Camera3D = world.get_viewport().get_camera_3d()
		var phase: int = stage.giant.phase
		var chest: float = world.actor.to_local(world.actor.execution_contact_position()).y
		if world.actor.is_executing() and contact_chest < 0.0: contact_chest = chest
		if phase == SlenderSpeaker.Phase.HOLD and held_chest < 0.0: held_chest = chest
		if not world.actor.is_executing() and not world.actor.is_player_dead and view != world.actor.camera and early_cut.is_empty():
			early_cut = "%s in %s" % [view.get_path() if view else NodePath(), SlenderSpeaker.Phase.keys()[phase]]
		if phase in [SlenderSpeaker.Phase.LIFT, SlenderSpeaker.Phase.HOLD, SlenderSpeaker.Phase.CRUSH] and view == world.actor.camera and pov_during_execution.is_empty():
			pov_during_execution = SlenderSpeaker.Phase.keys()[phase]
		if stage._marked_phases.has("death"): break
	for name in [SlenderSpeaker.Phase.GRAB, SlenderSpeaker.Phase.HOLD, SlenderSpeaker.Phase.CRUSH, "death"]:
		_check(stage._marked_phases.has(name), world.shot_id + " reaches %s (marked %s)" % [name, stage._marked_phases])
	_check(early_cut.is_empty(), world.shot_id + " stays in the survivor's eyes until the hand closes (%s)" % early_cut)
	var upright: float = world.actor.upright_chest_local().y
	_check(contact_chest >= 0.0 and held_chest > contact_chest and absf(held_chest - upright) < absf(contact_chest - upright) * 0.25,
		world.shot_id + " stands the survivor upright in the grip (chest %.2f m at contact, %.2f m held, %.2f m upright)" % [contact_chest, held_chest, upright])
	_check(stage._cut_away and pov_during_execution.is_empty(), world.shot_id + " cuts to third person for the grab and execution (first person in %s)" % pov_during_execution)
	sampler.queue_free()

func _verify_road_contact(world: Node) -> void:
	world.stage.drive_replay = true
	for frame in 800:
		await physics_frame
		match world.shot_id:
			"O2":
				if not is_instance_valid(world.subject): return
			"D1":
				if world.staged.all(func(tree): return tree.broken): return
			"D2":
				if world.rv.wheel_health.any(func(health): return is_zero_approx(health)): return
	_check(false, world.shot_id + " reaches the staged collision with production RV physics")
