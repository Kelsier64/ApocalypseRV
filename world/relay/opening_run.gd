class_name OpeningRun
extends Node3D
## Production only. The demo supplies its own vehicle, walk, survey and orders.
const PARTS := "Replacement parts at the station. Follow the red lights."
const TERMINAL := "Take the field terminal from the item box. It tracks the vehicle."
## Farther from the RV than this, someone has left without it.
const TERMINAL_RANGE := 15.0
var rv: Chassis:
	get: return get_parent().get_node("NewRv/Chassis") as Chassis
var run: StartRun
var field: WorldField
var network: DispatchNetwork
var _cell: BatteryState
var _awake := false
var _briefing := false
var _elapsed := 0.0
var _queued := false
var _nearest := INF
var _idle := 0.0
var _repeated := false
var _marked := false
var _terminal_told := false ## The terminal was taken or passed over, so the next order is up.
var _released := false ## A station was supplied after the opening, so the order is over.
var _display: MeshInstance3D

## The last charge lasts only for this playback. Removing or saving it always
## yields the dead cell, even if the player interrupts the recording.
class LastCharge extends BatteryState:
	func snapshot() -> Dictionary:
		var data := super.snapshot()
		data.condition = 0.0
		data.charge = 0.0
		return data

	func item_state() -> Dictionary:
		var state := super.item_state()
		state.condition = 0.0
		return state


func setup(world: Node, fresh: bool) -> void:
	run = world.get_node("StartRun")
	network = world.get_node("DispatchNetwork")
	field = world.get_node("WorldGenerator").field
	run.phase_changed.connect(_phase)
	network.delivered.connect(func(id: String):
		if id == field.opening.id: run.home_supplied = true)
	if fresh:
		rv.current_fuel = 0.0
		rv.get_engine().health = 0.0
		_cell = LastCharge.new()
		rv.get_node("BatterySocket").installed_battery = _cell
		DriverBox.stock(rv, self, (field.opening.plan as SitePlan).rng("driver_box", 1))
	world.ready_for_play.connect(_ready_for_play.bind(fresh), CONNECT_ONE_SHOT)


func _ready_for_play(fresh: bool) -> void:
	OpeningWalk.place(self, field, fresh)
	_light_display()
	_scuff.call_deferred()
	if not fresh:
		_awake = true
		_terminal_told = true
		_order()


## The management tablet has a static overview decal instead of a powered viewport.
## A checkpoint replaces the vehicle's mounts after the world is ready, so look again then.
func _light_display() -> void:
	if not is_instance_valid(_display): _display = rv.get_node_or_null("TabletScreen/Details/Display") as MeshInstance3D
	if is_instance_valid(_display): _display.visible = rv.has_usable_power()


func _scuff() -> void:
	var side := rv.get_node("StructureSlots").panel("left_1") as RVStructurePanel
	if side != null: side.get_node("PanelWear").scuffs = 0.55


func wake() -> void:
	if _awake: return
	_awake = true
	_briefing = true
	_order()
	_play()


func _play() -> void:
	var speaker := _speaker()
	if speaker == null or not speaker.powered: return
	_queued = true
	speaker.play_briefing()
	speaker.speaker.finished.connect(_finished.bind(speaker))


func _finished(cab: DispatchSpeaker) -> void:
	if _briefing and cab.speaker.stream == OpeningBriefing.CLIP: _blackout()


func _blackout() -> void:
	_briefing = false
	_cell.charge = 0.0
	_cell.condition = 0.0
	for device in rv.get_equipment():
		if device is SurveyTablet: device.record.frame = {}
	rv.power_changed.emit(rv.current_power, rv.max_power)


func _speaker() -> DispatchSpeaker:
	for device in rv.get_equipment():
		if device is DispatchSpeaker: return device
	return null


func _code() -> String:
	return RelayDirectory.code(field.opening.second_id, field.profile)


func _phase(value: String) -> void:
	if value != "started": return
	run.order_pending = true
	_order()


## Everyone in this world, indoors too. A checkpoint may hold a second world beside it.
func _crew() -> Array[Node3D]:
	return Players.all(self).filter(func(player: Node3D) -> bool: return get_parent().is_ancestor_of(player))


## The orders of the player at this machine.
func _feed() -> Control:
	for player in _crew():
		if PlayerControls.of(player).is_local(): return player.health_bar.feed
	return null


func _order() -> void:
	var feed := _feed()
	var order := ""
	if run.phase == "preparing": order = PARTS if _terminal_told else TERMINAL
	elif run.order_pending: order = "Station %s requires power. Locate the station." % _code()
	if order.is_empty(): return
	if Coop.hosting(): run.opening_order = order
	if feed != null: feed.show_order(order)


func _terminal_settled() -> bool:
	if run.phase != "preparing": return true
	return _crew().any(func(player: Node3D) -> bool:
		return player.inventory.items.any(func(item: Dictionary) -> bool: return item.get("scene_path", "") == FieldTerminal.SCENE) \
			or not WorldEntities.same_world(player, rv) or player.global_position.distance_to(rv.global_position) > TERMINAL_RANGE)


func _process(delta: float) -> void:
	if not _awake or _crew().is_empty(): return
	var cab := _speaker()
	_light_display()
	if not _terminal_told and _terminal_settled():
		_terminal_told = true
		_order()
	if _briefing:
		_elapsed += delta
		if cab != null and cab.powered:
			if not _queued: _play()
			if cab.speaker.stream == OpeningBriefing.CLIP and cab.speaking(): return
		# Muting or removing the speaker must not extend the last charge.
		if _elapsed >= OpeningBriefing.CLIP.get_length(): _blackout()
		return
	if not _marked and rv.has_usable_power():
		for device in rv.get_equipment():
			if device is SurveyAntenna and device.powered and not device.frame.is_empty():
				mark_station(device.survey, field, device.frame.stamp)
				device.retune()
				# Restored mounts have no scene-authored preset_antenna path.
				for tablet in rv.get_equipment():
					if tablet is SurveyTablet and tablet.mount_support == rv.get_node("DriverSeat") \
							and tablet.record.vehicle.is_empty() and tablet.pair(device):
						device.listener = tablet.persistent_id
				_marked = true
				break
	if run.phase == "preparing":
		_remind(delta, cab)
	elif _released: return
	elif network.dispatch != null and not network.dispatch.reached().is_empty():
		# Any station will do: the second one is an offer, not a gate.
		_released = true
		run.order_pending = false
		if Coop.hosting(): run.opening_order = ""
		var feed := _feed()
		if feed != null: feed.clear_order()
	elif run.order_pending and rv.has_usable_power() and cab != null and cab.ready_for_reminder():
		cab.insert(PackedStringArray(["survey station %s . battery required ." % SupervisorVoice.code(_code())]), false)
		run.order_pending = false


func _remind(delta: float, cab: DispatchSpeaker) -> void:
	var crew: Array[Node3D] = _crew().filter(func(player: Node3D) -> bool: return player.get("is_player_dead") != true)
	if _repeated or crew.is_empty(): return
	if get_parent().get_node("PoiInstances").active_id == field.opening.id \
			or crew.any(func(player: Node3D) -> bool: return player.get_parent() is PoiInterior and player.get_parent().instance_id == field.opening.id):
		_repeated = true
		return
	var grounds := field.grounds(field.opening.plan)
	# Places inside a building say nothing about the way there.
	var outside: Array[Node3D] = crew.filter(func(player: Node3D) -> bool: return WorldEntities.same_world(self, player))
	var gap := INF
	for player in outside if not outside.is_empty() else crew:
		gap = minf(gap, grounds.world(grounds.door).distance_to(Vector2(player.global_position.x, player.global_position.z)))
	if gap < _nearest - 1.0:
		_nearest = gap
		_idle = 0.0
	_idle += delta
	if _idle < OpeningBriefing.REPEAT: return
	if cab != null and cab.powered and not cab.ready_for_reminder(): return
	_repeated = true
	if cab != null and cab.ready_for_reminder(): cab.remind(PackedStringArray([OpeningBriefing.ORDER]))


## The previous driver filed only the opening station. Its dot is as tight as the receiver's best fix.
static func mark_station(survey: SignalSurvey, world: WorldField, stamp: String) -> void:
	var station := RelayDirectory.station(world, world.opening.id)
	survey.frequency = station.frequency
	survey.fixes[station.id] = {"point": station.point, "radius": SignalSurvey.FINAL_RADIUS, "stamp": stamp, "visited": false}
