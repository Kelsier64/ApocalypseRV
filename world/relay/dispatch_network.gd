class_name DispatchNetwork
extends Node
## The supervisor's side of one world: which relay stations are up, what they ask for and the
## running quota. A sibling of WorldGenerator, WorldClock and the RV; StartRun restores the opening delivery.

signal changed ## The list, a station or the quota's phase moved on.
signal delivered(station_id: String)
signal announced(lines: PackedStringArray, urgent: bool) ## The supervisor breaks into the cab speaker.
signal reminded(lines: PackedStringArray) ## A reminder for the cab speaker, which may break up on the way.
signal corrected(station_id: String) ## A station listed as online turned out to be dead.

const MIN_CHARGE := 0.01
const REFRESH := 400.0 ## Metres the RV moves before the stations around it are read again.
const FIRST_COMMENDATION := 4812 ## The player's first delivery follows thousands.
const DUE_SOON := 6.0 * DispatchProfile.HOUR
const STEP_OUT := 2.5 ## Seconds outdoors before a repaired station's roof names it.

static var _rules: DispatchProfile
static var unit := UnitHistory.FIRST_UNIT ## Printed on the title and failure screens; a lost run passes the van on to the next one.
var dispatch: RelayDispatch ## Null until the first survey of the stations returns.
var deaths := 0 ## Bodies this unit has gone through; each leaves a flat line on every machine wall.
var list: Array[Dictionary] = [] ## RelayDispatch.board rows with their code and frequency.
var coverage := PackedVector2Array() ## The opening station and the known stations on the air.
var _field: WorldField
var _private: WorldField
var _stations: Array[Dictionary] = []
var _worker: Thread
var _center := Vector2.INF
var _requested := Vector2.INF
var _next := 0.0
var strikes := StrikeControl.new()
var reminders := SupervisorReminders.new()
var roof_horns := true ## Whether station roofs speak. A staged scene turns it off where another sound must carry.
var _warned := false
var _filed: Dictionary[String, bool] = {} ## Stations whose demand has already been announced.
var _dead: Array[Node3D] = [] ## Players already counted in `deaths`.
var records: Array[Dictionary] = [] ## Sites from old survey records, for the survey tablet's map.
var _found: Dictionary[String, Array] = {} ## Records of repaired stations, held until the machine reads them out.
var _ask := "" ## A repaired station whose record still has to be looked up.
var _owed: Dictionary[String, float] = {} ## Repaired stations whose roof still has to name them, and the wait left.
var _buildings: Dictionary[String, WeakRef] = {}


## Loaded on first use: the recipes behind it reach this script again while it compiles.
static func rules() -> DispatchProfile:
	if _rules == null: _rules = load("res://core/dispatch/dispatch_profile.tres")
	return _rules


## The relay an interior belongs to: its own id, or the one above for its stairs and bunker.
static func station_of(instance_id: String) -> String:
	var parts := instance_id.split(":")
	return ":".join(parts.slice(0, 4)) if parts.size() >= 4 and parts[3] == "relay" else ""


static func find(from: Node) -> DispatchNetwork:
	var node := from
	while node != null:
		var network := node.get_node_or_null("DispatchNetwork") as DispatchNetwork
		if network != null: return network
		node = node.get_parent()
	return null


func _init() -> void:
	strikes.network = self
	add_child(strikes)

func _ready() -> void:
	if Coop.guest():
		set_process(false)
	elif Coop.hosting():
		announced.connect(func(lines: PackedStringArray, urgent: bool) -> void:
			Coop.tell(self, &"show_announcement", [lines, urgent]))
		reminded.connect(func(lines: PackedStringArray) -> void:
			Coop.tell(self, &"show_reminder", [lines]))

func net_state() -> Dictionary:
	return {"quota": dispatch.quota.net_state() if dispatch != null else {}, "stations": _stations,
		"list": list, "coverage": coverage, "records": records, "deaths": deaths}

func apply_net_state(state: Dictionary) -> void:
	_field = get_parent().get_node("WorldGenerator").field
	if state.has("quota"):
		if state.quota.is_empty(): dispatch = null
		else:
			if dispatch == null: dispatch = RelayDirectory.dispatch(_field, rules())
			dispatch.quota.apply_net_state(state.quota)
	if state.has("stations"): _stations.assign(state.stations)
	if state.has("list"): list.assign(state.list)
	if state.has("coverage"): coverage = state.coverage
	if state.has("records"): records.assign(state.records)
	deaths = state.get("deaths", deaths)
	if state.has("quota") or state.has("stations"):
		for id in _buildings: _show(id)
	changed.emit()

func show_announcement(lines: PackedStringArray, urgent: bool) -> void:
	announced.emit(lines, urgent)

func show_reminder(lines: PackedStringArray) -> void:
	reminded.emit(lines)


func _process(delta: float) -> void:
	_next -= delta
	if _next > 0.0: return
	_next = 0.5
	_pay_sign_on(_next)
	reminders.update(self)
	var generator := get_parent().get_node_or_null("WorldGenerator")
	var field: WorldField = generator.get("field") if generator != null else null
	if field == null: return
	if field != _field:
		_join()
		_field = field
		_private = field.scanner_field() as WorldField
		dispatch = null
		_filed.clear()
		coverage.clear()
		_owed.clear()
		records.clear()
		_found.clear()
		_ask = ""
		_center = Vector2.INF
	if _worker != null and not _worker.is_alive(): _publish(_join())
	var point: Variant = rv_point()
	if point == null: return
	if _worker == null and not _ask.is_empty():
		_worker = Thread.new()
		if _worker.start(_look_up.bind(_private, _ask)) != OK: _worker = null
		else: _ask = ""
	if _worker == null and _center.distance_to(point) > REFRESH:
		_requested = point
		_worker = Thread.new()
		if _worker.start(_survey.bind(_private, point)) != OK: _worker = null
	var dead: Array[Node3D] = Players.all(self).filter(func(player: Node3D) -> bool: return player.get("is_player_dead") == true)
	for player in dead:
		if player not in _dead: deaths += 1
	_dead = dead
	if dispatch == null: return
	dispatch.quota.update(now(), point)
	if dispatch.quota.phase == DispatchQuota.Phase.ON_TIME and not _warned and dispatch.quota.remaining(now()) < DUE_SOON:
		_warned = true
		notice("Quota due in %s." % quota_text(), "warn")
		announced.emit(SupervisorVoice.due(ceili(dispatch.quota.remaining(now()) / DispatchProfile.HOUR)), true)


func _exit_tree() -> void:
	_join()


static func _survey(field: WorldField, point: Vector2) -> Dictionary:
	var stations := RelayDirectory.stations(field, point, rules().list_radius + REFRESH)
	return {"stations": stations}


static func _look_up(field: WorldField, id: String) -> Dictionary:
	return {"record": id, "sites": RelayDirectory.survey_record(field, id, rules())}


func _join() -> Variant:
	if _worker == null: return null
	var result: Variant = _worker.wait_to_finish()
	_worker = null
	return result


func _publish(found: Variant) -> void:
	if found == null: return
	if found.has("record"):
		_found[found.record] = found.sites
		return
	_center = _requested
	_stations = found.stations
	if dispatch == null:
		dispatch = RelayDirectory.dispatch(_field, rules())
		var run := get_parent().get_node_or_null("StartRun") as StartRun
		if run != null and run.home_supplied:
			dispatch.quota.completed[dispatch.opening_id] = true
			dispatch.quota.received[dispatch.opening_id] = 1
		dispatch.quota.phase_changed.connect(_phase_changed)
		dispatch.quota.delivered.connect(_delivered)
		dispatch.quota.restored.connect(_restored)
		for id in _buildings: _show(id)
	_relist()


func now() -> float:
	var clock := get_parent().get_node_or_null("WorldClock") as WorldClock
	return clock.elapsed_seconds if clock != null else 0.0


func day() -> int:
	var clock := get_parent().get_node_or_null("WorldClock") as WorldClock
	return clock.day_number() if clock != null else 1


func field() -> WorldField:
	return _field


## From the authorization until a delivery or a repair calls it off. The unit then counts as a deserter.
func under_strike() -> bool:
	return dispatch != null and dispatch.quota.under_strike()


## Real seconds until the final strike.
func strike_seconds() -> float:
	return maxf(0.0, dispatch.quota.final_at() - now()) / _pace() if dispatch != null and dispatch.quota.overdue() else strike_length()


## Real seconds from the authorization to the final strike.
func strike_length() -> float:
	return rules().strike_hours * DispatchProfile.HOUR / _pace()


func _pace() -> float:
	var clock := get_parent().get_node_or_null("WorldClock") as WorldClock
	return clock.game_seconds_per_real_second() if clock != null else 1.0


## Game time the player may sleep to, or 0 once the quota is overdue.
func rest_until() -> float:
	if dispatch == null: return INF
	return 0.0 if dispatch.quota.overdue() else dispatch.quota.deadline


func rv_point() -> Variant:
	var rv := get_parent().get_node_or_null("NewRv/Chassis") as Node3D
	return Vector2(rv.global_position.x, rv.global_position.z) if rv != null else null


## The rules' record of a station, also when it is not on the list.
func station(id: String) -> Dictionary:
	for known in _stations:
		if known.id == id: return known
	return RelayDirectory.station(_field, id) if _field != null else {}


func demand(id: String) -> RelayDemand:
	var record := station(id) if dispatch != null else {}
	return dispatch.demand(record) if not record.is_empty() else null


## A repaired station counts as online. Sites the network does not know stay up.
func online(id: String) -> bool:
	var need := demand(id)
	return need == null or not dispatch.quota.needs_power(need)


## Whether a station is on the air. Unlike `online`, false until the network has read it.
func broadcasting(id: String) -> bool:
	var wanted := demand(id)
	return wanted != null and not dispatch.quota.needs_power(wanted)


## The giants walking this world within `radius` of a point, nearest first.
func giants(point: Vector2, radius: float) -> Array[Node3D]:
	var result: Array[Node3D] = []
	if not is_inside_tree(): return result
	var distance := func(giant: Node3D) -> float: return point.distance_to(Vector2(giant.global_position.x, giant.global_position.z))
	for giant: Node in get_tree().get_nodes_in_group("slender_speaker"):
		if not "serial" in giant or giant.is_queued_for_deletion() or not WorldEntities.same_world(get_parent() as Node3D, giant): continue
		if distance.call(giant) <= radius: result.append(giant)
	result.sort_custom(func(a: Node3D, b: Node3D) -> bool: return distance.call(a) < distance.call(b))
	return result


## Metres to the nearest edge of coverage: negative inside, INF while nothing is covered.
func coverage_gap(point: Vector3) -> float:
	var nearest := INF
	for center in coverage: nearest = minf(nearest, center.distance_to(Vector2(point.x, point.z)))
	return nearest - rules().coverage_radius


## Quality of the supervisor's line, from 1 well inside coverage to 0 far outside.
func signal_at(point: Vector3) -> float:
	if coverage.is_empty(): return 1.0
	var fade := rules().coverage_fade
	return clampf(inverse_lerp(fade.y, -fade.x, coverage_gap(point)), 0.0, 1.0)


## Whether the body link has a carrier at an outdoor point. Lost at the edge, regained `link_margin`
## inside it. Like the speaker's line, it stays clear while nothing is covered.
func linked_at(point: Vector3, linked := true) -> bool:
	if coverage.is_empty(): return true
	return coverage_gap(point) < (0.0 if linked else -rules().link_margin)


func _map_coverage() -> void:
	coverage.clear()
	if dispatch == null or rules().coverage_radius <= 0.0: return
	coverage.append(dispatch.origin)
	for known in _stations:
		if known.id != dispatch.opening_id and broadcasting(known.id): coverage.append(known.point)


## Whether a station has had its one delivery. A repair alone is not one.
func completed(id: String) -> bool:
	return dispatch != null and dispatch.quota.completed.has(id)


func code(id: String) -> String:
	return RelayDirectory.code(id, _field.profile) if _field != null else ""


## What a station still wants: item name and count, or an empty record.
func need(id: String) -> Dictionary:
	var wanted := demand(id)
	if wanted == null or completed(id): return {}
	return {"power": dispatch.quota.needs_power(wanted), "item": wanted.item, "count": dispatch.quota.missing(wanted)}


static func powers(item: Dictionary) -> bool:
	if item.get("name", "") not in rules().power_items: return false
	var state: Dictionary = item.get("state", {})
	var cell: Dictionary = state.get("battery", {})
	return state.get("condition", 100.0) > 0.0 and cell.get("condition", 0.0) > 0.0 and cell.get("charge", 0.0) >= MIN_CHARGE


## Items a listed station still waits for.
func wanted(row: Dictionary) -> int:
	return row.count - int(dispatch.quota.received.get(row.id, 0))


## Carrier as the RV's displays show it, coarse enough to leave the fine tuning to the player.
static func megahertz(frequency: int) -> String:
	return "%.1f" % (floorf(frequency / 10.0) / 10.0)


## One item into a station's port or socket. Returns whether the network takes it.
func offer(id: String, item_name: String) -> bool:
	if Coop.guest(): return false
	var wanted := demand(id)
	if wanted == null or not dispatch.quota.offer(wanted, item_name, station(id).point, now()): return false
	changed.emit()
	return true


## The player walked in. A dead station the list calls online is corrected once.
func arrive(id: String) -> void:
	if Coop.guest(): return
	var wanted := demand(id)
	if wanted == null or not dispatch.quota.reveal(wanted, now()): return
	_warned = false # The extension may lead up to a second deadline.
	corrected.emit(id)
	notice("Record corrected. Station %s requires power. Quota extended." % code(id), "warn")
	_relist()


## Whether the supervisor lets the crafting station make this recipe.
func authorized(recipe_id: String) -> bool:
	return rules().unlocked_at(recipe_id) == 0 or dispatch != null and dispatch.authorized(recipe_id)


## Display name of the recipe opened by the latest repair or delivery, made at this station, or "".
func just_unlocked(id: String) -> String:
	var recipe := RecipeCatalog.find(dispatch.just_unlocked(id)) if dispatch != null else null
	return recipe.display_name if recipe != null else ""


## Puts a repaired station's old survey record on the map. Returns how many sites it held.
func open_record(id: String) -> int:
	if Coop.guest(): return 0
	var sites: Array = _found.get(id, [])
	_found.erase(id)
	var added := 0
	for site: Dictionary in sites:
		if records.any(func(known: Dictionary) -> bool: return known.id == site.id): continue
		records.append(site)
		added += 1
	if added > 0: notice("Survey record received. %d %s marked on the survey map." % [added, "site" if added == 1 else "sites"])
	return added


## What the supervisor says about the weather after this station's delivery, or "" when it does not.
func forecast(id: String) -> String:
	if Coop.guest(): return ""
	var clock := get_parent().get_node_or_null("WorldClock") as WorldClock
	if clock == null or dispatch == null or not dispatch.rolls(id, "forecast", rules().forecast_chance): return ""
	var ahead := clock.weather.forecast(rules().forecast_hours * DispatchProfile.HOUR)
	if ahead.is_empty(): notice("Forecast: no severe weather.")
	else: notice("Forecast: %s in about %d h." % [" and ".join(SupervisorVoice.severe(ahead.weather)), SupervisorVoice.hours_until(ahead)])
	return SupervisorVoice.forecast(ahead)


## Repairs and deliveries are each commended, also at the same station.
func commendation() -> int:
	return FIRST_COMMENDATION - 1 + (dispatch.quota.repaired.size() + dispatch.quota.completed.size() if dispatch != null else 0)


## "02:41" until the final strike.
func countdown() -> String:
	var seconds := ceili(strike_seconds())
	return "%02d:%02d" % [seconds / 60, seconds % 60]


## "2D 14:20", or the strike's countdown once time has run out.
func quota_text() -> String:
	if dispatch == null: return "--"
	var quota := dispatch.quota
	if quota.phase == DispatchQuota.Phase.WAITING: return "STANDBY"
	if quota.under_strike(): return "STRIKE " + countdown()
	if quota.phase == DispatchQuota.Phase.WARNING: return "OVERDUE"
	var minutes := maxi(0, ceili(quota.remaining(now()) / 60.0))
	return "%dD %02d:%02d" % [minutes / 1440, minutes / 60 % 24, minutes % 60]


## A line from the supervisor in the local player's message feed.
func notice(text: String, severity := "normal") -> void:
	Coop.tell(self, &"show_notice", [text, severity])
	show_notice(text, severity)

func show_notice(text: String, severity: String) -> void:
	var player := Players.local(self)
	if player != null and is_instance_valid(player.get("health_bar")): player.health_bar.feed.push("DSP", text, severity)


## Keeps the lamps on a station's roof in step with its state.
func register_building(building: Node3D, id: String) -> void:
	if station_of(id).is_empty(): return
	_buildings[id] = weakref(building)
	_show(id)


func _show(id: String) -> void:
	var building: Node3D = _buildings[id].get_ref()
	if building == null: return
	building.call("set_online", online(id))
	building.call("set_code", code(id))


## The horns on a station's roof repeat what its terminal says.
func call_out(id: String, clip: AudioStream, caption: String) -> void:
	if not roof_horns: return
	if Coop.hosting() and clip.has_meta("relay_lines"):
		Coop.tell(self, &"show_roof_message", [id, clip.get_meta("relay_lines"), clip.get_meta("relay_lead")])
	var building: Node3D = _buildings[id].get_ref() if _buildings.has(id) else null
	if building != null: building.call("call_out", clip, caption)

func show_roof_message(id: String, lines: PackedStringArray, lead: PackedByteArray) -> void:
	if not _buildings.has(id) or _buildings[id].get_ref() == null: return
	var speech := SupervisorVoice.record(lines, lead)
	if not speech.is_empty(): call_out(id, speech.clip, speech.caption)


## Whoever repairs a station is indoors when it comes up, so its roof names it again once anyone is outside.
func owe_sign_on(id: String) -> void:
	_owed[id] = STEP_OUT


## In the building's world, and not in the whole rooms it may have there.
func _stands_outside(player: Node3D, building: Node3D) -> bool:
	if not WorldEntities.same_world(building, player): return false
	var floors: StationFloors = building.floors if building is ModularMegashelter else null
	return floors == null or not floors.contains(player.global_position)


func _pay_sign_on(delta: float) -> void:
	if _owed.is_empty(): return
	var players := Players.all(self)
	for id: String in _owed.keys():
		var building: Node3D = _buildings[id].get_ref() if _buildings.has(id) else null
		if building == null or not players.any(_stands_outside.bind(building)) or building.call("calling_out"): continue
		_owed[id] -= delta
		if _owed[id] > 0.0: continue
		_owed.erase(id)
		var lines := PackedStringArray([SupervisorVoice.sign_on(self, id)])
		var lead := SupervisorVoice.ident()
		var speech := SupervisorVoice.record(lines, lead)
		if Coop.hosting():
			speech.clip.set_meta("relay_lines", lines)
			speech.clip.set_meta("relay_lead", lead)
		call_out(id, speech.clip, speech.caption)


func _relist() -> void:
	_map_coverage()
	list.clear()
	var point: Variant = rv_point()
	if dispatch != null and point != null:
		for row in dispatch.board(_stations, point):
			row.code = code(row.id)
			for known in _stations:
				if known.id == row.id: row.frequency = known.frequency
			list.append(row)
	_file_new()
	changed.emit()


## Announces each station once, when it first comes onto the list. The opening list is not news.
func _file_new() -> void:
	var first := _filed.is_empty()
	var rows: Array[Dictionary] = []
	for row in list:
		if not _filed.has(row.id): rows.append(row)
		_filed[row.id] = true
	if first or rows.is_empty(): return
	notice("New demand on file: %s." % ", ".join(rows.map(func(row: Dictionary) -> String: return "%s %s" % [row.code, RelayDispatch.Bearing.keys()[row.bearing]])))
	announced.emit(SupervisorVoice.new_demands(self, rows), false)


func _delivered(id: String) -> void:
	_warned = false
	delivered.emit(id)
	notice("Delivery logged. Commendation %d. Quota reset." % commendation())
	_notice_unlocked(id)
	_relist()


func _restored(id: String) -> void:
	_warned = false # The extension leads up to a second deadline.
	if _buildings.has(id): _show(id)
	var waiting := dispatch.quota.phase == DispatchQuota.Phase.WAITING
	notice("Station %s online. Commendation %d.%s" % [code(id), commendation(), "" if waiting else " Quota extended."])
	_notice_unlocked(id)
	_ask = id
	_relist()


func _notice_unlocked(id: String) -> void:
	var recipe := just_unlocked(id)
	if not recipe.is_empty(): notice("Fabrication authorized: %s." % recipe)


func _phase_changed(phase: DispatchQuota.Phase) -> void:
	match phase:
		DispatchQuota.Phase.ON_TIME:
			# An extension of an overdue quota has its own notice.
			if is_equal_approx(dispatch.quota.remaining(now()), rules().quota_seconds()): notice("Quota running. Deliver to any station within %d days." % roundi(rules().quota_days))
		DispatchQuota.Phase.WARNING: notice("Quota overdue. Deliver immediately.", "warn")
		DispatchQuota.Phase.STRIKE: notice("Strike authorized.", "fault")
	if phase in [DispatchQuota.Phase.WARNING, DispatchQuota.Phase.STRIKE]: announced.emit(SupervisorVoice.overdue(self), true)
	changed.emit()
