class_name OpeningRun
extends Node3D
## Production only. The demo supplies its own vehicle, walk, survey and orders.
const PARTS := "Replacement parts at the station. Follow the red lights."
const TERMINAL := "Take the field terminal from the rear wall. It tracks the vehicle."
## Farther from the RV than this, the player has left without it.
const TERMINAL_RANGE := 15.0
const EXTRAS := ["lighting/chemical_lightstick", "lighting/road_flare", "repair/duct_tape", "medical/painkillers"]
var rv: Chassis:
	get: return get_parent().get_node("NewRv/Chassis") as Chassis
var player: CharacterBody3D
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
var _released := false ## The player has supplied a station after the opening, so the order is over.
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
	player = world.get_node("Player")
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
		_stock()
	world.ready_for_play.connect(_ready_for_play.bind(fresh), CONNECT_ONE_SHOT)


func _stock() -> void:
	var dice := (field.opening.plan as SitePlan).rng("driver_box", 1)
	for path in ["flashlight", "food/canned_food", "food/energy_bar", "medical/bandage",
			"recovery_jack", "gas_can_empty", EXTRAS[dice.randi_range(0, EXTRAS.size() - 1)]]:
		var prop: Item = load("res://props/%s.tscn" % path).instantiate()
		prop.presentation_only = true
		add_child(prop)
		if prop is Flashlight: prop.charge = Flashlight.FULL_CHARGE * 0.5
		rv.stored_items.append({"name": prop.item_name, "is_large": prop.is_large,
			"scene_path": prop.scene_file_path, "state": prop.capture_item_state()})
		prop.free()
	var reader := preload("res://props/field_terminal.tscn").instantiate() as FieldTerminal
	rv.add_child(reader)
	reader.confirm_placement(rv.global_transform * Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(1.745, 1.54, 2.55)),
		rv, rv.get_node("RightRear"))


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


func _order() -> void:
	var feed: Control = player.health_bar.feed
	if run.phase == "preparing": feed.show_order(PARTS if _terminal_told else TERMINAL)
	elif run.order_pending: feed.show_order("Station %s requires power. Locate the station." % _code())


func _terminal_settled() -> bool:
	if run.phase != "preparing": return true
	if player.inventory.items.any(func(item: Dictionary) -> bool: return item.get("scene_path", "") == FieldTerminal.SCENE): return true
	return not WorldEntities.same_world(player, rv) or player.global_position.distance_to(rv.global_position) > TERMINAL_RANGE


func _process(delta: float) -> void:
	if not _awake or not is_instance_valid(player): return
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
		player.health_bar.feed.clear_order()
	elif run.order_pending and rv.has_usable_power() and cab != null and cab.ready_for_reminder():
		cab.insert(PackedStringArray(["survey station %s . battery required ." % SupervisorVoice.code(_code())]), false)
		run.order_pending = false


func _remind(delta: float, cab: DispatchSpeaker) -> void:
	if _repeated or player.is_player_dead: return
	if get_parent().get_node("PoiInstances").active_id == field.opening.id:
		_repeated = true
		return
	var grounds := field.grounds(field.opening.plan)
	var gap := grounds.world(grounds.door).distance_to(Vector2(player.global_position.x, player.global_position.z))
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
