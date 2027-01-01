extends Node3D
## The whole dispatch loop in the seeded world: read the list, reach a station, repair or supply it,
## get a new list. Starts parked at the second relay. Moving on keeps the quota.
const OpenSites := preload("res://tests/support/open_sites.gd")
const Wait := preload("res://tests/support/test_wait.gd")
const Port := preload("res://tests/support/relay_port.gd")
const RUN := &"relay_run"
const CAPTURES := "res://.godot/relay-run-captures/"
const STARTER := "Starter RV"
const EQUIPPED := "RV that can reprint" ## Fabricator, full battery and the materials for one body.
const SEGMENTS := {
	"Report (stations only)": SignalSchedule.Kind.REPORT, "Message": SignalSchedule.Kind.MESSAGE,
	"Song (silent until songs exist)": SignalSchedule.Kind.MUSIC, "Show (carrier until its content exists)": SignalSchedule.Kind.SHOW,
	"Morse": SignalSchedule.Kind.MORSE, "Faulty machine": SignalSchedule.Kind.FAULT,
	"Carrier only": SignalSchedule.Kind.CARRIER, "Gap": SignalSchedule.Kind.GAP,
}

var site: Dictionary
var plan: Dictionary
var network: DispatchNetwork
var player: CharacterBody3D
var rv: Chassis
var building: Node3D
var _ordinary := -1


func _enter_tree() -> void:
	for path in ["StartRun", "WhiteApparitionEncounter", "BlackApparitionEncounter"]:
		var node := get_node(path)
		remove_child(node)
		node.free()
	if PlaygroundControls.scenario(STARTER) == STARTER:
		var equipped := $NewRv
		var place := equipped.get_index()
		remove_child(equipped)
		equipped.free()
		var starter := preload("res://rv/starter_rv.tscn").instantiate()
		add_child(starter)
		move_child(starter, place)
	var world_seed := 42
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--seed="): world_seed = arg.trim_prefix("--seed=").to_int()
	var profile: WorldProfile = $WorldGenerator.profile
	var field := WorldField.new(world_seed, profile)
	var id: String = Engine.get_meta(RUN).station if Engine.has_meta(RUN) else field.opening.second_id
	var at: Vector2 = RelayDirectory.station(field, id).point
	site = OpenSites.find(field, func(found: Dictionary) -> bool: return found.id == id, 3, ChunkLayout.new().at(Vector3(at.x, 0, at.y), profile), true)
	plan = site.get("exterior_plan", MegashelterPlan.generate(int(site.seed)))
	$WorldGenerator.world_seed = world_seed
	$Player.transform = site.building * Transform3D(Basis.IDENTITY, plan.access_point + Vector3(7, 0.5, 9))
	$NewRv.transform = site.building * Transform3D(Basis.IDENTITY, Vector3(plan.access_point.x, 1.8, plan.depth * 0.5 + 19.0))
	$WorldGenerator.restore_keys.assign(ChunkLayout.new().covering(site.bounds.expand($Player.position), profile, 1))


func _ready() -> void:
	get_window().title = "ApocalypseRV - Relay Run"
	player = $Player
	rv = $NewRv/Chassis
	network = $DispatchNetwork
	$WorldClock.weather_running = false
	$WorldClock.set_time(1, 14)
	$WorldClock.weather.set_weather(Vector3.ZERO, true)
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.note("Read the dispatch screen in the RV, enter the shelter and find the dispatch room. Fit a battery in the socket of a dark station. It then asks for a supply: open the port's hatch, put the item in and close the hatch.")
	controls.scenarios([STARTER, EQUIPPED], PlaygroundControls.scenario(STARTER))
	if PlaygroundControls.scenario(STARTER) == EQUIPPED:
		rv.current_power = rv.max_power
		rv.deposit_materials(RecipeCatalog.find("printed_player").costs)
	controls.readout("This station", func() -> String: return "%s  %s" % [network.code(site.id), "supplied" if network.completed(site.id) else _demand()])
	controls.readout("Quota", network.quota_text)
	controls.button("Give what this station needs", _give)
	controls.section("Delivery port")
	controls.note("Look into the open port to put an item in or take it back. Look at the hatch to close it. Leaving the building starts from the forecourt again.")
	controls.button("Stand at this station's port, with power", _stand_at_port)
	controls.button("Give one of each: wanted, not wanted, too large", _give_mixed)
	controls.button("Ask for three", func() -> void: if not network.completed(site.id): network.demand(site.id).count = network.dispatch.quota.received.get(site.id, 0) + 3)
	controls.section("Drive on")
	controls.note("Parks at the station on the list. The quota, finished stations and survey records are kept. Every third repaired or supplied station opens a recipe.")
	for i in DispatchNetwork.rules().list_size: controls.button("Station %d on the list" % (i + 1), _go.bind(i, controls))
	controls.button("A dead station listed as online", _go_stale.bind(controls))
	controls.section("Weather")
	controls.note("Weather is held still here. Let it run to see a forecast come true.")
	controls.button("Let the weather run", func() -> void: $WorldClock.weather_running = true)
	controls.section("Station radio")
	controls.note("Aims the roof antenna, tunes a signal and turns the dashboard tablet's Audio on. A station that stays silent through a report is dead or too far. Without songs the bands are mostly quiet.")
	for i in DispatchNetwork.rules().list_size: controls.button("Listen to station %d" % (i + 1), _listen.bind(i))
	controls.button("Listen to the next ordinary signal", _listen_ordinary)
	controls.button("Skip to the next segment", _skip)
	controls.choice("Play now", SEGMENTS.keys(), 0, func(index: int) -> void: _play(SEGMENTS.values()[index]), true)
	controls.readout("Tablet hears", _heard)
	controls.readout("On the air", _on_air)
	controls.section("Quota")
	controls.button("6 hours left", _set_remaining.bind(DispatchNetwork.DUE_SOON))
	controls.button("5 minutes left", _set_remaining.bind(300.0))
	controls.button("Overdue", _set_remaining.bind(0.0))
	controls.section("Strike")
	controls.note("The final strike ends the run and restarts this playground. In RV that can reprint, listen for the alarm during the body print and watch the cut to the RV.")
	controls.button("Strike", _set_final.bind(INF))
	controls.button("1 minute to the final strike", _set_final.bind(61.0))
	controls.button("Final strike", _set_final.bind(0.0))
	controls.button("Send a round now", func() -> void: if network.strikes.stage == StrikeControl.Stage.SIREN: network.strikes._next = minf(network.strikes._next, network.strikes.warning()))
	controls.readout("Next hit", func() -> String: return "%.0f s" % (network.strikes.flight if network.strikes.stage == StrikeControl.Stage.INCOMING else network.strikes._next) if network.strikes.stage != StrikeControl.Stage.OFF else "none")
	if not await Wait.until(get_tree(), func() -> bool: return network.dispatch != null and not network.list.is_empty(), 60000, true):
		push_error("FAIL: the dispatch network never listed a station")
		get_tree().quit(1)
		return
	_continue()
	player.inventory.add_item(ItemNames.FLASHLIGHT, false, "res://props/flashlight.tscn", {"flashlight": {"charge": Flashlight.FULL_CHARGE, "on": false}})
	player.refresh_inventory()
	print("RELAY_RUN_READY ", site.id, " ", network.code(site.id), " ", _demand())
	if "--radio" in OS.get_cmdline_user_args(): await _tune_through()
	if "--port" in OS.get_cmdline_user_args(): await _use_port()
	if "--capture" in OS.get_cmdline_user_args(): await _walk()


func _demand() -> String:
	var need := network.need(site.id)
	if need.is_empty(): return "nothing"
	return "needs a battery" if need.power else "needs %s x%d" % [need.item, need.count]


## Picks up the quota of the previous stop.
func _continue() -> void:
	if not Engine.has_meta(RUN): return
	var run: Dictionary = Engine.get_meta(RUN)
	Engine.remove_meta(RUN)
	$WorldClock.elapsed_seconds = run.time
	for key: StringName in run.quota: network.dispatch.quota.set(key, run.quota[key])
	network.records.assign(run.records)
	network._relist()


func _go(index: int, controls: PlaygroundControls) -> void:
	if index < network.list.size(): _visit(network.list[index].id, controls)


## The nearest station whose record is out of date, on the list or not.
func _go_stale(controls: PlaygroundControls) -> void:
	var here := Vector2(rv.global_position.x, rv.global_position.z)
	var best := ""
	var nearest := INF
	for station in RelayDirectory.stations(network.field(), here, 20000.0):
		var distance := here.distance_to(station.point)
		if distance >= nearest or network.dispatch.quota.revealed.has(station.id): continue
		if not network.dispatch.demand(station).stale: continue
		best = station.id
		nearest = distance
	if not best.is_empty(): _visit(best, controls)


func _visit(id: String, controls: PlaygroundControls) -> void:
	var kept := {}
	for key: StringName in [&"phase", &"deadline", &"anchor", &"completed", &"received", &"revealed", &"repaired"]:
		kept[key] = network.dispatch.quota.get(key)
	Engine.set_meta(RUN, {"station": id, "time": network.now(), "quota": kept, "records": network.records})
	controls.restart()


func _listen(index: int) -> void:
	if index < network.list.size(): _tune(network.list[index])


## Goes through the ordinary signals in range, nearest first.
func _listen_ordinary() -> void:
	var antenna: SurveyAntenna = rv.get_node("SurveyAntenna")
	var from := Vector2(antenna.global_position.x, antenna.global_position.z)
	var signals := antenna._sources.filter(func(source: Dictionary) -> bool: return source.has("bulletin") and from.distance_to(source.point) < SignalSurvey.RANGE)
	signals.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return from.distance_to(a.point) < from.distance_to(b.point))
	if signals.is_empty(): return
	_ordinary = (_ordinary + 1) % signals.size()
	_tune(signals[_ordinary])


func _segment() -> SignalSchedule.Segment:
	return rv.get_node("SurveyAntenna").programmes.now(rv.get_node("DashTablet").monitor.heard, network)


## Moves the receiver's clock, and with it every signal.
func _skip() -> void:
	var segment := _segment()
	if segment != null and is_finite(segment.ends): rv.get_node("SurveyAntenna").programmes.clock = segment.ends


func _play(kind: SignalSchedule.Kind) -> void:
	var programmes: SignalProgrammes = rv.get_node("SurveyAntenna").programmes
	var id: String = rv.get_node("DashTablet").monitor.heard
	if id.is_empty(): return
	if kind == SignalSchedule.Kind.GAP:
		for step in 4: if _segment() != null and _segment().kind != kind: _skip()
	elif kind != SignalSchedule.Kind.REPORT or network.broadcasting(id):
		programmes.play(id, kind).begin(programmes.clock, 1 if kind == SignalSchedule.Kind.MUSIC else 0)


func _heard() -> String:
	var id: String = rv.get_node("DashTablet").monitor.heard
	if id.is_empty(): return "nothing"
	if not network.code(id).is_empty(): return "station " + network.code(id)
	var bulletin: Dictionary = rv.get_node("SurveyAntenna").programmes.bulletins.get(id, {})
	return "ordinary signal, " + (SignalBulletins.Topic.keys()[bulletin.topic] if bulletin.has("topic") else SignalSchedule.Kind.keys()[bulletin.get("programme", 0)]).to_lower()


func _on_air() -> String:
	return _describe(_segment())


func _describe(segment: SignalSchedule.Segment) -> String:
	if segment == null: return "beacon only"
	var left: float = segment.ends - rv.get_node("SurveyAntenna").programmes.clock
	return "%s, %s" % [SignalSchedule.Kind.keys()[segment.kind].to_lower(), "%.0f s left" % left if is_finite(left) else "no end"]


## Aims the receiver at a list row or a source and puts it on the dash.
func _tune(row: Dictionary) -> void:
	var antenna: SurveyAntenna = rv.get_node("SurveyAntenna")
	var from := Vector2(antenna.global_position.x, antenna.global_position.z)
	antenna.survey.frequency = row.frequency
	antenna.survey.azimuth = wrapf(snappedf(rad_to_deg(Vector2.UP.angle_to(row.point - from)), 5.0), 0, 360)
	antenna.retune()
	var tablet: SurveyTablet = rv.get_node("DashTablet")
	if not tablet.listening(): tablet.toggle_audio()
	else: tablet.refresh()


## This station's rooms once they work: its real floors, or the instance the player is in.
func _inside() -> Node3D:
	for floors: StationFloors in get_tree().get_nodes_in_group(&"station_floors"):
		if floors.instance_id == site.id and floors.station != null: return floors
	var interior: PoiInterior = $PoiInstances.interior
	return interior if interior != null and interior.station != null else null


## Repairs a dark station on the way.
func _stand_at_port() -> void:
	var manager: PoiInstanceManager = $PoiInstances
	if network.need(site.id).get("power", false): network.offer(site.id, DispatchNetwork.rules().power_items[0])
	if _inside() == null and manager.interior == null:
		for found in get_tree().get_nodes_in_group("poi_entrances"):
			if found.get_meta("poi_id", "") == site.id: await manager.enter(player, found, site.id, found.get_meta("poi_seed"))
	if _inside() == null: return
	var room: DispatchRoom = _inside().station.room
	if room.abandoned: room.come_online()
	player.global_transform = Transform3D(room.port.global_basis.orthonormalized(), room.port.to_global(Vector3(0.1, 0.1, 1.9)))


func _give_mixed() -> void:
	var need := network.need(site.id)
	if not need.is_empty() and not need.power: _hand(need.item)
	_hand("Canned Food")
	player.add_item(ItemNames.WHEEL, false, "res://props/wheel.tscn")


func _give() -> void:
	var need := network.need(site.id)
	if need.is_empty(): return
	_hand(DispatchNetwork.rules().power_items[0] if need.power else need.item)


func _hand(item: String) -> void:
	for recipe in RecipeCatalog.all():
		if recipe.display_name != item: continue
		var scene: Item = load(recipe.scene_path).instantiate()
		player.add_item(item, scene.is_large, recipe.scene_path) # With its charge, unlike the bare inventory.
		scene.free()
	player.refresh_inventory()


func _set_remaining(seconds: float) -> void:
	network.dispatch.quota.deadline = network.now() + seconds
	network.dispatch.quota._set_phase(DispatchQuota.Phase.ON_TIME)


## Real seconds left until the final strike, at most a whole strike.
func _set_final(seconds: float) -> void:
	var rules := DispatchNetwork.rules()
	var left := minf(seconds / network.strike_length(), 1.0) * rules.strike_hours
	_set_remaining((left - rules.strike_hours - rules.warning_hours) * DispatchProfile.HOUR)


## Tries every segment on a station and an ordinary signal and prints what the tablet does.
func _tune_through() -> void:
	var antenna: SurveyAntenna = rv.get_node("SurveyAntenna")
	rv.get_node("DispatchSpeaker").set_enabled(false)
	await _expect(func() -> bool: return not antenna.frame.is_empty() and not antenna.programmes.bulletins.is_empty(), "the receiver finds its signals")
	for listen: Callable in [_listen_ordinary, _listen.bind(1), _listen.bind(2)]:
		listen.call()
		for name: String in SEGMENTS:
			_play(SEGMENTS[name])
			await get_tree().create_timer(SurveyMonitor.TAIL + 0.4).timeout
			var monitor: SurveyMonitor = rv.get_node("DashTablet").monitor
			print("RELAY_RADIO %s | %s | %s | playing=%s bus=%s" % [name, _heard(), _on_air(), monitor.voice != null and monitor.voice.playing, monitor.voice.bus if monitor.voice != null else &""])
		_skip()
	print("RELAY_RADIO_DONE")
	get_tree().quit()


## Sends one item by looking and pressing E, with a picture of the loaded port and of the item in the tube.
func _use_port() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES))
	await _expect(func() -> bool: return get_tree().get_nodes_in_group("poi_entrances").any(func(found: Node) -> bool: return found.get_meta("poi_id", "") == site.id), "the station streams in")
	await _expect(func() -> bool: return StationLayout.supports(plan) == (_inside() != null), "its rooms are ready")
	await _stand_at_port()
	_give()
	player._set_active_slot(1)
	player.interaction.set_control_hints_enabled(true)
	var room: DispatchRoom = _inside().station.room
	var mouth := room.port.to_global(DispatchRoom.MOUTH)
	await _expect(func() -> bool: return room.awake >= 1.0, "the station has power")
	await _press_at(mouth)
	await _expect(room.hatch_open, "E opens the hatch")
	await _press_at(mouth)
	await _expect(room.settled, "E puts the item in")
	player._toggle_flashlight() # The next item in the hand.
	await _shoot("port_loaded")
	await _press_at(room.leaf_control.to_global(Vector3(0.45, 0, 0.03)))
	await _expect(func() -> bool: return room.shipments.size() == 1 and room.shipments[0].time > 0.0, "E on the hatch sends it")
	room.set_process(false)
	room.shipments[0].time = DispatchRoom.FLIGHT * 0.53
	room.advance(0.0)
	player.global_transform = room.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0.2))
	await _aim_at(room.run.to_global(room.run.at(0.53 * room.run.length).origin))
	await _shoot("port_tube")
	print("RELAY_PORT_DONE")
	get_tree().quit()


func _press_at(target: Vector3) -> void:
	await _aim_at(target)
	Input.action_press("interact")
	for i in 3: await get_tree().physics_frame
	Input.action_release("interact")
	for i in 3: await get_tree().physics_frame


func _aim_at(target: Vector3) -> void:
	var way: Vector3 = target - player.camera.global_position
	player.rotation.y = atan2(-way.x, -way.z)
	await get_tree().physics_frame
	way = player.camera.global_position.direction_to(target)
	player.camera.rotation.x = asin(way.y)
	for i in 3: await get_tree().physics_frame


# Walks the loop by itself and leaves pictures of each step.


func _walk() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES))
	var screen: DispatchScreen = rv.get_node("DispatchScreen")
	await _expect(func() -> bool: return screen.powered and screen.page.rows.size() > 0, "the RV screen shows the list")
	var before: String = network.list[0].id
	await _look(screen.to_global(Vector3(0.05, 0.02, 0.95)), screen.global_position, "rv_screen")
	var manager: PoiInstanceManager = $PoiInstances
	await _expect(func() -> bool:
		for found in get_tree().get_nodes_in_group("poi_entrances"):
			if found.get_meta("poi_id", "") == site.id: building = found
		return building != null and building.has_node("Visuals/AntennaTower"), "the station streams in")
	await _expect(func() -> bool: return not $WorldGenerator.building and $WorldGenerator.active_chunks.all(func(entry: Dictionary) -> bool: return entry.node.navigation_ready), "the terrain settles")
	await get_tree().create_timer(2.0).timeout
	var view: Vector3 = site.building * Vector3(plan.access_point.x + 9.0, 2.2, plan.depth * 0.5 + 24.0)
	view.y = maxf(view.y, $WorldGenerator.field.height_at(view.x, view.z) + 1.7)
	await _look(view, site.building * Vector3(plan.access_point.x, 5.5, plan.depth * 0.5), "outside")
	view = site.building * Vector3(plan.access_point.x + 16.0, 3.0, plan.depth * 0.5 + 34.0)
	await _look(view, site.building * Vector3(plan.access_point.x, 14.0, plan.depth * 0.5), "code")
	if not StationLayout.supports(plan): await manager.enter(player, building, site.id, building.get_meta("poi_seed"))
	await _expect(func() -> bool: return _inside() != null, "the interior opens with its station")
	var room: DispatchRoom = _inside().station.room
	var outside := player.global_transform
	var middle := room.room.global_transform
	player.global_transform = middle * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 1.6))
	player._set_active_slot(0)
	player._toggle_flashlight()
	await _shoot("room_before")
	player._toggle_flashlight()
	_give()
	player._set_active_slot(1)
	var needed := network.need(site.id)
	print("RELAY_RUN need ", needed)
	if needed.power: room.socket_control.interact(player)
	else: await Port.send(get_tree(), room, player)
	await _expect(func() -> bool: return room.awake >= 1.0 and room.shipments.is_empty(), "the station answers")
	await get_tree().create_timer(1.0).timeout
	await _shoot("room_after")
	await _expect(func() -> bool: return network.broadcasting(site.id) if needed.power else network.completed(site.id), "the repair or delivery counts")
	await get_tree().create_timer(6.0).timeout
	player.global_transform = _inside().rooms[1 if manager.interior != null else 0].global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 0))
	await _shoot("hall_after")
	var programmes: SignalProgrammes = rv.get_node("SurveyAntenna").programmes
	var indoors := manager.interior == null or programmes.now(site.id, network) == null
	if manager.interior != null: await manager.leave()
	else: player.global_transform = outside
	if needed.power:
		var opening := func() -> bool: return programmes.now(site.id, network) != null and programmes.now(site.id, network).index == 0
		await _expect(func() -> bool: return indoors and opening.call(), "a repaired station starts its programme once the player is outside")
		print("RELAY_RUN programme %s at %.1f s" % [_describe(programmes.now(site.id, network)), programmes.clock])
	await _expect(func() -> bool: return not network.list.is_empty() and network.list.all(func(row: Dictionary) -> bool: return row.id != site.id or needed.power and not row.power), "the list moves on")
	print("RELAY_RUN list ", before, " -> ", network.list.map(func(row: Dictionary) -> String: return row.code), " quota ", network.quota_text())
	await get_tree().create_timer(1.0).timeout
	await _look(screen.to_global(Vector3(0.05, 0.02, 0.95)), screen.global_position, "rv_screen_after")
	print("RELAY_RUN_DONE")
	get_tree().quit()


func _expect(condition: Callable, what: String) -> void:
	if await Wait.until(get_tree(), condition, 90000, true): return
	push_error("FAIL: expected that " + what)
	get_tree().quit(1)


func _look(from: Vector3, to: Vector3, shot: String) -> void:
	var camera := Camera3D.new()
	camera.near = 0.025
	add_child(camera)
	camera.look_at_from_position(from, to)
	camera.make_current()
	await _shoot(shot)
	camera.free()
	player.camera.make_current()


func _shoot(shot: String) -> void:
	for i in 40: await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_window().get_texture().get_image().save_png(CAPTURES + shot + ".png")
	print("CAPTURE: ", shot)
