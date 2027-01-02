extends SceneTree
## Host and guest start the production run through the title, behind the test relay.
const SCRIPT := "res://tests/test_coop_world.gd"
const SHELTER := preload("res://world/starting_shelter/starting_shelter.tscn")
const BED := preload("res://equipment/bed.tscn")
const MINE := "coop-world-mine"

var peer: RefCounted
var guest: bool
var world: Node3D
var clock: WorldClock
var network: DispatchNetwork
var run_start: StartRun
var field: WorldField

func _init() -> void: run.call_deferred()

func run() -> void:
	peer = preload("res://tests/support/coop_peer.gd").new(self)
	guest = peer.is_guest()
	if await peer.begin(SCRIPT, 1, 4242, 24850):
		world = peer.world
		clock = world.get_node("WorldClock")
		network = world.get_node("DispatchNetwork")
		run_start = world.get_node("StartRun")
		field = world.get_node("WorldGenerator").field
		await peer.wait_for(func() -> bool: return network.dispatch != null, "the dispatch survey reached both machines", 20000)
		if await peer.meet("ready") and network.dispatch != null:
			await opening_and_gate()
			await skip_and_weather()
			await delivery()
			await scenery()
			await strike()
	else: peer.check(false, "both worlds can be played")
	await peer.finish("Two machines share the outdoor world")

func opening_and_gate() -> void:
	var player: CharacterBody3D = peer.me()
	var feed: Control = player.health_bar.feed
	await peer.wait_for(func() -> bool: return not feed.order.is_empty(), "the first opening order reaches the feed")
	peer.check(feed.order.get("text") in [OpeningRun.TERMINAL, OpeningRun.PARTS], "the opening order comes from the host")
	await peer.wait_for(func() -> bool:
		return not player.recovery.waking_in_printed_body and player.recovery.phase == player.recovery.Phase.IDLE,
		"the player wakes for the opening", 30000)
	# Use the same physical garage and controller without replacing the relay opening profile.
	var garage := SHELTER.instantiate() as Node3D
	garage.position = peer.rv().global_position + Vector3(0, 25, 100)
	world.add_child(garage)
	var places := {}
	for person in Players.all(world): places[person] = person.global_transform
	var rv: Chassis = peer.rv()
	var parked := rv.global_transform
	run_start.bind_shelter(garage, {})
	var spawn: Transform3D = garage.get_node("PlayerSpawn").global_transform
	for person: Node3D in places:
		var slot: int = peer.session.roster.find(person.peer)
		var expected := spawn.translated_local(Vector3.RIGHT * StartRun.SPOTS[slot])
		peer.check(person.global_position.is_equal_approx(expected.origin), "the same teammate uses garage spot %d" % slot)
		person.global_transform = places[person]
	rv.global_transform = parked
	if not await peer.meet("gate fitted"): return
	if not guest: peer.check(run_start.begin_run(player) == "Exit opening.", "the host starts the garage")
	await peer.wait_for(func() -> bool: return run_start.gate.progress > 0.15 and run_start.gate.progress < 0.9,
		"the garage leaves move through intermediate positions")
	await peer.wait_for(func() -> bool: return run_start.phase == "started" and run_start.gate.is_open(),
		"the garage and run open for both players")
	await peer.wait_for(func() -> bool: return String(feed.order.get("text", "")).begins_with("Station "),
		"the new opening order reaches the feed")
	await peer.meet("gate open")

func skip_and_weather() -> void:
	var center: Vector3 = world.get_node("NewRv").global_position + Vector3.UP * 22.0
	var floor := StaticBody3D.new()
	var surface := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(12, 1, 10)
	surface.shape = box
	floor.add_child(surface)
	floor.position = center
	world.add_child(floor)
	var player: CharacterBody3D = peer.me()
	var spot: int = peer.session.roster.find(peer.session.id)
	player.global_position = center + Vector3(-3 + spot * 6, 1.6, 0)
	player.velocity = Vector3.ZERO
	await peer.wait_for(func() -> bool: return player.grounded() and absf(player.feet_position().y - center.y - 0.5) < 0.15,
		"each player stands on the bed platform")
	if not await peer.meet("bed platform"): return
	if not guest:
		var crew := Players.all(world)
		await peer.wait_for(func() -> bool: return crew.all(func(body: Node3D) -> bool:
			return body.grounded() and absf(body.feet_position().y - center.y - 0.5) < 0.15),
			"the host sees every player standing")
		var beds: Array[Bed] = []
		for body in crew:
			var bed := BED.instantiate() as Bed
			bed.is_fixed = true
			bed.freeze = true
			var place: int = peer.session.roster.find(body.peer)
			bed.position = center + Vector3(-3 + place * 6, 0.5, 3.0)
			world.add_child(bed)
			beds.append(bed)
		await peer.seconds(0.5)
		for index in crew.size():
			var result: String = crew[index].begin_rest(beds[index])
			peer.check(result.is_empty(), "the player can rest on the bed: " + result)
	if not await peer.meet("ready to sleep"): return
	var start := clock.elapsed_seconds
	var weather := Vector3(0.0, 2.0, WorldWeather.FOG_MEDIUM)
	if not guest:
		clock.weather.set_weather(weather, true)
		clock.wind.set_override(WorldWind.STRONG)
		clock.set_deviation_fog(0.35)
		clock.thunder.replay(0.5, 0.15)
		player.sleep.request_skip(1)
		peer.check(player.sleep.skipping(), "the host's sleep begins a shared skip")
	var thunder_seen := false
	var until := Time.get_ticks_msec() + int((PlayerSleep.SKIP_DURATION + 0.75) * 1000.0)
	while Time.get_ticks_msec() < until:
		await physics_frame
		thunder_seen = thunder_seen or clock.thunder.flash > 0.0
	if not guest:
		await peer.wait_for(func() -> bool: return not player.sleep.skipping(), "the sleep skip finishes")
		clock.running = false
	await peer.wait_for(func() -> bool: return not clock.running and clock.elapsed_seconds > start + WorldClock.HOUR_SECONDS * 0.99,
		"the skipped hour reaches the settled clock")
	peer.check(thunder_seen, "the host's lightning flashes on both machines")
	await peer.meet("skip complete")
	var reading := [clock.elapsed_seconds, clock.weather.sample(), clock.wind.target_tier(), clock.deviation_fog]
	peer.meeting.publish("clock", reading)
	if await peer.wait_for(func() -> bool: return peer.meeting.published("clock") != null, "both clocks report their readings"):
		var sample: Array = peer.meeting.published("clock")
		peer.check(absf(reading[0] - sample[0]) <= 0.01, "time agrees after the host stops the clock")
		peer.check(reading[1] == weather and sample[1] == weather, "both machines have the same rain and fog")
		peer.check(reading[2] == sample[2] and is_equal_approx(reading[3], sample[3]), "wind and deviation fog agree")
	await peer.meet("clock compared")
	if not guest:
		clock.running = true
		for body in Players.all(world): body.sleep.request_wake()

func delivery() -> void:
	var id := network.dispatch.second_id
	var wanted := network.demand(id)
	peer.check(wanted != null, "the same station demand is available to both machines")
	if wanted == null or not await peer.meet("before delivery"): return
	if guest:
		peer.check(not network.offer(id, wanted.item), "the guest cannot spend a supply")
	else:
		if network.need(id).power: network.offer(id, DispatchNetwork.rules().power_items[0])
		for count in wanted.count: peer.check(network.offer(id, wanted.item), "the host accepts supply %d" % count)
	await peer.wait_for(func() -> bool: return network.completed(id), "the delivered order is complete on both machines")
	var feed: Control = peer.me().health_bar.feed
	peer.check(feed.lines.any(func(line: Dictionary) -> bool: return line.text.begins_with("Delivery logged.")), "the delivery notice reaches the local feed")
	if not await peer.meet("delivery logged"): return
	# The parked RV is already far from this delivery, so the new deadline may start at once.
	await peer.seconds(1.0)
	var quota := network.dispatch.quota
	var received: int = quota.received.get(id, 0)
	var quota_reading := [quota.phase, quota.deadline, quota.anchor, received]
	peer.meeting.publish("quota", quota_reading)
	if await peer.wait_for(func() -> bool: return peer.meeting.published("quota") != null, "both machines report the new quota"):
		peer.check(received == wanted.count and quota_reading == peer.meeting.published("quota"), "received count and restarted quota agree")

func scenery() -> void:
	var chunk := ChunkGenerator.new()
	chunk.name = "CoopSceneryFixture"
	chunk.key = Vector2i(999, 999)
	chunk.field = field
	world.get_node("WorldGenerator").add_child(chunk)
	var point: Vector3 = peer.rv().global_position + Vector3(30.0, 25.0, 0.0)
	MineField.build(chunk, [{"id": MINE, "pose": Transform3D(Basis.IDENTITY, point), "bare": false}])
	var patch: MineField = chunk.get_node("MineField")
	var trunk_id := TreeImpact.forest_id(chunk.key, 0)
	var pose := Transform3D(Basis.from_scale(Vector3(2.5, 10.0, 2.5)), point + Vector3.RIGHT * 8.0)
	var trees := ForestTrunks.new()
	trees.add_trunk({"trunk": Transform3D(Basis.IDENTITY, pose.origin), "point": pose.origin, "radius": 0.25}, trunk_id)
	trees.visuals = ForestScenery.batch(chunk, "FixtureTree", ForestMeshes.tree(0), [pose])
	chunk.add_child(trees)
	var changes := world.get_node("OutdoorChanges")
	if not await peer.meet("scenery loaded"): return
	if not guest:
		patch.detonate(0)
		# A repeated delivery of the same spent fuse cannot spawn a second effect.
		Coop.tell(changes, &"spend_mine", [MINE, point])
		peer.check(trees.vehicle_tree_impact(0, Vector3.FORWARD * 8.0), "the host knocks the tree down")
	await peer.wait_for(func() -> bool: return patch.mines.is_empty() and field.spent_mines.has(MINE), "the spent mine disappears")
	await peer.wait_for(func() -> bool: return field.destroyed_trees.has(trunk_id) and trees.vehicle_tree_is_broken(0),
		"the felled tree is absent from standing collisions")
	await peer.seconds(0.4)
	peer.check(changes.get_children().filter(func(node: Node) -> bool: return node.is_in_group("barrel_explosion_effects")).size() == 1,
		"one blast plays for a spent mine")
	peer.check(chunk.has_node("TreeDebris"), "the felled tree produces falling timber")
	await peer.meet("scenery changed")

func strike() -> void:
	var strikes := network.strikes
	if not await peer.meet("before strike"): return
	if not guest:
		var quota := network.dispatch.quota
		quota.deadline = network.now() - quota.profile.warning_hours * DispatchProfile.HOUR - 1.0
		quota.phase = DispatchQuota.Phase.STRIKE
		strikes.rng.seed = 2468
		strikes.launch(peer.me(), false)
	if await peer.wait_for(func() -> bool: return strikes.rounds.any(func(item: StrikeImpact) -> bool: return item._hit),
			"the incoming round lands", 20000):
		var landed: StrikeImpact = strikes.rounds[0]
		var impact := [landed._target, Time.get_unix_time_from_system() - landed.time]
		peer.meeting.publish("impact", impact)
		if await peer.wait_for(func() -> bool: return peer.meeting.published("impact") != null, "both machines report the impact"):
			var other: Array = peer.meeting.published("impact")
			peer.check(impact[0].distance_to(other[0]) < 0.01, "the same point takes the round")
			peer.check(absf(impact[1] - other[1]) <= 0.3, "impact timing differs by %.3f seconds" % absf(impact[1] - other[1]))
	if not await peer.meet("ordinary impact"): return
	if not guest:
		strikes.stage = StrikeControl.Stage.REPRINT
		strikes._home = peer.rv()
		strikes._send_last_round(0.0)
	await peer.wait_for(func() -> bool: return is_instance_valid(strikes._outside) and strikes._outside.is_current(),
		"both players see the final strike from outside")
	await peer.wait_for(func() -> bool: return strikes.rounds.any(func(item: StrikeImpact) -> bool: return item.bare and not item._hit),
		"the last round aims at the hull while still in flight")
	await peer.wait_for(func() -> bool: return strikes._last_round == StrikeControl.LastRound.HIT,
		"the last round bursts against the RV on both machines")
