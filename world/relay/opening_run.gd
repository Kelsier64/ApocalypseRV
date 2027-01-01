class_name OpeningRun
extends Node3D
## Production only. The demo supplies its own vehicle, walk, survey and orders.
const PARTS := "Replacement parts at the station. Follow the red lights."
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
var _logged := false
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
	# The management tablet has a static overview decal instead of a powered viewport.
	_display = rv.get_node_or_null("TabletScreen/Details/Display") as MeshInstance3D
	if is_instance_valid(_display): _display.visible = rv.has_usable_power()
	_scuff.call_deferred()
	if not fresh:
		_awake = true
		_order()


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
	if run.phase == "preparing": feed.show_order(PARTS)
	elif run.order_pending: feed.show_order("Station %s requires power. Locate the station." % _code())


func _process(delta: float) -> void:
	if not _awake or not is_instance_valid(player): return
	var cab := _speaker()
	if is_instance_valid(_display): _display.visible = rv.has_usable_power()
	if _briefing:
		_elapsed += delta
		if cab != null and cab.powered:
			if not _queued: _play()
			if cab.speaker.stream == OpeningBriefing.CLIP and cab.speaking(): return
		# Muting or removing the speaker must not extend the last charge.
		if _elapsed >= OpeningBriefing.CLIP.get_length(): _blackout()
		return
	if not _logged and rv.has_usable_power():
		for device in rv.get_equipment():
			if device is SurveyAntenna and device.powered and not device.frame.is_empty():
				log_example(device.survey, field, device.frame.stamp)
				device.retune()
				# Restored mounts have no scene-authored preset_antenna path.
				for tablet in rv.get_equipment():
					if tablet is SurveyTablet and tablet.mount_support == rv.get_node("DriverSeat") \
							and tablet.record.vehicle.is_empty() and tablet.pair(device):
						device.listener = tablet.persistent_id
				_logged = true
				break
	if run.phase == "preparing":
		_remind(delta, cab)
	elif run.order_pending and rv.has_usable_power() and cab != null and cab.ready_for_reminder():
		cab.insert(PackedStringArray(["survey station %s . battery required ." % SupervisorVoice.code(_code())]), false)
		run.order_pending = false
	if run.phase == "started" and network.dispatch != null and network.online(field.opening.second_id):
		player.health_bar.feed.clear_order()
		set_process(false)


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


## Approach from the flank, then turn onto the final straight. Put both
## readings on bin centres so that even the centre lines cross at the tower.
static func log_example(survey: SignalSurvey, world: WorldField, stamp: String) -> void:
	var site: SitePlan = world.opening.plan
	var station := RelayDirectory.station(world, site.id)
	station.range = SignalSurvey.BROADCAST_RANGE
	var at: Vector2 = station.point
	var distance := at.distance_to(site.parking)
	var axis := snappedf(rad_to_deg(Vector2.UP.angle_to(at - site.parking)), 4.0)
	var start := at - Vector2.UP.rotated(deg_to_rad(axis + 40.0)) * (distance + 170.0)
	var turn := at - Vector2.UP.rotated(deg_to_rad(axis)) * (distance + 85.0)
	survey.chart.trail.clear()
	survey.chart.surface.clear()
	survey.frequency = station.frequency
	var last := start
	for point: Vector2 in [start, turn, site.parking]:
		var steps := maxi(1, roundi(last.distance_to(point) / 12.0))
		for i in range(1, steps + 1):
			var sample := point if i == steps else last.lerp(point, float(i) / steps)
			var road := world.road_query(sample.x, sample.y)
			survey.chart.record_position(sample, road.distance < road.width)
		last = point
		if point == site.parking: break
		survey.azimuth = wrapf(snappedf(rad_to_deg(Vector2.UP.angle_to(at - point)), SignalSurvey.BEARING_STEP), 0, 360)
		var reading := survey.sample([station], point, 0.0, stamp)
		if not survey.log_bearing():
			push_error("Unable to log the opening station")
			return
		var ray: Dictionary = reading.rays[0]
		survey.chart.bearings.append({"frequency": survey.frequency, "count": 1,
			"area": SignalSurvey.wedge(point, ray.angle, ray.spread, ray.range)})
