extends SceneTree
## When a death ends the run: nothing can print, and what still counts as able to print.

class Training extends StartRun:
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func _physics_process(_delta: float) -> void: pass
	func tutorial_active() -> bool: return true

const FILLER := "battery"
var failures: Array[String] = []
var world: Node3D
var player: CharacterBody3D
var rv: Chassis
var station: CraftingStation
var network: DispatchNetwork
var recipe := RecipeCatalog.find(CraftingStation.BODY)


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok: failures.append(message)


func frames(count: int) -> void:
	for i in count: await physics_frame


func until(condition: Callable, seconds: float) -> bool:
	for i in ceili(seconds * Engine.physics_ticks_per_second):
		if condition.call(): return true
		await physics_frame
	return condition.call()


func ending() -> RunEnding:
	return root.get_node_or_null("RunEnding") as RunEnding


func _run() -> void:
	for scenario: Callable in [_unaffordable, _training, _power_and_destruction, _full_queue, _hand_over]:
		await _build()
		await scenario.call()
		paused = false
		if ending() != null: ending().free()
		RunEnding.fresh = false
		if current_scene != null and current_scene != world: current_scene.free()
		if is_instance_valid(world):
			current_scene = null
			world.free()
		await process_frame
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: what loses a run and what does not")
	quit(0 if failures.is_empty() else 1)


func _build() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	world.set_meta("entity_domain", true)
	var floor_body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(shape)
	world.add_child(floor_body)
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	world.add_child(clock)
	var shell := preload("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	rv = shell.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	station = rv.get_node("CraftingStation")
	player = preload("res://player/player.tscn").instantiate()
	player.position = Vector3(12, 1, 0)
	world.add_child(player)
	network = DispatchNetwork.new()
	network.name = "DispatchNetwork"
	world.add_child(network)
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, DispatchNetwork.rules(), RelayDirectory.known_recipes(), "")
	await frames(5)
	rv.inventory.clear()
	rv.current_power = rv.max_power


## Seconds from an ordinary death to the order.
func _order_time() -> float:
	return player.recovery.FALL_SECONDS + player.recovery.DEATH_FADE_SECONDS + player.recovery.RECORD_SECONDS + 1.0


func _unaffordable() -> void:
	var unit := DispatchNetwork.unit
	player.current_player_health = 1.0
	player.damage_cooldown = 0.0
	var raker := preload("res://enemies/raker.tscn").instantiate() as Raker
	player.position.y = 0.02
	raker.position = player.position + Vector3(0, -0.25, 0.8) # Within its reach, as in test_raker_grab.
	world.add_child(raker)
	raker.set_physics_process(false)
	await frames(3)
	raker.strike_target = raker._build_combat_target(player, "player")
	raker.strike_direction = -raker.global_basis.z
	raker.strike_elapsed = 0.0
	raker.strike_resolved = false
	raker._tick_strike(raker.strike_contact)
	check(player.is_player_dead and player.death_cause == raker.monster_name.to_lower(), "The killer is the cause: %s" % player.death_cause)
	check(ending() == null, "The death itself is still shown")
	check(await until(func() -> bool: return ending() != null, _order_time()), "Dead with nothing to print from: the run is lost")
	if ending() == null: return
	check(player.is_player_dead and paused and player.recovery.lost, "Nobody wakes again")
	var filed := UnitHistory.ending(unit)
	check(filed.cause == player.death_cause and filed.day == network.day() and DispatchNetwork.unit == unit + 1, "The unit is filed with its real cause: %s" % filed)
	check(RunEnding.begin(player, "again") == ending() and DispatchNetwork.unit == unit + 1, "One run is lost once")


func _training() -> void:
	var training := Training.new()
	training.name = "StartRun"
	world.add_child(training)
	station.is_fixed = false
	player.take_damage(player.current_player_health)
	check(await until(func() -> bool: return not player.is_player_dead, _order_time()), "Before the first fabricator is installed the trainee gets up again")
	check(ending() == null and not player.recovery.lost, "and nothing is lost")
	station.is_fixed = true
	await frames(120)
	player.damage_cooldown = 0.0
	player.take_damage(player.current_player_health, player.InjuryEffects.Cause.STARVATION)
	check(await until(func() -> bool: return ending() != null, _order_time()), "With it installed the training counts as well")
	check(player.death_cause == "hunger", "Hunger is named: %s" % player.death_cause)


func _power_and_destruction() -> void:
	rv.deposit_materials(recipe.costs)
	player.take_damage(player.current_player_health)
	check(await until(player.recovery.awaiting_print, _order_time()), "A body is ordered")
	rv.current_power = 0.0
	station.step_work(0.5)
	await frames(180)
	check(player.recovery.stalled and ending() == null and station.jobs.size() == 1, "Losing power during a print only waits")
	check(player.recovery.reprint_blocker() == &"power", "What it waits for is known: %s" % player.recovery.reprint_blocker())
	check(player.recovery.status.text.ends_with("Give up this unit"), "Waiting is not forced on the player: %s" % player.recovery.status.text)
	rv.current_power = rv.max_power
	station.take_damage(station.current_health)
	check(await until(func() -> bool: return ending() != null, 5.0), "A destroyed fabricator loses the run")
	check(RunEnding.record.get("blocked") == &"fabricator", "and is the reason: %s" % RunEnding.record)


func _full_queue() -> void:
	var filler := RecipeCatalog.find(FILLER)
	for i in station.queue_capacity:
		rv.deposit_materials(filler.costs)
		check(not station.queue_recipe(FILLER).is_empty(), "The queue takes %s: %s" % [FILLER, station.last_error])
	rv.deposit_materials(filler.costs)
	check(station.queue_recipe(FILLER).is_empty(), "Then it is full")
	rv.deposit_materials(recipe.costs)
	player.take_damage(player.current_player_health)
	check(await until(player.recovery.awaiting_print, _order_time()), "A full queue still takes a body")
	check(station.jobs.size() == station.queue_capacity + 1 and station.jobs[1].recipe == CraftingStation.BODY, "It waits only for the job being printed")
	check(ending() == null, "The run goes on")


## Picture and sound are cut first. Then the failure screen names the cause, with the lost world gone.
func _hand_over() -> void:
	# A long one-shot that starts right before the cut, as the final strike's blast does.
	var sfx := root.get_node("Sfx")
	var heard := [false]
	root.child_entered_tree.connect(func(node: Node) -> void:
		if node is RunEnding: heard[0] = sfx.play(preload("res://assets/audio/events/strike/blast.tres"), player), CONNECT_ONE_SHOT)
	player.blame("fall")
	player.take_damage(player.current_player_health)
	check(await until(func() -> bool: return ending() != null, _order_time()), "The run is lost")
	check(await until(func() -> bool: return current_scene is TitleScreen, RunEnding.SILENCE + 5.0), "The failure screen follows")
	var title := current_scene as TitleScreen
	if title == null: return
	await frames(3)
	check(heard[0] and not sfx._voices.any(func(voice: AudioStreamPlayer3D) -> bool: return voice.playing), "Nothing from the lost world sounds over the failure screen")
	check(not is_instance_valid(world) and not paused and ending() == null, "The lost world is gone")
	check(title.mode == TitleScreen.Mode.LOST and title.items().has("main menu"), "It offers the next unit and the main menu")
	title.hurry()
	check(await until(func() -> bool: return title.shell, 10.0), "It reaches its prompt")
	var said: PackedStringArray = title.feed.map(func(line: Array) -> String: return "".join(line.map(func(segment: Array) -> String: return segment[0])))
	check(said.has("approval: granted"), "Without a strike the reprint is approved: %s" % said)
	var record := title.record_rows()
	check(record.has("cause               fall") and record.has("bodies                 1"), "It names the real cause: %s" % [record])
	check(record[-1].ends_with(TitleLog.BLOCKED[&"material"][0]), "and what was missing for the next body: %s" % [record])
	check(UnitHistory.path.is_empty(), "A scene that never opened the history leaves the file alone")
