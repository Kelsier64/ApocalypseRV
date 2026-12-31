extends "res://world/world_base.gd"
## The ten-minute demo: wake on the print bed down the road from a station that has had its delivery, search it and
## the bunker below, craft a battery, drive to a dead station under the strike, walk in from the end of its road, light it, send the
## supply it asks for or leave without, and lose the body to the giant on the way back.
## The world, the strike and its game over are the game's own. This scene only sets the stage:
## the remains, everything the player needs and the Raker that comes out of the room next door once
## they take any of it, the deadline and the giant.
## dispatch_demo_playground.tscn opens it from the main menu, and it ends on the game's own failure screen.
const GiantEntrance := preload("res://tests/playgrounds/support/giant_entrance.gd")
const Gallery := preload("support/gallery_capture.gd")
const DemoProfile := preload("res://tests/playgrounds/support/dispatch_demo_profile.gd")
const OpenSites := preload("res://tests/support/open_sites.gd")
const Placement := preload("res://world/instances/interior_content_placement.gd")
const WAKE := "Wake on the print bed"
const DRIVE := "Battery ready, before the drive"
const WALK := "At the end of the road"
const LIT := "Station supplied"
const SCENARIOS: PackedStringArray = [WAKE, DRIVE, WALK, LIT]
const CAPTURES := "res://.godot/dispatch-demo-captures/"
## Picked by hand: the seed puts HOME on the air over a bunker, STATION dead and truthfully listed, asking for
## one roll of tape once repaired, and 1.3 km of road between the ends of their roads.
const SEED := 2
const HOME := "region:2,3:slot:relay"
const STATION := "region:2,2:slot:relay"
const RELAY_REPAIR := preload("res://assets/audio/dispatch_speaker/relay_k7_repair.wav") ## Names STATION. The demo's vehicle works.
const RELAY_REPAIR_TEXT := "Relay K7 repair required."
const SERVED: Array[String] = [HOME, "region:3,3:slot:relay"] ## The second is nearer than STATION, on the other road.
const WITNESS := "region:3,2:slot:relay" ## Its road is where the staged first bearing was taken: far to the side, so the next one crosses it well.
const SECTOR := 30.0 ## Of the staged first bearing and the Esc menu's shortcut.
const STAIRS := HOME + ":stairs"
const BUNKER := HOME + ":bunker"
## The bunker the rooms below were picked in. Held here, so a change to the relay buildings never swaps it.
## Three floors: the remains, the flood and the loot are on the second. The third is extra, for a player who looks
## around: the seed's own Overprint sleeps in the fourth room there, and a Barrel Man waits at the far end.
const BUNKER_SEED := 6326
## A real minute is 72 in the game. held_dusk_clock.gd keeps the sky at dusk, so the giant never arrives in the dark.
const HOURS := {WAKE: 9, DRIVE: 14, WALK: 16, LIT: 17}
const STEADY_SPEED := 10.0 ## m/s from which a round rarely hits. Two hits kill the engine.
const SOCKET_HEALTH := 100000.0 ## The strike must not take the battery the reprint needs.
const BODIES := 3 ## Reprints the RV can pay for at the start.
const BATTERY := "res://props/battery.tscn"
const SUPPLY := "res://props/repair/duct_tape.tscn"
const TELEPHONE := "res://props/scavenge_loot/field_telephone.tscn"
const CAR_BATTERY := "res://props/scavenge_loot/corroded_car_battery.tscn"
## All of it lies in one bunker room. The second roll may go to a repair on the way.
const KEY_LOOT: Array[String] = [TELEPHONE, CAR_BATTERY, SUPPLY, SUPPLY]
const TELEPHONE_SHORT := 2 ## Electronic scrap the battery needs beyond the least a telephone gives.
const TORCH := "res://props/flashlight.tscn"
## The way down to the loot leads through these in this order.
const REMAINS_ROOM := "r002"
const FLOOD_ROOM := "r003"
const LOOT_ROOM := "r020" ## Deep enough that a full sprint runs dry about at the way out.
const BARREL_ROOM := "r028" ## The room of the third floor farthest from the door.
const LOOT_DOOR_ROOM := "r009" ## Between the loot room and the flood.
const RAKER_DEN_ROOM := "r015" ## A dead end behind the passage west of the flood.
## The Raker sleeps here (in the bunker) from the start, by the game's own rules: out of sight from the way to the loot,
## and too far from it to hear a sprint.
const RAKER_DEN := Vector3(-16.4, -4.5, 9.4)
const RAKER_DOOR := Vector3(-14.9, -4.5, 12.0) ## Its way out, which it faces.
## A player on the way back with any of the loot calls it from here (in the bunker), just before the door to the flood.
const RAKER_CUE := AABB(Vector3(0.1, -5.0, 8.5), Vector3(3.8, 3.0, 5.3))
## It comes out of the passage to here, across the flood from that door. The way out is on the north side, clear of it.
const RAKER_SPOT := Vector3(-7.6, -4.5, 12.0)
const RAKER_STRIDE := 5.5 ## m/s on the way there, so it is out before a player who just walks on has left the flood.
const RAKER_WALK := 60.0 ## Seconds at most that it keeps trying to get there.
const RAKER_STARE := 2.5 ## Seconds at most that it waits, awake, for a player who stays out of the flood.
const RAKER_CATCH_UP := 8.5 ## m/s when the player is far ahead, just above their sprint. Close by it keeps the game's own pace.
const RAKER_PACE_GAP := Vector2(5.0, 10.0) ## Metres to the player between the game's own pace and the catch-up.
const RAKER_HEEL := 5.2 ## m/s right behind a player who keeps running: a little over their pace once out of breath.
const RAKER_HEEL_GAP := Vector2(3.0, 5.0) ## Metres to the player between that and the game's own pace.
const RUNNING := 4.0 ## m/s of a player who has not slowed down. Below it the Raker comes on at full pace.
const SLAM_GAP := 20.0 ## It hits the door behind a player who got out with it no farther than this.
const SLAM_SOUND := preload("res://assets/audio/events/rv/crash_medium.tres")
const QUOTA_HOURS := 10.0
const HELD_HOURS := 1.0 ## The deadline waits here until the RV leaves.
const WARNING_SECONDS := 18.0
const STRIKE_MINUTES := 5.0
const LEAVE := 200.0 ## Metres the RV gets away from that stretch before the quota runs out.
const ROAD_END := 45.0 ## Metres from the way between the dead station's road end and its door within which a player on foot has arrived.
const ROUTE_WIDTH := 8.0 ## Metres from the middle of that road within which no Barrel Man waits.
const GIANT_DELAY := 1.0 ## Seconds after leaving the lit station, with or without the delivery. Its melody is already there.
const ANNOUNCE := 1.0 ## Seconds with open eyes before the supervisor names STATION.
const DEMO_OUTSIDE_LEAD := 2.0 ## Time to see the clear morning from outside before the RV is hit.

enum Hint { NONE, APPROACH, DOOR, DESCEND, SALVAGE, FOUND_BATTERY, FOUND_TELEPHONE, SALVAGE_COMPLETE,
	RECYCLE, CRAFT, TAKE_BATTERY, RADAR, PROCEED, ON_FOOT, POWER, TAPE, RETURN }
const ORDER_REPEAT := 45.0 ## Seconds without progress before a reminder.
const HOME_DOOR_RANGE := 12.0 ## Metres from the first station's door that count as arriving.
const RECYCLE_ORDER_RANGE := 10.0 ## Metres from the RV for the recycler order to be heard outdoors.
const DRIVING_OFF := 2.0 ## m/s
const MOVEMENT_LESSON_DISTANCE := 3.0
const DIRECTIONS := ["north", "northeast", "east", "southeast", "south", "southwest", "west", "northwest"]

enum Step { WAKE, STATION, SEARCH, CHASED, CRAFT, DRIVE, WALK, REPAIR, DELIVER, RETURN, REPRINT, OVER }
var step := Step.WAKE
var home: SitePlan
var home_grounds: RelayGrounds
var station: SitePlan
var grounds: RelayGrounds
var path := PackedVector2Array() ## The road from the first station to the dead one.
var network: DispatchNetwork
var manager: PoiInstanceManager
var player: CharacterBody3D
var rv: Chassis
var giant: SlenderSpeaker
var entrance: GiantEntrance ## How the giant comes out of the fog and finds the player.
var raker: Raker
var loot: Array[Item] = []
var times: Dictionary[Step, float] = {}
var running := false
var elapsed := 0.0
var departed := false
var _staged := false
var _home_visit: PoiInterior ## The visit already cleared of what belongs in the bunker.
var _bunker: PoiInterior ## The visit whose loot and monsters are bound.
var _loot_ids: Array[String] = [] ## The bunker holds more of the same kinds.
var _stare := 0.0
var _called := false ## The Raker has been sent out of its den, blind until it hunts.
var _hunting := false ## The Raker always knows where the player is.
var _chase_gap := INF ## Metres between the two when the player last was in the bunker.
var _slammed := false
var _outside := 0.0
var _giant_retry := 0.0
var _curtain := CanvasLayer.new()
var _console := DeathConsole.new()
var _status := ""
var _sweep := 0.0
static var hazards := false ## Kept through a restart.
static var hints := true ## Kept through a restart.
var _hint := Hint.NONE ## What the player needs next, shown or not.
var _hint_age := 0.0
var _hint_repeated := false
var _hint_voice_pending := false
var _hint_requested := false
var _hint_drove_off := false
var _chased_to_exit := false ## The Raker stays below while the player climbs out.
var _announced := false
var _nearest := INF ## Closest the player has been to the current order's destination.
var _hint_step := Step.WAKE
var _salvaged: Dictionary[String, bool] = {} ## The battery's materials the player has carried, by scene.
var _had_battery := false
var _printed_battery := false
var _walked := 0.0
var _used_flashlight := false
var _captured_reminders: Array[String] = []
var _captured_cab_captions: Dictionary[String, String] = {}


class StagedInterior extends PoiInterior:
	func build(seed_value: int, saved: Dictionary = {}) -> bool:
		return await super(BUNKER_SEED if instance_id == BUNKER else seed_value, saved)

	## The fixed seed keeps its normal encounter rolls on every difficulty.
	func monster_spawn_chance(base: float) -> float:
		return base if instance_id == BUNKER else super(base)

	func overprint_starts_awake() -> bool:
		return instance_id != BUNKER and super()


## Before the title holds the world's nodes, so it holds the ones that stay.
func _notification(what: int) -> void:
	if what != NOTIFICATION_SCENE_INSTANTIATED: return
	# The starter RV has neither a recycler nor a print bed.
	var starter := $NewRv
	var place := starter.get_index()
	remove_child(starter)
	starter.free()
	var equipped := preload("res://rv/new_rv.tscn").instantiate()
	add_child(equipped)
	move_child(equipped, place)
	for path in ["StartRun", "WhiteApparitionEncounter", "BlackApparitionEncounter", "CrawlerEncounter"]:
		var node := get_node_or_null(path)
		if node == null: continue
		remove_child(node)
		node.free()


func _enter_tree() -> void:
	$WorldGenerator.profile = DemoProfile.new()
	super._enter_tree()
	# This scene's own copy, so the shorter countdown never reaches another world.
	var rules: DispatchProfile = DispatchNetwork.rules().duplicate()
	DispatchNetwork._rules = rules
	var pace: float = DispatchProfile.DAY / ($WorldClock.day_length_minutes * 60.0)
	rules.warning_hours = WARNING_SECONDS * pace / DispatchProfile.HOUR
	rules.strike_hours = STRIKE_MINUTES * 60.0 * pace / DispatchProfile.HOUR
	rules.drive_hit_speed = STEADY_SPEED
	rules.list_size = 1 # The supervisor names the next station only.
	rules.coverage_radius = 0.0 # The giant takes the player right outside a station on the air.
	rules.giant_chance = 0.0 # The supervisor does not give the staged giant away.
	rules.unlock_every = SERVED.size() + 2 # Those already served must not open a recipe halfway through.
	var generator := $WorldGenerator
	var field := WorldField.new(SEED, generator.profile)
	home = _site(field, HOME)
	home_grounds = field.grounds(home)
	station = _site(field, STATION)
	grounds = field.grounds(station)
	path = _route(field, home.connection, station.connection)
	if path.size() < 2: push_error("FAIL: no road between the stations")
	generator.world_seed = SEED
	var at_station := PlaygroundControls.scenario(WAKE) in [WALK, LIT]
	var park := _ground(field, _park(), 1.8)
	var facing := -Vector3(home.front.x, 0, home.front.y)
	if PlaygroundControls.scenario(WAKE) == DRIVE: facing = -facing # Turned around by now.
	if at_station:
		facing = -Vector3(station.front.x, 0, station.front.y)
		park = _ground(field, station.parking, 1.8)
	$NewRv.transform = Transform3D(Basis.looking_at(facing), park)
	$Player.transform = Transform3D(Basis.looking_at(facing), park + facing.cross(Vector3.UP) * 5.0)
	if PlaygroundControls.scenario(WAKE) == LIT:
		var door := grounds.world(grounds.door + Vector2(0, 14))
		$Player.transform = Transform3D(Basis.looking_at(Vector3(station.front.x, 0, station.front.y)), _ground(field, door, 0.6))
	var around := AABB($NewRv.position, Vector3.ZERO).expand($Player.position)
	generator.restore_keys.assign(ChunkLayout.new().covering(around, generator.profile, 1))
	# The only giant is the staged one.
	for x in range(-6, 7):
		for y in range(-6, 7): generator.generated_giant_segments.append(Vector2i(x, y))


func _exit_tree() -> void:
	DispatchNetwork._rules = null
	get_node("/root/GameSettings").set_temporary_master_mute(self, false)
	super._exit_tree()


func _ready() -> void:
	super._ready()
	if Gallery.active(): Gallery.prepare(get_window())
	get_window().title = "ApocalypseRV - Dispatch Demo"
	player = $Player
	player.drop_backpack_on_death = true
	player.health_bar.feed.accept_dispatch_notices = false
	player.interaction.set_control_hints_enabled(true)
	player.interaction.demo_key_hints = _key_hints
	rv = $NewRv/Chassis
	var bed: CraftingStation = rv.get_node("CraftingStation")
	bed.job_delivered.connect(func(_id: String, item: Item) -> void:
		if DispatchNetwork.powers(item.item_name): _printed_battery = true)
	rv.get_node("TabletScreen").prepare_terminal = _prepare_terminal
	network = $DispatchNetwork
	network.roof_horns = false # They would talk over the giant's melody outside the lit station.
	manager = $PoiInstances
	manager.show_transition_progress = false
	manager.interior_factory = func() -> PoiInterior: return StagedInterior.new()
	var clock: WorldClock = $WorldClock
	clock.weather_running = false
	clock.set_time(1, HOURS[PlaygroundControls.scenario(WAKE)])
	clock.weather.set_weather(Vector3(0, 0, WorldWeather.FOG_HEAVY if PlaygroundControls.scenario(WAKE) == LIT else WorldWeather.FOG_LIGHT), true)
	_build_curtain()
	if not OS.has_feature("demo"): _add_controls() # The exported demo has no test controls.
	if $WorldGenerator.gradual_opening: # The title covers the loading and calls the rest.
		_curtain.hide()
		return
	if not await wait_for_play(): return
	await stage()
	wake()


## Everything that takes time, before the player can see it.
func stage() -> void:
	await _until(func() -> bool: return network.dispatch != null and not network.list.is_empty(), 30.0)
	for i in 60: await get_tree().physics_frame
	_stock()
	_open_quota()
	await _log_first_bearing()


func wake() -> void:
	var scenario := PlaygroundControls.scenario(WAKE)
	running = true
	match scenario:
		WAKE, DRIVE:
			_wake_on_bed()
			if scenario == DRIVE:
				_give(BATTERY)
				_give(SUPPLY)
			_enter(Step.WAKE if scenario == WAKE else Step.CRAFT)
			_announce_station(player.recovery.WAKE_SECONDS + ANNOUNCE, scenario == WAKE)
		WALK:
			_announce_station()
			_give(BATTERY)
			_give(SUPPLY)
			_depart()
			_enter(Step.WALK)
		LIT:
			_announce_station()
			departed = true
			network.offer(station.id, ItemNames.BATTERY)
			network.offer(station.id, network.need(station.id).item)
			_enter(Step.RETURN)
	_curtain.hide()
	_console.stop()
	print("DISPATCH_DEMO_READY ", scenario, " materials=", rv.storage.items, " power=", rv.current_power)
	if Gallery.active(): await _gallery_shot(Gallery.option("gallery-shot"))
	elif "--capture" in OS.get_cmdline_user_args(): await _walk()


func _add_controls() -> void:
	var controls := PlaygroundControls.new()
	add_child(controls)
	controls.section("Demo")
	controls.buttons([["Restart from the beginning", controls.restart.bind(WAKE)], ["Restart this checkpoint", controls.restart]])
	controls.buttons([["Give key materials", _give_loot], ["Give finished battery", _give.bind(BATTERY)], ["Give the station's supply", _give.bind(SUPPLY)], ["Give flashlight", _give.bind(TORCH)]])
	controls.readout("Last item", func() -> String: return _status)
	controls.section("Checkpoints")
	var current := PlaygroundControls.scenario(WAKE)
	var entries: Array = []
	for scenario in SCENARIOS: entries.append([("> " + scenario) if scenario == current else scenario, controls.restart.bind(scenario)])
	controls.buttons(entries)
	controls.section("Pacing")
	controls.readout("Step", func() -> String: return Step.keys()[step].capitalize())
	controls.readout("Elapsed", func() -> String: return _clock(elapsed))
	controls.readout("Steps reached", _reached)
	controls.readout("Quota", network.quota_text)
	controls.button("Run the quota out now", _depart)
	controls.slider("Strike minutes", 2.0, 8.0, 0.5, STRIKE_MINUTES, func(value: float) -> void:
		DispatchNetwork.rules().strike_hours = value * 60.0 * network._pace() / DispatchProfile.HOUR)
	controls.section("Hints")
	controls.toggle("Supervisor orders", hints, func(on: bool) -> void: hints = on)
	controls.button("Give the current order now", func() -> void: _hint_requested = true)
	controls.readout("Current order", func() -> String: return Hint.keys()[_hint].capitalize())
	controls.section("Walk to a station")
	var look: WorldAtmosphereProfile = $WorldClock.atmosphere
	controls.slider("Mist up close", 0.0, 0.08, 0.005, look.lit_mist_station_density, func(value: float) -> void: look.lit_mist_station_density = value)
	controls.section("Route")
	controls.toggle("Spike strips, wrecks and the Barrel Man on the road (after a restart)", hazards, func(on: bool) -> void: hazards = on)
	controls.button("Bring the giant now", func() -> void: _bring_giant())
	controls.note("Fixed seed. Light fog, dense once the station is lit. The RV's battery does not run down. The bunker's own Raker, apparitions and batteries and the crawler are removed. Its Overprint sleeps on the third floor and follows its own rules. The strike and its game over are the game's own.")


## ---- Stage

func _site(field: WorldField, id: String) -> SitePlan:
	var key: Vector2i
	var xy := id.split(":")[1].split(",")
	key = Vector2i(xy[0].to_int(), xy[1].to_int())
	if id.ends_with(":relay"): return field.locations.relay(field.regions.plan(key))
	for plan: SitePlan in field.locations.plan(key):
		if plan.id == id: return plan
	push_error("FAIL: seed %d has no site %s" % [SEED, id])
	return null


func _ground(field: WorldField, at: Vector2, above: float) -> Vector3:
	return Vector3(at.x, field.height_at(at.x, at.y) + above, at.y)


## Where the RV starts: on the turnaround at the end of the first station's road.
func _park() -> Vector2:
	return home.parking


## Metres from the way between that place and the station's turning court.
func _off_approach(at: Vector3) -> float:
	var point := Vector2(at.x, at.z)
	return point.distance_to(Geometry2D.get_closest_point_to_segment(point, _park(), home_grounds.world(home_grounds.court)))


## Along the roads.
func _route(field: WorldField, from: Vector2, to: Vector2) -> PackedVector2Array:
	const JOIN := 9.0
	var star := AStar2D.new()
	var cells: Dictionary[Vector2i, PackedInt32Array] = {}
	var next := 0
	for road in field.locations.roads_in(Rect2(from, Vector2.ZERO).expand(to).grow(500.0)):
		var last := -1
		for point in road.points:
			star.add_point(next, point)
			if last >= 0: star.connect_points(last, next)
			last = next
			var cell := Vector2i((point / JOIN).floor())
			for x in range(-1, 2):
				for y in range(-1, 2):
					for other in cells.get(cell + Vector2i(x, y), PackedInt32Array()):
						if star.get_point_position(other).distance_to(point) < JOIN: star.connect_points(other, next)
			var held: PackedInt32Array = cells.get(cell, PackedInt32Array())
			held.append(next)
			cells[cell] = held
			next += 1
	if next == 0: return PackedVector2Array()
	return star.get_point_path(star.get_closest_point(from), star.get_closest_point(to))


## The bodies are for the reprints the game orders itself; the battery lacks only what the bunker holds.
func _stock() -> void:
	var stock: Dictionary = {}
	var body: Dictionary = RecipeCatalog.find("printed_player").costs
	for item: String in body: stock[item] = body[item] * BODIES
	stock[ItemNames.METAL_PARTS] = stock.get(ItemNames.METAL_PARTS, 0) + RecipeCatalog.find("battery").costs[ItemNames.METAL_PARTS]
	stock[ItemNames.ELECTRONIC_SCRAP] = stock.get(ItemNames.ELECTRONIC_SCRAP, 0) + TELEPHONE_SHORT
	if not rv.deposit_materials(stock): push_error("FAIL: the RV cannot hold the starting materials")
	rv.add_fuel(rv.max_fuel)
	rv.current_power = rv.max_power
	rv.unlimited_power = true # Parked devices empty a full battery in under five minutes, before the last print.
	player.inventory.active_slot = 1 # Wake empty-handed: slots fill from the first, so the flashlight waits in slot 1.
	_give(TORCH)
	_socket().max_health = SOCKET_HEALTH
	_socket().current_health = SOCKET_HEALTH


func _socket() -> BatterySocket:
	return rv.get_node("BatterySocket")


## The last scene needs a body, also after the player spent the materials or took the battery to the station.
func _ready_the_bed() -> void:
	if _socket().installed_battery == null: _socket().installed_battery = BatteryState.new()
	var short: Dictionary = {}
	var costs: Dictionary = RecipeCatalog.find("printed_player").costs
	for item: String in costs:
		var missing: int = costs[item] - int(rv.storage.items.get(item, 0))
		if missing > 0: short[item] = missing
	if not short.is_empty(): rv.deposit_materials(short)
	var reason: String = rv.get_node("CraftingStation").craft_rejection_reason("printed_player")
	if not reason.is_empty(): push_error("FAIL: no body can be printed: " + reason)


func _open_quota() -> void:
	var quota := network.dispatch.quota
	for id in SERVED: quota.completed[id] = true # So the battery is no use here either.
	quota.phase = DispatchQuota.Phase.ON_TIME # Without the opening notice, which counts in days.
	quota.deadline = network.now() + QUOTA_HOURS * DispatchProfile.HOUR
	player.health_bar.feed.lines.clear()


## The last body left the receiver tuned to the station and aimed from the previous survey point.
## The player turns it from the yard and logs the second bearing.
func _log_first_bearing() -> void:
	var antenna: SurveyAntenna = rv.get_node("SurveyAntenna")
	# The receiver starts a new survey once it knows the world.
	if not await _until(func() -> bool: return antenna.powered and not antenna.frame.is_empty(), 30.0):
		push_error("FAIL: the survey receiver never came on")
		return
	var from := _site($WorldGenerator.field, WITNESS).connection
	var survey := antenna.survey
	survey.frequency = network.station(station.id).frequency
	survey.width = SECTOR
	survey.azimuth = _azimuth(from)
	survey.sample(antenna._sources.filter(func(source: Dictionary) -> bool: return source.id == STATION), from, 0.0, antenna.frame.stamp)
	if not survey.log_bearing(): push_error("FAIL: no first bearing on the station")
	antenna.retune()
	var tablet: SurveyTablet = rv.get_node("DashTablet")
	tablet.refresh()


## Only once the player can hear it: the title mutes the world while it loads, and waking muffles it.
func _announce_station(delay := 0.0, brief := false) -> void:
	if delay > 0.0: await get_tree().create_timer(delay, false).timeout
	if brief: # In place of the news about the station, which the order on screen gives.
		network._filed[station.id] = true
		var cab := rv.get_node_or_null("DispatchSpeaker") as DispatchSpeaker
		if cab != null: cab.play_briefing(OpeningBriefing.record_with_repair(RELAY_REPAIR, RELAY_REPAIR_TEXT))
	network._relist()
	_announced = true


func _depart() -> void:
	if departed: return
	departed = true
	network.dispatch.quota.deadline = network.now()
	_enter(Step.DRIVE)


## The same handover the game makes when a print finishes.
func _wake_on_bed() -> void:
	var bed: CraftingStation = rv.get_node("CraftingStation")
	var body := bed._spawn_item(PrintedPlayerBody.SCENE, {}, 0.0, false, 0, 0) as PrintedPlayerBody
	if body == null: body = bed._spawn_item(PrintedPlayerBody.SCENE, {}, 0.0, true, 0, 0) as PrintedPlayerBody
	if body == null:
		push_error("FAIL: no room on the print bed: " + bed.last_error)
		return
	var target := body.controller_pose(player)
	var nozzle: Vector3 = (bed.get_node("Details/Gantry/Carriage/Head") as Node3D).global_position
	body.collision_layer = 0
	body.collision_mask = 0
	body.hide()
	player.global_transform = target
	player._finish_respawn(body.crouching)
	body.attach_controller_to_floor(player, target, body.linear_velocity)
	var direction: Vector3 = nozzle - player.camera.global_position
	player.rotation.y = atan2(-direction.x, -direction.z)
	player.camera.rotation.x = clampf(atan2(direction.y, Vector2(direction.x, direction.z).length()), -0.85, 0.85)
	player.recovery.wake_pitch = player.camera.rotation.x
	player.recovery.waking_in_printed_body = true
	player.reset_physics_interpolation()
	body.queue_free()


## Everything the player needs waits in the bunker: nothing up here powers a station, answers its demand or
## recycles into what the battery lacks. Coming back up rebuilds the station, so this runs on every visit.
func _strip_home(inside: PoiInterior) -> void:
	_home_visit = inside
	for item in inside.entities.get_children():
		if item is Item and _needed(item): item.queue_free()


func _needed(item: Item) -> bool:
	return item.scene_file_path == SUPPLY or DispatchNetwork.powers(item.item_name) \
		or item.scrap_yields.has(ItemNames.CHEMICALS) or item.scrap_yields.has(ItemNames.ELECTRONIC_SCRAP)


## Coming back down rebuilds the bunker, so the loot and the Raker are new nodes.
func _bind_bunker(inside: PoiInterior) -> void:
	if inside == _bunker: return
	_bunker = inside
	_hush(inside)
	loot.assign(inside.entities.get_children().filter(func(node: Node) -> bool: return node is Item and node.persistent_id in _loot_ids))
	var rakers := inside.entities.get_children().filter(func(node: Node) -> bool: return node is Raker)
	raker = rakers[0] if not rakers.is_empty() else null
	if raker == null: return
	if _hunting: _hunt()
	elif _called: _send_raker()


## Remains on the way in, the key loot behind the flooded room. The seed's own Overprint and upper Barrel Man stay
## where they are, off that way. The one on the third floor moves to its far end. No battery lies ready-made on any floor.
func _stage_bunker(inside: PoiInterior) -> void:
	_bunker = inside
	_hush(inside)
	for actor in inside.entities.get_children():
		if actor is BlackApparition or (actor is Monster and not actor is BarrelMan): actor.queue_free()
		elif actor is Item and DispatchNetwork.powers(actor.item_name): actor.queue_free()
	await get_tree().physics_frame
	var placement := _placement(inside)
	_lay_remains(inside, placement, _room(inside, REMAINS_ROOM))
	if not _place_loot(inside, placement, _room(inside, LOOT_ROOM)): push_error("FAIL: the key loot does not fit")
	_move_barrel_man(inside, placement, _room(inside, BARREL_ROOM))
	_lay_raker(inside)
	print("DISPATCH_DEMO_BUNKER barrel men=%s" % [_barrels(inside).map(func(actor: BarrelMan) -> String: return _room_at(inside, actor.global_position))])


## Only the player's own noise wakes the Overprint here, never a broadcast, a Barrel Man or the Raker.
func _hush(inside: PoiInterior) -> void:
	inside.facility.settings = inside.facility.settings.duplicate()
	for value: StringName in [&"speaker_loudness", &"knock_loudness", &"fall_loudness"]: inside.facility.settings.set(value, 0.0)
	inside.noise.rules = inside.noise.rules.duplicate()
	for value: StringName in [&"explosion_loudness", &"raker_loudness"]: inside.noise.rules.set(value, 0.0)


func _placement(inside: PoiInterior) -> Placement:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	return Placement.new(inside, rng)


func _room(inside: PoiInterior, id: String) -> int:
	var index := inside.rooms.find_custom(func(room: PoiRoom) -> bool: return str(room.name) == id)
	if index < 0: push_error("FAIL: the bunker has no room " + id)
	return index


func _room_at(inside: PoiInterior, point: Vector3) -> String:
	for i in inside.rooms.size():
		if inside.room_contains(i, point + Vector3.UP * 0.3): return str(inside.rooms[i].name)
	return ""


func _barrels(inside: PoiInterior) -> Array:
	return inside.entities.get_children().filter(func(node: Node) -> bool: return node is BarrelMan and not node.is_queued_for_deletion())


func _lay_remains(inside: PoiInterior, placement: Placement, index: int) -> void:
	var bounds := AABB(Vector3(-0.5, 0, -1.0), Vector3(1.0, 0.5, 2.0))
	var pose: Variant = placement.floor_pose(index, bounds, Vector3.ZERO, false)
	if pose == null:
		push_error("FAIL: the remains do not fit")
		return
	placement.reserve(pose, bounds)
	var remains: CorpseProp = load("res://props/corpse.tscn").instantiate()
	remains.kind = "player"
	remains.item_name = "Player remains"
	remains.body_state.sever(&"left_arm")
	inside.entities.add_child(remains)
	remains.scrap_yields[ItemNames.UNKNOWN_MATERIAL] = Vector2.ONE * CorpseProp.PLAYER_ANOMALOUS_YIELD
	remains.global_transform = pose * Transform3D(Basis(Vector3.RIGHT, -PI * 0.5), Vector3.UP * 0.35)


func _move_barrel_man(inside: PoiInterior, placement: Placement, index: int) -> void:
	var bounds := AABB(Vector3(-BarrelMan.BARREL_RADIUS, 0, -BarrelMan.BARREL_RADIUS), Vector3(BarrelMan.BARREL_RADIUS * 2.0, BarrelMan.STANDING_HEIGHT, BarrelMan.BARREL_RADIUS * 2.0))
	var pose: Variant = placement.floor_pose(index, bounds, Vector3.ZERO, true)
	var low := _barrels(inside).filter(func(actor: BarrelMan) -> bool: return inside.floor_at(actor.global_position) == 2)
	if pose == null or low.size() != 1:
		push_error("FAIL: the third floor's Barrel Man does not fit")
		return
	placement.reserve(pose, bounds)
	low[0].global_transform = pose
	low[0].reset_physics_interpolation()


func _place_loot(inside: PoiInterior, placement: Placement, index: int) -> bool:
	var placed: Array[Item] = []
	var poses: Array[Transform3D] = []
	for path in KEY_LOOT:
		var item: Item = load(path).instantiate()
		var pose: Variant = placement.item_pose(index, item, true)
		if pose == null:
			item.free()
			for other in placed: other.free()
			return false
		placement.reserve(pose, item.get_placement_bounds())
		placed.append(item)
		poses.append(pose)
	for i in placed.size():
		inside.entities.add_child(placed[i])
		placed[i].global_transform = poses[i]
	loot = placed
	_loot_ids.assign(placed.map(func(item: Item) -> String: return item.persistent_id))
	return true


func _lay_raker(inside: PoiInterior) -> void:
	raker = load("res://enemies/raker.tscn").instantiate()
	raker.position = RAKER_DEN
	var door := RAKER_DOOR - RAKER_DEN
	raker.rotation.y = atan2(-door.x, -door.z)
	raker.set_meta("bunker_actor_id", "demo:raker")
	BunkerContent.configure_monster(raker)
	inside.entities.add_child(raker)
	raker.configure_bunker_behavior(inside, _room(inside, RAKER_DEN_ROOM), -1, true)


## Blind, so it goes to its place and stands there.
func _send_raker() -> void:
	raker.move_speed = RAKER_STRIDE
	raker.requires_sight = true
	raker.detection_range = 0.0
	raker.bunker_behavior.post = _bunker.to_global(RAKER_SPOT)
	raker.bunker_behavior.summon(raker, raker.bunker_behavior.post, RAKER_WALK)


## Two flat tyres, a wreck or the seed's Barrel Man in the middle of the road would cost more time than the strike leaves.
func _clear_road(delta: float) -> void:
	_sweep -= delta
	if _sweep > 0.0 or hazards: return
	_sweep = 0.5
	for tile in $WorldGenerator.get_children():
		for node in tile.get_children():
			if node is TireSpikeStrip or str(node.name).begins_with("RoadWreck"): node.queue_free()
	# Those beside the route stay, and may run onto it.
	for actor in get_tree().get_nodes_in_group("monsters"):
		if not actor is BarrelMan or actor.has_meta(&"off_route") or not WorldEntities.same_world(actor, rv): continue
		if _off_route(actor.global_position) >= ROUTE_WIDTH: actor.set_meta(&"off_route", true)
		else:
			print("DISPATCH_DEMO_ROAD Barrel Man taken off the road at ", actor.global_position)
			actor.queue_free()


## Metres from the road between the two stations and from the one the player starts on.
func _off_route(at: Vector3) -> float:
	var point := Vector2(at.x, at.z)
	var best := _off_approach(at)
	for i in path.size() - 1: best = minf(best, Geometry2D.get_closest_point_to_segment(point, path[i], path[i + 1]).distance_to(point))
	return best


func _took_something() -> bool:
	return loot.size() < KEY_LOOT.size() or loot.any(func(item: Variant) -> bool: return not is_instance_valid(item) or item.is_queued_for_deletion())


## It never loses the player, or the chase would end at the first corner.
func _hunt() -> void:
	raker.requires_sight = false
	raker.detection_range = 80.0
	raker.lose_interest_range = 100.0


## It stares while the player stays out of the flood, and then stays on their heels.
func _drive_raker(delta: float) -> void:
	_chase_gap = raker.global_position.distance_to(player.global_position)
	_stare = _stare - delta if _room_at(_bunker, player.global_position) == LOOT_DOOR_ROOM else 0.0
	if _stare > 0.0 and raker.ai_state == Monster.State.CHASE: raker.alert_remaining = maxf(raker.alert_remaining, 0.1)
	var running_away := player.velocity.slide(Vector3.UP).length() > RUNNING
	var near := RAKER_HEEL if running_away else Raker.FOOT_PURSUIT_SPEED
	raker.pursuit_speed = lerpf(near, Raker.FOOT_PURSUIT_SPEED, smoothstep(RAKER_HEEL_GAP.x, RAKER_HEEL_GAP.y, _chase_gap)) \
		+ (RAKER_CATCH_UP - Raker.FOOT_PURSUIT_SPEED) * smoothstep(RAKER_PACE_GAP.x, RAKER_PACE_GAP.y, _chase_gap)


## Whether a Raker here is on the player's screen, clear of walls and furniture.
func _shows(at: Vector3) -> bool:
	var chest := at + Vector3.UP * 1.4
	if not player.camera.is_position_in_frustum(chest): return false
	var query := PhysicsRayQueryParameters3D.create(player.camera.global_position, chest, 1, [player.get_rid()])
	if is_instance_valid(raker): query.exclude += [raker.get_rid()]
	return player.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The player got out with it close behind: it runs into the shut door, and stays below.
func _slam_door(inside: PoiInterior) -> void:
	_slammed = true
	var sfx := get_node("/root/Sfx")
	var door: Node3D = inside.link_doors[&"bunker"]
	await get_tree().create_timer(clampf(_chase_gap / Raker.FOOT_PURSUIT_SPEED, 0.4, 2.0)).timeout
	if not is_instance_valid(door) or not sfx.play(SLAM_SOUND, door, Vector3.UP * 1.3): return
	print("DISPATCH_DEMO_SLAM %.0fm behind" % _chase_gap)
	await get_tree().create_timer(0.7).timeout
	if is_instance_valid(door): sfx.play(preload("res://assets/audio/events/raker/growl.tres"), door, Vector3.UP * 1.8, -8.0)


## Past the fog on the player's way back to the RV. The rest is the entrance's.
func _bring_giant() -> void:
	if is_instance_valid(giant) or manager.state != PoiInstanceManager.State.OUTDOOR: return
	var generator := $WorldGenerator
	var fog := PressureSpawns.effective_fog_end(self)
	if fog <= 0.0: fog = generator.visibility
	var way := (rv.global_position - player.global_position).slide(Vector3.UP)
	if way.length() < 30.0: way = -get_viewport().get_camera_3d().global_basis.z # Already at the RV.
	entrance = GiantEntrance.bring(WorldEntities.get_container(generator), generator.giant_navigation_map, player, way, fog)
	if entrance == null:
		_status = "No room for the giant yet"
		return
	giant = entrance.giant
	rv.engine_bay.fail_permanently()
	_status = "The giant is %.0f m away" % entrance.gap()


## ---- Run

func _process(delta: float) -> void:
	if not running or step == Step.OVER: return
	if step != Step.REPRINT: elapsed += delta
	if "--capture" in OS.get_cmdline_user_args(): _trace(delta)
	var quota := network.dispatch.quota if network.dispatch != null else null
	if quota == null: return
	if not departed:
		quota.deadline = maxf(quota.deadline, network.now() + HELD_HOURS * DispatchProfile.HOUR)
		if _off_approach(rv.global_position) > LEAVE: _depart()
	var inside := manager.interior if manager.state == PoiInstanceManager.State.INDOOR else null
	if inside != null and manager.active_id == HOME and inside != _home_visit:
		if step == Step.WAKE: _enter(Step.STATION)
		_strip_home(inside)
	if inside != null and manager.active_id == BUNKER:
		if _staged: _bind_bunker(inside)
		else:
			_staged = true
			if step <= Step.STATION: _enter(Step.SEARCH)
			_stage_bunker(inside)
	if inside != null and manager.active_id in [HOME, station.id]: _calm(inside)
	_follow_loot(inside)
	_clear_road(delta)
	if inside != null and inside == _bunker and _hunting and is_instance_valid(raker) and not raker.is_dead: _drive_raker(delta)
	elif inside == _bunker or manager.active_id.is_empty(): _chase_gap = INF
	if inside != null and manager.active_id == STAIRS and _chase_gap < SLAM_GAP and not _slammed: _slam_door(inside)
	if (step == Step.CHASED or (step == Step.SEARCH and not _loot_ids.is_empty() and _took_something())) and inside == null and manager.active_id.is_empty(): _enter(Step.CRAFT)
	if step == Step.DRIVE and not is_instance_valid(player.seated_in) and _at_road_end(): _enter(Step.WALK)
	if step < Step.REPAIR and network.broadcasting(station.id):
		_enter(Step.REPAIR)
		($WorldClock as WorldClock).weather.set_weather(Vector3(0, 0, WorldWeather.FOG_HEAVY), true) # It closes in while the player is inside and hides the giant until close by.
	if step in [Step.REPAIR, Step.RETURN] and network.completed(station.id) and not times.has(Step.DELIVER):
		_outside = 0.0
		_enter(Step.DELIVER)
	if step in [Step.REPAIR, Step.DELIVER] and manager.state == PoiInstanceManager.State.OUTDOOR and not player.is_player_dead:
		_ready_the_bed()
		_enter(Step.RETURN)
	if step == Step.RETURN:
		_outside += delta
		if _outside >= GIANT_DELAY and not is_instance_valid(giant) and manager.state == PoiInstanceManager.State.OUTDOOR and not player.is_player_dead:
			_giant_retry -= delta
			if _giant_retry <= 0.0:
				_giant_retry = 0.5 # The ground out there may still be streaming in.
				_bring_giant()
		_lead_giant()
		if player.is_player_dead:
			if is_instance_valid(giant): giant.quarry = null # The next body only hears it.
			_finish()
	_guide(delta)


## ---- Hints

func _guide(delta: float) -> void:
	var salvaged := _salvaged.size()
	for item: Dictionary in player.inventory.items:
		if DispatchNetwork.powers(item.name): _had_battery = true
		if item.scene_path in [CAR_BATTERY, TELEPHONE]: _salvaged[item.scene_path] = true
	if _walked < MOVEMENT_LESSON_DISTANCE and player.get_player_mode() == player.PlayerMode.NORMAL and not player.is_gameplay_input_blocked():
		if Input.get_vector("move_left", "move_right", "move_forward", "move_back").length_squared() > 0.0:
			_walked += player.velocity.slide(Vector3.UP).length() * delta
	if manager.active_id in [STAIRS, BUNKER] and player.held_item_node is Flashlight and player.held_item_node.switched_on:
		_used_flashlight = true
	var feed: Control = player.health_bar.feed
	var next := _next_hint() if _announced else Hint.NONE
	if next != _hint:
		_hint = next
		_nearest = INF
		_reset_hint()
		if _hint == Hint.NONE: feed.clear_order()
		else: feed.show_order(_hint_text(_hint))
		_hint_voice_pending = _hint != Hint.APPROACH and not _hint_voice(_hint).is_empty() # The briefing ends on it; only the repeat says it again.
	if manager.state == PoiInstanceManager.State.OUTDOOR or (is_instance_valid(raker) and raker.is_dead):
		_chased_to_exit = false
	elif manager.active_id == BUNKER and _hunting and is_instance_valid(raker):
		_chased_to_exit = true
	var giant_chase := manager.state == PoiInstanceManager.State.OUTDOOR and is_instance_valid(giant) \
		and (giant.phase == SlenderSpeaker.Phase.CHASE or giant.grab.has_player())
	feed.order_hidden = not hints or _chased_to_exit or giant_chase or player.is_player_dead
	if feed.order_hidden or _hint == Hint.NONE:
		_hint_requested = false
		return

	var gap := INF
	if manager.state == PoiInstanceManager.State.OUTDOOR:
		if _hint in [Hint.APPROACH, Hint.FOUND_BATTERY, Hint.FOUND_TELEPHONE]: gap = _door_gap(home_grounds)
		if _hint in [Hint.SALVAGE_COMPLETE, Hint.RETURN]: gap = player.global_position.distance_to(rv.global_position)
		if _hint in [Hint.PROCEED, Hint.ON_FOOT]: gap = _door_gap(grounds)
	var closer := gap < _nearest - 1.0
	var cab := rv.get_node_or_null("DispatchSpeaker") as DispatchSpeaker
	var briefing := _hint == Hint.APPROACH and cab != null and cab.speaking()
	if closer: _nearest = gap
	if closer or briefing or step != _hint_step or salvaged != _salvaged.size(): _hint_age = 0.0
	else: _hint_age += delta
	_hint_step = step
	var drove_off := _hint == Hint.RADAR and not _hint_drove_off and rv.linear_velocity.length() > DRIVING_OFF
	if drove_off: _hint_drove_off = true
	if _hint_requested or (not _hint_repeated and (_hint_age >= ORDER_REPEAT or drove_off)):
		_hint_voice_pending = not _hint_voice(_hint).is_empty()
		_hint_repeated = true
	_hint_requested = false
	if _hint_voice_pending: _speak_hint()


func _reset_hint() -> void:
	_hint_repeated = false
	_hint_voice_pending = false
	_hint_drove_off = false
	_hint_age = 0.0


func _speak_hint() -> void:
	var cab := rv.get_node_or_null("DispatchSpeaker") as DispatchSpeaker
	if cab == null or not cab.enabled or not cab.powered:
		_hint_voice_pending = false
	elif cab.network == network and cab.ready_for_reminder():
		_hint_voice_pending = false
		network.reminded.emit(PackedStringArray([_hint_voice(_hint)]))


func _door_gap(relay: RelayGrounds) -> float:
	return Vector2(player.global_position.x, player.global_position.z).distance_to(relay.world(relay.door))


func _at_road_end() -> bool:
	return station.walk_distance(Vector2(player.global_position.x, player.global_position.z)) < ROAD_END


## Read from the state of the world, so doing things in another order never leaves a wrong line up.
func _next_hint() -> Hint:
	if step >= Step.REPRINT: return Hint.NONE
	if step >= Step.DELIVER: return Hint.RETURN
	if step == Step.REPAIR: return Hint.TAPE
	if manager.active_id == station.id and manager.state == PoiInstanceManager.State.INDOOR: return Hint.POWER
	if step == Step.WALK or (step == Step.DRIVE and _at_road_end()): return Hint.ON_FOOT
	if _had_battery: return Hint.PROCEED if _located() else Hint.RADAR
	if _printed_battery: return Hint.TAKE_BATTERY
	var bed: CraftingStation = rv.get_node_or_null("CraftingStation")
	if bed != null and (bed.craft_rejection_reason("battery").is_empty() or bed.jobs.any(func(job: Dictionary) -> bool: return job.recipe == "battery")):
		return Hint.CRAFT
	if _salvaged.size() == 2:
		if manager.state == PoiInstanceManager.State.OUTDOOR and player.global_position.distance_to(rv.global_position) <= RECYCLE_ORDER_RANGE:
			return Hint.RECYCLE
		# Once the player reaches the recycler, keep its order while they move around it.
		return Hint.RECYCLE if _hint == Hint.RECYCLE else Hint.SALVAGE_COMPLETE
	if _salvaged.has(CAR_BATTERY): return Hint.FOUND_BATTERY
	if _salvaged.has(TELEPHONE): return Hint.FOUND_TELEPHONE
	if manager.active_id in [STAIRS, BUNKER]: return Hint.SALVAGE
	if manager.active_id == HOME: return Hint.DESCEND
	if _door_gap(home_grounds) <= HOME_DOOR_RANGE: return Hint.DOOR
	return Hint.APPROACH


func _located() -> bool:
	var antenna := rv.get_node_or_null("SurveyAntenna") as SurveyAntenna
	return antenna != null and antenna.survey.fixes.has(station.id)


func _prepare_terminal(ui: Node) -> void:
	if _hint == Hint.CRAFT:
		ui.select_recipe("battery")
		ui.select_page("crafting")


func _key_hints(seated: bool) -> Dictionary:
	if not running or step >= Step.REPRINT: return {}
	if seated:
		if step in [Step.DRIVE, Step.WALK] and _at_road_end():
			return {"S": "Brake"} if rv.linear_velocity.length() > 0.5 else {"E": "Leave seat"}
		if _had_battery and not _located() and rv.linear_velocity.length() <= 0.5:
			return {"RMB": "Open radar"}
		return {}
	if step == Step.WAKE and _walked < MOVEMENT_LESSON_DISTANCE:
		return {"W A S D": "Move", "Shift": "Sprint"}
	if manager.active_id in [STAIRS, BUNKER] and not _used_flashlight:
		if player.held_item_node is Flashlight: return {"RMB": "Turn on"}
		if not player.inventory.items.is_empty() and player.inventory.items[0].scene_path == TORCH:
			return {"1": "Take flashlight"}
	return {}


func _hint_text(hint: Hint) -> String:
	var code := network.code(station.id)
	match hint:
		Hint.APPROACH: return "Station %s needs a battery. Materials are at station %s. Follow the red lights." % [code, network.code(HOME)]
		Hint.DOOR: return "Recover a car battery and a field telephone from the level below this station."
		Hint.DESCEND: return "Find the steel door. The service stairs lead to the lower level."
		Hint.SALVAGE: return "Recover a car battery and a field telephone."
		Hint.FOUND_BATTERY: return "Car battery recovered. Field telephone still required."
		Hint.FOUND_TELEPHONE: return "Field telephone recovered. Car battery still required."
		Hint.SALVAGE_COMPLETE: return "Salvage complete. Return to vehicle."
		Hint.RECYCLE: return "Drop the salvage into the vehicle recycler."
		Hint.CRAFT: return "Materials complete. Order a battery at the vehicle terminal, right wall."
		Hint.TAKE_BATTERY: return "Battery complete. Take it from the print bed."
		Hint.RADAR: return "Locate station %s. Take the driver's seat and open the radar." % code
		Hint.PROCEED:
			var from := Vector2(rv.global_position.x, rv.global_position.z)
			var target: Vector2 = network.station(station.id).point
			return "Station %s located, %.1f km %s. Follow the road." % [code, from.distance_to(target) / 1000.0, DIRECTIONS[RelayDispatch.bearing(from, target)]]
		Hint.ON_FOOT: return "Road ends. Station %s is ahead. Bring the battery." % code
		Hint.POWER: return "Install the battery. Socket is in the dispatch room."
		Hint.TAPE: return "Station %s requires duct tape. Use the delivery hatch in the dispatch room." % code
		Hint.RETURN: return "Return to vehicle."
	return ""


func _hint_voice(hint: Hint) -> String:
	var code := SupervisorVoice.code(network.code(station.id))
	match hint:
		Hint.APPROACH: return OpeningBriefing.ORDER
		Hint.SALVAGE_COMPLETE: return "return salvage to vehicle ."
		Hint.CRAFT: return "materials complete . battery required ."
		Hint.RADAR: return "survey station %s ." % code
		Hint.PROCEED: return "proceed to station %s ." % code
		Hint.ON_FOOT: return "road ends . station %s ahead . battery required ." % code
	return ""


## The station's own shadow figure would end the demo at random.
func _calm(inside: PoiInterior) -> void:
	for path in ["BlackApparitionEncounter"]:
		var encounter := inside.get_node_or_null(path)
		if encounter != null: encounter.queue_free()


## In any step: a player who drove off without the tape and came back for it meets the Raker too.
func _follow_loot(inside: PoiInterior) -> void:
	if _hunting or _loot_ids.is_empty() or inside == null or inside != _bunker or player.is_player_dead or not _took_something(): return
	if not is_instance_valid(raker) or raker.is_dead: return
	var at := _room_at(inside, player.global_position)
	var chasing := not _called and raker.ai_state != Monster.State.WANDER # The player woke it before.
	if not _called and not chasing:
		if at != FLOOD_ROOM and not RAKER_CUE.has_point(inside.to_local(player.global_position)): return
		_called = true
		_send_raker()
	var out := _room_at(inside, raker.global_position) == FLOOD_ROOM
	if not chasing and not out and at in [LOOT_ROOM, LOOT_DOOR_ROOM, FLOOD_ROOM]: return
	_hunting = true
	if not out or not _shows(raker.global_position): raker.ai_state = Monster.State.CHASE # Nobody would see it stare.
	_stare = RAKER_STARE
	_hunt()
	print("DISPATCH_DEMO_RAKER hunts from %.0fm away" % raker.global_position.distance_to(player.global_position))
	if step == Step.SEARCH: _enter(Step.CHASED)


## While the player is indoors the giant circles its home, so its home comes along.
func _lead_giant() -> void:
	if not is_instance_valid(giant): return
	entrance.suspended = manager.state != PoiInstanceManager.State.OUTDOOR
	if entrance.stage != GiantEntrance.Stage.HUNT or giant.phase != SlenderSpeaker.Phase.PATROL: return
	giant.home_position = player.global_position if manager.active_id.is_empty() else manager.stream_anchor


## The next body is a day late: morning, no giant, and a quota that ran out meanwhile. The final strike skips its
## first round for a player already dead, then cuts from the print to the van's destruction.
func _finish() -> void:
	_enter(Step.REPRINT)
	Engine.set_meta(PlaygroundControls.SCENARIO_META, WAKE) # The next unit starts from the beginning.
	var recovery: Node = player.recovery
	await _until(func() -> bool: return recovery.phase != recovery.Phase.IDLE, 5.0)
	recovery.day_late = true
	await _until(func() -> bool: return recovery.phase == recovery.Phase.RECORD, 30.0)
	_next_day()
	await _until(func() -> bool: return is_instance_valid(network.strikes.ending), 90.0)
	_enter(Step.OVER)
	print("DISPATCH_DEMO_OVER ", _reached())


## Behind the console.
func _next_day() -> void:
	if is_instance_valid(giant): giant.queue_free()
	var clock: WorldClock = $WorldClock
	$WorldClock.next_morning()
	# Clear the station's local mist along with the weather, keeping the stream's horizon fade.
	var morning := clock.atmosphere.duplicate() as WorldAtmosphereProfile
	morning.relay_mist_reach = Vector2(morning.clear_begin, morning.landscape_end)
	morning.lit_mist_depth = 0.0
	clock.atmosphere = morning
	clock.weather.set_weather(Vector3(1, 0, 0), true) # Clear.
	var rules := DispatchNetwork.rules()
	var quota := network.dispatch.quota
	quota.deadline = network.now() - (rules.warning_hours + rules.strike_hours) * DispatchProfile.HOUR
	quota.phase = DispatchQuota.Phase.FINAL # Without the notices on the way there, which would give it away.
	network.strikes.outside_lead = DEMO_OUTSIDE_LEAD


func _enter(next: Step) -> void:
	step = next
	times[next] = elapsed
	print("DISPATCH_DEMO_STEP %s %s" % [Step.keys()[next], _clock(elapsed)])


func _reached() -> String:
	var parts := PackedStringArray()
	for key in times: parts.append("%s %s" % [Step.keys()[key].capitalize(), _clock(times[key])])
	return " / ".join(parts)


func _clock(seconds: float) -> String:
	return "%d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _give_loot() -> void:
	for path in KEY_LOOT: _give(path)


func _give(path: String) -> void:
	var item: Item = load(path).instantiate()
	var label: String = item.definition.display_name if item.definition != null else item.item_name
	var state := {"flashlight": {"charge": Flashlight.FULL_CHARGE, "on": false}} if path == TORCH else {}
	_status = ("%s added" if player.add_item(label, item.is_large, path, state) else "No room for %s") % label
	item.free()
	player.refresh_inventory()


## The receiver's aim at the station, in the steps its controls use.
func _azimuth(from: Vector2) -> float:
	return wrapf(snappedf(rad_to_deg(Vector2.UP.angle_to(network.station(station.id).point - from)), 5.0), 0, 360)


## The player's part of finding the station: open the radar, turn it and log from the yard.
func _take_bearing() -> void:
	var antenna: SurveyAntenna = rv.get_node("SurveyAntenna")
	var survey := antenna.survey
	await _expect(func() -> bool: return antenna.powered and not antenna.frame.is_empty(), "the receiver comes on", 30.0)
	var frequency: int = network.station(station.id).frequency
	var first := _azimuth(_site($WorldGenerator.field, WITNESS).connection)
	print("DISPATCH_DEMO %s: the preset is exact, west and unlocked" % (
		"ok" if survey.frequency == frequency and survey.azimuth == first and not antenna.frame.locked and not antenna.frame.can_log else "FAIL"))
	print("DISPATCH_DEMO %s: one bearing is on file and gives no position yet" % ("ok" if antenna.frame.entries.size() == 1 and antenna.frame.entries[0].count == 1 and not survey.fixes.has(station.id) else "FAIL"))
	await _check_hint(Hint.RADAR, "01a_order_survey")
	var radar_voice := _hint_voice(Hint.RADAR)
	var before := _captured_reminders.count(radar_voice)
	rv.linear_velocity = -rv.global_basis.z * (DRIVING_OFF + 2.0)
	await _expect(func() -> bool: return _hint_repeated, "driving off repeats the survey order immediately", 2.0)
	rv.linear_velocity = Vector3.ZERO
	await _expect(func() -> bool: return _captured_reminders.count(radar_voice) == before + 1,
		"the driving-off repeat reaches the cab speaker", 20.0)
	var open := InputEventAction.new()
	open.action = "use_held_item"
	open.pressed = true
	Input.parse_input_event(open)
	await _expect(func() -> bool: return player.has_node("SurveyPanel"), "RMB opens the dashboard radar")
	open.pressed = false
	Input.parse_input_event(open)
	var panel := player.get_node_or_null("SurveyPanel")
	if not is_instance_valid(panel): return
	print("DISPATCH_DEMO %s: the full tuning spectrum is visible" % ("ok" if is_instance_valid(panel.spectrum) and panel.spectrum.is_visible_in_tree() else "FAIL"))
	await get_tree().create_timer(0.5).timeout
	await _shoot("01a_first_bearing")
	await _press_key(KEY_ENTER)
	print("DISPATCH_DEMO %s: Enter cannot log before locking" % ("ok" if antenna.frame.log_count == 1 else "FAIL"))
	var south := _azimuth(Vector2(antenna.global_position.x, antenna.global_position.z))
	for turn in roundi(wrapf(first - south, 0, 360) / 5.0):
		await _press_key(KEY_LEFT)
	await _expect(func() -> bool: return survey.frequency == frequency and antenna.frame.locked and antenna.frame.heard == station.id and antenna.frame.can_log,
		"turning south alone locks the preset signal", 10.0)
	await get_tree().create_timer(0.5).timeout
	await _shoot("01a_tuned")
	await _press_key(KEY_ENTER)
	await _expect(func() -> bool: return survey.fixes.has(station.id), "Enter gives the station's position", 5.0)
	var fix: Dictionary = survey.fixes.get(station.id, {})
	if not fix.is_empty(): print("DISPATCH_DEMO %s: the station is inside the fix, %.0f m off, +-%.0f m" % ["ok" if fix.point.distance_to(network.station(station.id).point) <= fix.radius else "FAIL", fix.point.distance_to(network.station(station.id).point), fix.radius])
	await get_tree().create_timer(0.5).timeout
	await _shoot("01a_fix")
	await _press_key(KEY_ESCAPE)
	await _check_hint(Hint.PROCEED, "01a_order_proceed")


func _press_key(key: Key, hold := 0.0) -> void:
	var press := InputEventKey.new()
	press.keycode = key
	press.physical_keycode = key
	press.pressed = true
	Input.parse_input_event(press)
	if hold > 0.0: await get_tree().create_timer(hold).timeout
	else: await get_tree().process_frame
	press.pressed = false
	Input.parse_input_event(press)
	await get_tree().process_frame


func _aim_in_cabin(at: Vector3, from: Vector3) -> void:
	player.global_position = rv.to_global(from)
	player.velocity = Vector3.ZERO
	for i in 8: await get_tree().physics_frame
	player.look_at(Vector3(at.x, player.global_position.y, at.z))
	player.camera.look_at(at)
	player.reset_physics_interpolation()


func _build_curtain() -> void:
	_curtain.layer = 90
	add_child(_curtain)
	_curtain.add_child(_console)
	_console.play(DeathLog.reprint(DispatchNetwork.unit - 1, DispatchNetwork.unit, 0, player.recovery.RECORD_SECONDS))
	_console.show_at(_console.story.length) # Loading waits on the finished approval.


## Gives up once `seconds` have passed both on the clock, for loading, and in the game, which a capture may run slower.
func _until(done: Callable, seconds: float) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000.0)
	var played := 0.0
	while Time.get_ticks_msec() < deadline or played < seconds:
		if done.call(): return true
		await get_tree().process_frame
		played += get_process_delta_time()
	return false


## ---- Walks the beats by itself, jumping between places, and leaves a picture of each.

func _walk() -> void:
	if not player.drop_backpack_on_death: push_error("FAIL: dispatch demo must start with death drops on")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CAPTURES))
	var cab: DispatchSpeaker = rv.get_node("DispatchSpeaker")
	network.reminded.connect(func(lines: PackedStringArray) -> void:
		_captured_reminders.append_array(lines)
		# The cab receives the signal first. An alert may take over its caption as soon as this returns.
		if lines.size() == 1: _captured_cab_captions[lines[0]] = cab.caption)
	var scenario := PlaygroundControls.scenario(WAKE)
	if scenario == WAKE:
		await get_tree().create_timer(2.5).timeout
		await _shoot("01_wake")
		print("DISPATCH_DEMO %s: the player wakes empty-handed with the flashlight stowed" % ("ok" if player.held_item_node == null and player.inventory.items.any(func(item: Dictionary) -> bool: return item.scene_path == TORCH) else "FAIL"))
		await _expect(func() -> bool: return _announced and _listed(), "the order lists the dead station", 5.0)
		await _check_briefing(cab)
		var duplicate_dsp: bool = player.health_bar.feed.lines.any(func(line: Dictionary) -> bool: return line.source == "DSP")
		print("DISPATCH_DEMO %s: the order is the only DSP line" % ("FAIL" if duplicate_dsp else "ok"))
		await _check_order_repeats()
		await _check_key_guide()
		var building := await _entrance(HOME)
		print("DISPATCH_DEMO %s: a person gets from the road's end to the first door, %.0f m" % ["ok" if _walkable(home) else "FAIL", home.walk])
		await _face(building.global_position + Vector3.UP * 40.0, "01b_ahead", rv.global_position + rv.global_basis.x * 5.0)
		await _press_key(KEY_W, 2.0)
		await _expect(func() -> bool: return _walked >= MOVEMENT_LESSON_DISTANCE and not player.interaction._control_hints._bindings.has("W A S D"),
			"moving dismisses the movement lesson", 2.0)
		var field: WorldField = $WorldGenerator.field
		var out := home.door_court.direction_to(home.connection)
		var breach := home_grounds.world(home_grounds.remains.breaches[0])
		await _face(_ground(field, breach, 1.0), "01b_fence", _ground(field, breach + out * 11.0, 0.0))
		var stand := home_grounds.world(Vector2(home_grounds.cover[-1].x, home_grounds.cover[-1].y))
		await _face(_ground(field, stand, 1.2), "01b_grass", _ground(field, stand + out * 14.0, 0.0))
		await _face(building.global_position + Vector3.UP * 6.0, "01b_home", _ground($WorldGenerator.field, home_grounds.world(home_grounds.court), 0.6))
		player.global_position = _ground($WorldGenerator.field, home_grounds.world(home_grounds.door + Vector2(0, 4)), 0.6)
		await _check_hint(Hint.DOOR, "01b_order_salvage")
		await manager.enter(player, building, HOME, building.get_meta("poi_seed"))
		await _expect(func() -> bool: return manager.interior != null and manager.interior == _home_visit, "the first station is cleared")
		var bare := func() -> bool: return not manager.interior.entities.get_children().any(func(node: Node) -> bool: return node is Item and _needed(node))
		await _expect(bare, "the first station holds nothing the player needs", 5.0)
		print("DISPATCH_DEMO %s: the first station wants nothing more" % ("ok" if network.online(HOME) and network.need(HOME).is_empty() else "FAIL"))
		print("DISPATCH_DEMO home items ", manager.interior.entities.get_children().map(func(node: Node) -> String: return node.item_name if node is Item else str(node.name)))
		await _shoot("01c_home_inside")
		await _check_hint(Hint.DESCEND, "01d_order_descend")
		await _face(manager.interior.link_doors[&"megashelter_stairwell"].global_position + Vector3.UP, "01e_stairs")
		await manager.enter_link(&"megashelter_stairwell")
		await _expect(func() -> bool: return manager.active_id == STAIRS and manager.state == PoiInstanceManager.State.INDOOR, "the stairs open")
		await _expect(func() -> bool: return _hint == Hint.SALVAGE, "the stairs end the order to find them", 2.0)
		await _check_hint(Hint.SALVAGE)
		await manager.enter_link(&"bunker")
		await _expect(func() -> bool: return manager.active_id == BUNKER, "the stairs lead to the bunker")
		await _expect(func() -> bool: return loot.size() == KEY_LOOT.size(), "the bunker is staged")
		var monsters := manager.interior.entities.get_children().filter(func(actor: Node) -> bool: return actor is Monster or actor is Overprint or actor is BlackApparition)
		print("DISPATCH_DEMO %s: one Raker, two Barrel Men and one Overprint" % ("ok" if monsters.size() == 4 and _barrels(manager.interior).size() == 2 and _overprint(manager.interior) != null and is_instance_valid(raker) else "FAIL"))
		var floods := _check_bunker()
		_still_overprint()
		var barrels := _barrels(manager.interior)
		var trap: BarrelMan = barrels.filter(func(actor: BarrelMan) -> bool: return manager.interior.floor_at(actor.global_position) == 0)[0]
		await get_tree().create_timer(2.0).timeout
		await _expect(func() -> bool: return player.interaction._control_hints._bindings.get("1") == "Take flashlight", "the dark bunker teaches the flashlight slot", 2.0)
		player._set_active_slot(0)
		await _expect(func() -> bool: return player.interaction._control_hints._bindings.get("RMB") == "Turn on", "equipping the flashlight teaches its switch", 2.0)
		player._toggle_flashlight()
		print("DISPATCH_DEMO %s: the flashlight comes out of slot 1 and lights" % ("ok" if player.held_item_node is Flashlight and player.held_item_node.switched_on else "FAIL"))
		print("DISPATCH_DEMO %s: the Barrel Man waits in disguise" % ("ok" if trap.phase == BarrelMan.Phase.DISGUISED else "FAIL"))
		await _face(trap.global_position + Vector3.UP * 0.6, "02_barrel_man")
		player.global_position = manager.interior.navigation_anchor(0) + Vector3.UP * 0.1
		trap.detonate()
		await _expect(func() -> bool: return _barrels(manager.interior).size() == barrels.size() - 1, "the Barrel Man blows up", 5.0)
		player.current_player_health = player.max_player_health
		var remains: Node3D = manager.interior.entities.get_children().filter(func(node: Node) -> bool: return node is CorpseProp)[0]
		await _face(remains.global_position, "02b_remains")
		await _face(manager.interior.rooms[_room(manager.interior, FLOOD_ROOM)].global_position, "02c_flood")
		await manager.leave()
		await manager.enter_link(&"bunker")
		_still_overprint()
		await _expect(func() -> bool: return manager.interior == _bunker and _loot_ids.all(func(id: String) -> bool: return not id.is_empty()) and loot.size() == KEY_LOOT.size(), "going up and back down keeps the loot", 10.0)
		print("DISPATCH_DEMO %s: the floods are where they were" % ("ok" if _check_bunker() == floods else "FAIL"))
		print("DISPATCH_DEMO %s: the blown Barrel Man stays gone, the other stays" % ("ok" if _barrels(manager.interior).size() == barrels.size() - 1 else "FAIL"))
		await _face(loot[0].global_position, "03_loot")
		for item in loot.duplicate():
			if item.scene_file_path == TELEPHONE: item.interact(player)
		await _check_hint(Hint.FOUND_TELEPHONE)
		for item in loot.duplicate():
			if is_instance_valid(item) and item.scene_file_path == CAR_BATTERY: item.interact(player)
		await _check_hint(Hint.SALVAGE_COMPLETE)
		await manager.leave()
		await manager.enter_link(&"bunker")
		_still_overprint()
		await _expect(func() -> bool: return manager.interior == _bunker and loot.size() == KEY_LOOT.count(SUPPLY), "coming back finds only the tape", 10.0)
		var sleeps := func() -> bool: return step == Step.SEARCH and is_instance_valid(raker) and not _called and raker.bunker_behavior.dormant
		await _face(loot[0].global_position, "03b_tape")
		for item in loot.duplicate(): item.interact(player)
		await _expect(func() -> bool: return KEY_LOOT.all(func(path: String) -> bool:
			return player.inventory.items.filter(func(item: Dictionary) -> bool: return item.scene_path == path).size() >= KEY_LOOT.count(path)), "everything needed is carried out of one room", 5.0)
		print("DISPATCH_DEMO %s: the Raker sleeps on while the player is at the loot" % ("ok" if sleeps.call() else "FAIL"))
		player.global_position = manager.interior.to_global(Vector3(0.6, -4.4, 11.5)) # At the door to the flood.
		player.rotation = Vector3(0, PI * 0.5, 0)
		player.camera.rotation = Vector3.ZERO
		await _expect(func() -> bool: return step == Step.CHASED and is_instance_valid(raker), "on the way back the Raker comes out across the flood", 6.0)
		await _expect(func() -> bool: return _hunting and raker.alert_remaining > 0.0 and _shows(raker.global_position), "the Raker stands ahead of the player and stares", 2.0)
		var chasing := _captured_reminders.size()
		_hint_requested = true # Even the Playground button must obey the chase.
		await _expect(func() -> bool: return player.health_bar.feed.order_hidden and not player.health_bar.feed.order.is_empty(), "the Raker chase hides the current order", 2.0)
		await _shoot("03c_stand_off")
		await manager.leave()
		await _expect(func() -> bool: return _slammed, "the Raker runs into the door behind the player", 3.0)
		await get_tree().create_timer(3.0).timeout
		await manager.enter_link(&"bunker")
		_still_overprint()
		await _expect(func() -> bool: return manager.interior == _bunker and is_instance_valid(raker) and _hunting and not raker.requires_sight, "the Raker still hunts after a trip upstairs", 10.0)
		# It has to come through the flooded room and up the stairs.
		await _expect(func() -> bool: return is_instance_valid(raker) and raker.global_position.distance_to(player.global_position) < 5.0, "the Raker comes all the way to the door", 40.0)
		if is_instance_valid(raker): await _face(raker.global_position + Vector3.UP, "04_raker")
		player.current_player_health = player.max_player_health
		await manager.leave()
		await manager.leave()
		await _expect(func() -> bool: return manager.active_id == HOME and manager.interior == _home_visit and bare.call(), "the first station stays bare on the way out", 10.0)
		print("DISPATCH_DEMO %s: the chase suppresses orders" % ("ok" if player.health_bar.feed.order_hidden and _captured_reminders.size() == chasing else "FAIL"))
		await manager.leave()
		await _expect(func() -> bool: return step == Step.CRAFT, "back outside")
		if raker != null and player.is_player_dead: print("DISPATCH_DEMO note: the Raker killed the idle player")
		await _check_hint(Hint.SALVAGE_COMPLETE)
		await _capture_crafting()
		_depart()
		await _expect(func() -> bool: return network.strikes.stage != StrikeControl.Stage.OFF, "the strike follows the overdue quota", 40.0)
	elif scenario == DRIVE:
		await _drive()
	elif scenario == WALK:
		await _check_hint(Hint.ON_FOOT, "05a_order_on_foot")
		var building := await _entrance(station.id)
		print("DISPATCH_DEMO %s: a person gets from the road's end to the door, %.0f m" % ["ok" if _walkable(station) else "FAIL", station.walk])
		await _face(building.global_position + Vector3.UP * 40.0, "05_road_end", rv.global_position + rv.global_basis.x * 5.0)
		print("DISPATCH_DEMO %s: the dead station looks as staged" % ("ok" if grounds.plan.seed == DemoProfile.BUILDING and building.get_meta("poi_seed") == DemoProfile.BUILDING and grounds.plan.ruin.get("heavy", false) else "FAIL"))
		var forecourt := grounds.world(grounds.door + Vector2(0, 36))
		await _face(building.global_position + Vector3.UP * 16.0, "05b_station", _ground($WorldGenerator.field, forecourt, 0.0))
		await manager.enter(player, building, station.id, building.get_meta("poi_seed"))
		await _expect(func() -> bool: return manager.interior != null and manager.interior.station != null, "the station opens")
		await _check_hint(Hint.POWER, "05c_order_power")
		var room := manager.interior.station.room
		player.global_transform = room.room.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 1.6))
		_holding(ItemNames.BATTERY)
		room.socket_control.interact(player)
		await _expect(func() -> bool: return step == Step.REPAIR and network.strikes.stage == StrikeControl.Stage.OFF, "the battery lights the station and ends the strike", 20.0)
		await _check_hint(Hint.TAPE)
		await get_tree().create_timer(6.0).timeout
		await _shoot("06_lit_room")
		var want := network.need(station.id)
		print("DISPATCH_DEMO %s: the station asks for the supply (%s)" % ["ok" if not want.is_empty() and _holding(want.item) and want.count == 1 else "FAIL", want])
		await _expect(func() -> bool: return room.awake >= 1.0, "the machine wakes", 20.0)
		if "--undelivered" not in OS.get_cmdline_user_args():
			await preload("res://tests/support/relay_port.gd").send(get_tree(), room, player)
			await _expect(func() -> bool: return step == Step.DELIVER and network.dispatch.quota.phase == DispatchQuota.Phase.WAITING, "the delivery resets the quota", 10.0)
			await _check_hint(Hint.RETURN)
			await get_tree().create_timer(1.5).timeout
			await _shoot("06b_delivery")
		await manager.leave()
	if scenario in [WALK, LIT]:
		await _check_hint(Hint.RETURN)
		var clock: WorldClock = $WorldClock
		if scenario == LIT: clock.advance_game_seconds(6.0 * 3600.0, 0.0) # A slow player, long after sunset.
		print("DISPATCH_DEMO %s: it is not night outside (%.2f daylight, sun %.2f)" % ["ok" if clock.sun_direction().y > 0.0 and clock.sun.light_energy > 0.0 else "FAIL", clock.daylight(), clock.sun.light_energy])
		await _expect(func() -> bool: return is_instance_valid(giant), "the giant comes", 40.0)
		var failed_engine := not rv.has_working_engine() and not rv.energy.engine_running and not rv.set_engine_running(true)
		print("DISPATCH_DEMO %s: the giant arrives and the RV cannot restart" % ("ok" if failed_engine else "FAIL"))
		await _expect(func() -> bool: return not rv.get_node("DriverSeat").driving_hints().has("B"),
			"the driving guide omits the unavailable engine start", 2.0)
		print("DISPATCH_DEMO %s: it starts past the fog" % ("ok" if entrance.gap() >= PressureSpawns.effective_fog_end(self) else "FAIL"))
		# The player looks along the way back to the RV, and at the giant once it hunts them.
		var way := rv.global_position - player.global_position
		var roof: Node3D = network._buildings[station.id].get_ref()
		var called := [false]
		var watching := func() -> void:
			if is_instance_valid(roof) and roof.call("calling_out"): called[0] = true
			if is_instance_valid(giant) and not player.is_player_dead and not giant.grab.has_player():
				var to := giant.global_position - player.global_position if entrance.stage == GiantEntrance.Stage.HUNT else way
				player.rotation.y = atan2(-to.x, -to.z)
		get_tree().physics_frame.connect(watching)
		await _shoot("07a_fog")
		for at: float in [32.0, 29.0]:
			await _expect(func() -> bool: return entrance.gap() < at, "the giant walks to %.0f m" % at, 40.0)
			print("DISPATCH_DEMO %s: it passes unaware, in view" % ("ok" if entrance.stage == GiantEntrance.Stage.WALK and entrance.shows() else "FAIL"))
			await _shoot("07a_giant_passes_%.0f" % at)
		print("DISPATCH_DEMO %s: the station's roof leaves the melody alone" % ("FAIL" if called[0] else "ok"))
		var pace := [0.0] # A lambda keeps its own copy of a plain number.
		await _expect(func() -> bool:
			if entrance.stage == GiantEntrance.Stage.WALK: pace[0] = giant.velocity.length()
			return entrance.stage == GiantEntrance.Stage.HUNT, "the giant notices the player", 40.0)
		print("DISPATCH_DEMO %s: close by and in mid-stride (%.0f m, %.1f m/s)" % ["ok" if entrance.gap() < PressureSpawns.effective_fog_end(self) and pace[0] > giant.settings.patrol_speed * 0.5 else "FAIL", entrance.gap(), pace[0]])
		await _expect(func() -> bool: return giant.phase == SlenderSpeaker.Phase.CHASE and giant.target_player == player and giant.target_vehicle == null, "it hunts the player at once, not the RV", 1.0)
		await _expect(func() -> bool: return player.health_bar.feed.order_hidden and not player.health_bar.feed.order.is_empty(), "the giant chase hides the return order", 2.0)
		await _shoot("07b_giant_notices")
		await _expect(func() -> bool: return entrance.gap() < 15.0, "the giant closes in", 20.0)
		await _shoot("07c_giant_close")
		await _expect(func() -> bool: return giant.grab.has_player(), "the giant takes the player in its hands", 40.0)
		await get_tree().create_timer(giant.settings.lift_seconds).timeout
		await _shoot("07d_giant_holds")
		await _expect(func() -> bool: return player.is_player_dead, "the giant kills the player", 30.0)
		if not player.inventory.items.is_empty(): push_error("FAIL: the giant's victim keeps the backpack")
		var recovery: Node = player.recovery
		await _expect(func() -> bool: return recovery.record.shows(DeathLog.APPROVED), "another body is approved", 15.0)
		await get_tree().create_timer(DeathLog.WAITS.size() * DeathLog.WAIT_STEP + 1.2).timeout
		await _shoot("09a_day_late")
		await _expect(func() -> bool: return recovery.awaiting_print(), "the body is ordered", 15.0)
		var strike := network.strikes
		var recipe := RecipeCatalog.find(CraftingStation.BODY)
		await _expect(func() -> bool: return strike._last_round == StrikeControl.LastRound.PRINTING and strike._siren.playing, "the alarm starts with the body", 15.0)
		await get_tree().create_timer(recipe.duration * 0.5).timeout
		await _shoot("09b_mid_print")
		await _expect(func() -> bool: return is_instance_valid(recovery.final_body), "the body finishes without waking", recipe.duration)
		await _expect(func() -> bool: return player.is_player_dead and not strike._siren.playing and get_viewport().get_camera_3d() == recovery.observer, "the alarm stops on the print view", 1.0)
		await _expect(func() -> bool: return strike._last_round == StrikeControl.LastRound.FALLING, "the gantry parks before the cut", 5.0)
		await _shoot("09c_print_done")
		await _expect(func() -> bool: return is_instance_valid(strike._outside), "the view cuts to the RV", 8.0)
		print("DISPATCH_DEMO %s: the exterior holds for %.1f s without waking" % ["ok" if player.is_player_dead and is_equal_approx(strike.outside_lead, DEMO_OUTSIDE_LEAD) and absf(strike.flight - DEMO_OUTSIDE_LEAD) < 0.1 and not recovery.shade.visible else "FAIL", strike.flight])
		print("DISPATCH_DEMO %s: it is the next morning, without the giant" % ("ok" if clock.day_number() == 2 and clock.daylight() >= 1.0 and not is_instance_valid(giant) else "FAIL"))
		var clear_begin := minf(clock.atmosphere.clear_begin, clock.environment.fog_depth_end * clock.atmosphere.fog_begin_limit_ratio)
		var clear := clock.weather.sample() == Vector3(1, 0, 0) and is_equal_approx(clock.environment.fog_depth_begin, clear_begin) and is_zero_approx(clock.lit_mist_density())
		print("DISPATCH_DEMO %s: the sky has cleared (sees %.0f m)" % ["ok" if clear else "FAIL", PressureSpawns.effective_fog_end(self)])
		await _shoot("09d_next_day")
		await _expect(func() -> bool: return strike._burst, "the last round hits the van", DEMO_OUTSIDE_LEAD + 1.0)
		await get_tree().create_timer(0.15).timeout
		await _shoot("09e_van_destroyed")
		await _expect(func() -> bool: return not StrikeControl.HULL.has_point(rv.to_local(player.ragdoll_control.bodies["pelvis"].global_position)), "the blast throws the player out of the van", 2.0)
		await get_tree().create_timer(0.8).timeout
		await _shoot("09f_thrown_out")
		await _expect(func() -> bool: return step == Step.OVER, "the run ends", 10.0)
	print("DISPATCH_DEMO_DONE ", scenario, " power=", rv.current_power, " / ", _reached())
	get_tree().quit()


func _capture_crafting() -> void:
	var recycler: Node = rv.get_node("Scrapper")
	var recycled := [0]
	recycler.recycle_committed.connect(func(_rv: String, _item: String, _amounts: Dictionary) -> void: recycled[0] += 1)
	for path in [TELEPHONE, CAR_BATTERY]:
		var slot: int = player.inventory.items.find_custom(func(item: Dictionary) -> bool: return item.scene_path == path)
		if slot < 0:
			push_error("FAIL: salvage missing: " + path)
			return
		player._set_active_slot(slot)
		await _aim_in_cabin(recycler.to_global(Vector3(0, 0.69, 0)), Vector3(0.20, 0.57, -2.2))
		await _check_hint(Hint.RECYCLE, "04a_order_recycle")
		await _expect(func() -> bool: return player.interaction._control_hints._bindings.get("G") == "Drop into recycler", "aiming shows the recycler drop key", 2.0)
		var previous: int = recycled[0]
		await _press_key(KEY_G)
		await _expect(func() -> bool: return recycled[0] > previous, "G drops the salvage into the powered recycler", 10.0)
	player._set_active_slot(player.inventory.items.size()) # An empty slot keeps the aim prompts clear.
	var radar: SurveyTablet = rv.get_node("DashTablet")
	await _aim_in_cabin(radar.global_position, Vector3(0.25, 0.57, -3.9))
	await _expect(func() -> bool: return player.interaction.repair_label.text == "Radar", "aiming names the radar", 2.0)
	await _shoot("04b_aim_radar")
	var terminal: Node3D = rv.get_node("TabletScreen")
	await _aim_in_cabin(terminal.global_position + Vector3.UP * 0.12, Vector3(0.75, 0.57, -3.8))
	await _check_hint(Hint.CRAFT, "04b_aim_vehicle_terminal")
	await _expect(func() -> bool: return player.interaction.repair_label.text == "Vehicle Terminal", "aiming names the vehicle terminal", 2.0)
	await _press_key(KEY_E, 1.2)
	var ui: Node = terminal.ui_instance
	await _expect(func() -> bool: return ui.visible and ui.current_page == "crafting" and ui.selected_recipe == "battery", "the terminal opens with the battery selected", 3.0)
	var bed: CraftingStation = rv.get_node("CraftingStation")
	var printed: Array[Item] = []
	bed.job_delivered.connect(func(_id: String, item: Item) -> void: printed.append(item))
	await _press_key(KEY_ENTER)
	await _expect(func() -> bool: return not bed.jobs.is_empty() and bed.jobs[0].recipe == "battery", "Enter orders the battery", 2.0)
	await _press_key(KEY_ESCAPE)
	await _expect(func() -> bool: return not printed.is_empty(), "the battery is printed", 30.0)
	await _check_hint(Hint.TAKE_BATTERY)
	if not printed.is_empty(): printed[0].interact(player)
	await _check_hint(Hint.RADAR, "04c_order_survey")


## The way from the door to the loot, on the baked navigation. Returns the rooms under water.
func _check_bunker() -> Array[String]:
	var inside := manager.interior
	var way := NavigationServer3D.map_get_path(inside.navigation.get_navigation_map(), inside.navigation_anchor(0), loot[0].global_position, true)
	var passed: Array[String] = []
	var length := 0.0
	for i in range(1, way.size()):
		length += way[i - 1].distance_to(way[i])
		for j in ceili(way[i - 1].distance_to(way[i]) / 0.25) + 1:
			var id := _room_at(inside, way[i - 1].move_toward(way[i], j * 0.25))
			if not id.is_empty() and id not in passed: passed.append(id)
	var wet: Array[String] = []
	for flood in inside.floods: wet.append(_room_at(inside, flood.global_position))
	var pits := inside.floods.filter(func(flood: BunkerFlood) -> bool: return flood.pit.has_area()).map(func(flood: BunkerFlood) -> String: return _room_at(inside, flood.global_position))
	print("DISPATCH_DEMO %s: the way to the loot is %.0f m, past the remains, then the flood (%s)" % ["ok" if passed.back() == LOOT_ROOM and passed.has(REMAINS_ROOM) and passed.find(REMAINS_ROOM) < passed.find(FLOOD_ROOM) else "FAIL", length, passed])
	print("DISPATCH_DEMO %s: no Barrel Man in a room on that way" % ("ok" if _barrels(inside).all(func(actor: BarrelMan) -> bool: return _room_at(inside, actor.global_position) not in passed) else "FAIL"))
	print("DISPATCH_DEMO %s: that flood is there, and no pit on that way (%s, pits %s)" % ["ok" if FLOOD_ROOM in wet and not pits.any(func(id: String) -> bool: return id in passed) else "FAIL", wet, pits])
	print("DISPATCH_DEMO %s: the loot is one floor down, with a floor below it" % ("ok" if inside.floor_at(loot[0].global_position) == 1 and InteriorLayout.floor_count(inside.layout) == 3 else "FAIL"))
	print("DISPATCH_DEMO %s: the Raker sleeps behind the flood before the loot is taken" % ("ok" if is_instance_valid(raker) and raker.bunker_behavior.dormant and _room_at(inside, raker.global_position) == RAKER_DEN_ROOM else "FAIL"))
	print("DISPATCH_DEMO %s: no ready-made battery on any floor" % ("ok" if not inside.entities.get_children().any(func(node: Node) -> bool: return node is Item and DispatchNetwork.powers(node.item_name)) else "FAIL"))
	var sleeper := _overprint(inside)
	print("DISPATCH_DEMO %s: the Overprint sleeps on the third floor" % ("ok" if sleeper != null and sleeper.phase == Overprint.Phase.ASLEEP and inside.floor_at(sleeper.global_position) == 2 else "FAIL"))
	print("DISPATCH_DEMO %s: a Barrel Man waits at the far end of the third floor" % ("ok" if _barrels(inside).any(func(actor: BarrelMan) -> bool: return _room_at(inside, actor.global_position) == BARREL_ROOM) else "FAIL"))
	return wet


func _overprint(inside: PoiInterior) -> Overprint:
	for node in inside.entities.get_children():
		if node is Overprint: return node
	return null


## It follows its own rules in play. Here it would end the walk at random.
func _still_overprint() -> void:
	var sleeper := _overprint(manager.interior)
	if sleeper == null: return
	sleeper.process_mode = Node.PROCESS_MODE_DISABLED
	var noise := manager.interior.noise
	for heard: Signal in [noise.heard, noise.faint, manager.interior.cargo_lifted, manager.interior.floor_powered]:
		for link in heard.get_connections():
			if link.callable.get_object() == sleeper: heard.disconnect(link.callable)


func _listed() -> bool:
	return network.list.size() == 1 and network.list[0].id == station.id


## Takes the item in hand, if the player carries one.
func _holding(label: String) -> bool:
	for i in player.inventory.items.size():
		player._set_active_slot(i)
		if player.get_active_item_name() == label: return true
	return false


var _traced := 0.0

func _trace(delta: float) -> void:
	_traced -= delta
	if _traced > 0.0: return
	_traced = 5.0
	var line := "DISPATCH_DEMO_TRACE %s power=%.0f health=%.0f" % [_clock(elapsed), rv.current_power, player.current_player_health]
	if is_instance_valid(raker) and manager.interior != null and step <= Step.CHASED:
		line += " raker %.1fm state=%s dormant=%s sight=%s v=%.1f at=%s" % [raker.global_position.distance_to(player.global_position), Monster.State.keys()[raker.ai_state], raker.bunker_behavior.dormant, raker.requires_sight, raker.velocity.length(), raker.global_position]
	if is_instance_valid(giant): line += " giant %.0fm %s nav=%s v=%.1f" % [giant.global_position.distance_to(player.global_position), SlenderSpeaker.Phase.keys()[giant.phase], giant._navigation_status, giant.velocity.length()]
	print(line)


func _entrance(id: String) -> Node3D:
	var found: Array[Node3D] = [null]
	await _expect(func() -> bool:
		for node in get_tree().get_nodes_in_group("poi_entrances"):
			if node.get_meta("poi_id", "") == id: found[0] = node
		return found[0] != null, "%s streams in" % id, 60.0)
	return found[0]


func _order_notice(order: String) -> Dictionary:
	var feed: Control = player.health_bar.feed
	if not feed.order_hidden and feed.order.get("text") == order: return feed.order
	return {}


## Each order must appear by itself and only the voiced orders go through the cab speaker.
func _check_hint(wanted: Hint, shot := "") -> void:
	var before := _captured_reminders.size()
	if wanted == Hint.NONE:
		await _expect(func() -> bool: return _hint == Hint.NONE and player.health_bar.feed.order.is_empty(), "no order remains", 2.0)
		return
	var order := _hint_text(wanted)
	await _expect(func() -> bool: return _hint == wanted and not _order_notice(order).is_empty(), "order appears: " + order, 5.0)
	await get_tree().create_timer(2.0).timeout
	await _shoot(shot)
	var voice := _hint_voice(wanted)
	if voice.is_empty():
		var silent := voice.is_empty() and _captured_reminders.size() == before and not _hint_voice_pending
		print("DISPATCH_DEMO %s: %s is text only" % ["ok" if silent else "FAIL", Hint.keys()[wanted]])
		return
	var tokens := WordBank.tokenize(voice)
	var recording := SupervisorVoice.record(PackedStringArray([voice]))
	var caption := WordBank.caption(tokens)
	var complete: bool = not voice.is_empty() and SupervisorVoice.BANK.missing(tokens).is_empty() and recording.get("caption", "") == caption
	print("DISPATCH_DEMO %s: complete word bank line: %s" % ["ok" if complete else "FAIL", voice])
	await _expect(func() -> bool: return _captured_cab_captions.get(voice, "") == caption, "cab speaker: " + caption, 20.0)


func _check_briefing(cab: DispatchSpeaker) -> void:
	var order := _hint_text(Hint.APPROACH)
	await _expect(func() -> bool: return _hint == Hint.APPROACH and not _order_notice(order).is_empty(), "order appears: " + order, 5.0)
	await _expect(func() -> bool: return cab.speaking() and cab.inserting, "the cab plays the welcome recording", 5.0)
	await _shoot("01a_order_approach")
	await _expect(func() -> bool: return cab.caption == "Driver replacement complete.", "the supervisor follows the damaged tape", OpeningBriefing.CLIP.get_length())
	await _expect(func() -> bool: return cab.caption == RELAY_REPAIR_TEXT, "the supervisor names the relay to repair", 5.0)
	print("DISPATCH_DEMO %s: the recorded relay is the station on the order" % ("ok" if RELAY_REPAIR_TEXT.contains(network.code(STATION)) else "FAIL"))
	await _expect(func() -> bool: return cab.caption == "Replacement parts at the station.", "the parts order follows the relay", 5.0)
	await _expect(func() -> bool: return not cab.speaking(), "the briefing plays to its end", 15.0)


func _check_order_repeats() -> void:
	var order := _hint_text(Hint.APPROACH)
	var voice := _hint_voice(Hint.APPROACH)
	var before := _captured_reminders.count(voice)
	var caption := WordBank.caption(WordBank.tokenize(voice))
	await get_tree().create_timer(12.0).timeout
	await _expect(func() -> bool: return _order_notice(order).get("age", 0.0) >= 5.0, "the order dims and stays beyond the notice lifetime", 2.0)
	await _expect(func() -> bool: return _captured_reminders.count(voice) == before + 1 and _captured_cab_captions.get(voice, "") == caption,
		"the repeat speaks when the cab speaker is free", ORDER_REPEAT + 5.0)
	print("DISPATCH_DEMO %s: the same order survives the repeat" % ("ok" if not _order_notice(order).is_empty() else "FAIL"))


func _check_key_guide() -> void:
	var guide: CanvasLayer = player.interaction._control_hints
	await _expect(func() -> bool: return guide.visible, "the demo starts with the key guide on", 2.0)
	await _expect(func() -> bool: return guide._bindings.get("W A S D") == "Move" and guide._primary == "W A S D",
		"movement is the primary wake lesson", 2.0)
	for shown in [false, true]:
		var press := InputEventAction.new()
		press.action = "toggle_control_hints"
		press.pressed = true
		Input.parse_input_event(press)
		await _expect(func() -> bool: return guide.visible == shown, "J turns the key guide %s" % ("on" if shown else "off"), 2.0)
		press.pressed = false
		Input.parse_input_event(press)


func _expect(done: Callable, what: String, seconds := 30.0) -> void:
	print("DISPATCH_DEMO %s: %s" % ["ok" if await _until(done, seconds) else "FAIL", what])


## A plain driver on the real road: how long the trip to the road's end takes.
func _drive() -> void:
	await get_tree().create_timer(3.0).timeout
	rv.get_node("DriverSeat").interact_hold(player)
	await _expect(func() -> bool: return is_instance_valid(player.seated_in), "the player sits down", 5.0)
	await _take_bearing()
	await _expect(func() -> bool: return player.interaction._control_hints._bindings == {"B": "Start engine"}, "the driving guide starts with the engine", 2.0)
	await _shoot("01b_driver_guide")
	await _press_key(KEY_B)
	await _expect(func() -> bool: return player.interaction._control_hints._bindings == {"Space": "Release parking brake"}, "the guide advances to the parking brake", 2.0)
	await _press_key(KEY_SPACE)
	await _expect(func() -> bool: return player.interaction._control_hints._bindings == {"W": "Accelerate", "A D": "Steer"}, "the guide advances to acceleration and steering", 2.0)
	await _shoot("01b_dashboard")
	await _press_key(KEY_W, 1.5)
	await _expect(func() -> bool: return -rv.linear_velocity.dot(rv.global_basis.z) > 0.5,
		"W drives forward from the starting gear", 2.0)
	rv.allow_test_controls = true
	rv.handbrake = false
	rv.set_engine_running(true)
	rv.vehicle_impact.connect(func(kind: String, loss: float, damage: float) -> void:
		print("DISPATCH_DEMO impact %s loss=%.1f damage=%.0f at=%s by=%s" % [kind, loss, damage, rv.global_position, rv.get_colliding_bodies().map(func(node: Node) -> String: return str(node.get_path()).right(50))]))
	var next := 0
	while next < path.size() - 1 and rv.to_local(Vector3(path[next].x, rv.global_position.y, path[next].y)).z > 0.0: next += 1 # The road ends behind the RV.
	var from := elapsed
	var stopped := 0.0
	var limit: float = rv.max_steering
	while elapsed - from < 400.0 and not player.is_player_dead:
		var delta := get_physics_process_delta_time()
		var here := Vector2(rv.global_position.x, rv.global_position.z)
		while next < path.size() - 1 and path[next].distance_to(here) < 14.0: next += 1
		var local := rv.to_local(Vector3(path[next].x, rv.global_position.y, path[next].y))
		var angle := atan2(-local.x, -local.z)
		var speed := -rv.linear_velocity.dot(rv.global_basis.z)
		rv.set_gear(1 if speed < 4.0 else 2 if speed < 7.5 else 3 if speed < 11.5 else 4)
		var wanted := lerpf(15.0, 5.0, clampf(absf(angle) * 2.0, 0.0, 1.0))
		rv.control_override = {"throttle": clampf((wanted - speed) * 0.4, 0, 1), "brake": clampf((speed - wanted - 2.0) * 0.3, 0, 1), "steering": clampf(angle * 1.8 / limit, -1, 1)}
		stopped = stopped + delta if rv.linear_velocity.length() < 0.5 else 0.0
		if Engine.get_physics_frames() % 120 == 0:
			print("DISPATCH_DEMO_AUTO %.0fs node %d/%d %.0fm off, v=%.1f gear=%d up=%.2f at=%s engine=%.0f fuel=%.0f tires=%s strike=%s power=%.0f throttle=%.1f angle=%.2f wanted=%.1f pitch=%.2f" % [elapsed - from, next, path.size(), path[next].distance_to(here), speed, rv.gear, rv.global_basis.y.y, rv.global_position, rv.get_engine().health if rv.get_engine() != null else -1.0, rv.current_fuel, rv.wheel_health, network.strikes.stage, rv.current_power, rv.control_override.get("throttle", 0.0), angle, wanted, rv.global_basis.z.y])
		if stopped > 8.0 or next >= path.size() - 1: break
		await get_tree().physics_frame
	rv.control_override = {}
	for part: String in ["CraftingStation", "BatterySocket"]:
		var device: Item = rv.get_node_or_null(part)
		print("DISPATCH_DEMO part %s %s" % [part, "gone" if device == null else "health=%.0f lost=%s destroyed=%s parent=%s" % [device.current_health, device.support_lost, device.is_destroyed, device.get_parent().name]])
	var waiting := get_tree().get_nodes_in_group("monsters").any(func(actor: Node) -> bool: return actor is BarrelMan and WorldEntities.same_world(actor, rv) and _off_route(actor.global_position) < ROUTE_WIDTH)
	print("DISPATCH_DEMO %s: no Barrel Man stands on the road" % ("ok" if not waiting else "FAIL"))
	print("DISPATCH_DEMO %s: the dead station is still the one on the list" % ("ok" if _listed() else "FAIL"))
	print("DISPATCH_DEMO bed: '%s'" % (rv.get_node("CraftingStation").craft_rejection_reason("printed_player") if rv.has_node("CraftingStation") else "gone"))
	print("DISPATCH_DEMO drive %.0f s, stopped %.0f m from the end of the road, health=%.0f, engine=%s" % [elapsed - from, Vector2(rv.global_position.x, rv.global_position.z).distance_to(station.connection), player.current_player_health, rv.energy.engine_running])
	await _expect(func() -> bool: return player.interaction._control_hints._bindings == {"S": "Brake"}, "the road end teaches braking", 2.0)
	await _press_key(KEY_S, 3.0)
	await _expect(func() -> bool: return player.interaction._control_hints._bindings == {"E": "Leave seat"}, "stopping at the road end teaches leaving the seat", 3.0)
	await _shoot("08_drive_end")


## Whether a person gets from the end of the road to the court in front of the door.
func _walkable(site: SitePlan) -> bool:
	const CELL := 0.4
	const HALF_WIDTH := 14.0
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = CylinderShape3D.new()
	query.shape.radius = 0.45
	query.shape.height = 0.8
	query.exclude = [player.get_rid(), rv.get_rid()]
	var space := player.get_world_3d().direct_space_state
	var field: WorldField = $WorldGenerator.field
	var length := site.connection.distance_to(site.door_court)
	var ahead := site.connection.direction_to(site.door_court)
	var open: Array[Vector2i] = [Vector2i.ZERO]
	var seen: Dictionary = {}
	while not open.is_empty():
		var cell: Vector2i = open.pop_back()
		if seen.has(cell) or absf(cell.x * CELL) > HALF_WIDTH or cell.y < 0: continue
		seen[cell] = true
		if cell.y * CELL >= length: return true
		var at := _ground(field, site.connection + ahead * cell.y * CELL + ahead.orthogonal() * cell.x * CELL, 1.0)
		query.transform = Transform3D(Basis.IDENTITY, at)
		if space.intersect_shape(query, 8).any(func(hit: Dictionary) -> bool: return not RVConnection.is_rv(RVConnection.resolve(hit.collider))): continue
		for step_to: Vector2i in [Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.DOWN]: open.append(cell + step_to)
	return false


func _face(at: Vector3, shot: String, from := Vector3.INF) -> void:
	await _frame(at, from)
	await _shoot(shot)


func _frame(at: Vector3, from: Vector3) -> void:
	var map := player.get_world_3d().navigation_map if from == Vector3.INF else RID()
	if from.is_finite(): player.global_position = from + Vector3.UP * 0.8
	elif manager.interior != null:
		map = manager.interior.navigation.get_navigation_map()
		var near := NavigationServer3D.map_get_closest_point(map, at + (player.global_position - at).slide(Vector3.UP).normalized() * 2.4)
		player.global_position = near + Vector3.UP * 0.1
	player.velocity = Vector3.ZERO
	for i in 20: await get_tree().physics_frame
	player.look_at(Vector3(at.x, player.global_position.y, at.z))
	player.camera.look_at(at)


func _gallery_shot(shot: String) -> void:
	var clock: WorldClock = $WorldClock
	if shot == "slender-speaker":
		if not await _until(func() -> bool: return is_instance_valid(giant), 40.0):
			Gallery.fail(get_tree(), "the Slender Speaker did not arrive")
			return
		if not await _until(func() -> bool: return entrance.gap() <= 16.0, 40.0):
			Gallery.fail(get_tree(), "the Slender Speaker did not approach")
			return
		var to := giant.global_position - player.global_position
		player.rotation.y = atan2(-to.x, -to.z) - deg_to_rad(14.0)
		player.camera.rotation.x = atan2(6.3 + to.y, 16.0)
		player.camera.fov = 71.0
	elif shot in ["megashelter-exterior", "dispatch-room"]:
		var building := await _entrance(station.id)
		clock.running = false
		clock.set_time(1, 16.2)
		clock.weather.set_weather(Vector3(0, 0, 0.5), true)
		player.camera.fov = 66.0
		if shot == "megashelter-exterior":
			_holding(ItemNames.BATTERY)
			var door := grounds.world(grounds.door + Vector2(-7, 28))
			await _frame(building.global_position + Vector3.UP * 12.04, _ground($WorldGenerator.field, door, 0))
			await get_tree().create_timer(1.0).timeout
		else:
			await manager.enter(player, building, station.id, building.get_meta("poi_seed"))
			var room := manager.interior.station.room
			player.global_transform = room.room.global_transform * Transform3D(Basis.IDENTITY, Vector3(0, 0.1, 1.6))
			player.camera.rotation = Vector3.ZERO
			_holding(ItemNames.BATTERY)
			room.socket_control.interact(player)
			if not await _until(func() -> bool: return room.awake >= 1.0, 20.0):
				Gallery.fail(get_tree(), "the dispatch room did not power on")
				return
	else:
		await get_tree().create_timer(2.5).timeout
		clock.running = false
		var building := await _entrance(HOME)
		await manager.enter(player, building, HOME, building.get_meta("poi_seed"))
		await manager.enter_link(&"megashelter_stairwell")
		await manager.enter_link(&"bunker")
		if not await _until(func() -> bool: return loot.size() == KEY_LOOT.size(), 10.0):
			Gallery.fail(get_tree(), "the bunker did not stage")
			return
		_still_overprint()
		var inside := manager.interior
		var trap: BarrelMan = _barrels(inside).filter(func(actor: BarrelMan) -> bool: return inside.floor_at(actor.global_position) == 0)[0]
		if shot != "bunker-flooded":
			player._set_active_slot(0)
			player._toggle_flashlight()
		if shot == "barrel-man":
			await _frame(trap.global_position + Vector3.UP * 0.6, Vector3.INF)
		else:
			var pool: Vector3 = inside.rooms[_room(inside, FLOOD_ROOM)].global_position
			var from := inside.to_global(Vector3(0.6, -4.4, 11.5))
			var target := pool + Vector3.UP
			if shot == "raker":
				raker.set_physics_process(false)
				raker.global_position = inside.to_global(RAKER_SPOT)
				raker.look_at(Vector3(from.x, raker.global_position.y, from.z))
				raker.reset_physics_interpolation()
				target = raker.global_position + Vector3.UP * 1.1
			player.camera.fov = 63.0
			await _frame(target, from)
	await Gallery.finish(get_window())


func _shoot(shot: String) -> void:
	if DisplayServer.get_name() == "headless": return
	for i in 2: await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(CAPTURES + shot + ".png")
