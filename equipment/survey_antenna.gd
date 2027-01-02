extends Item
class_name SurveyAntenna
## Queries the final site plans on a private field. Relay stations on the air reach farther.
const POWER_PER_SECOND := 0.1
const REFRESH := 250.0
const Terrain := preload("res://world/terrain/terrain_survey.gd")
const SCAN_COST := 40.0
const SCAN_SECONDS := 2.0
enum Job { SOURCES, PASSIVE, ACTIVE }
var _job := Job.SOURCES
var _atlas := {}
## Observed ground, kept without power. Each update is a new dictionary.
var terrain: Dictionary:
	get: return _atlas
var _last_ground := Vector2.INF
var _sweep: Terrain.Sweep
var _rings_scanned := 0
var scanning: bool:
	get: return _sweep != null
var elapsed := 0.0
var scan_status := ""
var survey := SignalSurvey.new()
var frame := {}
var powered := false
## Persistent id of the one paired tablet that plays what the receiver hears.
var listener := ""
## Runs on without power or a listener; only pausing the game holds it.
var programmes := SignalProgrammes.new()
var _bulletins: SignalBulletins ## Only for the worker.
var _field: WorldField
var _private: WorldField
var _worker: Thread
var _requested := Vector2.INF
var _center := Vector2.INF
var _sources := []
var _remaining := 0.0
const RECEIVERS := &"survey_receivers"

func _ready() -> void:
	super._ready()
	if not presentation_only:
		add_to_group(RECEIVERS)
		availability_changed.connect(_availability)
	else: set_process(false)

func _process(delta: float) -> void:
	programmes.clock += delta
	var players := Players.all(self)
	if players.is_empty() or players.any(func(player: Node3D) -> bool: return WorldEntities.same_world(self, player) and StationFloors.enclosing(player) == null): programmes.sign_on(DispatchNetwork.find(self))

func _availability() -> void:
	if not can_operate(): _on_service_stopped()

static func sources(field: WorldField, point: Vector2, bulletins: SignalBulletins) -> Array:
	var radius := Vector2.ONE * (SignalSurvey.RANGE + REFRESH * 2.0)
	var low := field.regions.at(point - radius)
	var high := field.regions.at(point + radius)
	var result := []
	var relays := {}
	for data in field.locations.relays(point, SignalSurvey.BROADCAST_RANGE + REFRESH * 2.0):
		var at := Vector2(data.building.origin.x, data.building.origin.z)
		if at.distance_to(point) > SignalSurvey.BROADCAST_RANGE + REFRESH * 2.0: continue
		relays[data.id] = true
		result.append({"id": data.id, "point": at, "frequency": frequency_of(data.plan), "site": data.plan, "relay": true})
	for x in range(mini(low.x, high.x), maxi(low.x, high.x) + 1):
		for y in range(mini(low.y, high.y), maxi(low.y, high.y) + 1):
			for site in field.locations.plan(Vector2i(x, y)):
				if site.access == PoiDefinition.Access.FIXED or relays.has(site.id): continue
				var pos: Vector3 = site.building.origin
				var at := Vector2(pos.x, pos.z)
				result.append({"id": site.id, "point": at, "frequency": frequency_of(site), "site": site, "bulletin": bulletins.of(site.id, at)})
	return result

## The carrier every receiver and the supervisor's list agree on, in hundredths.
static func frequency_of(site: SitePlan) -> int:
	var rng := site.rng("survey_frequency", 1)
	# Leave room for fine tuning on both sides of every coarse step.
	var coarse := rng.randi_range(0, SignalSurvey.BINS - 2)
	return SignalSurvey.MIN_FREQ + coarse * SignalSurvey.COARSE + rng.randi_range(SignalSurvey.LOCK_TOLERANCE + 1, SignalSurvey.COARSE - SignalSurvey.LOCK_TOLERANCE - 1)

static func on_roof(support: Node3D, pose: Transform3D) -> bool:
	if not is_instance_valid(support) or not support is RVStructurePanel or support.structure_kind != "roof": return false
	return support.to_local(pose.origin).y > 0.0 and support.global_basis.y.dot(pose.basis.y) > 0.9

func roof_mounted() -> bool:
	return on_roof(mount_support, global_transform)

func can_operate() -> bool:
	return super.can_operate() and roof_mounted()

func _start(job: Job, task: Callable, point: Vector2) -> bool:
	_worker = Thread.new()
	if _worker.start(task) != OK:
		_worker = null
		return false
	_job = job
	_requested = point
	return true

func _finish() -> void:
	if _worker == null: return
	var result = _worker.wait_to_finish()
	_worker = null
	match _job:
		Job.SOURCES:
			_sources = result
			programmes.publish(result)
			_center = _requested
		Job.PASSIVE:
			_atlas = Terrain.combine(_atlas, result)
			_last_ground = _requested
		Job.ACTIVE:
			# Rings are already queued, or the scan was cancelled.
			pass

func scan_blocker() -> String:
	if not powered or not can_operate() or frame.is_empty(): return "Receiver offline"
	var rv := get_connected_rv() as Chassis
	if rv.linear_velocity.length() > 0.5: return "Stop the vehicle"
	if _worker != null or scanning: return "Receiver busy"
	if not rv.has_usable_power(SCAN_COST): return "Low battery"
	return ""

func start_scan() -> bool:
	if not scan_blocker().is_empty(): return false
	var roof := global_position
	var sweep := Terrain.Sweep.new()
	if not _start(Job.ACTIVE, Terrain.observe.bind(_private, roof, true, sweep), Vector2(roof.x, roof.z)):
		scan_status = "Scan unavailable"
		return false
	if not consume_rv_power(SCAN_COST):
		sweep.cancel()
		return false
	(get_connected_rv() as Chassis).set_handbrake(true)
	_sweep = sweep
	_rings_scanned = 0
	elapsed = 0.0
	scan_status = ""
	_publish_ground()
	return true

func _cancel_scan() -> void:
	if not scanning: return
	_sweep.cancel()
	_sweep = null
	scan_status = "Scan cancelled"
	_publish_ground()

func _advance_scan(delta: float) -> void:
	var rv := get_connected_rv() as Chassis
	if not rv.handbrake or rv.linear_velocity.length() > 0.5:
		_cancel_scan()
		return
	var count := ceili(float(Terrain.RANGE) / Terrain.STEP)
	var interval := SCAN_SECONDS / count
	elapsed = minf(elapsed + delta, SCAN_SECONDS)
	var previous := _rings_scanned
	while _rings_scanned < count and elapsed + 0.000001 >= (_rings_scanned + 1) * interval:
		var ring: Variant = _sweep.take()
		if ring == null:
			# Slow terrain generation pauses progress instead of revealing a backlog at once.
			elapsed = _rings_scanned * interval
			break
		if not ring.is_empty(): _atlas = Terrain.combine(_atlas, ring)
		_rings_scanned += 1
	if _rings_scanned == previous: return
	if _rings_scanned == count:
		_sweep = null
		scan_status = "Survey complete"
		_remaining = 0.0
	_publish_ground()

func _publish_ground() -> void:
	if frame.is_empty(): return
	# Keep old snapshots intact without resampling the radio for each map step.
	frame = frame.duplicate()
	_set_ground()

func _set_ground() -> void:
	frame.terrain = _atlas
	frame.scan_radius = mini(_rings_scanned * Terrain.STEP, Terrain.RANGE) if scanning else -1
	frame.scan_origin = _requested

func _exit_tree() -> void:
	_finish()
	super._exit_tree()

func _on_service_stopped() -> void:
	_cancel_scan()
	powered = false
	survey.followed = ""
	frame = {}
	_remaining = 0.0

func step_work(delta: float) -> void:
	powered = consume_rv_power(delta * POWER_PER_SECOND)
	if not powered:
		_on_service_stopped()
		return
	if scanning: _advance_scan(delta)
	_remaining -= delta
	if _remaining > 0.0: return
	_remaining = 0.2
	var root: Node = get_parent()
	while root != null and not root.has_meta("entity_domain"): root = root.get_parent()
	var generator := root.get_node_or_null("WorldGenerator") as WorldGenerator if root else null
	if generator == null or not WorldEntities.same_world(self, generator):
		frame = {}
		return
	if generator.field != _field:
		_finish()
		_cancel_scan()
		_atlas = {}
		_last_ground = Vector2.INF
		scan_status = ""
		_field = generator.field as WorldField
		_private = _field.scanner_field() as WorldField
		_bulletins = SignalBulletins.new(_private, SignalProgrammes.rules())
		programmes = SignalProgrammes.new(_field.world_seed)
		_center = Vector2.INF
		survey = SignalSurvey.new()
	if _worker and not _worker.is_alive(): _finish()
	var origin := Vector2(global_position.x, global_position.z)
	var gap := _center.distance_to(origin)
	if not _worker and not scanning:
		if gap > REFRESH:
			_start(Job.SOURCES, sources.bind(_private, origin, _bulletins), origin)
		elif not _last_ground.is_finite():
			_last_ground = origin
		elif origin.distance_to(_last_ground) >= Terrain.STEP:
			_start(Job.PASSIVE, Terrain.observe.bind(_private, global_position, false), origin)
	if gap > REFRESH * 2.0:
		frame = {}
		return
	var clock := root.get_node_or_null("WorldClock") as WorldClock
	var seconds := WorldClock.DEFAULT_TIME
	if clock: seconds = clock.elapsed_seconds
	elif "survey_time" in root: seconds = root.survey_time
	var stamp := "D%d  %02d:%02d" % [1 + floori(seconds / WorldClock.DAY_SECONDS), floori(seconds / 3600) % 24, floori(seconds / 60) % 60]
	var front := -get_connected_rv().global_basis.z
	var road := _field.road_query(origin.x, origin.y)
	survey.chart.record_position(origin, road.distance < road.width)
	_publish(origin, Vector2.UP.angle_to(Vector2(front.x, front.z)), stamp)

func publish_chart() -> void:
	if frame.is_empty(): return
	frame = frame.duplicate()
	survey.chart.publish(frame)

func retune() -> void:
	# Reuse the last position and cached sites. Input must not step power or terrain jobs.
	if powered and can_operate() and not frame.is_empty():
		_publish(frame.origin, frame.heading, frame.stamp)

func _publish(origin: Vector2, heading: float, stamp: String) -> void:
	var network := DispatchNetwork.find(self)
	for source: Dictionary in _sources:
		if not source.has("relay"): continue
		source.range = SignalSurvey.BROADCAST_RANGE if network != null and network.broadcasting(source.id) else SignalSurvey.RANGE
	frame = survey.sample(_sources, origin, heading, stamp)
	# A place the player has seen for themself no longer needs its old record.
	frame.records = network.records.filter(func(site: Dictionary) -> bool: return not survey.fixes.get(site.id, {}).get("visited", false)) if network != null else []
	_set_ground()
	$Rotor.rotation.y = Vector2.UP.angle_to(Vector2(-global_basis.z.x, -global_basis.z.z)) - deg_to_rad(survey.azimuth)
