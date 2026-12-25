extends SceneTree
## SAN rules by situation, the strain of a whole night or bunker, and driving at zero.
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
	if failures.is_empty(): print("PASS: SAN by situation, strain over time, driving at zero")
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
	player.survival.san = 0.0
	player.seated_in.exit_seat(true)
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
	player.survival.san = 0.0
	var at_zero := PlayerSanity.strange_event_rate(player)
	player.survival.san = -RATES.debt_depth
	check(at_zero > 1.0 and PlayerSanity.strange_event_rate(player) > at_zero, "They come faster at zero and faster yet in debt")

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
	effects.reset()
	player.set_physics_process(true)
	player.survival.reset()
	player.seated_in.exit_seat(true)
	rv.set_engine_running(false)
	rv.set_gear(0)
	await steps(20)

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
