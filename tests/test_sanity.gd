extends SceneTree
## SAN rules by situation, the strain of a whole night or bunker, driving at zero, and the rest chair.
const RATES := PlayerSanity.RATES
const WAIT := preload("res://tests/support/test_wait.gd")
const BUNKER := preload("res://tests/playgrounds/bunker_playground.tscn")
const NOON := 12.0
const MIDNIGHT := 0.0
var failures: Array[String] = []
var world: Node3D
var player: CharacterBody3D
var rv: Chassis
var clock: WorldClock

class Hunter extends Node3D:
	var hunting := true
	func _ready() -> void: add_to_group(Groups.PURSUERS)
	func is_pursuing(_player: Node3D) -> bool: return hunting

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func steps(count: int) -> void:
	for i in count: await physics_frame

func _run() -> void:
	Input.use_accumulated_input = false
	await _outdoors()
	await _bunker()
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: SAN by situation, strain over time, driving at zero, rest chair")
	quit(int(not failures.is_empty()))

func _outdoors() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	PlaygroundStage.flat_lot(world)
	clock = WorldClock.new()
	clock.name = "WorldClock"
	world.add_child(clock)
	clock.running = false
	rv = PlaygroundStage.parked_rv(world, Vector3(0, 1.6, 0))
	rv.unlimited_power = true
	player = PlaygroundStage.player(world, Vector3(20, 0.1, 20))
	await steps(90)
	_on_foot()
	_driving()
	_in_vehicle()
	_chased()
	await _corpses()
	_strange_events()
	_faults()
	await _fault_priority()
	await _chair_on_ground()
	await _chair_in_vehicle()
	world.free()
	await process_frame

## Points per minute here, at a SAN value.
func rate(san := PlayerSurvival.MAX_SAN) -> float:
	player.survival.san = san
	player.sanity.assess(player)
	return player.sanity.rate(san)

func hold_flashlight(on: bool) -> void:
	player.inventory.items.clear()
	player.inventory.active_slot = 0
	if on: player.inventory.add_item("Flashlight", false, "res://props/flashlight.tscn")
	player.refresh_inventory()
	if on: player.held_item_node.switched_on = true

func _on_foot() -> void:
	clock.set_time(1, NOON)
	var day := rate()
	clock.set_time(1, MIDNIGHT)
	var dark := rate()
	hold_flashlight(true)
	var lit := rate()
	hold_flashlight(false)
	check(day < 0.0 and dark < lit and lit < day, "Night wears SAN down faster than day, and faster still without a light")

func _driving() -> void:
	rv.get_node("DriverSeat").interact_hold(player)
	check(is_instance_valid(player.seated_in), "The player takes the driver seat")
	rv.headlights_requested = true
	rv.lamps_powered = true
	rv._road_speed = 12.0
	clock.set_time(1, NOON)
	var day := rate()
	clock.set_time(1, MIDNIGHT)
	var night := rate()
	rv.headlights_requested = false
	var dark := rate()
	check(day < 0.0 and day > -RATES.day, "Driving by day costs less than walking")
	check(night < day and dark < night, "Night driving wears SAN down, faster with the headlights off")
	rv.headlights_requested = true
	var spent := 0.0
	var seconds := 5.0
	for i in int(clock.day_length_minutes * 60.0 / seconds):
		clock.set_time(1, i * seconds / (clock.day_length_minutes * 60.0) * 24.0)
		if clock.daylight() < 1.0: spent -= rate() * seconds / 60.0
	check(spent > 32.0 and spent < 48.0, "A night of driving costs about 40 SAN, not %.1f" % spent)
	print("Night of driving: %.1f SAN" % spent)

func _in_vehicle() -> void:
	rv._road_speed = 0.0
	clock.set_time(1, MIDNIGHT)
	rv.interior_powered.cabin = true
	var half := PlayerSanity.ceiling()
	check(half == PlayerSurvival.MAX_SAN * 0.5, "Safe places stop at half")
	check(rate(half - 10.0) > 0.0, "A lit, whole RV restores SAN at night")
	check(rate(half) <= 0.0 and rate() > -RATES.day, "It restores nothing above half and hardly falls there")
	rv.interior_powered.cabin = false
	check(rate(half - 10.0) < 0.0, "A dark cabin does not restore SAN")
	rv.interior_powered.cabin = true
	var slots: RVStructureSlots = rv.get_node("StructureSlots")
	var panel := slots.occupant(RVStructureSlots.layout()[0].id)
	var health: float = panel.current_health
	panel.is_destroyed = true
	check(rate(half - 10.0) <= 0.0, "A hole in the shell stops the recovery")
	panel.is_destroyed = false
	panel.current_health = health
	check(rate(half - 10.0) > 0.0, "The mended shell brings it back")
	player.survival.san = half - 1.0
	for i in 2400: player.sanity.advance(player, 0.25)
	check(is_equal_approx(player.survival.san, half) or player.survival.san < half and player.survival.san > half - 0.1, "Ten minutes in the RV end at half")

func _chased() -> void:
	var half := PlayerSanity.ceiling()
	var hunter := Hunter.new()
	hunter.hunting = false
	world.add_child(hunter)
	var calm := rate(half - 10.0)
	hunter.hunting = true
	var hunted := rate(half - 10.0)
	check(calm > 0.0 and hunted < 0.0, "A chase stops the recovery and wears SAN down")
	check(-hunted > RATES.bunker_blind, "A chase is worse than the dark")
	hunter.free()
	var giant: LighthouseGiant = load("res://enemies/lighthouse_giant/lighthouse_giant.tscn").instantiate()
	giant.position = Vector3(60, 0.1, 60)
	world.add_child(giant)
	giant.set_physics_process(false)
	check(not giant.is_pursuing(player), "A patrolling Lighthouse giant does not count as a chase")
	giant.lock_on(rv)
	check(giant.is_pursuing(player), "A Lighthouse giant after the RV chases the driver")
	check(rate(half - 10.0) < 0.0, "A Lighthouse giant's chase wears SAN down")
	player.survival.san = 0.0
	player.seated_in.exit_seat(true)
	giant.lock_on(player)
	check(giant.is_pursuing(player), "A Lighthouse giant after the player on foot counts as a chase")
	giant.phase = LighthouseGiant.Phase.SEARCH
	check(not giant.is_pursuing(player), "A Lighthouse giant that lost the player does not count as a chase")
	giant.free()
	var raker: Raker = load("res://enemies/raker.tscn").instantiate()
	raker.position = Vector3(60, 0.1, 60)
	world.add_child(raker)
	raker.set_physics_process(false)
	check(not raker.is_pursuing(player), "A wandering Raker does not count as a chase")
	raker.ai_state = Monster.State.CHASE
	raker.current_combat_target = {"node": player}
	check(raker.is_pursuing(player), "A Raker after the player counts as a chase")
	player.sanity.refresh()
	player.sanity.advance(player, 1.0)
	check(player.survival.san < 0.0, "A chase drives SAN below zero")
	raker.free()
	player.global_position = Vector3(20, 0.1, 20)
	player.survival.san = 0.0
	player.sanity.refresh()
	player.sanity.advance(player, 60.0)
	check(player.survival.san == 0.0, "A place alone stops at zero")

func _corpses() -> void:
	clock.set_time(1, NOON)
	player.global_position = Vector3(30, 0.1, 30)
	player.rotation = Vector3.ZERO
	player.camera.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	var body: CorpseProp = load("res://props/corpse.tscn").instantiate()
	body.position = Vector3(30, 0.4, 36)
	body.freeze = true
	world.add_child(body)
	player.set_physics_process(false)
	await steps(20)
	check(_shock() < 1.0, "A corpse behind the player costs nothing")
	player.rotation.y = PI
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(6, 4, 0.2)
	wall.add_child(shape)
	wall.position = Vector3(30, 2, 33)
	world.add_child(wall)
	await steps(3)
	check(_shock() < 1.0, "A corpse behind a wall costs nothing")
	wall.free()
	await steps(3)
	clock.set_time(1, MIDNIGHT)
	check(_shock() < 1.0, "A corpse in the dark goes unseen")
	clock.set_time(1, NOON)
	var first := _shock()
	check(first >= RATES.corpse and first < RATES.corpse + 1.0, "Seeing a corpse costs SAN at once")
	check(_shock() < 1.0, "The same corpse costs nothing again")
	body.free()
	player.set_physics_process(true)

func _shock() -> float:
	player.survival.san = 60.0
	player.sanity.refresh()
	player.sanity.advance(player, 0.1)
	return 60.0 - player.survival.san

func _strange_events() -> void:
	player.survival.san = 1.0
	check(PlayerSanity.strange_event_rate(player) == 1.0, "Strange events keep their pace above zero")
	var calm_nights := WindowScareEncounter.nightly_chance(player)
	player.survival.san = 0.0
	var at_zero := PlayerSanity.strange_event_rate(player)
	player.survival.san = -RATES.debt_depth
	check(at_zero > 1.0 and PlayerSanity.strange_event_rate(player) > at_zero, "They come faster at zero and faster yet in debt")
	check(WindowScareEncounter.nightly_chance(player) > calm_nights and WindowScareEncounter.nightly_chance(player) <= 1.0, "Someone at the window comes on more nights too")

func _fault_seconds(effects: PlayerSanEffects, san: float) -> float:
	effects.reset()
	effects._rng.seed = 11
	var faulty := 0
	for i in 36000:
		effects.advance(0.05, san, PlayerSanEffects.InputMode.DRIVE)
		effects.driving_input(0.0, 1.0 if i % 40 < 20 else 0.0)
		if effects._fault == PlayerSanEffects.Fault.WHEEL or effects._stuck_throttle > 0.0: faulty += 1
	return faulty * 0.05

func _faults() -> void:
	var effects: PlayerSanEffects = player.san_effects
	player.set_physics_process(false)
	check(_fault_seconds(effects, 1.0) == 0.0, "Controls keep working above zero SAN")
	var at_zero := _fault_seconds(effects, 0.0)
	var deep := _fault_seconds(effects, -RATES.debt_depth)
	check(at_zero > 0.0 and deep > at_zero, "Control faults start at zero and take up more time in debt")
	effects.advance(0.01, 1.0, PlayerSanEffects.InputMode.DRIVE)
	check(not range(200).any(func(_i: int) -> bool: return effects.gear_misses(1.0)), "Every gear change takes above zero")
	effects.advance(0.01, 0.0, PlayerSanEffects.InputMode.DRIVE)
	var missed := range(400).filter(func(_i: int) -> bool: return effects.gear_misses(0.0)).size()
	check(missed > 0 and missed < 400, "Some gear changes fail at zero")
	effects.reset()
	player.set_physics_process(true)

func _fault_priority() -> void:
	rv.set_handbrake(false)
	rv.get_node("DriverSeat").interact_hold(player)
	player.set_physics_process(false)
	player.survival.san = -RATES.debt_depth
	var effects: PlayerSanEffects = player.san_effects
	player._advance_san_effects(0.0)
	effects._delay_wait = 1000.0
	effects._misdirection_wait = 1000.0
	rv.set_engine_running(true)
	rv.set_gear(1)
	effects._start_fault(PlayerSanEffects.Fault.THROTTLE, player.survival.san)
	Input.action_press("move_forward")
	rv._physics_process(1.0 / 60.0)
	Input.action_release("move_forward")
	rv._physics_process(1.0 / 60.0)
	check(rv.throttle_input > 0.0, "A stuck throttle stays down after the foot lifts")
	rv.set_handbrake(true)
	rv._physics_process(1.0 / 60.0)
	check(rv.handbrake, "The handbrake goes on during a fault")
	Input.action_press("move_back")
	rv._physics_process(0.2)
	check(rv.throttle_input == 0.0 and rv.brake_input > 0.0, "The brake ends a stuck throttle at once")
	Input.action_release("move_back")
	rv._physics_process(1.0 / 60.0)
	check(rv.throttle_input == 0.0, "The throttle stays up after the brake")
	effects._start_fault(PlayerSanEffects.Fault.WHEEL, player.survival.san)
	effects._fault_remaining = effects._fault_duration * 0.5
	rv.steering = 0.0
	Input.action_press("move_back")
	rv._physics_process(1.0 / 60.0)
	check(rv.steering != 0.0 and rv.brake_input > 0.0, "The wheel pulls to a side and the brake still works")
	Input.action_release("move_back")
	rv.linear_velocity = Vector3.ZERO
	rv.set_gear(-1)
	rv.set_handbrake(false)
	effects._start_fault(PlayerSanEffects.Fault.THROTTLE, player.survival.san)
	pedal_key(KEY_S, true)
	rv._physics_process(1.0 / Engine.physics_ticks_per_second)
	pedal_key(KEY_S, false)
	rv._physics_process(1.0 / Engine.physics_ticks_per_second)
	check(effects._stuck_throttle > 0.0, "Lifting S can leave the throttle stuck in reverse")
	rv.linear_velocity = rv.global_basis.z * (2.0 * Chassis.DIRECTION_SHIFT_MAX_SPEED)
	pedal_key(KEY_W, true)
	rv._physics_process(rv.throttle_release_seconds)
	check(rv.gear == -1 and rv.throttle_input == 0.0 and rv.brake_input > 0.0 and effects._stuck_throttle == 0.0,
		"W brakes in reverse and ends a stuck throttle")
	pedal_key(KEY_W, false)
	_direction_shift_faults(effects)
	effects.reset()
	player.set_physics_process(true)
	player.survival.reset()
	player.seated_in.exit_seat(true)
	rv.set_engine_running(false)
	rv.set_gear(0)
	await steps(20)

func pedal_key(key: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func _direction_shift_faults(effects: PlayerSanEffects) -> void:
	var delta := 1.0 / Engine.physics_ticks_per_second
	rv.linear_velocity = Vector3.ZERO
	rv.set_gear(1)
	# Pick a reproducible RNG state just before a miss.
	var probe := RandomNumberGenerator.new()
	probe.seed = 42
	var before := probe.state
	while probe.randf() >= RATES.at_debt(RATES.gear_miss, player.survival.san):
		before = probe.state
	effects._rng.state = before
	pedal_key(KEY_S, true)
	for i in range(Engine.physics_ticks_per_second): rv._physics_process(delta)
	var grinding := false
	for cue in root.get_node("Sfx/SpatialOneShots").get_children():
		if cue.playing and cue.stream in Chassis.GEAR_GRIND_SOUND.samples: grinding = true
	check(rv.gear == 1 and grinding and rv.brake_input > 0.0 and effects._rng.state == probe.state,
		"A direction miss grinds once and leaves S on the brake until a new press")
	pedal_key(KEY_S, false)

	player.survival.san = 10.0
	effects._delay_seconds = 0.6
	effects._delay_remaining = 3.0
	pedal_key(KEY_W, true)
	rv._physics_process(delta)
	check(rv.throttle_input == 0.0, "Forward throttle is still buffered before the shift")
	player._advance_san_effects(0.3)
	pedal_key(KEY_W, false)
	pedal_key(KEY_S, true)
	rv._physics_process(delta)
	check(rv.gear == -1, "The next press can select reverse after a miss")
	player._advance_san_effects(0.32)
	rv._physics_process(delta)
	check(rv.throttle_input == 0.0, "A delayed forward throttle sample cannot accelerate in reverse")
	player._advance_san_effects(0.3)
	rv._physics_process(delta)
	check(rv.throttle_input > 0.0, "The new reverse throttle is delivered after its own delay")
	pedal_key(KEY_S, false)
	rv.linear_velocity = Vector3.ZERO
	rv.set_handbrake(true)

func _chair(at: Transform3D, parent: Node3D, support: Node3D) -> RestChair:
	var chair: RestChair = load("res://equipment/rest_chair.tscn").instantiate()
	world.add_child(chair)
	var reason := PlacementRules.rejection_reason(chair, support, at)
	check(reason.is_empty(), "The chair fits its place: " + reason)
	chair.confirm_placement(at, parent, support)
	return chair

func _floor_under(point: Vector3) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(point, point + Vector3.DOWN * 3.0, 1))

func _stand_clear(where: String) -> void:
	check(player.get_player_mode() == player.PlayerMode.NORMAL, "The player gets up " + where)
	var pose: Transform3D = player.global_transform * player.standing_collision_transform
	check(PlayerSleep.volume_clear(player, player.standing_collision_shape, pose), "Nothing overlaps the player who got up " + where)

func _chair_on_ground() -> void:
	clock.set_time(1, MIDNIGHT)
	var ground := _floor_under(Vector3(40, 1, -40))
	var chair := _chair(Transform3D(Basis.IDENTITY, ground.position + Vector3.UP * 0.01), world, ground.collider)
	player.global_position = Vector3(40, 0.05, -41.2)
	player.rotation = Vector3(0, PI, 0)
	player.velocity = Vector3.ZERO
	await steps(20)
	check(chair.is_fixed and chair.get_connected_rv() == null, "The chair stands on the ground without an RV")
	var stamina := _stamina_gain()
	check(chair.interact(player).is_empty() and player.get_player_mode() == player.PlayerMode.RESTING, "The player sits down")
	check(not chair.can_pickup(player) and chair.interact(player) != "", "A taken chair stays put")
	await steps(10)
	check(player.global_position.distance_to(chair.global_position) < 0.05, "The player stays in the chair")
	var half := PlayerSanity.ceiling()
	check(rate(half - 10.0) > RATES.safe_place * 2.0, "The chair restores SAN clearly faster than the lit RV")
	check(_stamina_gain() > stamina * 1.5, "Sitting restores stamina clearly faster")
	player.survival.san = half - 5.0
	for i in 1200: player.sanity.advance(player, 0.25)
	check(is_equal_approx(player.survival.san, half), "The chair stops at half")
	player.survival.san = half + 20.0
	for i in 1200: player.sanity.advance(player, 0.25)
	check(player.survival.san == half + 20.0, "Above half the chair changes nothing")
	player.sitting.request_stand()
	await steps(3)
	_stand_clear("on the ground")
	await steps(20)
	# Closed in on every side: no way out, then the only free side is used.
	chair.interact(player)
	var walls: Array[StaticBody3D] = []
	for pose: Vector3 in [Vector3(0, 1, -0.55), Vector3(0, 1, 0.55), Vector3(0.5, 1, 0), Vector3(-0.5, 1, 0)]:
		var wall := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = BoxShape3D.new()
		shape.shape.size = Vector3(0.06 if pose.x != 0.0 else 1.2, 2, 0.06 if pose.z != 0.0 else 1.2)
		wall.add_child(shape)
		wall.position = chair.global_position + pose
		world.add_child(wall)
		walls.append(wall)
	await steps(3)
	player.sitting.request_stand()
	await steps(3)
	check(player.sitting.active(), "Without room to stand the player stays seated")
	walls.pop_back().free()
	await steps(3)
	player.sitting.request_stand()
	await steps(3)
	_stand_clear("through the one free side")
	check(player.global_position.x < chair.global_position.x - 0.5, "The free side is the one used")
	for wall in walls: wall.free()
	await steps(3)
	chair.interact(player)
	player.damage_cooldown = 0.0
	player.take_damage(1.0)
	await steps(4)
	_stand_clear("after a hit")
	player.global_position = Vector3(40, 0.05, -41.2)
	await steps(10)
	chair.interact(player)
	chair.free()
	await steps(3)
	_stand_clear("when the chair is gone")

func _stamina_gain() -> float:
	player.survival.san = PlayerSurvival.MAX_SAN
	player.current_stamina = 0.0
	player._update_stamina(1.0, false)
	return player.current_stamina

func _chair_in_vehicle() -> void:
	var floor_hit := _floor_under(rv.to_global(Vector3(0.0, 1.6, 1.0)))
	check(ClimbMath.find_rv_ancestor(floor_hit.collider) == rv, "The RV has a floor for the chair")
	var chair := _chair(Transform3D(rv.global_basis.orthonormalized(), floor_hit.position + Vector3.UP * 0.01), rv, floor_hit.collider)
	check(chair.get_connected_rv() == rv, "The chair mounts in the RV")
	player.global_position = floor_hit.position + rv.global_basis * Vector3(0, 0.05, -1.1)
	player.velocity = Vector3.ZERO
	await steps(20)
	var said := chair.interact(player)
	check(said.is_empty(), "The player sits down in the RV: " + said)
	await steps(5)
	rv.interior_powered.cabin = true
	check(rate(10.0) == RATES.chair, "The chair and the lit cabin do not add up")
	player.sitting.request_stand()
	await steps(3)
	_stand_clear("in the RV")
	check(PlayerSanity.vehicle_around(player) == rv, "Getting up keeps the player inside the RV")
	chair.free()

func _bunker() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Encounter behavior")
	var stage := BUNKER.instantiate()
	root.add_child(stage)
	current_scene = stage
	if not await WAIT.until(self, func(): return stage.inspection_light != null, 30000):
		check(false, "The seed 42 bunker is built")
		return
	var inside: PoiInterior = stage.inside
	player = stage.player
	player.set_physics_process(false)
	var dark := inside.navigation_anchor(inside.dark_room_indices(0)[0])
	player.global_position = dark
	hold_flashlight(true)
	var lit := rate()
	player.survival.san = PlayerSurvival.MAX_SAN
	player.sanity.refresh()
	var seconds := 0.0
	while player.survival.san > 20.0 and seconds < 3600.0:
		player.sanity.advance(player, 0.25)
		seconds += 0.25
	check(seconds > 8.0 * 60.0 and seconds < 12.0 * 60.0, "An unlit bunker with a flashlight takes SAN from 100 to 20 in about 10 minutes, not %.1f" % (seconds / 60.0))
	print("Unlit bunker, flashlight on: 100 to 20 in %.1f minutes" % (seconds / 60.0))
	hold_flashlight(false)
	var blind := rate()
	check(blind < lit, "Without a light the dark is worse")
	player.global_position = inside.navigation_anchor(inside.dark_room_indices(1)[0])
	hold_flashlight(true)
	check(rate() < lit, "The second floor is worse than the first")
	inside.content.powered_floors.append(0)
	player.global_position = dark
	var powered := rate()
	check(powered < 0.0 and powered > lit * 0.1, "A floor with power hardly wears SAN down")
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.free()
	await process_frame
