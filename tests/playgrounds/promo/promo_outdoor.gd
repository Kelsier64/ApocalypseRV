extends RefCounted

const TREE := "res://world/roadside_kit/tree.tscn"
const FLASHLIGHT := "res://props/flashlight.tscn"
const STANDARD_ENGINE := "res://props/engine_standard.tscn"
const AERIAL_RAIL_SECONDS := 12.0
const TIME_LAPSE_SECONDS := 12.0

var road_event: Dictionary
var event_mark := Vector3.INF
var giant_mark := Vector3.INF
var triggered := false
var white: WhiteApparition
var crawler_encounter: CrawlerEncounter
var time_lapse_seconds := 0.0
var drive_replay := false
var drive_offset := 0.0

## Shots pick their staging and F3 action by `setup`, not by shot id, so a new shot or
## variant can reuse one.
func _setup(world) -> String:
	return str(world.shot.get("setup", ""))

func placement(world) -> Transform3D:
	var field: WorldField = world.field
	var setup := _setup(world)
	var distance := float(world.shot.distance)
	if world.shot.has("event"):
		var plan := RoadSpawns.plan(field, int(world.shot.band))
		var events: Array = plan[world.shot.event]
		if not events.is_empty():
			if setup == "roadside_monster":
				event_mark = events.front()
				event_mark.y -= 0.5
			else:
				road_event = events.front()
				event_mark = road_event.transform.origin
	if setup in ["barrel_hit", "spike_strip"]:
		if event_mark.is_finite():
			var lane := field.road_query(event_mark.x, event_mark.z)
			var approach: Transform3D = lane.frame
			drive_offset = approach.basis.x.dot(event_mark - approach.origin)
			drive_offset += float(world.shot.get("offset_shift", 0.0))
			var runup := float(world.shot.runup)
			return _road_mark(field, float(lane.s) - runup * absf(approach.basis.z.z), drive_offset)
	if setup == "tree_row":
		drive_offset = field.road_width(distance) * 0.5 + 0.7
		return _road_mark(field, distance - 14.0, drive_offset)
	if world.shot.has("lateral"): return _road_mark(field, distance, float(world.shot.lateral))
	if world.shot.get("reverse", false):
		var parked := field.road_frame(distance)
		parked.basis = parked.basis.rotated(Vector3.UP, PI)
		return parked
	if world.shot.has("stop"):
		var site := field.stop(int(world.shot.stop))
		var building: Transform3D = site.building
		var point := building * Vector3(-4.5, 0, 8)
		point.y = field.height_at(point.x, point.z)
		return Transform3D(building.basis, point)
	return field.road_frame(distance)

func _road_mark(field: WorldField, distance: float, lateral: float) -> Transform3D:
	var frame := field.road_frame(distance)
	frame.origin += frame.basis.x * lateral
	frame.origin.y = field.height_at(frame.origin.x, frame.origin.z)
	return frame

func prepare(world) -> bool:
	var generator: Node = world.get_node("WorldGenerator")
	var container := WorldEntities.get_container(world)
	var actor: Node3D = world.actor
	var rv: Chassis = world.rv
	var field: WorldField = generator.field
	if world.shot.get("seat", false):
		actor.camera_locked = false
		var seat: Node = rv.get_node("DriverSeat")
		seat.interact_hold(actor)
		if seat.current_driver != actor: return false
	if world.shot.has("event") and not event_mark.is_finite(): return false
	match _setup(world):
		"roadside_monster":
			for child in container.get_children():
				if child is BarrelMan and child.global_position.distance_to(event_mark) < 15.0:
					child.queue_free()
			var enemy: BarrelMan = world.spawn(RoadSpawns.BARREL_MAN_SCENE, event_mark + Vector3.UP * 0.02, container)
			enemy.set_physics_process(false)
			world.subject = enemy
			var lane: Transform3D = field.road_frame(-event_mark.z)
			for offset in [-1.8, 1.7]:
				var point := event_mark + lane.basis.x * float(offset)
				point.y = field.height_at(point.x, point.z) + 0.5
				world.spawn(RoadSpawns.OIL_BARREL_SCENE, point, container, true)
			actor.global_position = event_mark + lane.basis.z * 8.0
			actor.global_position.y = field.height_at(actor.global_position.x, actor.global_position.z) + 0.12
			world._aim_at(event_mark + Vector3.UP * 0.72)
		"barrel_hit":
			world.subject = _event_actor(container, event_mark)
			if world.subject == null: return false
		"white":
			world.spawn("res://props/scrap.tscn", actor.global_position + actor.global_basis.z * -1.8 + Vector3.UP * 0.08, container)
			white = world.spawn("res://enemies/white_apparition/white_apparition.tscn", actor.global_position, container)
			white.configure(actor, world.get_node("WorldClock"))
			white._world_id = white.get_world_3d().get_instance_id()
			white.set_physics_process(false)
		"reverse_crawler":
			return await _prepare_crawler(world)
		"giant_chase", "giant_parked":
			if _setup(world) == "giant_parked":
				var slots: RVStructureSlots = rv.get_node("StructureSlots")
				for slot in ["roof_0", "roof_1", "roof_2"]:
					var panel := slots.panel(slot)
					panel.set_health(minf(panel.max_health, 20.0))
				# The RV has already lost the driver's side panel. The giant
				# still has to remove the roof and reach the seated survivor.
				slots.panel("left_0").set_health(0.0)
			for frame in 240:
				if NavigationServer3D.map_get_iteration_id(generator.giant_navigation_map) != 0:
					giant_mark = _find_giant_mark(generator, rv.global_position, _setup(world) == "giant_parked")
					if giant_mark.is_finite(): break
				await world.get_tree().physics_frame
			if not giant_mark.is_finite(): return false
			print("PROMO GIANT MARK: ", giant_mark)
		"tree_row":
			var distance := float(world.shot.distance)
			for offset in [0.0, 7.0, 14.0]:
				var pose := _road_mark(field, distance + float(offset), field.road_width(distance) * 0.5 + 0.7)
				var tree: Node3D = world.spawn(TREE, pose.origin, container)
				tree.scale = Vector3.ONE * 0.74
		"spike_strip":
			var chunk: Node3D
			for entry in generator.active_chunks:
				if entry.index == int(world.shot.band): chunk = entry.node
			if chunk == null: return false
			world.subject = chunk.get_node_or_null("RoadSpikeStrip")
			if world.subject == null: return false
			for wreck in chunk.get_children():
				if not str(wreck.name).begins_with("RoadWreck"): continue
				var lane := field.road_query(event_mark.x, event_mark.z)
				wreck.global_transform = _road_mark(field, float(lane.s) + 16.0, drive_offset + 4.4)
				break
		"tipped":
			actor.add_item("Recovery Jack", false, RecoveryJack.SCENE)
			rv.global_basis = rv.global_basis.rotated(rv.global_basis.z, deg_to_rad(57))
			rv.global_position.y += 0.42
			rv.reset_physics_interpolation()
			world._aim_at(rv.global_position + Vector3.UP)
		"rollaway":
			world._aim_at(rv.global_position + rv.global_basis.z * 3.0 + Vector3.UP * 0.35)
		"aerial", "time_lapse":
			if world.director.use_generated_rail(): _aerial_rail(world)
	return true

func _prepare_crawler(world) -> bool:
	var mark: Dictionary = world.shot.forest_mark
	var ground := _road_mark(world.field, float(world.shot.distance), float(mark.lateral))
	var actor: CharacterBody3D = world.actor
	var yaw := ground.basis.get_euler().y + deg_to_rad(float(mark.yaw))
	actor.global_transform = Transform3D(Basis(Vector3.UP, yaw), ground.origin + Vector3.UP * 0.12)
	actor.camera.rotation.x = deg_to_rad(float(mark.pitch))
	actor.velocity = Vector3.ZERO
	if not actor.add_item(ItemNames.FLASHLIGHT, false, FLASHLIGHT): return false
	actor._toggle_flashlight()
	crawler_encounter = world.get_node("CrawlerEncounter")
	var beam := crawler_encounter._active_flashlight_beam(actor)
	if beam == null: return false
	var engine_position := actor.to_global(Vector3(1.5, 0.0, -1.8))
	engine_position.y = world.field.height_at(engine_position.x, engine_position.z) + 0.6
	world.spawn(STANDARD_ENGINE, engine_position, WorldEntities.get_container(world))
	var beam_range := beam.spot_range
	var fill := DirectionalLight3D.new()
	fill.name = "NightForestFill"
	fill.rotation_degrees = Vector3(-48.0, -55.0, 0.0)
	fill.light_color = Color("a1b8e8")
	fill.light_energy = 0.14
	fill.light_volumetric_fog_energy = 0.0
	fill.sky_mode = DirectionalLight3D.SKY_MODE_LIGHT_ONLY
	world.add_child(fill)
	world.fill_light = fill
	# The production encounter uses the current fog distance to plan a crossing.
	# Let streaming fog clear the beam before the take can cue its first attempt.
	for frame in 5 * Engine.physics_ticks_per_second:
		if crawler_encounter._fog_end() >= beam_range: return true
		await world.get_tree().physics_frame
	return false

func _event_actor(container: Node3D, mark: Vector3) -> Node3D:
	for entity in container.get_children():
		if entity is OilBarrel and entity.global_position.distance_to(mark) < 2.5: return entity
	return null

func _find_giant_mark(generator: Node, target: Vector3, parked: bool) -> Vector3:
	var field: WorldField = generator.field
	var best := Vector3.INF
	var best_score := INF
	for longitudinal in [-50.0, -35.0, -20.0, 0.0, 16.0, 27.0, 42.0, 60.0]:
		var frame := field.road_frame(-target.z + float(longitudinal))
		for side in [-1, 1]:
			for distance in [41.0, 48.0, 55.0, 68.0, 85.0]:
				var p := frame.origin + frame.basis.x * (float(distance) + field.road_width(-frame.origin.z) * 0.5) * float(side)
				p.y = field.height_at(p.x, p.z)
				if not SlenderSpeakerSpawns.static_valid(field, p) or not SlenderSpeakerSpawns.forest_valid(field, p): continue
				var nav := NavigationServer3D.map_get_closest_point(generator.giant_navigation_map, p)
				if nav.distance_to(p) > 1.8: continue
				var score := absf(float(longitudinal) - (0.0 if parked else 35.0)) + p.distance_to(target) * 0.25
				if score < best_score:
					best_score = score
					best = nav + Vector3.UP * 0.12
	return best

func _aerial_rail(world) -> void:
	var field: WorldField = world.field
	var center := float(world.shot.distance)
	var side := float(world.shot.get("rail_side", 1.0))
	world.director.clear_generated_rail()
	world.director.rail.duration = float(world.shot.get("rail_seconds", AERIAL_RAIL_SECONDS))
	for offset in [-65.0, -36.0, -6.0, 24.0, 55.0]:
		var frame := field.road_frame(center + float(offset))
		var target := field.road_frame(center + float(offset) + 50.0).origin
		var origin := frame.origin + frame.basis.x * side * lerpf(39.0, 12.0, (float(offset) + 65.0) / 120.0)
		origin.y = maxf(field.height_at(origin.x, origin.z), frame.origin.y) + 32.0
		world.director.generated_rail_key(Transform3D(Basis.looking_at(target - origin), origin))

func trigger(world) -> bool:
	var rv: Chassis = world.rv
	if triggered:
		if _setup(world) != "tipped": return false
		var result := RecoveryJack.deploy_from_inventory(world.actor, rv)
		world.director.notify(result.message)
		return result.has("jack")
	match _setup(world):
		"roadside_monster":
			world.subject.set_physics_process(true)
		"white":
			white._rng.seed = int(world.shot.seed) ^ 0x57484954
			if not white._try_emerge(world.actor.camera): return false
			white.set_physics_process(true)
			world.subject = white
		"reverse_crawler":
			crawler_encounter.rng.seed = int(world.shot.seed)
			crawler_encounter.queue_pass()
			crawler_encounter.set_physics_process(true)
		"giant_chase", "giant_parked":
			var giant: SlenderSpeaker = world.spawn(SlenderSpeakerSpawns.SCENE, giant_mark, WorldEntities.get_container(world))
			giant.set_giant_navigation_map(world.get_node("WorldGenerator").giant_navigation_map)
			var target := rv.global_position
			giant.look_at(Vector3(target.x, giant_mark.y, target.z))
			world.subject = giant
			if _setup(world) == "giant_chase":
				rv.set_engine_running(true)
				rv.set_handbrake(false)
		"barrel_hit", "tree_row", "spike_strip", "drive":
			if not rv.set_engine_running(true): return false
			rv.set_handbrake(false)
		"tipped":
			rv.freeze = false
			rv.sleeping = false
			rv.angular_velocity = rv.global_basis.z * 0.65
		"rollaway":
			rv.set_handbrake(false)
			rv.sleeping = false
		"aerial":
			return world.director.play_rail()
		"time_lapse":
			if not world.director.play_rail(): return false
			time_lapse_seconds = TIME_LAPSE_SECONDS
	triggered = true
	return true

func tick(world, delta: float) -> void:
	if triggered and is_instance_valid(crawler_encounter):
		world.subject = crawler_encounter.crawler
		if world.subject == null and not crawler_encounter._preview_queued:
			crawler_encounter.set_physics_process(false)
	if drive_replay:
		_drive_road(world)
	if time_lapse_seconds <= 0.0: return
	time_lapse_seconds -= delta
	var clock := world.get_node("WorldClock") as WorldClock
	var fog := 1.0 - smoothstep(2.0, 8.0, absf(time_lapse_seconds - 5.0))
	clock.weather.sample_override = Vector3(1.0 - fog, fog, fog)
	clock.advance_game_seconds(delta * WorldClock.DAY_SECONDS / 12.0, delta)

func _drive_road(world) -> void:
	var rv: Chassis = world.rv
	var field: WorldField = world.field
	var road := field.road_query(rv.global_position.x, rv.global_position.z)
	var frame: Transform3D = road.frame
	var lookahead := clampf(5.0 + rv.linear_velocity.length() * 0.65, 5.0, 13.0)
	var ahead := _road_mark(field, float(road.s) + lookahead * absf(frame.basis.z.z), drive_offset)
	var relative := rv.to_local(ahead.origin)
	var correction := -atan2(relative.x, maxf(0.1, -relative.z))
	rv.control_override = {"throttle": 1.0, "steering": clampf(correction * 2.4, -1.0, 1.0)}

func mark_jack_operator(world) -> bool:
	var rv: Chassis = world.rv
	var player: CharacterBody3D = world.actor
	var approach := rv.global_basis.z.slide(Vector3.UP).normalized()
	var side := Vector3.UP.cross(approach)
	if not RecoveryJack._can_lift_from(rv, approach): side = -side
	var prior := player.global_position
	var space := rv.get_world_3d().direct_space_state
	for along in [0.0, -2.0, 2.0, -4.0, 4.0]:
		for offset in [2.8, 3.4, 3.9]:
			var point := rv.global_position + approach * float(along) + side * float(offset)
			var hit := RecoveryJack._ground_point(space, point + Vector3.UP * 3.0, point - Vector3.UP * 5.0, [rv.get_rid(), player.get_rid()])
			if hit.is_empty(): continue
			player.global_position = Vector3(hit.position) + Vector3.UP * 0.05
			if RecoveryJack._find_deployment(player, rv, approach, side).is_empty(): continue
			world._aim_at(rv.global_position + Vector3.UP)
			player.reset_physics_interpolation()
			return true
	player.global_position = prior
	return false

## Unattended take for Movie Maker. Returns how long to keep filming, or -1 after failing.
func autoplay(world) -> float:
	match _setup(world):
		"aerial", "time_lapse":
			var lapse := _setup(world) == "time_lapse"
			if not world.trigger_take():
				world._fail("Could not start the rail")
				return -1.0
			var rail_seconds := float(world.director.rail.duration) + 0.5
			return maxf(TIME_LAPSE_SECONDS, rail_seconds) if lapse else rail_seconds
		"white":
			if not world.trigger_take():
				world._fail("White apparition had no valid emergence point")
				return -1.0
			await world.get_tree().create_timer(0.6).timeout
			world._aim_at(world.subject.global_position + WhiteApparition.CHEST)
			return float(world.shot.get("autoplay_seconds", 4.5))
		"reverse_crawler":
			return await _autoplay_crawler(world)
		"barrel_hit", "tree_row", "spike_strip", "drive", "giant_chase":
			if not world.trigger_take():
				world._fail("Could not start the driving action")
				return -1.0
			drive_replay = true
			if world.director.exterior_requested(): world.director.follow_preset("chase", world.rv)
			# [seconds after the start, gear] pairs, in order.
			var elapsed := 0.0
			for shift in world.shot.get("autoplay_gears", []):
				await world.get_tree().create_timer(float(shift[0]) - elapsed).timeout
				elapsed = float(shift[0])
				world.rv.set_gear(int(shift[1]))
			return float(world.shot.get("autoplay_seconds", 11.0))
		"tipped":
			world.trigger_take()
			await world.get_tree().create_timer(7.0).timeout
			if world.rv.rollover_state() == Chassis.Rollover.UPRIGHT or not mark_jack_operator(world) or not world.trigger_take():
				world._fail("RV did not settle at a usable recovery-jack mark")
				return -1.0
			return float(world.shot.get("autoplay_seconds", 9.0))
	if not world.trigger_take():
		world._fail("Could not start the take")
		return -1.0
	return float(world.shot.get("autoplay_seconds", 7.0))

func _autoplay_crawler(world) -> float:
	if not world.trigger_take():
		world._fail("Could not cue the Reverse Crawler")
		return -1.0
	Input.action_press("move_forward")
	for frame in 12 * Engine.physics_ticks_per_second:
		await world.get_tree().physics_frame
		if crawler_encounter._witnessed: break
	Input.action_release("move_forward")
	if not crawler_encounter._witnessed:
		world._fail("Reverse Crawler did not cross the flashlight beam")
		return -1.0
	world.director.mark("crawler_crossing")
	return 2.0

func autoplay_error(world) -> String:
	if _setup(world) == "tipped" and world.rv.rollover_state() != Chassis.Rollover.UPRIGHT: return "Recovery jack did not right the RV"
	return ""
