extends SceneTree
## The Overprint in the generated bunker its playground scenario builds.

const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const WAIT := preload("res://tests/support/test_wait.gd")
const Phase := Overprint.Phase

var failures: Array[String] = []
var stage: Node3D
var hunt: Node
var bunker: PoiInterior
var player: CharacterBody3D
var buttons := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Overprint")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	var ready := await WAIT.until(self, func() -> bool: return stage.get("overprint_stage") != null and is_instance_valid(stage.overprint_stage.actor), 30000)
	_check(ready, "The Overprint playground places its monster")
	if ready:
		hunt = stage.overprint_stage
		hunt.return_to_entrance = false # The checks on reviving beside it need the fallback.
		bunker = stage.inside
		player = stage.player
		for hazard in bunker.hazards: hazard.set_physics_process(false)
		var panel := VBoxContainer.new()
		stage.add_child(panel)
		(stage.get_node("PlaygroundControls") as PlaygroundControls).build(panel)
		for button: Button in panel.find_children("*", "Button", true, false): buttons[button.text] = button
		await _check_bed_and_hearing()
		await _check_chase()
		await _check_pursuit()
		await _check_touch()
		await _check_remains()
		await _check_drowning()
		await _check_player_steps()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: Overprint bed, hearing, chase, doorway hold, pursuit, stairs, search, contact, remains, drowning and player steps")
	quit(int(not failures.is_empty()))

func _check_bed_and_hearing() -> void:
	var bed: Variant = Overprint.find_bed(bunker)
	_check(bed != null and bed == Overprint.find_bed(bunker), "One layout always gives the same bed")
	if bed == null: return
	_check(bunker.floor_at(bed.origin) == InteriorLayout.floor_count(bunker.layout) - 1, "It sleeps on the deepest floor")
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	var start := actor.global_position
	await _ticks(30)
	_check(actor.phase == Phase.ASLEEP and actor.global_position.distance_to(start) < 0.05, "It stays asleep in a silent bunker")
	var rules := bunker.noise.rules
	var reach := rules.walking_loudness * actor.settings.sleeping_hearing
	bunker.noise.emit_step(start + Vector3(reach * 1.2, 0, 0), rules.walking_loudness)
	_check(actor.phase == Phase.ASLEEP, "Footsteps out of earshot do not wake it")
	bunker.noise.emit_step(start + Vector3(reach * 0.8, 0, 0), rules.walking_loudness)
	_check(actor.phase == Phase.ROUSED, "Footsteps close to its bed wake it")

func _check_chase() -> void:
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.searches = 0
	var bed := actor.global_position
	var goal := _far_room(bed)
	bunker.noise.emit_noise(goal, 1000.0)
	_check(actor.phase == Phase.ROUSED, "A loud noise across the floor wakes it")
	var fastest := 0.0
	var held := 0
	var widest := 0.0
	var reached := false
	for _tick in Engine.physics_ticks_per_second * 60:
		await physics_frame
		fastest = maxf(fastest, actor.speed)
		if actor.squeezing():
			held += 1
			# The frame it stands in leaves it no more than the opening.
			var sides := actor.spine.room[OverprintSpine.LEAD]
			if (actor.global_position - actor._door.at).slide(Vector3.UP).length() < 0.2: widest = maxf(widest, sides.x + sides.y)
		if actor.phase == Phase.LISTENING:
			reached = true
			break
	_check(reached and actor.global_position.distance_to(goal) < 1.5, "It runs to the noise through the bunker (%.1f m away)" % actor.global_position.distance_to(goal))
	_check(fastest > player.SPRINT_SPEED, "On a straight it is faster than a sprinting player (%.1f m/s)" % fastest)
	_check(actor.doorways_passed > 0, "The route crosses doorways")
	if actor.doorways_passed > 0:
		var each := float(held) / Engine.physics_ticks_per_second / actor.doorways_passed
		_check(each > actor.settings.doorway_seconds * 0.7 and each < actor.settings.doorway_seconds * 1.6, "Each doorway holds it for about its set time (%.1f s)" % each)
		_check(widest > 0.0 and widest < OverprintSpine.HALF_WIDTH * 2.0, "The body is pressed into the opening (%.1f m)" % widest)
	var still := actor.global_position
	await _ticks(20)
	_check(actor.global_position.distance_to(still) < 0.6 and actor.speed < 0.1, "It stops dead to listen")
	actor.settings.listen_seconds = 0.1
	actor.settings.grope_seconds = 0.1
	actor.settings.return_speed = actor.settings.top_speed
	var home := await WAIT.until(self, func() -> bool: return actor.phase == Phase.ASLEEP, 60000, true)
	_check(home and actor.global_position.distance_to(bed) < 1.5, "Hearing nothing more, it goes back to its bed")

func _check_pursuit() -> void:
	var map := bunker.navigation.get_navigation_map()
	var rules := bunker.noise.rules
	# A runner leaves the room it sleeps in and goes quiet at the door.
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.searches = 0
	await _ticks(3)
	var route := NavigationServer3D.map_get_path(map, actor.global_position, _far_room(actor.global_position), true)
	var trail: Array[Vector3] = []
	for step in 8: trail.append(actor._ahead(route, 3.0 + step * 1.5))
	for at in trail:
		bunker.noise.emit_noise(at, rules.running_loudness)
		await _ticks(12)
	var silent := trail[-1]
	var doorways := actor.doorways_passed
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 30000, true)
	var beyond := actor.global_position.distance_to(silent)
	_check(actor.phase == Phase.LISTENING and beyond > Overprint.GUESS_BEYOND and actor.doorways_passed > doorways,
		"Where the footsteps end it runs on through the next doorway (%.1f m)" % beyond)
	# A machine only fools it once.
	var machine := _far_room(actor.global_position)
	actor.settings.listen_seconds = 1000.0
	bunker.noise.emit_noise(machine, 1000.0)
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.HUNTING, 5000, true)
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 60000, true)
	_check(actor.global_position.distance_to(machine) < 1.5, "A noise without a trail is searched where it was (%.1f m away)" % actor.global_position.distance_to(machine))
	bunker.noise.emit_noise(machine, 1000.0)
	_check(actor.phase == Phase.LISTENING, "The same noise from the empty place no longer fools it")
	# Stairs carry sound, and nothing is struck at through a wall.
	var stairs := _stair_ends()
	_check(not stairs.is_empty(), "The playground bunker has stairs between two floors")
	if stairs.is_empty(): return
	player.set_physics_process(false)
	player.global_position = _away_from(stairs) + Vector3.UP * 0.1
	hunt._add(Transform3D(Basis.IDENTITY, stairs[0]))
	actor = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.floor_muffle = 1000.0
	await _ticks(3)
	var length := actor._length(NavigationServer3D.map_get_path(map, stairs[0], stairs[1], true))
	actor._enter(Phase.LISTENING)
	var loudness := length * 1.05 / actor.settings.hunting_hearing
	bunker.noise.emit_noise(stairs[1], loudness)
	_check(actor.phase == Phase.ROUSED, "It hears a noise at the other end of the stairs")
	var climbed := await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 30000, true)
	_check(climbed and actor.global_position.distance_to(stairs[1]) < 1.5, "It takes the stairs to it (%.1f m away)" % actor.global_position.distance_to(stairs[1]))
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	await _ticks(3)
	var ahead := -actor.global_basis.z
	var wall := _wall(actor.global_position + ahead * 1.6 + Vector3.UP, ahead)
	await _ticks(2)
	bunker.noise.emit_noise(actor.global_position + ahead * actor.settings.strike_range * 0.8, 1000.0)
	actor._enter(Phase.HUNTING)
	await _ticks(10)
	_check(actor.phase != Phase.STRIKING, "It does not strike at a noise behind a wall")
	wall.free()
	player.set_physics_process(true)

func _away_from(places: Array[Vector3]) -> Vector3:
	var best := Vector3.ZERO
	var clear := -1.0
	for index in bunker.rooms.size():
		var anchor := bunker.navigation_anchor(index)
		var nearest := places.map(func(at: Vector3) -> float: return at.distance_to(anchor)).min() as float
		if nearest > clear:
			clear = nearest
			best = anchor
	return best

## The two ends of a way between floors, a few steps clear of the stairs.
func _stair_ends() -> Array[Vector3]:
	var map := bunker.navigation.get_navigation_map()
	for index in bunker.rooms.size():
		if not "stairs" in bunker.rooms[index].scene_file_path: continue
		var at := bunker.rooms[index].global_position
		var ends: Array[Vector3] = []
		for link: Dictionary in bunker.layout.links:
			if link.a != index and link.b != index: continue
			var anchor := bunker.navigation_anchor(link.b if link.a == index else link.a)
			if ends.is_empty() or bunker.floor_at(anchor) != bunker.floor_at(ends[0]): ends.append(anchor)
			if ends.size() == 2: return ends
	return []

func _check_touch() -> void:
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	await _ticks(3)
	player.set_physics_process(false)
	var line := actor.spine
	var beside := line.points[6] + line.rights[6] * (OverprintSpine.TOUCH_WIDTH + 1.2)
	player.global_position += beside - player.feet_position()
	await _ticks(3)
	_check(not player.is_player_dead, "Standing clear of the body is safe")
	var wall := _wall(line.points[6] + line.rights[6] * 0.9 + Vector3.UP, line.rights[6])
	await _ticks(2)
	player.global_position += line.points[6] + line.rights[6] * 1.3 - player.feet_position()
	await _ticks(3)
	_check(not player.is_player_dead, "A wall in between protects the player")
	wall.free()
	await _ticks(3)
	_check(player.is_player_dead, "Touching any part of the body kills")
	_check(actor.phase == Phase.STRIKING, "It takes whoever touches it")
	bunker.noise.emit_noise(actor.global_position, 1000.0)
	_check(actor.phase == Phase.STRIKING, "Fed, it no longer listens")
	var slept := await WAIT.until(self, func() -> bool: return actor.phase == Phase.ASLEEP, 30000, true)
	_check(slept, "After a kill it goes back to sleep")
	_check(actor.bodies_joined == 1 and actor.visual._parts["Joined0"].visible, "The body it killed is now part of it")
	var revived := await WAIT.until(self, func() -> bool: return not player.is_player_dead, 20000, true)
	await _ticks(5)
	_check(revived and _remains().is_empty(), "The player revives and leaves no second body behind")
	player.global_position += line.points[6] - player.feet_position()
	await _ticks(30)
	_check(not player.is_player_dead, "Reviving against its bed does not kill the player again")
	player.global_position += beside - player.feet_position()
	await WAIT.until(self, func() -> bool: return not actor._fed, 20000, true)
	player.global_position += line.points[6] - player.feet_position()
	await _ticks(3)
	_check(player.is_player_dead, "Once the player has stepped clear, touching it kills again")
	# Killed far from its bed, the player does not have to wait until it is back there.
	actor._home = _far_room(actor.global_position)
	actor.settings = actor.settings.duplicate()
	actor.settings.return_speed = 0.5
	await WAIT.until(self, func() -> bool: return not player.is_player_dead and actor.phase == Phase.RETURNING, 20000, true)
	player.global_position = _away_from([actor.global_position, actor._home]) + Vector3.UP * 0.1
	await _ticks(10)
	bunker.noise.emit_noise(actor._home, 1000.0)
	_check(actor.phase == Phase.RETURNING, "It spares a player who has just revived")
	await _ticks(ceili(actor.settings.spare_seconds * Engine.physics_ticks_per_second))
	_check(actor.phase == Phase.RETURNING, "It is still on its way to bed")
	bunker.noise.emit_noise(actor._home, 1000.0)
	_check(actor.phase == Phase.HUNTING, "On its way back it hunts again")
	player.set_physics_process(true)

func _check_remains() -> void:
	player.complete_world_transition(bunker.spawn_transform())
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.listen_seconds = 0.2
	actor.settings.grope_seconds = 0.2
	await _ticks(3)
	var player_body: CorpseProp = hunt.leave_remains()
	player_body.global_position = actor.spine.points[6] + actor.spine.rights[6] * 0.8 + Vector3.UP
	var held: CorpseProp = hunt.leave_remains()
	held.global_position = player_body.global_position
	held.set_held(true)
	var joined := await WAIT.until(self, func() -> bool: return actor.bodies_joined == 1, 10000, true)
	_check(joined, "Remains lying against it are fused in, even while it sleeps")
	_check(is_instance_valid(held) and held.processing_owner == null, "Remains someone carries are left alone")
	held.free()
	var raker: CorpseProp = preload("res://props/corpse.tscn").instantiate()
	bunker.entities.add_child(raker)
	var map := bunker.navigation.get_navigation_map()
	raker.global_position = NavigationServer3D.map_get_closest_point(map, actor.global_position - actor.global_basis.z * actor.settings.search_radius * 0.6) + Vector3.UP
	await _ticks(60)
	actor._enter(Phase.GROPING)
	var found := await WAIT.until(self, func() -> bool: return _remains().is_empty(), 30000, true)
	_check(found and actor.bodies_joined == 1, "Searching, it finds other remains nearby and takes them too")

func _remains() -> Array[Node]:
	return bunker.entities.get_children().filter(func(child: Node) -> bool: return child is CorpseProp and not child.is_queued_for_deletion())

func _check_player_steps() -> void:
	var steps: Array[float] = []
	bunker.noise.stepped.connect(func(_at: Vector3, loudness: float): steps.append(loudness))
	player.complete_world_transition(bunker.spawn_transform())
	await WAIT.until(self, player.is_on_floor, 2000, true)
	Input.action_press("crouch")
	await _ticks(10)
	Input.action_press("move_forward")
	await _ticks(Engine.physics_ticks_per_second)
	_check(steps.is_empty(), "Crouch walking gives it nothing to hear")
	Input.action_release("crouch")
	await _ticks(Engine.physics_ticks_per_second)
	Input.action_release("move_forward")
	_check(not steps.is_empty() and steps[0] == bunker.noise.rules.walking_loudness, "Upright walking can be heard")

func _check_drowning() -> void:
	for flood in bunker.floods:
		if not flood.pit.has_area(): continue
		var ends := _across(flood)
		if ends.is_empty(): continue
		player.global_position = bunker.spawn_transform().origin
		hunt._add(Transform3D(Basis.looking_at((ends[1] - ends[0]).slide(Vector3.UP)), ends[0]))
		await _ticks(3)
		bunker.noise.emit_noise(ends[1], 1000.0)
		var drowned := await WAIT.until(self, func() -> bool: return not is_instance_valid(hunt.actor) or hunt.actor.phase == Phase.DROWNED, 20000, true)
		_check(drowned, "A noise across the deep water drowns it")
		var gone := await WAIT.until(self, func() -> bool: return not is_instance_valid(hunt.actor), 20000, true)
		_check(gone, "The drowned mass is removed")
		return
	_check(false, "The playground bunker has a pit with floor on both sides")

## Floor on opposite sides of a pit with nothing solid between them.
func _across(flood: BunkerFlood) -> Array[Vector3]:
	var map := bunker.navigation.get_navigation_map()
	var space := bunker.get_world_3d().direct_space_state
	var centre := Vector3(flood.pit.get_center().x, 0, flood.pit.get_center().y)
	for step in 24:
		var way := Vector3.FORWARD.rotated(Vector3.UP, step * TAU / 24)
		var ends: Array[Vector3] = []
		for side: float in [-1.0, 1.0]:
			for distance: float in [1.6, 2.2, 2.8, 3.4]:
				var local := centre + way * side * distance
				if flood.over_pit(local, 0.6): continue
				var wish := flood.to_global(local)
				var spot := NavigationServer3D.map_get_closest_point(map, wish)
				if (spot - wish).slide(Vector3.UP).length() < 0.1 and flood.contains(flood.to_local(spot)):
					ends.append(spot)
					break
		if ends.size() < 2: continue
		var ray := PhysicsRayQueryParameters3D.create(ends[0] + Vector3.UP * 0.7, ends[1] + Vector3.UP * 0.7, 1)
		if space.intersect_ray(ray).is_empty(): return ends
	return []

func _far_room(from: Vector3) -> Vector3:
	var best := from
	for index in bunker.rooms.size():
		var anchor := bunker.navigation_anchor(index)
		if bunker.flood_in(index) != null or bunker.floor_at(anchor) != bunker.floor_at(from): continue
		if anchor.distance_to(from) > best.distance_to(from): best = anchor
	return best

func _wall(at: Vector3, facing: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4, 3, 0.1)
	collision.shape = shape
	body.add_child(collision)
	bunker.add_child(body)
	body.look_at_from_position(at, at + facing)
	return body

func _press(label: String) -> void:
	if not buttons.has(label):
		_check(false, "Playground offers " + label)
		return
	buttons[label].pressed.emit()

func _ticks(count: int) -> void:
	for _tick in count: await physics_frame

func _check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error("FAIL: " + message)
