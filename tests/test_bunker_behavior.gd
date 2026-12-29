extends SceneTree

const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const TORCH := preload("res://props/flashlight.tscn")
const PISTOL := preload("res://props/pistol.tscn")
const WAIT := preload("res://tests/support/test_wait.gd")

var failures: Array[String] = []
var stage: Node3D
var bunker: PoiInterior
var player: CharacterBody3D
var buttons := {}
var noises: Array[Dictionary] = []

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	seed(42)
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Encounter behavior")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	var ready := await WAIT.until(self, func() -> bool: return stage.get("player") != null and stage.get("inspection_light") != null, 30000)
	_check(ready, "Build the seed-42 playground")
	if ready:
		bunker = stage.inside
		player = stage.player
		var panel := VBoxContainer.new()
		stage.add_child(panel)
		var controls := stage.get_node("PlaygroundControls") as PlaygroundControls
		controls.build(panel)
		for button: Button in panel.find_children("*", "Button", true, false):
			buttons[button.text] = button
		bunker.noise.heard.connect(func(at: Vector3, loudness: float): noises.append({"at": at, "loudness": loudness}))
		await _check_wakes()
		await _check_patrol()
		await _check_homecoming("Spawn dormant Raker")
		await _check_homecoming("Spawn patrolling Raker")
		await _check_apparition()
		await _check_player_noise()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: bunker dormancy, wake sources, adjacent patrol, the way home, a clear entry on revisits, apparition standby and Playground controls")
	quit(int(not failures.is_empty()))

func _check_wakes() -> void:
	var actor := _spawn("Spawn dormant Raker") as Raker
	if actor == null: return
	var start := actor.global_transform
	var audio := actor.get_node("Audio")
	audio.vocal_in = 0.0
	await _ticks(Engine.physics_ticks_per_second)
	_check(actor.bunker_behavior.dormant and actor.global_transform == start, "A dormant Raker holds its exact spawn pose")
	_check(audio.vocal_in == 0.0, "Dormancy keeps even a due patrol vocal silent")
	var rules := bunker.noise.rules
	var player_start := player.global_transform
	var toward := (player_start.origin - start.origin).slide(Vector3.UP).normalized()
	var source: Vector3 = start.origin + toward * rules.running_loudness * 0.45
	bunker.noise.emit_noise(source, rules.running_loudness * 0.25)
	bunker.noise.emit_noise(actor.global_position + Vector3.UP * (rules.hearing_height + 0.5), rules.gunshot_loudness)
	_check(actor.bunker_behavior.dormant, "Out-of-radius and other-floor noises leave the Raker dormant")
	player.remove_from_group(Groups.PLAYER)
	player.global_position = source
	_press("Emit noise")
	_check(not actor.bunker_behavior.dormant and noises[-1].at.is_equal_approx(source), "The Playground noise wakes a nearby Raker")
	player.global_transform = player_start
	await _ticks(ceili(rules.investigate_seconds * Engine.physics_ticks_per_second * 0.5))
	_check(actor.current_combat_target.is_empty(), "Hearing a noise does not supply a combat target")
	_check(start.origin.distance_to(source) - actor.global_position.distance_to(source) > actor.nav_path_desired_distance,
		"An awakened Raker moves toward the noise source (%s -> %s toward %s)" % [start.origin, actor.global_position, source])
	player.add_to_group(Groups.PLAYER)
	var saved := bunker.snapshot()
	var behavior: Dictionary = saved.actors[0].raker_behavior
	_check(not behavior.dormant and CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "A woken Raker serializes as awake")
	var old := saved.duplicate(true)
	old.content.version -= 1
	_check(not CheckpointSchema.poi_error({"bunker": old}).is_empty(), "Prior bunker content version is rejected")

	actor = _spawn("Spawn dormant Raker") as Raker
	if actor == null: return
	var toward_player := (player.global_position - actor.global_position).slide(Vector3.UP).normalized()
	var near := actor.global_position + toward_player * rules.sight_wake_distance * 0.85
	near.y = player.global_position.y
	player.global_position = near
	await _ticks(3)
	_check(not actor.bunker_behavior.dormant and actor.current_combat_target.get("node") == player,
		"Close unobstructed player sight wakes the Raker into ordinary targeting")

	actor = _spawn("Spawn dormant Raker") as Raker
	if actor == null: return
	player.remove_from_group(Groups.PLAYER)
	var beam_direction := (player.global_position - actor.global_position).slide(Vector3.UP).normalized()
	player.global_transform = bunker.spawn_transform()
	var torch := TORCH.instantiate() as Flashlight
	torch.freeze = true
	torch.collision_layer = 0
	torch.collision_mask = 0
	bunker.entities.add_child(torch)
	torch.switched_on = true
	torch.set_held_active(true)
	var beam := torch.get_node("Beam") as SpotLight3D
	var aim := actor.global_position + Vector3.UP * 1.65
	await physics_frame
	var direct := false
	for direction in 8:
		var candidate := beam_direction.rotated(Vector3.UP, direction * TAU / 8.0)
		beam.global_position = aim + candidate * (rules.flashlight_wake_distance + 0.5)
		beam.look_at(aim)
		if ApparitionLightExposure.is_exposed(actor, PackedVector3Array([aim]), [beam]):
			beam_direction = candidate
			direct = true
			break
	await _ticks(3)
	_check(direct and actor.bunker_behavior.dormant,
		"A directly illuminating flashlight outside the wake distance does not wake the Raker")
	var near_beam := aim + beam_direction * (rules.flashlight_wake_distance * 0.7)
	var wall := _box(near_beam.lerp(aim, 0.5), Vector3(4.0, 4.0, 0.15))
	wall.look_at(aim)
	await _ticks(3)
	beam.global_position = near_beam
	beam.look_at(aim)
	await _ticks(3)
	_check(actor.bunker_behavior.dormant, "A nearby flashlight behind a wall does not wake the Raker")
	wall.queue_free()
	await _ticks(3)
	_check(not actor.bunker_behavior.dormant, "Close direct flashlight exposure wakes the Raker without player sight")
	torch.queue_free()
	player.add_to_group(Groups.PLAYER)

func _check_patrol() -> void:
	var actor := _spawn("Spawn patrolling Raker") as Raker
	if actor == null: return
	var home: int = actor.bunker_behavior.home_room
	var neighbor: int = actor.bunker_behavior.patrol_room
	_check(neighbor in BunkerContent.patrol_neighbors(bunker.layout, home), "Patrol is assigned a connected room on the same floor")
	player.remove_from_group(Groups.PLAYER)
	var entered_neighbor := false
	var returned := false
	var confined := true
	for _tick in Engine.physics_ticks_per_second * 32:
		await physics_frame
		var in_home := bunker.room_contains(home, actor.global_position)
		var in_neighbor := bunker.room_contains(neighbor, actor.global_position)
		confined = confined and (in_home or in_neighbor)
		entered_neighbor = entered_neighbor or in_neighbor
		if entered_neighbor and in_home and not in_neighbor:
			returned = true
			break
	_check(entered_neighbor and returned and confined, "Raker walks into its adjacent room and returns without leaving the pair")
	player.global_position = actor.global_position + actor.global_basis.z * actor.attack_range * 2.0
	player.add_to_group(Groups.PLAYER)
	await _ticks(3)
	_check(actor.current_combat_target.get("node") == player, "Patrolling Raker acquires the player by ordinary indoor sight")

## Drawn to the way in, a Raker leaves it again and is not there on the next visit.
func _check_homecoming(label: String) -> void:
	var actor := _spawn(label) as Raker
	if actor == null: return
	var behavior := actor.bunker_behavior
	var rules := bunker.noise.rules
	var home := behavior.home_room
	var patrols := behavior.patrol_room >= 0
	var entry := bunker.spawn_transform().origin
	var player_start := player.global_transform
	player.remove_from_group(Groups.PLAYER)
	behavior.summon(actor, entry, 60.0)
	var arrived := await WAIT.until(self, func() -> bool: return behavior.heading_home(actor), 30000, true)
	_check(arrived and actor.global_position.distance_to(entry) < rules.entry_clearance, "%s: the call brings it to the way in" % label)
	var saved := bunker.snapshot()
	var distance := actor.global_position.distance_to(bunker.navigation_anchor(home))
	var back := await WAIT.until(self, func() -> bool: return not behavior.heading_home(actor), int(distance / rules.patrol_speed * 3000.0) + 5000, true)
	_check(back and (bunker.room_contains(home, actor.global_position) or patrols and bunker.room_contains(behavior.patrol_room, actor.global_position)),
		"%s: it walks back to its room (at %s)" % [label, actor.global_position])
	if patrols:
		var before := actor.global_position
		await _ticks(Engine.physics_ticks_per_second * 3)
		_check(actor.global_position.distance_to(before) > 0.5, "It takes up its patrol again")
	_check(CheckpointSchema.poi_error({"bunker": saved}).is_empty(), "%s: the displaced Raker can be saved" % label)
	await _check_clear_entry(label, saved)
	player.add_to_group(Groups.PLAYER)
	player.global_transform = player_start

func _check_clear_entry(label: String, saved: Dictionary) -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	var built := await revisit.build(bunker.layout.seed, saved)
	_check(built, "%s: the bunker opens again" % label)
	if built:
		var visitor := CharacterBody3D.new()
		revisit.add_child(visitor)
		visitor.global_transform = revisit.spawn_transform()
		revisit.bind_player(visitor, null, int(revisit.layout.seed), 2)
		# The stand-in is no real player for them to chase.
		viewport.process_mode = Node.PROCESS_MODE_DISABLED
		var actor: CharacterBody3D = null
		for candidate in revisit.entities.get_children():
			if candidate is Raker or candidate is BlackApparition: actor = candidate
		_check(actor != null, "%s: it is still in the bunker" % label)
		if actor is Raker:
			var room: int = actor.bunker_behavior.home_room
			_check(actor.global_position.distance_to(visitor.global_position) >= revisit.noise.rules.entry_clearance,
				"%s: the way in is clear (%.1f m)" % [label, actor.global_position.distance_to(visitor.global_position)])
			_check(not actor.bunker_behavior.dormant and revisit.room_contains(room, actor.global_position), "%s: it is awake in a room of its own" % label)
			_check(CheckpointSchema.poi_error({"bunker": revisit.snapshot()}).is_empty(), "%s: its new place can be saved" % label)
		elif actor is BlackApparition:
			var dark := revisit.dark_room_indices(revisit.floor_at(actor.global_position))
			_check(actor.phase == BlackApparition.Phase.OBSERVING and dark.any(func(index: int) -> bool: return revisit.room_contains(index, actor.global_position)),
				"%s: it stands by in a dark room again" % label)
	viewport.queue_free()
	await process_frame

func _check_apparition() -> void:
	var actor := _spawn("Spawn standby Black Apparition") as BlackApparition
	if actor == null: return
	var start := actor.global_position
	var floor_index := bunker.floor_at(start)
	await _ticks(5)
	_check(actor.phase == BlackApparition.Phase.OBSERVING and actor.global_position == start, "The Black Apparition stands by in its spawn room")
	actor._frenzy()
	actor.global_position = NavigationServer3D.map_get_closest_point(bunker.navigation.get_navigation_map(), bunker.spawn_transform().origin)
	var chasing := bunker.snapshot()
	actor.global_position = start
	actor.process_mode = Node.PROCESS_MODE_DISABLED
	await _check_clear_entry("Black Apparition in mid-chase", chasing)
	actor.process_mode = Node.PROCESS_MODE_INHERIT
	player.complete_world_transition(bunker.spawn_transform())
	# Use a wall to force sight loss while leaving a same-floor refuge.
	var player_offset := (player.global_position - actor.global_position).slide(Vector3.UP).normalized()
	var wall := _box(actor.global_position + player_offset + Vector3.UP * 1.5, Vector3(6.0, 5.0, 0.15))
	wall.look_at(wall.global_position + player_offset)
	actor._last_seen = actor.global_position
	await _ticks(ceili(BlackApparition.LOST_SECONDS * Engine.physics_ticks_per_second) + 5)
	var dark := bunker.dark_room_indices(floor_index)
	_check(is_instance_valid(actor) and actor.phase == BlackApparition.Phase.OBSERVING and bunker.floor_at(actor.global_position) == floor_index
		and dark.any(func(index: int) -> bool: return bunker.room_contains(index, actor.global_position)),
		"After losing the player, the same apparition returns to standby in a same-floor dark room")
	wall.queue_free()
	if not is_instance_valid(actor): return
	var saved := bunker.snapshot()
	_check(saved.actors.size() == 1 and saved.actors[0].apparition.phase == BlackApparition.Phase.OBSERVING,
		"The returned Black Apparition remains in the visit snapshot")
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var revisit := PoiInterior.new()
	viewport.add_child(revisit)
	var restored := await revisit.build(bunker.layout.seed, saved)
	_check(restored and revisit.snapshot() == saved, "A revisit preserves the same apparition in standby at the refuge")
	viewport.queue_free()
	for index in dark:
		bunker.rooms[index].set_meta(&"bunker_dark", false)
	bunker.refresh_bunker_darkness(floor_index)
	_check(actor.phase == BlackApparition.Phase.HIDDEN and actor.is_queued_for_deletion(), "The floor lighting hook retires the apparition when no dark room remains")

func _check_player_noise() -> void:
	# Steam and falling debris publish on the same bus as the player's footsteps.
	for hazard in bunker.hazards:
		hazard.set_physics_process(false)
	player.complete_world_transition(bunker.spawn_transform())
	await _ticks(2)
	var grounded := await WAIT.until(self, player.is_on_floor, 2000, true)
	_check(grounded, "Player settles before the footstep check (position=%s, velocity=%s)" % [player.global_position, player.velocity])
	if not grounded: return
	var footsteps := player.get_node("Footsteps")
	var steps_before: int = footsteps.steps_taken
	noises.clear()
	var before := player.global_position
	Input.action_press("crouch")
	Input.action_press("move_forward")
	var stayed_crouched := true
	for _tick in Engine.physics_ticks_per_second / 2:
		await physics_frame
		stayed_crouched = stayed_crouched and player.is_crouching()
	var displacement := (player.global_position - before).slide(Vector3.UP).length()
	var steps: int = footsteps.steps_taken - steps_before
	_check(stayed_crouched, "Player stays crouched while moving (stayed=%s, final=%s)" % [stayed_crouched, player.is_crouching()])
	_check(displacement > 0.2, "Crouch-walk displacement exceeds 0.2 m (actual=%.3f m)" % displacement)
	_check(steps > 0, "Crouch walking produces a footfall (steps=%d)" % steps)
	_check(noises.is_empty(), "Crouch walking emits no indoor wake event (events with position and loudness=%s)" % [noises])
	Input.action_release("crouch")
	noises.clear()
	Input.action_press("sprint")
	await _ticks(Engine.physics_ticks_per_second / 2)
	Input.action_release("sprint")
	Input.action_release("move_forward")
	_check(noises.any(func(event: Dictionary) -> bool: return event.loudness == bunker.noise.rules.running_loudness),
		"Real running footfalls publish indoor noise (events with position and loudness=%s)" % [noises])
	_press("Toggle flashlight")
	_check(player._active_flashlight_state().get("on", false), "Playground toggles the actual held flashlight")
	noises.clear()
	player.drop_item()
	_check(noises.size() == 1 and noises[0].loudness == bunker.noise.rules.dropped_item_loudness, "Dropping the held item publishes one event")
	var pistol := PISTOL.instantiate() as Pistol
	bunker.entities.add_child(pistol)
	pistol.interact(player)
	noises.clear()
	_check(player.weapon.try_fire() and noises.size() == 1 and noises[0].loudness == bunker.noise.rules.gunshot_loudness,
		"A real shot publishes one muzzle event")

func _spawn(label: String) -> CharacterBody3D:
	_press(label)
	var actor: CharacterBody3D = stage.behavior_actor
	_check(is_instance_valid(actor), "%s creates a fixture at seed 42" % label)
	return actor

func _press(label: String) -> void:
	if not buttons.has(label):
		_check(false, "Playground offers " + label)
		return
	buttons[label].pressed.emit()

func _box(at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	collision.shape = shape
	body.add_child(collision)
	bunker.add_child(body)
	body.global_position = at
	return body

func _ticks(count: int) -> void:
	for _tick in count:
		await physics_frame

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)
