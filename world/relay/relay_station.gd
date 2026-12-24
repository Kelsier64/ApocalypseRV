class_name RelayStation
extends Node
## Runs one relay station's dispatch room: takes deliveries and the battery, lets the supervisor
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
var _present := false
var _next := 0.0


func setup(interior: Node3D, dispatch_room: DispatchRoom, world_network: DispatchNetwork) -> void:
	inside = interior
	room = dispatch_room
	network = world_network
	id = DispatchNetwork.station_of(inside.instance_id)
	var online := powered()
	room.abandon(not online)
	if online: room.charge(true)
	room.port_control.used = _deliver
	room.port_control.hint = _port_hint
	room.terminal_control.used = func(_player: Node3D) -> void: _repeat()
	room.terminal_control.hint = func(_player: Node3D) -> String: return "Repeat message" if _awake() else "No power"
	room.socket_control.used = _install
	room.socket_control.hint = _socket_hint
	room.woke.connect(_woke)
	room.sent.connect(_received)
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
	var player := get_tree().get_first_node_in_group(Groups.PLAYER) as Node3D
	var present := player != null and WorldEntities.same_world(room, player) and room.contains(player.global_position)
	if present and not _present and _awake() and not room.speaking: room.notice()
	_present = present
	if player != null:
		var health: float = clampf(player.get("current_player_health") / maxf(player.get("max_player_health"), 1.0), 0.0, 1.0)
		room.beats = lerpf(FAILING, CALM, health)
	if network != null: room.fallen = network.deaths
	_next -= delta
	if _next <= 0.0:
		_next = 1.0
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


func _port_hint(player: Node3D) -> String:
	if not _awake(): return "No power"
	if room.delivery >= 0.0: return "Sending"
	return "Send item" if not player.get_active_item_name().is_empty() else "Repeat demand"


func _deliver(player: Node3D) -> void:
	if network == null or not _awake() or room.delivery >= 0.0: return
	var held: String = player.get_active_item_name()
	if held.is_empty():
		_repeat()
		return
	var scene_path: String = player.inventory.active_item().get("scene_path", "")
	if scene_path.is_empty() or not network.offer(id, held):
		room.speak(PackedStringArray(["item refused ."]) + _demand_lines())
		return
	player.consume_active_item()
	room.send(load(scene_path))
	_refresh()


func _received() -> void:
	if network == null: return
	if network.completed(id):
		var lines := PackedStringArray(["delivery received .", _commendation()]) + _unlocked()
		var weather := network.forecast(id)
		if not weather.is_empty(): lines.append(weather)
		lines.append("new demands on file .")
		room.speak(lines)
	else: room.speak(PackedStringArray(["item received .", "%s more required ." % SupervisorVoice.digits(network.need(id).count)]))


func _socket_hint(player: Node3D) -> String:
	if room.charged: return "Locked"
	return "Insert battery" if DispatchNetwork.powers(player.get_active_item_name()) else "Hold a battery"


func _install(player: Node3D) -> void:
	if network == null or room.charged: return
	var held: String = player.get_active_item_name()
	if not DispatchNetwork.powers(held) or not network.offer(id, held): return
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

