class_name RelayStation
extends Node
## Runs one relay station's dispatch room: takes deliveries and the battery, lets the
## supervisor speak, and brings the building's lights back when the power returns.

## How the supervisor says each demand; every word must be in the word bank.
const SPOKEN := {
	"Gasoline Can": "gasoline", "Battery": "battery", "Engine Repair Kit": "engine repair kit",
	"Flashlight": "flashlight", "Road Flare": "road flare", "Pistol Ammo": "pistol ammunition",
	"Bandage": "bandage", "Duct Tape": "duct tape", "Tire Patch Kit": "tire patch kit",
}
const ROOM_DELAY := 0.55 ## Seconds between rooms as the light spreads.
const CALM := 1.15 ## Heartbeats per second, unhurt and near death.
const FAILING := 2.4

var inside: Node3D ## The PoiInterior.
var room: DispatchRoom
var network: DispatchNetwork ## Null where a building is shown without a world.
var id := ""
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
	_refresh()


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
	if network.completed(id): room.speak(PackedStringArray(["delivery received .", _commendation(), "new demands on file ."]))
	else: room.speak(PackedStringArray(["item received .", "%s more required ." % _digits(network.need(id).count)]))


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
	room.speak(PackedStringArray(["power restored .", "station %s online ." % _spoken_code(), _commendation()]))
	_spread_light()


## Lamps come back one room after another, away from the machine. Failed circuits stay dark.
func _spread_light() -> void:
	var failed := MegashelterInteriorLighting.dark_room_ids(inside.layout, inside.profile)
	var order: Array = inside.rooms.filter(func(module: PoiRoom) -> bool: return module != room.room and str(module.name) not in failed)
	order.sort_custom(func(a: PoiRoom, b: PoiRoom) -> bool:
		return a.global_position.distance_squared_to(room.global_position) < b.global_position.distance_squared_to(room.global_position))
	var spread := create_tween()
	for module: PoiRoom in order:
		spread.tween_interval(ROOM_DELAY)
		spread.tween_callback(func() -> void:
			MegashelterInteriorLighting.restore(module)
			get_node("/root/Sfx").play(preload("res://assets/audio/events/rv/light_switch.tres"), module, Vector3(0, 3, 0)))


func _repeat() -> void:
	if not _awake(): return
	room.tube.press(room.device.get_node("RepeatButton"), 0.008)
	if network == null: return
	room.speak(PackedStringArray(["station %s ." % _spoken_code()]) + _demand_lines() + PackedStringArray([_quota_line()]))


func _demand_lines() -> PackedStringArray:
	var want := network.need(id)
	if want.is_empty(): return PackedStringArray(["no new demands ."])
	return PackedStringArray(["demand . %s . %s ." % [SPOKEN[want.item], _digits(want.count)]])


func _quota_line() -> String:
	if network.dispatch == null: return "end of message ."
	var quota := network.dispatch.quota
	if quota.phase == DispatchQuota.Phase.STRIKE: return "strike authorized . level %s ." % _digits(quota.strike_level)
	if quota.phase == DispatchQuota.Phase.WARNING: return "warning . quota overdue ."
	var hours := ceili(quota.remaining(network.now()) / DispatchProfile.HOUR)
	return "quota %s days %s hours ." % [_digits(hours / 24), _digits(hours % 24)]


func _commendation() -> String:
	return "commendation %s ." % _digits(network.commendation() if network != null else 0)


func _spoken_code() -> String:
	var code := network.code(id) if network != null else ""
	if code.length() < 2: return ""
	return "%s %s" % [WordBank.LETTERS[code.unicode_at(0) - 65], _digits(code.substr(1).to_int())]


static func _digits(value: int) -> String:
	return " ".join(Array(str(value).split("")).map(func(digit: String) -> String: return WordBank.DIGITS[digit.to_int()]))
