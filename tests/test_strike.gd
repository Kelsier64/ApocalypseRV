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
	await _station_rooms()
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
	await _final_underground()
	await _tear_down()
	for stall in [&"queued", &"power", &"output"]:
		await _build()
		await _final_stall(stall)
		await _tear_down()
	await _build()
	await _final_protected()
	await _tear_down()
	await _build()
	await _team()
	await _tear_down()
	await _build()
	await _salvage_dud()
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


func _salvage_dud() -> void:
	player.set_physics_process(false)
	player.global_position = Vector3(60, 0, 0)
	var ray: RayCast3D = player.interaction
	ray.set_physics_process(false)
	var round := strikes._prepare(Vector2(60, -2), true, 0.0)
	round.finish()
	var planted := round.get_node("PlantedDud") as PlantedStrikeDud
	var id := planted.persistent_id
	player.camera.look_at(planted.global_position + planted.global_basis.y * 0.45)
	await frames(2)
	ray.force_raycast_update()
	check(ray.get_collider() == planted, "Aimed interaction ray hits the planted rocket")
	var duration := PlantedStrikeDud.PULL_TIME
	ray._step_buttons(planted, true, false, duration * 0.75)
	check(ray.action_progress.visible and player.inventory.active_item().is_empty(), "Partial pull shows progress and leaves the dud planted")
	ray._step_buttons(planted, false, false, 0.0)
	ray._step_buttons(planted, true, false, duration * 0.75)
	check(not planted.is_queued_for_deletion(), "Releasing E cancels and the next pull starts from zero")
	ray._step_buttons(planted, false, false, 0.0)
	player.add_item("Oil Barrel", true, OilBarrel.OIL_BARREL_SCENE)
	ray._step_buttons(planted, true, false, duration)
	check(player.inventory.active_item().scene_path == OilBarrel.OIL_BARREL_SCENE and not planted.is_queued_for_deletion(), "A second large item cannot be pulled")
	ray._step_buttons(planted, false, false, 0.0)
	player.consume_active_item()
	var body: Dictionary = player.body_state.capture()
	player.sever_part(&"left_arm")
	ray._step_buttons(planted, true, false, duration)
	check(player.inventory.active_item().is_empty() and not planted.is_queued_for_deletion(), "One arm cannot pull the dud")
	ray._step_buttons(planted, false, false, 0.0)
	player.body_state.restore(body)
	ray._step_buttons(planted, true, false, duration + 0.01)
	var held := player.held_item_node as OilBarrel
	check(held != null and held.scene_file_path == OilBarrel.STRIKE_DUD_SCENE and held.is_large, "Completing the pull equips the whole dud")
	if held == null: return
	var expected_length := StrikeImpact.ROUND_LENGTH * 0.8
	check(is_equal_approx(held.get_placement_bounds().size.y, expected_length)
		and held.get_node("Rocket").scale.is_equal_approx(Vector3.ONE * 0.8), "Dud mesh and collision shrink to 80 percent")
	check(planted.is_queued_for_deletion() and not round._round.visible and round._plume.is_queued_for_deletion()
		and round.crater.visible, "Pull clears the body, mesh and smoke, leaving the crater")
	player.camera.rotation = Vector3.ZERO
	await frames(4)
	await _dud_carry(held)
	var container := WorldEntities.get_container(world)
	player.drop_item()
	var dropped := container.get_children().filter(func(node: Node) -> bool: return node is OilBarrel and node.persistent_id == id)
	check(dropped.size() == 1 and player.inventory.active_item().is_empty(), "A normal G toss puts the same dud in WorldEntities")
	if dropped.is_empty(): return
	var salvage := dropped[0] as OilBarrel
	await frames(Engine.physics_ticks_per_second * 2)
	check(is_instance_valid(salvage), "Normal toss and landing do not ignite the dud")
	if not is_instance_valid(salvage): return
	check(salvage.get_node("Rocket").scale.is_equal_approx(Vector3.ONE * 0.8)
		and is_equal_approx(salvage.get_placement_bounds().size.y, expected_length), "The dropped dud keeps its carry size")
	player.global_position.x += StrikeControl.KEEP + 10.0
	strikes._prepare(Vector2(player.global_position.x, 0), false, 1.0)
	await frames(2)
	check(not is_instance_valid(round) and is_instance_valid(salvage), "StrikeControl forgetting the crater leaves the recovered dud alone")
	check(player.add_prop_item(salvage, salvage.scene_file_path), "Recovered dud can be picked up again")
	salvage.queue_free()
	var recycler: Item = rv.get_node("Scrapper")
	rv.current_power = 10.0
	var metals := rv.get_item_count(ItemNames.METAL_PARTS)
	var chemicals := rv.get_item_count(ItemNames.CHEMICALS)
	var yields: Dictionary = player.inventory.active_item().get("state", {}).get("scrap_yields", {})
	ray._step_buttons(null, false, false, 0.0)
	ray._step_buttons(recycler, true, false, 1.1)
	check(recycler.props_being_crushed.size() == 1 and player.inventory.active_item().is_empty(), "Hold E feeds the dud lengthwise into the recycler")
	if recycler.props_being_crushed.is_empty(): return
	var input: OilBarrel = recycler.props_being_crushed[0].prop
	check(recycler.FEED.fits(input, recycler), "An upright dud fits the production recycler opening")
	input.receive_projectile_hit()
	check(not input._explosion_queued, "A dud claimed by the recycler cannot ignite")
	recycler.step_work(recycler.crush_time + 0.1)
	var metal_yield: Vector2 = yields[ItemNames.METAL_PARTS]
	var chemical_yield: Vector2 = yields[ItemNames.CHEMICALS]
	var metal_gain := rv.get_item_count(ItemNames.METAL_PARTS) - metals
	var chemical_gain := rv.get_item_count(ItemNames.CHEMICALS) - chemicals
	check(metal_gain >= metal_yield.x and metal_gain <= metal_yield.y
		and chemical_gain >= chemical_yield.x and chemical_gain <= chemical_yield.y, "Recycling deposits both materials inside the scene's ranges")


## Both palms lie under the rocket, and it turns to leave where its length does not fit.
func _dud_carry(held: OilBarrel) -> void:
	var carry: Node = player.get_node("Visuals/Carry")
	for side: String in ["R", "L"]:
		var grip: Vector3 = held.get_node("GripRight" if side == "R" else "GripLeft").global_position
		var inward: Vector3 = (held.global_position - grip).slide(held.global_basis.y.normalized()).normalized()
		var palm: Basis = carry.skeleton.global_basis * carry.skeleton.get_bone_global_pose(carry.skeleton.find_bone("hand_" + side)).basis \
			* carry.skeleton.get_bone_global_rest(carry.skeleton.find_bone("hand_" + side)).basis.inverse() * carry._palm_axes(side)
		check(carry._palm_position(side).distance_to(grip) < 0.01 and inward.y > 0.7 and palm.z.normalized().dot(inward) > 0.95,
			"The %s palm supports the dud from below" % side)
	var cargo := load(OilBarrel.STRIKE_DUD_SCENE).instantiate() as OilBarrel
	var pose := held.global_transform
	var open: Dictionary = cargo.find_release_pose(player, pose)
	check(not open.is_empty() and open.direction.dot(-player.global_basis.z) > 0.99 and absf(open.transform.basis.y.normalized().dot(player.global_basis.x)) > 0.99,
		"In the open the dud leaves level, across the front")
	# Wall distances from the player: front, back, left, right.
	var loads: Array[OilBarrel] = [cargo]
	for path: String in [OilBarrel.OIL_BARREL_SCENE, OilBarrel.PROPANE_TANK_SCENE]: loads.append(load(path).instantiate())
	for room: Array in [
		[[0.5, 9.0, 9.0, 9.0], "facing a wall", true],
		[[9.0, 0.5, 9.0, 9.0], "with a wall behind", true],
		[[9.0, 9.0, 0.5, 0.5], "in a narrow corridor", true],
		[[1.3, 0.5, 0.5, 0.5], "in a closet", true],
		[[0.5, 0.5, 0.5, 0.5], "in a shaft as narrow as the player", false],
	]:
		var walls: Array[StaticBody3D] = []
		for i in 4:
			var body := StaticBody3D.new()
			var shape := CollisionShape3D.new()
			shape.shape = BoxShape3D.new()
			shape.shape.size = Vector3(0.2, 4, 20) if i > 1 else Vector3(20, 4, 0.2)
			body.add_child(shape)
			world.add_child(body)
			body.global_position = player.global_position + Vector3.UP * 2.0 + [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT][i] * (room[0][i] + 0.1)
			walls.append(body)
		await frames(2)
		for yaw: float in [0.0, 0.4, 1.1, 1.9, 2.7]:
			player.global_rotation.y = yaw
			await frames(1)
			for cargo_load in loads:
				var release: Dictionary = cargo_load.find_release_pose(player, Transform3D(Basis(Vector3.UP, yaw), player.global_position) * (Transform3D(Basis.IDENTITY, -player.global_position) * pose))
				# A barrel may still leave against the player, so even the shaft lets it go.
				if room[2] or cargo_load == cargo:
					check(release.is_empty() != room[2], "The %s %s %s" % [cargo_load.item_name, "can be let go" if room[2] else "stays in hand", room[1]])
				if release.is_empty(): continue
				var from: Vector3 = release.transform.origin - player.global_position
				check(-from.z < room[0][0] and from.z < room[0][1] and -from.x < room[0][2] and from.x < room[0][3], "The %s stays on the player's side of the walls %s" % [cargo_load.item_name, room[1]])
		for body in walls: body.free()
	player.global_rotation.y = 0.0
	for cargo_load in loads: cargo_load.free()
	await _drops_in_cabin()
	await frames(2)


## Setting explosive cargo down inside the RV always works and never sets it off.
func _drops_in_cabin() -> void:
	var outside := player.global_transform
	var item: Dictionary = player.inventory.active_item().duplicate(true)
	var container := WorldEntities.get_container(world)
	for i in 12:
		player.consume_active_item()
		var kind: String = [item.scene_path, OilBarrel.OIL_BARREL_SCENE, OilBarrel.PROPANE_TANK_SCENE][i % 3]
		player.add_item(kind.get_file(), true, kind)
		player.global_transform = Transform3D(Basis(Vector3.UP, i * 1.3), rv.to_global(Vector3(0, Chassis.CABIN.position.y + 0.1, 1.0 + 0.16 * i)))
		player.camera.rotation.x = -0.9 if i % 2 else 0.0
		player.velocity = Vector3.ZERO # Left over from the spawn fall; a drop inherits it.
		await process_frame
		await frames(3)
		player.drop_item()
		var loads := container.get_children().filter(func(node: Node) -> bool: return node is OilBarrel)
		check(loads.size() == 1 and player.inventory.active_item().is_empty(), "G lets %s go inside the RV" % kind.get_file())
		if loads.is_empty(): break
		await frames(Engine.physics_ticks_per_second * 3 / 2)
		var safe := is_instance_valid(loads[0])
		check(safe, "%s set down in the RV does not explode" % kind.get_file())
		if not safe: break
		check(Chassis.CABIN.grow(0.1).has_point(rv.to_local(loads[0].global_position)), "%s stays inside the RV" % kind.get_file())
		loads[0].free()
	player.consume_active_item()
	player.add_item(item.name, true, item.scene_path)
	player.inventory.items[player.inventory.active_slot].state = item.state.duplicate(true)
	player.camera.rotation.x = 0.0
	player.global_transform = outside
	await frames(4)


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
	return strikes._siren.playing and strikes._siren.stream == strikes._cut


func _until_whistle() -> float:
	var left := strikes.flight if strikes.stage == StrikeControl.Stage.INCOMING else strikes._next
	return left - strikes._whistle


## The clip repeats one pair at the top pace from here on.
func _steady_after(seconds: float) -> bool:
	var pair := strikes._pair(rules.strike_top_gap)
	var data := strikes._cut.data
	var count := roundi((strikes._cut.get_length() - seconds) / rules.strike_top_gap)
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


## The rooms of a station stand in the open world and shelter like an interior. Its roof and its break do not.
class StationRooms extends StationFloors:
	var around := false
	func _ready() -> void: add_to_group(&"station_floors")
	func _process(_delta: float) -> void: pass
	func contains(point: Vector3) -> bool: return around and point.x > 0.0


func _station_rooms() -> void:
	player.position = Vector3(60, 1, 0)
	var floors := StationRooms.new()
	world.add_child(floors)
	_countdown(network.strike_length())
	await frames(3)
	strikes._next = rules.strike_lead.x + 1.0
	check(await until(_rapid, 0.5), "A round is close when the player walks into the station")
	floors.around = true
	await frames(2)
	check(not _rapid() and not strikes.exposed(player), "The alarm breaks up in the rooms of a station, and the final round waits")
	var mate: CharacterBody3D = preload("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	mate.position = Vector3(-60, 1, 0)
	world.add_child(mate)
	check(strikes._lost, "With the only player in its rooms nobody can be placed")
	await frames(2)
	check(not strikes._lost and strikes._muffled, "A teammate outdoors keeps the strike going, unheard in the rooms")
	mate.remove_from_group(Groups.PLAYER)
	mate.queue_free()
	await frames(2)
	floors.around = false
	await frames(2)
	check(strikes._siren.playing and not _rapid() and strikes.exposed(player), "On its roof the strike goes on with an even pair")
	_call_off()
	await frames(2)
	floors.free()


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
	station.step_work(recipe.duration * 0.5)
	await frames(3)
	check(player.is_player_dead and not strikes._siren.playing, "An ordinary reprint is silent even while the body is printing")
	station.step_work(station.jobs[0].remaining)
	check(await until(func() -> bool: return not player.is_player_dead, 1.0), "The player revives during the strike")
	check(pacing.phase == pacing.Phase.WAKING and root.get_camera_3d() == player.camera, "The ordinary reprint still opens the player's eyes")
	check(await until(func() -> bool: return not player.is_gameplay_input_blocked(), pacing.WAKE_SECONDS + 0.2), "Ordinary recovery returns control")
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
		and is_equal_approx(strikes.hit_chance(rules.drive_hit_speed * 2.0), rules.drive_hit_chance.y), "The faster the vehicle, the rarer a hit")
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
	var prior := station.queue_recipe(recipe.recipe_id)
	rv.deposit_materials(recipe.costs)
	player.position = Vector3(60, 1, 0)
	_countdown(0.0)
	check(await until(func() -> bool: return player.is_player_dead, StrikeControl.OUTDOORS + rules.final_lead + 1.0), "The final round kills")
	var pacing: Node = player.recovery
	check(await until(func() -> bool: return pacing.awaiting_print(), pacing.FALL_SECONDS + pacing.DEATH_FADE_SECONDS + pacing.RECORD_SECONDS + DeathLog.DENIED_SECONDS + 0.5), "The fabricator prints although the unit is written off")
	if not pacing.awaiting_print(): return
	var print_camera: Camera3D = pacing.observer
	check(await until(func() -> bool: return not pacing.shade.visible, 1.0), "The print view opens after the record")
	station.step_work(recipe.duration * 0.5)
	await frames(3)
	check(station.jobs[0].id == prior and not strikes._siren.playing, "Printing another job ahead of the final body is silent")
	station.cancel_job(prior)
	station.step_work(recipe.duration * 0.1)
	await frames(3)
	check(strikes._siren.playing and strikes._last_round == StrikeControl.LastRound.PRINTING, "The final body starts the alarm")
	var quiet := strikes._siren.volume_db
	var early := recipe.duration - float(station.jobs[0].remaining)
	var warning_clip := strikes._siren.stream as AudioStreamWAV
	await frames(10)
	check(strikes._siren.volume_db == quiet, "A print with unchanged work progress holds its level")
	station.step_work(station.jobs[0].remaining - strikes._peak_time() * 0.5)
	await frames(3)
	var late := recipe.duration - float(station.jobs[0].remaining)
	check(strikes._siren.volume_db > quiet and is_equal_approx(strikes._siren.volume_db, StrikeControl.PRINT_LOUD_DB), "The alarm grows louder with work and reaches peak level")
	check(warning_clip != null and absf(warning_clip.get_length() - recipe.duration) < 0.01 and strikes._print_pair_gap(late, recipe.duration) < strikes._print_pair_gap(early, recipe.duration), "One print-length clip accelerates with work")
	if warning_clip != null:
		var peak := strikes._print_peak()
		check(warning_clip.data.slice(warning_clip.data.size() - peak.size()) == peak, "The clip ends with whole pairs at top pace")
	var uninterrupted := [true]
	var watch := func() -> void:
		var view := root.get_camera_3d()
		uninterrupted[0] = uninterrupted[0] and player.get_player_mode() == player.PlayerMode.DEAD and pacing.phase != pacing.Phase.WAKING and not pacing.shade.visible and root.get_meta("cinematic_hud_hidden", false) and (view == print_camera or view == strikes._outside)
	process_frame.connect(watch)
	rv.set_physics_process(true)
	check(await until(func() -> bool: return is_instance_valid(pacing.final_body), recipe.duration), "The body is finished")
	await frames(2)
	check(station.jobs.is_empty() and root.get_camera_3d() == print_camera and not strikes._siren.playing, "The completed body stays on the print view after the alarm stops")
	check(await until(func() -> bool: return is_instance_valid(strikes._outside), 6.0), "The view cuts outside")
	check(station.get_node("Details").is_parked() and absf(strikes.flight - StrikeControl.OUTSIDE_LEAD) < 0.06 and not strikes._siren.playing and strikes._incoming.playing, "The gantry is parked and only the falling whistle warns of the hit outside")
	check(await until(func() -> bool: return strikes._burst, StrikeControl.OUTSIDE_LEAD + 0.2), "The second round hits")
	check(uninterrupted[0], "The camera never closes or returns to first person and the player never wakes or leaves dead mode")
	process_frame.disconnect(watch)
	var second := strikes._second
	check(is_instance_valid(second) and second._hit and second.bare and not is_instance_valid(strikes.ending), "It bursts in plain view before the cut")
	if not is_instance_valid(second): return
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


func _final_stall(stall: StringName) -> void:
	var station: CraftingStation = rv.get_node("CraftingStation")
	rv.inventory.clear()
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	if stall == &"queued":
		station.queue_recipe(recipe.recipe_id)
		rv.deposit_materials(recipe.costs)
	player.kill()
	_countdown(0.0)
	var recovery: Node = player.recovery
	check(await until(recovery.awaiting_print, recovery.FALL_SECONDS + recovery.DEATH_FADE_SECONDS + recovery.RECORD_SECONDS + DeathLog.DENIED_SECONDS + 1.0), "The dead unit orders a body at zero")
	if not recovery.awaiting_print(): return
	station.step_work(recipe.duration * 0.3)
	await frames(3)
	var old_bones: Node3D = player.ragdoll_control.bodies["pelvis"]
	var blocker: StaticBody3D
	if stall == &"output":
		blocker = StaticBody3D.new()
		var volume := CollisionShape3D.new()
		volume.shape = BoxShape3D.new()
		blocker.add_child(volume)
		world.add_child(blocker)
		blocker.global_position = station.spawn_marker.global_position + Vector3.UP * 0.5
		await frames(2)
		station.step_work(recipe.duration)
		check(station.work_blockage.begins_with("Output blocked"), "The output itself can stall the final body")
	else:
		rv.current_power = 0
		station.step_work(1.0 / Engine.physics_ticks_per_second)
	await frames(3)
	if stall != &"queued":
		check(strikes._last_round == StrikeControl.LastRound.STALLED and strikes._siren.stream.data == strikes._print_peak() and strikes._siren.volume_db == StrikeControl.PRINT_LOUD_DB, "A started body that stalls jumps straight to loud peak pairs")
		if blocker != null: blocker.free()
		rv.current_power = rv.max_power
		station.step_work(recipe.duration)
		check(not is_instance_valid(recovery.final_body), "Clearing the blockage after the warning cannot finish the interrupted body")
		check(await until(func() -> bool: return strikes._burst, strikes._peak_time() + strikes.outside_lead + 0.2), "The stall brings an early hit")
		check(root.get_camera_3d() == strikes._outside and not recovery.shade.visible and not strikes._siren.playing, "The early hit uses the same open exterior view after the pairs stop")
		check(player.is_player_dead and player.ragdoll_control.bodies["pelvis"] == old_bones and not player.ragdoll_control.thrown, "An unfinished body is never thrown and the old corpse stays where it fell")
	else:
		check(await until(func() -> bool: return is_instance_valid(strikes.ending), StrikeControl.DENIED_AFTER + 0.2), "A stall in the work ahead ends the run")
		check(strikes._second == null and not strikes._siren.playing, "A stall ahead of the body gives no second round or alarm")


func _final_underground() -> void:
	var manager := PoiInstanceManager.new()
	world.add_child(manager)
	var entrance := Node3D.new()
	var marker := Marker3D.new()
	marker.name = "ReturnPoint"
	entrance.add_child(marker)
	world.add_child(entrance)
	manager.interior_factory = func() -> PoiInterior:
		var room := PoiInterior.new()
		room.room_count = 2
		room.target_floors = 1
		room.populate_content = false
		return room
	await manager.enter(player, entrance, "final-strike-test", 42)
	if manager.state != PoiInstanceManager.State.INDOOR:
		check(false, "The final strike fixture entered the bunker")
		return
	var station: CraftingStation = rv.get_node("CraftingStation")
	rv.inventory.clear()
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	player.kill()
	_countdown(0.0)
	var recovery: Node = player.recovery
	check(await until(recovery.awaiting_print, recovery.FALL_SECONDS + recovery.DEATH_FADE_SECONDS + recovery.RECORD_SECONDS + DeathLog.DENIED_SECONDS + 1.0), "The indoor death orders a body at the exterior fabricator")
	if not recovery.awaiting_print(): return
	check(root.get_camera_3d() == recovery.observer and not manager._display.visible and strikes.rounds.is_empty(), "The indoor death skips the first round and watches the print outdoors")
	station.step_work(recipe.duration)
	check(await until(func() -> bool: return strikes._burst, StrikeControl.OUTSIDE_LEAD + 6.0), "The second round hits after an underground death")
	await frames(2)
	check(root.get_camera_3d() == strikes._outside and not manager._display.visible and not recovery.shade.visible, "The cut stays outside with no shade")
	check(manager.state == PoiInstanceManager.State.OUTDOOR and player.is_player_dead and player.get_viewport() == root and player.ragdoll_control.thrown, "Only the dead ragdoll transfers to the RV for the blast")
	var corpses: int = manager.saved_instances.get("final-strike-test", {}).get("actors", []).filter(func(actor: Dictionary) -> bool: return actor.scene == "res://props/corpse.tscn").size()
	check(corpses == 1, "The original corpse stays underground")


func _final_protected() -> void:
	var unit := DispatchNetwork.unit
	player.god_mode = true
	_countdown(0.0)
	var limit := StrikeControl.OUTDOORS + rules.final_lead + strikes.outside_lead + StrikeControl.SHOWN + 2.0
	check(await until(func() -> bool: return is_instance_valid(strikes.ending), limit), "Protection cannot save the unit")
	check(not player.is_player_dead and player.current_player_health == player.max_player_health, "Both rounds spare the body")
	check(strikes._burst and strikes._home == rv and strikes._panels().all(func(panel: Node) -> bool: return panel.is_destroyed), "The last round still destroys the RV without a reprint")
	_check_filed(unit)


## A teammate keeps the strike going, is judged on their own and shares the end.
func _team() -> void:
	var mate: CharacterBody3D = preload("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	mate.position = Vector3(61, 1, 0)
	world.add_child(mate)
	await frames(20)
	var source := Node3D.new()
	world.add_child(source)
	strikes._harm(source, Vector3(60.5, 1, rules.blast_radius * 0.7), null)
	source.free()
	check(player.current_player_health < player.max_player_health and mate.current_player_health < mate.max_player_health, "One blast hurts everyone in reach")
	for person in [player, mate]: person.current_player_health = person.max_player_health
	mate.position = Vector3(-60, 1, 0)
	mate.god_mode = true
	var manager := PoiInstanceManager.new()
	world.add_child(manager)
	var room := SubViewport.new()
	room.own_world_3d = true
	var slab := StaticBody3D.new()
	slab.add_child(CollisionShape3D.new())
	slab.get_child(0).shape = WorldBoundaryShape3D.new()
	room.add_child(slab)
	manager.add_child(room)
	manager.stream_anchor = player.position
	_countdown(network.strike_length())
	await frames(3)
	player.reparent(room)
	await frames(2)
	var drop := strikes._siren.stream
	check(strikes._siren.playing and drop != StrikeControl.SIREN and drop != strikes._cut and not strikes._lost, "The alarm breaks up for the one indoors, not for the strike")
	strikes._next = strikes._along(rules.strike_lead) + 1.0
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.INCOMING, 2.0) and strikes._mark == mate, "The next round is meant for the one outdoors")
	check(await until(func() -> bool: return strikes.stage == StrikeControl.Stage.SIREN, rules.strike_lead.x + 0.5), "It lands")
	check(strikes._siren.stream == drop and not strikes._incoming.playing, "Nothing of it is heard indoors")
	mate.reparent(room)
	await frames(2)
	check(strikes._lost, "With everyone indoors nobody can be placed")
	player.reparent(world)
	await frames(2)
	check(not strikes._lost and strikes._siren.playing and strikes._siren.stream == StrikeControl.SIREN, "One player outside brings the alarm back")
	mate.reparent(world)
	await frames(2)
	var abroad: Array[CharacterBody3D] = [player, mate]
	strikes._graces[mate.get_instance_id()] = 1.0
	check(range(20).all(func(_i: int) -> bool: return strikes._pick(abroad) == player), "Whoever just woke is not aimed at")
	strikes._graces[mate.get_instance_id()] = 0.0
	check(range(20).any(func(_i: int) -> bool: return strikes._pick(abroad) == mate), "Anyone else may be")
	_call_off()
	await frames(2)
	await _team_end(mate, room)
	player.reparent(world)
	manager.free()


func _team_end(mate: CharacterBody3D, room: SubViewport) -> void:
	var station: CraftingStation = rv.get_node("CraftingStation")
	rv.inventory.clear()
	rv.current_power = rv.max_power
	rv.deposit_materials(recipe.costs)
	mate.god_mode = false
	player.position = Vector3(60, 1, 0)
	_countdown(0.0)
	check(await until(func() -> bool: return strikes.final, StrikeControl.OUTDOORS + 1.0) and strikes._mark == player, "The final round follows someone in the open")
	player.reparent(room)
	await frames(2)
	check(strikes.final and strikes._mark == mate, "It turns to the other when that one takes cover")
	player.reparent(world)
	mate.reparent(room)
	await frames(2)
	check(strikes._mark == player, "And back")
	mate.reparent(world)
	mate.set_physics_process(false)
	mate.global_position = rv.to_global(Vector3(0, StrikeControl.HULL.position.y + 0.1, -signf(station.position.z) * 1.5))
	check(await until(func() -> bool: return player.is_player_dead, rules.final_lead + 1.0), "The final round kills")
	check(mate.is_player_dead and player.recovery.condemned and mate.recovery.condemned, "The unit is written off with everyone in it")
	var pacing: Node = player.recovery
	var ordered := func() -> bool: return player.recovery.awaiting_print() or mate.recovery.awaiting_print()
	check(await until(ordered, pacing.FALL_SECONDS + pacing.DEATH_FADE_SECONDS + pacing.RECORD_SECONDS + DeathLog.DENIED_SECONDS + 1.0), "One of them is printed")
	if not ordered.call(): return
	var printed := player if player.recovery.awaiting_print() else mate
	var other := mate if printed == player else player
	await frames(20)
	station.step_work(recipe.duration)
	rv.set_physics_process(true)
	var flew := {}
	check(await until(func() -> bool:
		for person in [player, mate]:
			if person.ragdoll_control.thrown: flew[person] = true
		return strikes._burst, StrikeControl.OUTSIDE_LEAD + 6.0), "The second round hits")
	for person in [player, mate]:
		if person.ragdoll_control.thrown: flew[person] = true
	check(flew.has(printed) and (flew.has(mate) or other != mate), "The finished body and the one lying aboard are both thrown out")
	check(root.get_camera_3d() == strikes._outside, "This screen watches from outside")
	check(await until(func() -> bool: return is_instance_valid(strikes.ending), StrikeControl.SHOWN + 0.2), "The run ends once for everyone")


func _check_filed(unit: int) -> void:
	check(RunEnding.denied, "The failure screen has no approval to show")
	var filed := UnitHistory.ending(unit)
	check(filed.cause == StrikeControl.CAUSE and filed.day == network.day() and DispatchNetwork.unit == unit + 1, "The strike is filed as the cause and the next unit is up: %s" % filed)
