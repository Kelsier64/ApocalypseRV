class_name RelayStation
extends Node
## Runs one relay station's dispatch room: takes the battery and what the player puts in the port, lets the supervisor
## speak through the whole building, and brings its lights and air back when the power returns.

const ROOM_DELAY := 0.55 ## Seconds between rooms as the light spreads.
const SIGN_ON := 1.6 ## Seconds the first fans run before the building names itself.
const CALM := 1.15 ## Heartbeats per second, unhurt and near death.
const FAILING := 2.4

var inside: Node3D ## The PoiInterior.
var room: DispatchRoom
var network: DispatchNetwork ## Null where a building is shown without a world.
var id := ""
var ducts: Dictionary[PoiRoom, StationDuct] = {} ## Every room but the dispatch room.
var own_duct: StationDuct ## The dispatch room's, over the machine; the terminal speaks for it.
var _loaded := {} ## The inventory record lying in the open port.
var _taken := 0 ## Sent items the supervisor has not answered yet: wanted and unwanted.
var _refused := 0
var _present := false
var _next := 0.0
var _replica := false


func setup(interior: Node3D, dispatch_room: DispatchRoom, world_network: DispatchNetwork) -> void:
	inside = interior
	room = dispatch_room
	network = world_network
	_replica = Coop.guest()
	id = DispatchNetwork.station_of(inside.instance_id)
	var online := powered()
	room.abandon(not online)
	if online: room.charge(true)
	for control: RelayControl in [room.port_control, room.leaf_control]:
		control.used = func(_player: Node3D) -> void: _use_hatch()
		control.hint = func(_player: Node3D) -> String: return _hatch_hint()
	for control: RelayControl in [room.port_control, room.leaf_control, room.mouth_control]:
		control.accepts = _takes_held
		control.put = _load
	room.mouth_control.used = _reach_in
	room.mouth_control.hint = _mouth_hint
	room.terminal_control.used = func(_player: Node3D) -> void: _repeat()
	room.terminal_control.hint = func(_player: Node3D) -> String: return "Repeat message" if _awake() else "No power"
	room.socket_control.used = _install
	room.socket_control.hint = _socket_hint
	room.woke.connect(_woke)
	room.spoke.connect(_repeat_aloud)
	_refresh()


## Call once every room stands.
func wire() -> void:
	own_duct = StationDuct.fit(room.room, false)
	for module: PoiRoom in inside.rooms:
		if module != room.room: ducts[module] = StationDuct.fit(module)
	if not powered(): return
	own_duct.ventilate(true)
	for module in _working_rooms(): ducts[module].ventilate(true)


## The other rooms and the roof say what the terminal says.
func _repeat_aloud(clip: AudioStream, caption: String) -> void:
	for duct: StationDuct in ducts.values(): duct.say(clip, caption)
	if network != null: network.call_out(id, clip, caption)


func powered() -> bool:
	return network == null or network.online(id)


func _process(delta: float) -> void:
	var present := Players.all(self).any(func(person: Node3D) -> bool: return WorldEntities.same_world(room, person) and room.contains(person.global_position))
	if not _replica and present and not _present and _awake() and not room.speaking: room.notice()
	_present = present
	# The one beating line shows whoever stands nearest. With nobody alive here it may show the dead.
	var player := Players.nearest(Players.here(room), room.global_position)
	if player == null: player = Players.nearest(Players.all(self), room.global_position)
	if player != null:
		var health: float = clampf(player.get("current_player_health") / maxf(player.get("max_player_health"), 1.0), 0.0, 1.0)
		room.beats = lerpf(FAILING, CALM, health)
	if network != null: room.fallen = network.deaths
	if not _replica:
		if not _loaded.is_empty(): DisposableLight.advance_record(_loaded, delta)
		if _taken + _refused > 0 and room.shipments.is_empty() and not room.speaking: _answer()
	_next -= delta
	if _next <= 0.0:
		_next = 1.0
		if _replica and room.abandoned == powered():
			room.abandon(not powered())
			if powered(): room.charge(true)
		_refresh()


func _awake() -> bool:
	return not room.abandoned and room.awake >= 1.0


func _refresh() -> void:
	var rows: Array = [["NONE", ""]]
	var want := network.need(id) if network != null else {}
	if not want.is_empty() and not want.power:
		rows = Array(DispatchRoom.fold(String(want.item).to_upper()).split("\n")).map(func(row: String) -> Array: return [row, ""])
		rows[-1][1] = "x%d" % want.count
	var page := {"code": network.code(id) if network != null else "", "state": "ONLINE", "need": rows,
		"quota": network.quota_text() if network != null else "--"}
	if page == room.status: return
	room.status = page
	if not room.speaking: room.refresh()


## Whether the station still waits for a supply. Otherwise its hatch stays shut.
func _wants() -> bool:
	if network == null or not _awake(): return false
	var want := network.need(id)
	return not want.is_empty() and not want.power


func _hatch_hint() -> String:
	if room.opening and (_loaded.is_empty() or _awake()): return "Close hatch"
	if not _awake(): return "No power"
	if not room.hatch_ready() and not room.shipments.is_empty(): return "Sending"
	return "Open hatch" if _wants() else "Locked"


## Nothing here tells whether the item is the right one.
func _mouth_hint(player: Node3D) -> String:
	if not _loaded.is_empty(): return "Take item back"
	if player.get_active_item_name().is_empty(): return "Close hatch"
	return "Put item in" if TubeRun.takes(player.inventory.active_item()) else "Too large"


func _use_hatch() -> void:
	if _replica: return
	if room.hatch_open(): _close()
	elif room.hatch_ready() and _wants(): room.open_hatch()


func _reach_in(player: Node3D) -> void:
	if _replica: return
	if not room.hatch_open(): return
	if not _loaded.is_empty(): _take_back(player)
	elif player.get_active_item_name().is_empty(): _close()
	elif _takes_held(player):
		var item: Dictionary = player.inventory.active_item()
		player.consume_active_item()
		_load(item)


## Whether the held item can go into the open, empty port, wherever on the port the player aims.
func _takes_held(player: Node3D) -> bool:
	return room.hatch_open() and _loaded.is_empty() and TubeRun.takes(player.inventory.active_item())


func _load(item: Dictionary) -> void:
	if _replica: return
	_loaded = item
	room.put(load(item.scene_path))
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/release.tres"), room.mouth_control, DispatchRoom.MOUTH)


func _take_back(player: Node3D) -> void:
	if not room.settled() or not player.add_item(_loaded.name, _loaded.is_large, _loaded.scene_path, _loaded.state): return
	_empty_port()
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/pickup.tres"), room.mouth_control, DispatchRoom.MOUTH)


func _empty_port() -> void:
	_loaded = {}
	room.take()


## Only this sends an item, and it counts at once: leaving or dying while it travels loses nothing.
## Without power there is no suction, so an item keeps the hatch open.
func _close() -> void:
	if not _loaded.is_empty():
		if not _awake(): return
		if inside.is_opening_floor() and StartRun.quiet(network.get_parent()) and (
				_loaded.name in DispatchNetwork.rules().power_items or _loaded.name == ItemNames.GAS_CAN
				or _loaded.name == RecipeCatalog.find("engine_repair_kit").display_name):
			_refused += 1
			leave_goods()
		elif network.offer(id, _loaded.name): _taken += 1
		else: _refused += 1
		_loaded = {}
	room.close_hatch()
	_refresh()


## Abandoned or refused goods land below the port, where the building remembers them.
func leave_goods() -> void:
	if _loaded.is_empty(): return
	var item: Item = load(_loaded.scene_path).instantiate()
	item.item_name = _loaded.name
	item.is_large = _loaded.is_large
	item.restore_item_state(_loaded.state)
	inside.entities.add_child(item)
	item.global_transform = Transform3D(room.port.global_basis.orthonormalized(), room.port.to_global(Vector3(0, 0.5, 1.3)))
	_empty_port()


## Once the tube is empty the supervisor answers everything that went through it.
func _answer() -> void:
	var done := _taken > 0 and network.completed(id)
	var lines := PackedStringArray()
	if _taken > 0 and not done: lines.append("item received .")
	if _refused > 0: lines.append("item refused .")
	if done:
		lines.append_array(PackedStringArray(["delivery received .", _commendation()]))
		lines.append_array(_unlocked())
		var weather := network.forecast(id)
		if not weather.is_empty(): lines.append(weather)
		lines.append("new demands on file .")
	elif _refused > 0: lines.append_array(_demand_lines())
	else: lines.append("%s more required ." % SupervisorVoice.digits(network.need(id).count))
	_taken = 0
	_refused = 0
	room.speak(lines)


func _socket_hint(player: Node3D) -> String:
	if room.charged: return "Locked"
	return "Insert battery" if DispatchNetwork.powers(player.inventory.active_item()) else "Hold a battery"


func _install(player: Node3D) -> void:
	if _replica: return
	if network == null or room.charged: return
	var held: Dictionary = player.inventory.active_item()
	if not DispatchNetwork.powers(held) or not network.offer(id, held.name): return
	player.consume_active_item()
	room.charge()
	create_tween().tween_callback(room.come_online).set_delay(DispatchRoom.LOCKING + 0.5)


func _woke() -> void:
	_refresh()
	own_duct.ventilate()
	_spread_light()
	network.owe_sign_on(id)
	create_tween().tween_callback(func() -> void:
		var lines := PackedStringArray([SupervisorVoice.sign_on(network, id), "power restored .", _commendation()]) + _unlocked()
		if network.open_record(id) > 0: lines.append("survey record received .")
		lines.append_array(_demand_lines())
		lines.append(SupervisorVoice.quota(network))
		room.speak(lines, SupervisorVoice.ident())).set_delay(SIGN_ON)


## Rooms whose circuits still work, besides the dispatch room.
func _working_rooms() -> Array:
	var failed := MegashelterInteriorLighting.dark_room_ids(inside.layout, inside.profile)
	return inside.rooms.filter(func(module: PoiRoom) -> bool: return module != room.room and str(module.name) not in failed)


## Lamps and fans come back one room after another, away from the machine. Failed circuits stay dark and still.
func _spread_light() -> void:
	var order := _working_rooms()
	order.sort_custom(func(a: PoiRoom, b: PoiRoom) -> bool:
		return a.global_position.distance_squared_to(room.global_position) < b.global_position.distance_squared_to(room.global_position))
	var spread := create_tween()
	for module: PoiRoom in order:
		spread.tween_interval(ROOM_DELAY)
		spread.tween_callback(func() -> void:
			MegashelterInteriorLighting.restore(module, int(inside.layout.seed))
			ducts[module].ventilate()
			get_node("/root/Sfx").play(preload("res://assets/audio/events/rv/light_switch.tres"), module, Vector3(0, 3, 0)))


func _repeat() -> void:
	if _replica: return
	if not _awake(): return
	room.tube.press(room.device.get_node("RepeatButton"), 0.008)
	if network == null: return
	room.speak(PackedStringArray(["station %s ." % SupervisorVoice.code(network.code(id))]) + _demand_lines() + PackedStringArray([SupervisorVoice.quota(network)]))


func _demand_lines() -> PackedStringArray:
	var want := network.need(id)
	if want.is_empty(): return PackedStringArray(["no new demands ."])
	return PackedStringArray(["demand . " + SupervisorVoice.demand(want.item, want.count)])


func _unlocked() -> PackedStringArray:
	var item := network.just_unlocked(id)
	return SupervisorVoice.unlocked(item) if not item.is_empty() else PackedStringArray()


func _commendation() -> String:
	return "commendation %s ." % SupervisorVoice.digits(network.commendation() if network != null else 0)

