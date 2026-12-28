extends SceneTree
## The overdue strike around a real player and RV on flat ground: siren, rounds, protections, sleep and both endings.

var failures: Array[String] = []
var world: Node3D
var player: CharacterBody3D
var rv: Chassis
var clock: WorldClock
var network: DispatchNetwork
var strikes: StrikeControl
var quota: DispatchQuota
var rules: DispatchProfile
var recipe := RecipeCatalog.find("printed_player")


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


func _run() -> void:
	rules = DispatchNetwork.rules()
	await _build()
	_aiming()
	await _rounds()
	await _called_off()
	await _shelter()
	await _indoors()
	await _reprint_guard()
	await _direct_hits()
	await _sleep()
	await _final_denied()
	await _tear_down()
	await _build()
	await _driving()
	await _tear_down()
	await _build()
	await _final_complete()
	await _tear_down()
	await _build()
	await _final_protected()
	await _tear_down()
	for message in failures: push_error(message)
	if failures.is_empty(): print("PASS: strike siren, rounds, protections, sleep and endings")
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
	clock = WorldClock.new()
	clock.name = "WorldClock"
	world.add_child(clock)
	var shell := preload("res://rv/new_rv.tscn").instantiate()
	world.add_child(shell)
	rv = shell.get_node("Chassis")
	rv.freeze = true
	rv.set_physics_process(false)
	player = preload("res://player/player.tscn").instantiate()
	player.position = Vector3(60, 1, 0)
	world.add_child(player)
	network = DispatchNetwork.new()
	network.name = "DispatchNetwork"
	world.add_child(network)
	strikes = network.strikes
	strikes.rng.seed = 5
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, rules, RelayDirectory.known_recipes(), "")
	quota = network.dispatch.quota
	quota.phase_changed.connect(network._phase_changed)
	quota.update(network.now(), Vector2(rules.leave_radius + 1.0, 0))
	await frames(10)


func _tear_down() -> void:
	paused = false
	if is_instance_valid(strikes.ending): strikes.ending.free()
	current_scene = null
	world.free()
	await process_frame


## Sets the countdown to this many real seconds before the final strike.
func _countdown(seconds: float) -> void:
	quota.deadline = network.now() + seconds * clock.game_seconds_per_real_second() - (rules.strike_hours + rules.warning_hours) * DispatchProfile.HOUR
	quota._set_phase(DispatchQuota.Phase.ON_TIME)
	quota.update(network.now(), Vector2.ZERO)


func _call_off() -> void:
	quota.deadline = network.now() + rules.quota_seconds()
	quota._set_phase(DispatchQuota.Phase.ON_TIME)


func _aiming() -> void:
	var still := true
	var led := true
	for i in 200:
		still = still and strikes.aim(Vector3(5, 0, 7), Vector3.ZERO, 8.0, rules.strike_error.x).distance_to(Vector2(5, 7)) <= rules.strike_error.x + 0.001
		led = led and strikes.aim(Vector3.ZERO, Vector3(20, 0, 0), 8.0, rules.strike_error.y).distance_to(Vector2(160, 0)) <= rules.strike_error.y + 0.001
	check(still, "A round lands within its error of a player standing still")
	check(led, "A round is laid ahead of a moving player")
	player.velocity = Vector3(player.SPEED, -3.0, 0)
	check(strikes._travel(player) == Vector3(player.SPEED, 0, 0), "Walking counts as moving")
	player.velocity = Vector3.ZERO
	check(rules.strike_lead.x >= rules.strike_whistle.x and rules.strike_lead.y >= rules.strike_whistle.y, "The place is fixed before the whistle starts")
	var reach := rules.blast_radius + rules.strike_error.y
	check(player.SPRINT_SPEED * (rules.strike_whistle.y - 1.0) >= reach, "Even the last whistle leaves time to sprint clear")
	check(rules.strike_error.x <= rules.blast_radius * 1.2, "A player who ignores the warning is hit from the first round")
	check(rules.strike_lead.x > rules.strike_lead.y and rules.strike_error.x > rules.strike_error.y and rules.strike_interval.x > rules.strike_interval.y and rules.strike_beat.x > rules.strike_beat.y,
		"The strike closes in towards its end")


## Read the newly scheduled interval. Headless playback can outlast the game clock.
func _next_gap() -> float:
	for i in ceili(rules.strike_beat.x * Engine.physics_ticks_per_second) + 2:
		var previous := strikes._beat
		await physics_frame
		if strikes._beat > previous: return strikes._beat
	return INF


func _rapid() -> bool:
	return strikes._siren.playing and strikes._siren.stream in [strikes._approach, strikes._cut]


func _until_whistle() -> float:
	var left := strikes.flight if strikes.stage == StrikeControl.Stage.INCOMING else strikes._next
	return left - strikes._whistle


## The clip repeats one pair at the top pace from here on.
func _steady_after(seconds: float) -> bool:
	var pair := strikes._pair(rules.strike_top_gap)
	var data := strikes._approach.data
	var count := roundi((strikes._approach.get_length() - seconds) / rules.strike_top_gap)
	for i in count:
		var from := data.size() - (i + 1) * pair.size()
		if from < 0 or data.slice(from, from + pair.size()) != pair: return false
	return true


func _rounds() -> void:
	check(strikes.stage == StrikeControl.Stage.OFF and not strikes._siren.playing, "A running quota is silent")
	_countdown(network.strike_length())
	check(quota.phase == DispatchQuota.Phase.STRIKE and network.countdown() == "03:00", "The strike starts with its whole countdown: %s" % network.countdown())
	await frames(3)
	check(strikes.stage == StrikeControl.Stage.SIREN and strikes._siren.playing, "The siren starts with the strike")
	check(await _next_gap() < 1.0, "The opening pairs repeat within a second")
	var steady := strikes._siren.volume_db
	var level := [true]
	check(await until(func() -> bool:
		if not _rapid(): level[0] = level[0] and strikes._siren.volume_db == steady
		return _rapid(), rules.first_round), "The acceleration starts")
	check(level[0], "The even pairs keep one level")
	check(not strikes._incoming.playing and strikes._run_up > rules.strike_ramp - rules.strike_beat.x and strikes._run_up <= rules.strike_ramp,
		"It leads the whistle by the configured time within one pair")
	check(absf(_until_whistle() - strikes._cut.get_length() - rules.strike_rest * rules.strike_top_gap) < 0.05 and strikes._siren.stream == strikes._cut, "It ends the configured beats before the whistle")
	var held := strikes._cut.data.slice(roundi(strikes._run_up * StrikeControl.SIREN.mix_rate) * 2)
	check(absi(held.size() - strikes._pair(rules.strike_top_gap).size() * StrikeControl.PEAK_PAIRS) < 100, "It ends on whole pairs at the top pace")
	check(_steady_after(strikes._run_up) and not _steady_after(0.0), "The pace climbs and then holds")
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.INCOMING, rules.first_round), "The first round comes on time")
	check(not strikes._incoming.playing, "The directional flight sound waits after lock")
	check(await until(func() -> bool: return _until_whistle() < rules.strike_top_gap * (rules.strike_rest + 1.5), rules.strike_lead.x) and _rapid() and not strikes._incoming.playing and strikes._siren.volume_db > steady, "The alarm peaks alone, louder than its even pairs")
	var aimed := strikes.target
	var item := strikes._round
	player.position = Vector3(110, 1, 0)
	check(await until(func() -> bool: return strikes._incoming.playing, rules.strike_lead.x), "The round can be heard before it lands")
	check(strikes.stage == StrikeControl.Stage.INCOMING and strikes.target == aimed, "The place stays fixed through the warning")
	check(absf(StrikeControl.INCOMING.get_length() - strikes._incoming.get_playback_position() - strikes.flight) < 0.4, "Its sound ends on the hit")
	await frames(2)
	check(not strikes._siren.playing and strikes._incoming.playing, "The whistle flies alone outdoors")
	var health: float = player.current_player_health
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.SIREN, rules.strike_lead.x), "The round lands")
	check(not strikes._siren.playing and not strikes._incoming.playing, "Both warnings stop on impact")
	check(item._hit and item.crater.visible and player.current_player_health == health, "It leaves a crater and spares a player who ran")
	check(await until(func() -> bool: return strikes._siren.playing, StrikeControl.RESUME + 0.5) and strikes._siren.volume_db == steady, "The siren resumes after the hit at its even level")


func _called_off() -> void:
	strikes.launch(player, false)
	var flying := strikes.rounds.size()
	check(await until(func() -> bool: return strikes._incoming.playing, rules.strike_lead.x), "A delivery can interrupt even the whistle")
	var need: RelayDemand
	for i in 200:
		need = RelayDemand.create(42, "region:1,%d:slot:relay" % i, 0.0, network.dispatch.known_recipes, rules)
		if not need.needs_power(): break
	for i in need.count: quota.offer(need, need.item, Vector2.ZERO, network.now())
	await frames(2)
	check(quota.phase == DispatchQuota.Phase.WAITING and strikes.stage == StrikeControl.Stage.OFF, "A delivery calls the strike off")
	check(strikes.rounds.size() == flying - 1 and not strikes._siren.playing and not strikes._incoming.playing, "Also the round in the air")
	quota.update(network.now(), Vector2(rules.leave_radius + 1.0, 0))


func _shelter() -> void:
	player.position = Vector3(60, 1, 0)
	var roof := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(12, 0.4, 12)
	roof.add_child(shape)
	roof.position = Vector3(60, 5, 0)
	world.add_child(roof)
	await frames(2)
	check(not strikes.exposed(player), "A roof is cover")
	_countdown(0.0)
	await frames(ceili((StrikeControl.OUTDOORS + 1.0) * 60))
	check(quota.phase == DispatchQuota.Phase.FINAL and strikes.stage == StrikeControl.Stage.SIREN, "The final strike waits for the player to come out")
	_call_off()
	await frames(2)
	_countdown(60.0)
	await frames(2)
	strikes.launch(player, false)
	strikes.target = Vector2(60, 0)
	strikes.rounds.erase(strikes._round)
	strikes._round.free()
	strikes._round = strikes._prepare(strikes.target, true, strikes.flight)
	strikes.flight = 0.0
	await frames(2)
	var landed: StrikeImpact = strikes.rounds.back()
	check(landed.bare and not landed.dud and landed._target.y > 5.0, "A round over a roof bursts on it")
	check(player.current_player_health == player.max_player_health, "The roof shields the player")
	roof.queue_free()
	_call_off()
	await frames(2)
	check(strikes.exposed(player), "Open sky is no cover")


## Walls hide the body: no alarm, no new rounds, and a whole warning on the way out.
func _indoors() -> void:
	player.position = Vector3(60, 1, 0)
	var manager := PoiInstanceManager.new()
	world.add_child(manager)
	var room := SubViewport.new()
	room.own_world_3d = true
	manager.add_child(room)
	manager.stream_anchor = player.position
	_countdown(network.strike_length())
	await frames(3)
	strikes._next = rules.strike_lead.x + 1.0 # In the acceleration, but not locked yet.
	check(await until(_rapid, 0.5), "A round is close when the player goes in")
	player.reparent(room)
	await frames(2)
	check(strikes._siren.playing and not _rapid(), "The alarm breaks up at the door")
	# Headless playback can outlast the game clock, so check that nothing follows the clip.
	var drop := strikes._siren.stream
	check(drop != StrikeControl.SIREN and drop.get_length() < rules.strike_beat.y, "In less than one beat")
	var flying := strikes.rounds.size()
	var left := network.strike_seconds()
	var quiet := [true]
	await until(func() -> bool:
		quiet[0] = quiet[0] and strikes._siren.stream == drop and strikes.stage == StrikeControl.Stage.SIREN
		return false, rules.strike_interval.x + rules.strike_lead.x)
	check(quiet[0] and strikes.rounds.size() == flying, "Nothing sounds and nothing is aimed inside")
	check(network.strike_seconds() < left - rules.strike_interval.x, "The countdown runs on inside")
	player.reparent(world)
	await frames(2)
	check(strikes._siren.playing and not _rapid(), "Outside the alarm returns at once with an even pair")
	check(strikes._next > strikes.warning(), "The next round gives its whole warning")
	strikes.launch(player, false)
	var aimed := strikes.target
	var item := strikes._round
	player.reparent(room)
	await frames(2)
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.SIREN, rules.strike_lead.x + 0.5), "A round already on its way still lands")
	check(item._hit and strikes.target == aimed, "Where it was aimed")
	check(not strikes._siren.playing and not strikes._incoming.playing and not strikes._thud.playing, "Unheard inside")
	_countdown(0.0)
	await frames(ceili((StrikeControl.OUTDOORS + 1.0) * 60))
	check(quota.phase == DispatchQuota.Phase.FINAL and strikes.stage == StrikeControl.Stage.SIREN and not strikes._siren.playing, "The final strike waits in silence")
	player.reparent(world)
	await frames(2)
	check(strikes._siren.playing, "It announces itself outside")
	_call_off()
	await frames(2)
	manager.free()


func _reprint_guard() -> void:
	_countdown(network.strike_length() * 0.6)
	await frames(2)
	strikes._next = 0.1
	var station: CraftingStation = rv.get_node("CraftingStation")
	rv.inventory.clear()
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	player.kill()
	await frames(60)
	check(player.is_player_dead and strikes.stage == StrikeControl.Stage.SIREN and not strikes._siren.playing, "Nothing falls on a dead player and the link is silent")
	var pacing: Node = player.recovery
	check(await until(func() -> bool: return pacing.record.shows(DeathLog.DENIED), pacing.FALL_SECONDS + pacing.DEATH_FADE_SECONDS + pacing.RECORD_SECONDS), "The supervisor denies the reprint during a strike, whatever killed the unit")
	check(await until(pacing.awaiting_print, pacing.RECORD_SECONDS + DeathLog.DENIED_SECONDS), "The fabricator takes the order anyway")
	station.step_work(recipe.duration)
	check(await until(func() -> bool: return not player.is_player_dead, 1.0), "The player revives during the strike")
	player.position = Vector3(60, 1, 0)
	var left := network.strike_seconds()
	check(left < network.strike_length() * 0.6 - 2.0 and quota.phase == DispatchQuota.Phase.STRIKE, "The countdown runs on through death")
	check(await until(_rapid, rules.reprint_grace + rules.strike_lead.x), "The alarm returns after waking")
	check(absf(_until_whistle() - strikes._cut.get_length() - rules.strike_rest * rules.strike_top_gap) < 0.05, "With its whole acceleration")
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.INCOMING, rules.reprint_grace), "The strike goes on after the grace")
	check(strikes._grace <= 0.0, "Nothing is aimed at a player who just woke")
	_call_off()
	await frames(2)
	_countdown(strikes.warning() * 0.5)
	await frames(2)
	strikes._next = strikes.warning() * 0.7
	await frames(30)
	check(not _rapid(), "No acceleration towards a round that would come after the countdown")
	_call_off()
	await frames(2)


func _direct_hits() -> void:
	var station: CraftingStation = rv.get_node("CraftingStation")
	var screen: DispatchScreen = rv.get_node("DispatchScreen")
	var roof: RVStructurePanel = rv.get_node("RoofMiddle")
	var above := strikes._in_the_way(Vector3(roof.global_position.x, 0, roof.global_position.z))
	check(above.get("rv") == rv, "A round over the RV meets its roof")
	if above.is_empty(): return
	var origin: Vector3 = above.point + Vector3.UP * 0.3
	var whole := roof.current_health
	for hit in 4:
		var source := Node3D.new()
		world.add_child(source)
		strikes._harm(source, origin, rv)
		source.free()
		if hit == 0: check(roof.current_health < whole and not roof.is_destroyed and rv.get_engine().health > 0.0, "One hit wrecks but does not destroy a sound hull")
	await frames(2)
	check(is_instance_valid(station) and not station.is_destroyed and station.current_health >= 1.0, "The fabricator survives every ordinary round")
	check(is_instance_valid(screen) and not screen.is_destroyed and screen.current_health >= 1.0, "So does the dispatch screen")


func _sleep() -> void:
	var bed := preload("res://equipment/bed.tscn").instantiate() as Bed
	bed.is_fixed = true
	bed.freeze = true
	bed.position = Vector3(61, 0, 0)
	player.position = Vector3(60, 1, 0)
	world.add_child(bed)
	await frames(60)
	quota.deadline = network.now() + 0.5 * DispatchProfile.HOUR
	check(player.begin_rest(bed).is_empty(), "The player may sleep before the deadline")
	if player.sleep.active():
		player.sleep.request_skip(6)
		await until(func() -> bool: return network.now() >= quota.deadline, 5.0)
		check(network.now() - quota.deadline < 0.1 * DispatchProfile.HOUR, "Sleep never runs past the deadline")
		quota.update(network.now(), Vector2.ZERO)
		await frames(6)
		check(quota.phase == DispatchQuota.Phase.WARNING and not player.sleep.active(), "The warning wakes the player")
	check(not player.begin_rest(bed).is_empty() and not player.sleep.active(), "No rest while the quota is overdue")
	bed.queue_free()
	_call_off()
	await frames(2)


## Around a vehicle a round mostly frightens; speed decides how rarely it hits.
func _driving() -> void:
	var hull := Rect2(StrikeControl.HULL.position.x, StrikeControl.HULL.position.z, StrikeControl.HULL.size.x, StrikeControl.HULL.size.z)
	var sides := {"front": 0, "rear": 0, "left": 0, "right": 0}
	var clear := true
	for i in 400:
		var at := strikes.beside()
		clear = clear and at.distance_to(at.clamp(hull.position, hull.end)) > rules.blast_radius
		sides["front" if at.y < hull.position.y else "rear" if at.y > hull.end.y else "left" if at.x < 0.0 else "right"] += 1
	check(clear, "A miss keeps the whole hull out of the blast")
	check(sides.values().min() > 0 and sides.front > sides.rear + sides.left + sides.right, "Misses fall on every side, mostly in front: %s" % sides)
	check(strikes.hit_chance(0.0) > strikes.hit_chance(rules.drive_hit_speed * 0.5) and strikes.hit_chance(rules.drive_hit_speed * 0.5) > strikes.hit_chance(rules.drive_hit_speed)
		and strikes.hit_chance(rules.drive_hit_speed * 2.0) == rules.drive_hit_chance.y, "The faster the vehicle, the rarer a hit")
	var chance := rules.drive_hit_chance
	var seat: Node = rv.get_equipment().filter(func(device: Node) -> bool: return device.has_method("exit_seat"))[0]
	var roof: RVStructurePanel = rv.get_node("RoofMiddle")
	_call_off()
	await frames(2)
	_countdown(network.strike_length())
	await frames(2)
	player.current_player_health = player.max_player_health
	seat.interact_hold(player)
	await frames(2)
	check(strikes._vehicle(player) == rv, "The driver is aboard")
	for hits in [false, true]:
		rules.drive_hit_chance = Vector2.ONE if hits else Vector2.ZERO
		var whole := roof.current_health
		var health: float = player.current_player_health
		strikes.launch(player, false)
		strikes.flight = StrikeImpact.SEEN + 0.5
		var before := strikes.target
		rv.position += Vector3(0, 0, -40)
		await frames(3)
		check(strikes.target.distance_to(before + Vector2(0, -40)) < 0.5 and strikes._round == null, "The round keeps its place beside a moving vehicle")
		check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.SIREN, 3.0), "It lands beside the vehicle")
		await frames(2)
		check(roof.current_health < whole if hits else roof.current_health == whole, "Only a hit harms the hull")
		check(player.current_player_health == health, "The hull shields the driver from hits and misses")
		check(seat._shake > 0.0 and strikes._thud.playing, "Either one shakes the cabin")
	var inside := Node3D.new()
	world.add_child(inside)
	strikes._harm(inside, rv.to_global(Vector3(0, 1.4, 2.0)), rv)
	inside.free()
	check(player.current_player_health < player.max_player_health, "A blast with no wall between still hurts")
	strikes.launch(player, false)
	seat.exit_seat(true)
	player.position = Vector3(60, 1, 0)
	await frames(3)
	check(not strikes._following and strikes._round != null, "Getting out settles where the round falls")
	rules.drive_hit_chance = chance
	_call_off()
	await frames(2)


func _final_denied() -> void:
	player.position = Vector3(60, 1, 0)
	rv.inventory.clear()
	_countdown(0.0)
	check(await until(func() -> bool: return strikes.final, StrikeControl.OUTDOORS + 1.0), "The final round is sent")
	player.position = Vector3(75, 1, 5)
	check(await until(func() -> bool: return player.is_player_dead, rules.final_lead + 1.0), "It follows the player")
	check(strikes.target.distance_to(Vector2(player.position.x, player.position.z)) < 1.0, "It lands where they are")
	check(quota.phase == DispatchQuota.Phase.LOST, "The unit is written off")
	var unit := DispatchNetwork.unit
	check(await until(func() -> bool: return is_instance_valid(strikes.ending), 12.0), "Without a print the run ends")
	if not is_instance_valid(strikes.ending): return
	check(player.is_player_dead and paused, "Everything stops")
	_check_filed(unit)


func _final_complete() -> void:
	var unit := DispatchNetwork.unit
	var station: CraftingStation = rv.get_node("CraftingStation")
	rv.inventory.clear()
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	player.position = Vector3(60, 1, 0)
	_countdown(0.0)
	check(await until(func() -> bool: return player.is_player_dead, StrikeControl.OUTDOORS + rules.final_lead + 1.0), "The final round kills")
	var pacing: Node = player.recovery
	check(await until(func() -> bool: return pacing.awaiting_print(), pacing.FALL_SECONDS + pacing.DEATH_FADE_SECONDS + pacing.RECORD_SECONDS + DeathLog.DENIED_SECONDS + 0.5), "The fabricator prints although the unit is written off")
	rv.set_physics_process(true)
	check(await until(func() -> bool: return not player.is_player_dead, recipe.duration * 1.5), "The body is finished")
	check(station.jobs.is_empty() and not is_instance_valid(strikes.ending) and not strikes._siren.playing, "Nothing disturbs the print")
	check(await until(func() -> bool: return not player.is_gameplay_input_blocked() and not player.recovery.visible, 3.0), "The player opens their eyes and has control")
	check(not is_instance_valid(strikes.ending) and not strikes._siren.playing, "For a moment it looks like another life")
	check(await until(_rapid, StrikeControl.AWAKE + 0.2), "Then the rapid pairs warn of the last hit")
	check(await until(func() -> bool: return player.is_player_dead, StrikeControl.LAST_CALL + 0.2), "The second round hits")
	var second := strikes._second
	check(is_instance_valid(second) and second._hit and second.bare and not is_instance_valid(strikes.ending), "It bursts in plain view before the cut")
	check(second._target.distance_to(rv.global_position) < 2.0 and root.get_camera_3d() == strikes._outside and not player.recovery.shade.visible, "The view from outside shows it hit the RV")
	await frames(2)
	check(not is_instance_valid(station) or station.is_destroyed or station.is_queued_for_deletion(), "The fabricator is destroyed")
	check(strikes._panels().all(func(panel: Node) -> bool: return panel.is_destroyed), "So is the whole hull")
	var remains := func() -> Vector3: return player.ragdoll_control.bodies["pelvis"].global_position
	var clear := func() -> bool:
		var at: Vector3 = rv.to_local(remains.call())
		var hull := StrikeControl.HULL
		return at.y < hull.position.y and not Rect2(hull.position.x, hull.position.z, hull.size.x, hull.size.z).has_point(Vector2(at.x, at.z))
	check(await until(clear, StrikeControl.SHOWN - 0.5), "The blast throws the body out, and it comes down beside the RV")
	check(strikes._outside.is_position_in_frustum(remains.call()), "The view from outside shows it there")
	check(await until(func() -> bool: return is_instance_valid(strikes.ending), StrikeControl.SHOWN + 0.2), "Then the run is cut")
	if not is_instance_valid(strikes.ending): return
	check(RunEnding.record.get("blocked") == &"vehicle", "The lost vehicle is why nothing prints: %s" % RunEnding.record)
	_check_filed(unit)


func _final_protected() -> void:
	var unit := DispatchNetwork.unit
	player.god_mode = true
	_countdown(0.0)
	var limit := StrikeControl.OUTDOORS + rules.final_lead + StrikeControl.AWAKE + StrikeControl.LAST_CALL + StrikeControl.SHOWN + 2.0
	check(await until(func() -> bool: return is_instance_valid(strikes.ending), limit), "Protection cannot save the unit")
	check(not player.is_player_dead and player.current_player_health == player.max_player_health, "Both rounds spare the body")
	check(strikes._burst and strikes._home == rv and strikes._panels().all(func(panel: Node) -> bool: return panel.is_destroyed), "The last round still destroys the RV without a reprint")
	_check_filed(unit)


func _check_filed(unit: int) -> void:
	check(RunEnding.denied, "The failure screen has no approval to show")
	var filed := UnitHistory.ending(unit)
	check(filed.cause == StrikeControl.CAUSE and filed.day == network.day() and DispatchNetwork.unit == unit + 1, "The strike is filed as the cause and the next unit is up: %s" % filed)
