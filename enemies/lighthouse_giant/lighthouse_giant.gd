extends Monster
class_name LighthouseGiant
## A giant with an air-defence searchlight for a head. It walks a slow patrol and
## sweeps its beam; whatever stays in the beam is locked on, chased and stomped.
## Unlike the Slender Speaker it is seen first and heard late. It cannot be killed.
## It borrows the Speaker's route, relay coverage, footprint and leg reach modules.

enum Phase { PATROL, INVESTIGATE, INSPECT, CHASE, SEARCH, STOMP, STAGGER, WATCH, LEAVE }
const Route := preload("res://enemies/slender_speaker/slender_speaker_route.gd")
const Coverage := preload("res://enemies/slender_speaker/slender_speaker_coverage.gd")
const LegReach := preload("res://enemies/slender_speaker/slender_speaker_arm_ik.gd")
const VehicleShape := preload("res://enemies/slender_speaker/slender_speaker_vehicle_follow.gd")
const CabinCheck := preload("res://enemies/slender_speaker/slender_speaker_parked_attack.gd")
const TREE_BREAK: SoundEvent = preload("res://assets/audio/events/slender_speaker/tree_break.tres")
const GROUP := &"lighthouse_giant"
## Metres per cycle of the gait clips and the stomp clip's contact time, from
## art_source/lighthouse_giant/build.py.
const STRIDES := {"walk": 7.0, "chase": 12.0}
const STOMP_IMPACT := 1.25
## Speeds between which the walk turns into the chase gait.
const GAIT_BLEND := Vector2(3.6, 5.4)
## Ankle joint above the sole, and the pad's centre in front of the ankle.
const ANKLE_HEIGHT := 0.62
const PAD_FORWARD := 0.22
const PAD_RADIUS := 0.7
## Clear ground kept between the body's axis and an RV's side.
const VEHICLE_MARGIN := 1.45
const CABIN_INSPECTION_RANGE := 10.0
const SENSE_SECONDS := 0.1
## A search resumes the hunt sooner than a patrol starts one.
const SEARCH_LOCK := 0.5
const WAYPOINT_DISTANCE := 2.0
const STALL_SECONDS := 2.5
const STALL_DISTANCE := 1.2
const LAMP_SECONDS := 1.5
## Pace of the swings over a suspicious place, in radians per second.
const COMB_RATE := 1.6
## Stomping someone on foot, it strides to this ground distance from the landing point.
const STOMP_STANCE := 2.0
## Share of its running speed it counts on for that stride once the landing point is fixed.
const STOMP_STRIDE := 0.7

@export var settings: LighthouseGiantSettings = LighthouseGiantSettings.new()
var phase := Phase.PATROL
var phase_elapsed := 0.0
## Whom it hunts: a player on foot, or the RV a player is in.
var subject: Node3D
var last_seen := Vector3.ZERO
var lock := 0.0
var home := Vector3.ZERO
## Direction of the lamp in the world, in radians.
var aim_yaw := 0.0
var aim_pitch := 0.0
var lamp_power := 1.0
var giant_navigation_map: RID
var _seen := {}
## Nearest light or sound now, how far that is within its range, and how long it has lasted (1 = noticed).
var _clue := Vector3.INF
var _clue_share := 0.0
var _notice := 0.0
## How long the passing beam has rested on someone (1 = it stops).
var _suspicion := 0.0
var _glance := Vector3.INF
var _glance_wait := 0.0
## Last visible position along this RV, in its own frame so the memory travels with it.
var _cabin_z := INF
var _sense_wait := 0.0
var _lost := 0.0
var _arrived := false
## Where a suspect was seen, and the wait until that place may be corrected.
var _held := Vector3.ZERO
var _held_wait := 0.0
## Turning speed of the lamp: yaw and pitch, in radians per second.
var _lamp_speed := Vector2.ZERO
## Where this swing of the lamp ends, against the body, and its tilt, pace and rest.
var _sweep_goal := 0.0
var _sweep_pitch := 0.0
var _sweep_pace := 1.0
var _sweep_rest := 0.0
var _patrol_index := 0
var _drifting_off := false
var _route := Route.new()
var _map_iteration := 0
var _blocked := false
var _anchor := Vector3.INF
var _anchor_seconds := 0.0
var _detour := Vector3.INF
var _detour_seconds := 0.0
var _detour_side := 1.0
var _coverage := Coverage.new()
var _leave_point := Vector3.INF
var _leave_turn := 0.0
## True once daylight or fog ended the night: the lamp is out and it walks away.
var retiring := false
var _clock: WorldClock
var _gait_phase := 0.0
var _gait_frame := -1
var _clip_time := 0.0
var _clip := ""
var _blend_pose: Array[Transform3D] = []
var _blend_left := 0.0
var _landing := Vector3.ZERO
var _landing_locked := false
var _struck := false
var _stagger_wait := 0.0
@onready var visual: LighthouseGiantVisual = $BodyMesh
@onready var beam: LighthouseBeam = $Beam

func _ready() -> void:
	enable_boarding_visual = false
	contact_damage = 0.0
	super()
	add_to_group(GROUP)
	home = global_position
	last_seen = global_position
	aim_yaw = rotation.y
	_next_swing()
	aim_yaw += _sweep_goal
	aim_pitch = _sweep_pitch
	_clock = _find_clock()
	visual.sample("idle", 0.0)
	_aim_lamp()

func _find_clock() -> WorldClock:
	var ancestor := get_parent()
	while ancestor != null:
		var found := ancestor.get_node_or_null("WorldClock") as WorldClock
		if found != null: return found
		ancestor = ancestor.get_parent()
	return null

func set_giant_navigation_map(map: RID) -> void:
	if map == giant_navigation_map: return
	giant_navigation_map = map
	_map_iteration = 0
	_route.clear()

func reset_after_restore() -> void:
	subject = null
	_cabin_z = INF
	_glance_wait = 0.0
	lock = 0.0
	retiring = false
	home = global_position
	aim_yaw = rotation.y
	_lamp_speed = Vector2.ZERO
	_seen = {}
	_route.clear()
	_set_phase(Phase.PATROL)

func can_save() -> bool: return true
func take_damage(_amount: float) -> void: pass
func die() -> void: pass

## Searching and watching from the edge of relay coverage do not count.
func is_pursuing(player: Node3D) -> bool:
	if not is_instance_valid(subject) or not phase in [Phase.CHASE, Phase.STOMP, Phase.STAGGER]: return false
	return subject == player or subject == vehicle_around(player)

# ---------------------------------------------------------------------- senses

## The beam confirms targets only within reach. A light can be visible
## farther away, with the same occlusion and tall grass rules.
func can_see(target: Node3D, point: Vector3) -> bool:
	return beam.global_position.distance_to(point) <= settings.beam_range and _clear_sight(target, point)

func _clear_sight(target: Node3D, point: Vector3) -> bool:
	var origin := beam.global_position
	if TallGrass.conceals(target): return false
	var query := PhysicsRayQueryParameters3D.create(origin, point, collision_mask, [get_rid()])
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	if hit.is_empty() or hit.collider == target or target.is_ancestor_of(hit.collider): return true
	return RVConnection.is_rv(target) and RVConnection.resolve(hit.collider) == target

## Angle in degrees between the middle of the beam and a point.
func beam_angle(point: Vector3) -> float:
	return rad_to_deg(beam_direction().angle_to(point - beam.global_position))

func beam_direction() -> Vector3:
	return Vector3(-sin(aim_yaw) * cos(aim_pitch), sin(aim_pitch), -cos(aim_yaw) * cos(aim_pitch))

## The RV a player is inside. On its roof or ladder they count as on foot.
static func vehicle_around(player: Node3D) -> Node3D:
	var seat: Node = player.get("seated_in")
	if is_instance_valid(seat): return RVConnection.resolve(seat)
	var support: RefCounted = player.get("rv_support")
	var vehicle: Node3D = support.get("rv") if support != null else null
	return vehicle if is_instance_valid(vehicle) and CabinCheck.new().player_in_cabin(player, vehicle) else null

## Whether a target gives itself away: headlights or cabin lights, or any light a
## player carries. Brake lights do not count, since no switch turns them off.
func shows_light(target: Node3D) -> bool:
	return _light_range(target) > 0.0

func _light_range(target: Node3D) -> float:
	var carriers: Array[Node] = [target]
	if RVConnection.is_rv(target):
		if target.lamps_powered and target.headlights_requested: return settings.headlight_range
		if target.interior_powered.values().any(func(on: bool) -> bool: return on): return settings.cabin_light_range
		carriers.clear()
		for player in get_tree().get_nodes_in_group(Groups.PLAYER):
			if vehicle_around(player) == target: carriers.append(player)
	for light: Light3D in get_tree().get_nodes_in_group(Groups.LOCAL_LIGHTS):
		if light.has_meta(&"first_person_light_copy") or light.light_energy <= 0.0 or not light.is_visible_in_tree(): continue
		if carriers.any(func(carrier: Node) -> bool: return carrier.is_ancestor_of(light)): return settings.carried_light_range
	return 0.0

## A sound gives a position even behind a wall, never a confirmed sighting.
func _noise_range(target: Node3D) -> float:
	if RVConnection.is_rv(target):
		return settings.engine_range if target.energy.engine_running else 0.0
	if target.get("hammering"): return settings.hammer_range
	return settings.sprint_range if target.get("sprinting") else 0.0

func _target_points(target: Node3D) -> Array[Vector3]:
	if not RVConnection.is_rv(target):
		var chest: Vector3 = target.execution_contact_position()
		return [chest, chest + Vector3.UP * 0.35]
	var points: Array[Vector3] = []
	for local: Vector3 in [Vector3(0, 1.6, 0), Vector3(0, 1.4, -4.5), Vector3(0, 1.4, 4.5), Vector3(1.7, 1.0, -2.5), Vector3(-1.7, 1.0, -2.5), Vector3(1.7, 1.0, 2.5), Vector3(-1.7, 1.0, 2.5)]:
		points.append(target.to_global(local))
	return points

## Keep the RV as the moving platform. A single opening can reveal the occupant.
func _exposed_sighting(player: Node3D, vehicle: Node3D, lit: bool) -> Dictionary:
	var aboard := vehicle == subject
	if vehicle != null and not aboard: return {}
	var chest: Vector3 = player.execution_contact_position()
	var angle := beam_angle(chest)
	var in_beam := angle <= settings.beam_half_angle_degrees
	var nearby := _flat_gap(subject.global_position) < CABIN_INSPECTION_RANGE and _flat_gap(chest) < CABIN_INSPECTION_RANGE
	if not nearby and angle > (settings.notice_lit_degrees if lit else settings.notice_dark_degrees): return {}
	if not can_see(player, chest): return {}
	if aboard: _cabin_z = vehicle.to_local(chest).z
	return {"target": vehicle if aboard else player, "point": chest, "lit": lit, "beam": in_beam, "player": player, "exposed": not aboard or _open_above(player, chest)}

## The best sighting now: {} or target, point, lit and beam (inside the light).
func _look() -> Dictionary:
	_clue = Vector3.INF
	if lamp_power < 0.5: return {}
	var listening := phase in [Phase.PATROL, Phase.INVESTIGATE, Phase.INSPECT]
	var nearest_clue := INF
	var hunting := phase in [Phase.CHASE, Phase.STOMP, Phase.WATCH, Phase.STAGGER]
	var lit_angle := settings.beam_half_angle_degrees * (1.0 if hunting else settings.beam_core_share)
	var glance_due := phase == Phase.SEARCH and _glance_wait <= 0.0 and _glance == Vector3.INF
	if glance_due: _glance_wait = settings.glance_interval
	var best := {}
	var nearest := INF
	for player in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not player is Node3D or not WorldEntities.same_world(self, player) or player.get("is_player_dead") == true: continue
		var vehicle := vehicle_around(player)
		var target: Node3D = vehicle if vehicle != null else player
		if hunting and is_instance_valid(subject) and target != subject and nearest < INF: continue
		var light_range := _light_range(target)
		var lit := light_range > 0.0
		if hunting and RVConnection.is_rv(subject):
			var exposed := _exposed_sighting(player, vehicle, lit)
			if not exposed.is_empty(): return exposed
		var noise_range := _noise_range(target) if listening else 0.0
		var peripheral := settings.notice_lit_degrees if lit else settings.notice_dark_degrees
		var may_glance := glance_due
		for point in _target_points(target):
			var distance := beam.global_position.distance_to(point)
			var heard := distance <= noise_range
			var glows := distance <= light_range and _lamp_offset(point) <= settings.light_view_degrees
			if listening and distance < nearest_clue and (heard or (glows and _clear_sight(target, point))):
				_clue = point
				nearest_clue = distance
				_clue_share = distance / maxf(noise_range if heard else 0.0, light_range if glows else 0.0)
			if distance > settings.beam_range: continue
			var angle := beam_angle(point)
			var in_beam := angle <= lit_angle
			# One roll per silhouette, not per RV sample or physics tick. Turn
			# toward a fixed spot nearby, never build lock from the hint itself.
			if may_glance and not heard and not in_beam and _clear_sight(target, point):
				may_glance = false
				if lit or randf() < settings.glance_chance * (1.0 - 0.5 * distance / settings.beam_range):
					var offset := randf_range(-0.75, 0.75) * settings.beam_half_angle_degrees
					_glance = beam.global_position + (point - beam.global_position).rotated(Vector3.UP, deg_to_rad(offset))
			if not in_beam and not (hunting and angle <= peripheral): continue
			if not in_beam: distance += 1000.0
			if distance >= nearest or not _clear_sight(target, point): continue
			nearest = distance
			best = {"target": target, "point": point, "lit": lit, "beam": in_beam, "player": player, "exposed": false}
	return best

## Lights and sounds need time to register, longer from afar, and give only a rough place.
## Each time one registers anew, the place is guessed again.
func _notice_clue() -> void:
	var step := SENSE_SECONDS / lerpf(settings.notice_near_seconds, settings.notice_far_seconds, _clue_share)
	_notice = maxf(0.0, _notice + (step if _clue != Vector3.INF else -step))
	if _notice < 1.0 or not _seen.is_empty(): return
	var error := deg_to_rad(randf_range(-settings.clue_error_degrees, settings.clue_error_degrees))
	var place := global_position + (_clue - global_position).rotated(Vector3.UP, error)
	if phase == Phase.PATROL: _set_phase(Phase.INVESTIGATE)
	_notice = 0.0
	_lost = 0.0
	if phase == Phase.INSPECT: _held = place
	else: last_seen = place

## Horizontal angle in degrees between where the lamp points and a place.
func _lamp_offset(point: Vector3) -> float:
	var offset := point - beam.global_position
	return absf(rad_to_deg(angle_difference(aim_yaw, atan2(-offset.x, -offset.z))))

func _sense() -> void:
	_seen = _look()
	_notice_clue()
	if _seen.is_empty(): return
	if phase in [Phase.PATROL, Phase.SEARCH, Phase.INSPECT, Phase.LEAVE] and not _seen.beam: return
	# A change of target before commitment needs a fresh approach and wind-up.
	if phase == Phase.STOMP and not _landing_locked and _seen.target != subject:
		_set_phase(Phase.CHASE)
	if _seen.target != subject:
		_cabin_z = INF
		# A runner just disappeared into the RV. Remember the entry point,
		# not where they move once hidden behind a panel.
		if subject == _seen.player and RVConnection.is_rv(_seen.target):
			var entry: Vector3 = _seen.target.to_local(last_seen)
			if entry.slide(Vector3.UP).length() < CABIN_INSPECTION_RANGE: _cabin_z = entry.z
	subject = _seen.target
	last_seen = _seen.point

# ----------------------------------------------------------------------- brain

func _physics_process(delta: float) -> void:
	phase_elapsed += delta
	_stagger_wait = maxf(0.0, _stagger_wait - delta)
	if subject != null and (not is_instance_valid(subject) or not subject.is_inside_tree()): subject = null
	_sense_wait -= delta
	_glance_wait -= delta
	if _sense_wait <= 0.0:
		_sense_wait = SENSE_SECONDS
		_coverage.refresh(self)
		_check_night()
		if not is_queued_for_deletion(): _sense()
	lamp_power = move_toward(lamp_power, 0.0 if retiring else 1.0, delta / LAMP_SECONDS)
	_update_lock(delta)
	_respect_coverage()
	var yaw := rotation.y
	var motion := Vector3.ZERO
	match phase:
		Phase.PATROL: motion = _patrol(delta)
		Phase.INVESTIGATE: motion = _investigate(delta)
		Phase.INSPECT: _inspect(delta)
		Phase.CHASE: motion = _chase(delta)
		Phase.SEARCH: motion = _search(delta)
		Phase.STOMP: motion = _stomp_motion(delta)
		Phase.STAGGER:
			if phase_elapsed >= settings.stagger_seconds: _set_phase(Phase.CHASE if subject != null else Phase.SEARCH)
		Phase.WATCH:
			_turn_lamp(last_seen, _follow_rate(), delta)
			_turn_body(aim_yaw, delta, 45.0)
		Phase.LEAVE: motion = _leave(delta)
	_move(motion, delta)
	_animate(delta, angle_difference(yaw, rotation.y) / maxf(delta, 0.0001))
	_aim_lamp()

func _set_phase(next: Phase) -> void:
	phase = next
	_glance = Vector3.INF
	_notice = 0.0
	_suspicion = 0.0
	if next in [Phase.PATROL, Phase.SEARCH]: lock = 0.0
	phase_elapsed = 0.0
	_lost = 0.0
	_arrived = false
	_anchor = Vector3.INF
	_route.clear()
	if next != Phase.STOMP: _struck = false

## A beam that rests on someone long enough stops and comes back to that place. Only
## someone it then keeps in the light is hunted.
func _update_lock(delta: float) -> void:
	if phase not in [Phase.PATROL, Phase.INVESTIGATE, Phase.INSPECT, Phase.SEARCH]: return
	var lit: bool = not _seen.is_empty() and _seen.beam
	if phase != Phase.INSPECT:
		_suspicion = clampf(_suspicion + (delta if lit else -delta) / (settings.suspect_lit_seconds if lit and _seen.lit else settings.suspect_dark_seconds), 0.0, 1.0)
		if not lit or (_suspicion < 1.0 and phase != Phase.SEARCH): return
		# A search knows whom it is after, so it is half convinced already.
		var start := SEARCH_LOCK if phase == Phase.SEARCH else 0.0
		_held = _seen.point
		_held_wait = settings.suspect_refresh
		_set_phase(Phase.INSPECT)
		lock = start
		return
	_held_wait -= delta
	if lit:
		_lost = 0.0
		if _held_wait <= 0.0:
			_held = _seen.point
			_held_wait = settings.suspect_refresh
		if phase_elapsed < settings.suspect_pause: return
		lock += delta / (settings.lock_lit_seconds if _seen.lit else settings.lock_dark_seconds)
		if lock >= 1.0: lock_on(_seen.target)
		return
	_lost += delta
	lock = maxf(0.0, lock - delta * settings.lock_drain / settings.lock_lit_seconds)
	if _lost >= settings.suspect_seconds:
		subject = null
		_set_phase(Phase.PATROL)

func lock_on(target: Node3D) -> void:
	if target != subject: _cabin_z = INF
	subject = target
	last_seen = _target_points(target)[0]
	lock = 1.0
	_set_phase(Phase.CHASE)
	if CombatTargeting.hunts_local(target): get_node("/root/Sfx").accent(&"chase", self)

func _patrol(delta: float) -> Vector3:
	_sweep_lamp(1.0, delta)
	for skip in 8:
		if _coverage.gap(_patrol_point()) > Coverage.WATCH_WITHIN: break
		_patrol_index += 1
	if _coverage.gap(home) < Coverage.WATCH_WITHIN: home = global_position
	var point := _patrol_point()
	if _flat_gap(point) < WAYPOINT_DISTANCE or _blocked:
		# A place it cannot reach becomes the middle of the next patrol.
		if _blocked: home = global_position
		else: _drift_patrol()
		_patrol_index += 1
		_blocked = false
		_route.clear()
		point = _patrol_point()
	return _walk_to(point, settings.patrol_speed, delta)

## Moves the patrol a little toward the area of the nearest survivor, and away again once it
## has been there. It never learns where they are: only its round shifts, not its lamp or steps.
func _drift_patrol() -> void:
	var survivor := _nearest_survivor()
	if survivor == Vector3.INF: return
	var gap := (survivor - home).slide(Vector3.UP)
	var limits := settings.patrol_drift_range
	if gap.length() <= limits.x + 1.0: _drifting_off = true
	elif gap.length() >= limits.y: _drifting_off = false
	var step := settings.patrol_drift if _drifting_off else minf(settings.patrol_drift, gap.length() - limits.x)
	var error := deg_to_rad(settings.patrol_drift_error_degrees)
	var way := gap.normalized().rotated(Vector3.UP, randf_range(-error, error)) * step
	var next := home - way if _drifting_off else home + way
	if _coverage.gap(next) > Coverage.WATCH_WITHIN: home = next

## Ground position of the nearest living survivor outside relay coverage, or INF.
func _nearest_survivor() -> Vector3:
	var nearest := Vector3.INF
	for player in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not player is Node3D or not WorldEntities.same_world(self, player) or player.get("is_player_dead") == true: continue
		if _coverage.gap(player.global_position) < 0.0: continue
		if nearest == Vector3.INF or _flat_gap(player.global_position) < _flat_gap(nearest): nearest = player.global_position
	return nearest

func _patrol_point() -> Vector3:
	var angle := float(_patrol_index) * 2.399963
	return home + Vector3(cos(angle), 0, sin(angle)) * settings.patrol_radius

## Turn first. A distant light draws it closer at walking pace. When the
## source goes quiet or dark, only the last reported location remains.
func _investigate(delta: float) -> Vector3:
	_lost += delta
	if _lost >= settings.search_seconds:
		subject = null
		_set_phase(Phase.PATROL)
		return Vector3.ZERO
	var aim := _comb(last_seen, phase_elapsed, settings.clue_error_degrees)
	_turn_lamp(aim, settings.investigate_degrees, delta)
	if beam_angle(aim) > settings.beam_half_angle_degrees or beam.global_position.distance_to(last_seen) <= settings.beam_range:
		_turn_body(aim_yaw, delta)
		return Vector3.ZERO
	return _walk_to(last_seen, settings.patrol_speed, delta)

## Something was there. The lamp glides on a little, hesitates, then turns back to where
## it saw them, not to where they are now, and combs that place in widening swings.
func _inspect(delta: float) -> void:
	if phase_elapsed < settings.suspect_pause:
		_drive_lamp(Vector2.ZERO, delta, 0.25)
		return
	var unseen := maxf(0.0, _lost - settings.suspect_pause)
	_turn_lamp(_comb(_held, unseen, minf(unseen * 4.0, settings.suspect_comb_degrees)), settings.investigate_degrees, delta)

## A point swinging to both sides of a place, seen from here.
func _comb(place: Vector3, time: float, degrees: float) -> Vector3:
	return global_position + (place - global_position).rotated(Vector3.UP, deg_to_rad(degrees) * sin(time * COMB_RATE))

func _chase(delta: float) -> Vector3:
	if subject == null or subject.get("is_player_dead") == true:
		subject = null
		_set_phase(Phase.PATROL)
		return Vector3.ZERO
	# Someone who leaves or enters the RV in full view stays the same prey.
	_turn_lamp(last_seen, _follow_rate(), delta)
	if _seen.is_empty():
		_lost += delta
		if _lost >= (settings.lose_lit_seconds if shows_light(subject) else settings.lose_dark_seconds):
			_set_phase(Phase.SEARCH)
			return Vector3.ZERO
	else:
		_lost = 0.0
		var goal := _stomp_goal()
		if goal == Vector3.INF: return _walk_to(last_seen, _hunting_speed(), delta)
		if _flat_gap(goal) <= settings.stomp_reach:
			_face_and_stomp(goal, delta)
			return Vector3.ZERO
		if RVConnection.is_rv(subject) and _flat_gap(subject.global_position) < CABIN_INSPECTION_RANGE:
			return _approach_roof(goal, delta)
	if _flat_gap(last_seen) < 1.0: return Vector3.ZERO
	return _walk_to(last_seen, _hunting_speed(), delta)

func _hunting_speed() -> float:
	return settings.vehicle_chase_speed if subject != null and RVConnection.is_rv(subject) else settings.foot_chase_speed

func _follow_rate() -> float:
	return settings.follow_lit_degrees if not _seen.is_empty() and (_seen.lit or _seen.exposed) else settings.follow_dark_degrees

## Walks to where it last saw the target and combs the ground around that place.
func _search(delta: float) -> Vector3:
	_sweep_lamp(1.6, delta)
	if not _arrived:
		_arrived = _flat_gap(last_seen) < 6.0 or _blocked or phase_elapsed > 25.0
		if _arrived: phase_elapsed = 0.0
		else: return _walk_to(last_seen, settings.foot_chase_speed * 0.6, delta)
	if phase_elapsed >= settings.search_seconds:
		subject = null
		home = global_position
		_set_phase(Phase.PATROL)
	return Vector3.ZERO

# ------------------------------------------------------- relay coverage and dawn

## Online stations keep it out, as they do the Slender Speaker. An attack under way finishes.
func _respect_coverage() -> void:
	if phase in [Phase.STOMP, Phase.STAGGER] or retiring: return
	var gap := _coverage.gap(global_position)
	var target_covered := _coverage.gap(last_seen) < 0.0
	if gap < 0.0:
		if phase != Phase.LEAVE: _go_away()
	elif phase in [Phase.CHASE, Phase.SEARCH]:
		if target_covered and gap <= Coverage.WATCH_WITHIN: _set_phase(Phase.WATCH)
	elif phase == Phase.WATCH:
		if not target_covered and not _seen.is_empty(): _set_phase(Phase.CHASE)
		elif phase_elapsed >= settings.edge_watch_seconds: _go_away()
	elif phase == Phase.LEAVE and gap >= settings.edge_leave_distance:
		home = global_position
		_set_phase(Phase.PATROL)

func _go_away() -> void:
	subject = null
	lock = 0.0
	_leave_point = Vector3.INF
	_leave_turn = 0.0
	_set_phase(Phase.LEAVE)

func _leave(delta: float) -> Vector3:
	_sweep_lamp(1.0, delta)
	if _leave_point == Vector3.INF or _flat_gap(_leave_point) < WAYPOINT_DISTANCE or _blocked:
		_leave_turn = _leave_turn + deg_to_rad(50.0) if _blocked else 0.0
		_blocked = false
		var away := _coverage.way_out(global_position, settings.edge_leave_distance)
		var eyes := _eyes() if retiring else []
		if not eyes.is_empty():
			eyes.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.distance_squared_to(global_position) < b.distance_squared_to(global_position))
			away = (global_position - eyes[0]).slide(Vector3.UP).normalized()
		_leave_point = global_position + away.rotated(Vector3.UP, _leave_turn) * 30.0
		_route.clear()
	return _walk_to(_leave_point, settings.patrol_speed * (1.6 if retiring else 1.0), delta)

## It belongs to clear nights. Daylight or fog puts the lamp out; it walks off and
## is gone once the haze hides it. Fog is the Slender Speaker's, so they never meet.
func _check_night() -> void:
	if _clock == null: return
	if not retiring and not LighthouseGiantSpawns.night_holds(_clock):
		retiring = true
		_go_away()
	if not retiring: return
	var hidden_at := PressureSpawns.effective_fog_end(_clock.get_parent())
	if hidden_at <= 0.0: hidden_at = 260.0
	if _eyes().all(func(eye: Vector3) -> bool: return eye.distance_to(global_position) > hidden_at + 15.0): queue_free()

## Where everyone here watches from. The view on this screen counts for its living player, and alone when nobody here is left.
func _eyes() -> Array:
	var eyes := []
	var here := Players.here(self)
	for player in here:
		var view := Players.view_of(player)
		if view != null and not PlayerControls.of(player).is_local(): eyes.append(view.global_position)
	var screen := get_viewport().get_camera_3d()
	if screen != null and (eyes.is_empty() or Players.local(self) in here): eyes.append(screen.global_position)
	return eyes

# ------------------------------------------------------------------------ lamp

func _sweep_lamp(pace: float, delta: float) -> void:
	if _glance != Vector3.INF:
		_turn_lamp(_glance, settings.investigate_degrees, delta)
		if beam_angle(_glance) < 1.0: _glance = Vector3.INF
		return
	var pitch := clampf((_sweep_pitch - aim_pitch) * settings.lamp_eagerness, -deg_to_rad(10.0) * pace, deg_to_rad(10.0) * pace)
	if _sweep_rest > 0.0:
		_sweep_rest -= delta * pace
		_drive_lamp(Vector2(0.0, pitch), delta)
		return
	# The lamp keeps its own direction while the body turns under it, and hurries only
	# when that leaves it looking backwards.
	var at := angle_difference(rotation.y, aim_yaw)
	var hurry := 2.0 if absf(at) > deg_to_rad(settings.sweep_degrees) + 0.01 else 1.0
	var rate := deg_to_rad(settings.sweep_speed_degrees) * _sweep_pace * pace * hurry
	_drive_lamp(Vector2(clampf((_sweep_goal - at) * settings.lamp_eagerness, -rate, rate), pitch), delta)
	if absf(_sweep_goal - at) < deg_to_rad(1.0): _next_swing()

## Picks where the lamp wanders next: anywhere around the front, now and then across a
## survivor and on to a place beside them. It never turns to someone behind it, and never
## slows down or stops on anyone.
func _next_swing() -> void:
	var limit := deg_to_rad(settings.sweep_degrees)
	_sweep_rest = randf_range(settings.sweep_rest_range.x, settings.sweep_rest_range.y)
	_sweep_pace = randf_range(settings.sweep_pace_range.x, settings.sweep_pace_range.y)
	_sweep_pitch = -deg_to_rad(settings.sweep_pitches_degrees.pick_random())
	# At least a third of the arc away, so it keeps travelling instead of fidgeting.
	_sweep_goal = wrapf(angle_difference(rotation.y, aim_yaw) + randf_range(limit * 2.0 / 3.0, limit * 4.0 / 3.0), -limit, limit)
	if phase != Phase.PATROL or randf() >= settings.sweep_near_chance: return
	var survivor := _open_bearing()
	if absf(survivor.x) > limit: return
	var miss := deg_to_rad(randf_range(settings.sweep_near_miss_degrees.x, settings.sweep_near_miss_degrees.y))
	# Ends on their far side. At the end of the arc only the inner side is left.
	if survivor.x < angle_difference(rotation.y, aim_yaw): miss = -miss
	_sweep_goal = survivor.x + miss if absf(survivor.x + miss) <= limit else survivor.x - miss
	_sweep_pitch = survivor.y + deg_to_rad(randf_range(-settings.sweep_near_tilt_degrees, settings.sweep_near_tilt_degrees))

## Direction of the nearest survivor or occupied RV in plain view, against the body, and the
## lamp's tilt to them. INF without one.
func _open_bearing() -> Vector2:
	var bearing := Vector2.INF
	var nearest := settings.beam_range
	for player in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not player is Node3D or not WorldEntities.same_world(self, player) or player.get("is_player_dead") == true: continue
		var vehicle := vehicle_around(player)
		var target: Node3D = vehicle if vehicle != null else player
		var point := _target_points(target)[0]
		var distance := beam.global_position.distance_to(point)
		if distance >= nearest or not _clear_sight(target, point): continue
		nearest = distance
		var offset := point - beam.global_position
		bearing = Vector2(angle_difference(rotation.y, atan2(-offset.x, -offset.z)), atan2(offset.y, offset.slide(Vector3.UP).length()))
	return bearing

## Turns the beam to a point, at most this fast. The lamp has weight: it lags behind and overshoots.
func _turn_lamp(point: Vector3, degrees: float, delta: float) -> void:
	var offset := point - beam.global_position
	var gap := Vector2(angle_difference(aim_yaw, atan2(-offset.x, -offset.z)), atan2(offset.y, offset.slide(Vector3.UP).length()) - aim_pitch)
	_drive_lamp((gap * settings.lamp_eagerness).limit_length(deg_to_rad(degrees)), delta)

## Brings the lamp to a turning speed with a share of its full acceleration.
func _drive_lamp(speed: Vector2, delta: float, effort := 1.0) -> void:
	_lamp_speed = _lamp_speed.move_toward(speed, deg_to_rad(settings.lamp_acceleration) * effort * delta)
	aim_yaw = wrapf(aim_yaw + _lamp_speed.x * delta, -PI, PI)
	aim_pitch = clampf(aim_pitch + _lamp_speed.y * delta, -PI * 0.49, PI * 0.49)

func _aim_lamp() -> void:
	beam.place(visual.aim_lamp(beam_direction()), beam_direction(), lamp_power, settings, self)
	visual.set_lamp(lamp_power)

# -------------------------------------------------------------------- movement

func _flat_gap(point: Vector3) -> float:
	return (point - global_position).slide(Vector3.UP).length()

func _turn_body(yaw: float, delta: float, slack := 0.0) -> void:
	if absf(rad_to_deg(angle_difference(rotation.y, yaw))) > slack: rotation.y = rotate_toward(rotation.y, yaw, deg_to_rad(settings.turn_degrees) * delta)

## Horizontal velocity along the giant ground toward a point. _blocked tells
## that the route ends short of it.
func _walk_to(point: Vector3, speed: float, delta: float) -> Vector3:
	_blocked = false
	if _detour != Vector3.INF:
		_detour_seconds -= delta
		if _detour_seconds <= 0.0 or _flat_gap(_detour) < 0.5:
			_detour = Vector3.INF
			_route.clear()
		else:
			point = _detour
			speed = minf(speed, settings.patrol_speed)
	var next := point
	# Without a map, as on a bare test floor, it walks straight.
	if giant_navigation_map.is_valid():
		var iteration := NavigationServer3D.map_get_iteration_id(giant_navigation_map)
		if iteration == 0: return Vector3.ZERO
		if iteration != _map_iteration or _route.goal == Vector3.INF or _route.goal.distance_to(point) > 1.0 or _route.strayed(global_position):
			_map_iteration = iteration
			_route.plan(giant_navigation_map, global_position, point)
		next = _route.advance(global_position)
		if _route.path.is_empty() or (_flat_gap(_route.path[-1]) < 1.0 and _flat_gap(point) > WAYPOINT_DISTANCE):
			_blocked = true
			return Vector3.ZERO
		speed = _route.corner_speed(global_position, speed, settings.braking)
	var direction := (next - global_position).slide(Vector3.UP).normalized()
	if direction.is_zero_approx(): return Vector3.ZERO
	_turn_body(atan2(-direction.x, -direction.z), delta)
	return -global_basis.z * speed * maxf(0.0, (-global_basis.z).dot(direction))

func _move(motion: Vector3, delta: float) -> void:
	motion = _keep_off_vehicles(motion)
	motion = _coverage.hold_back(global_position, motion, settings.braking)
	var flat := velocity.slide(Vector3.UP)
	var heading := motion.normalized() if motion.length_squared() > 0.0001 else flat.normalized()
	# The body turns its way; only the speed along it has inertia.
	var speed := move_toward(maxf(0.0, flat.dot(heading)), motion.length(), (settings.acceleration if motion.length() > flat.length() else settings.braking) * delta)
	velocity.x = heading.x * speed
	velocity.z = heading.z * speed
	velocity.y = velocity.y - gravity * delta if not is_on_floor() else minf(velocity.y, 0.0)
	contact_approach_velocity = velocity
	contact_sample_frame = Engine.get_physics_frames()
	move_and_slide()
	for index in get_slide_collision_count():
		var hit := get_slide_collision(index)
		var rv := RVConnection.resolve(hit.get_collider())
		if rv != null: receive_vehicle_body_contact(rv, hit.get_normal(), hit.get_position())
		else: _push_through_tree(hit)
	_watch_stall(motion, delta)

## Stops short of an RV's side instead of shoving it along.
func _keep_off_vehicles(motion: Vector3) -> Vector3:
	for rv in get_tree().get_nodes_in_group(Groups.RV):
		if not rv is Node3D or not WorldEntities.same_world(self, rv) or _flat_gap(rv.global_position) > 16.0: continue
		var right: Vector3 = rv.global_basis.x.slide(Vector3.UP).normalized()
		if right.length_squared() < 0.5: continue
		var frame := Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.UP)), rv.global_position)
		var shape := VehicleShape.new()
		shape._refresh_shapes(rv)
		var footprint: AABB = shape._footprint(frame, true)
		var near: Dictionary = shape._nearest_footprint((frame.affine_inverse() * global_position).slide(Vector3.UP), footprint)
		var inward: Vector3 = (frame * Vector3(near.point) - global_position).slide(Vector3.UP).normalized()
		if near.clearance < 0.0: inward = -inward
		var rv_speed := ClimbMath.point_velocity(rv, frame * Vector3(near.point)).slide(Vector3.UP).dot(inward)
		var room := maxf(0.0, float(near.clearance) - VEHICLE_MARGIN)
		var excess := motion.dot(inward) - rv_speed - sqrt(2.0 * settings.braking * room)
		if excess > 0.0: motion -= inward * minf(excess, maxf(0.0, motion.dot(inward)))
	return motion

## Trunks give way while it hunts, and it steps over fallen timber.
func _push_through_tree(hit: KinematicCollision3D) -> void:
	var collider := hit.get_collider() as Node
	if collider is RigidBody3D and collider.get_parent() is TreeFall:
		add_collision_exception_with(collider)
		return
	if absf(hit.get_normal().y) > 0.65: return
	var tree := TreeImpact.target_for(collider)
	if tree == null or not tree.vehicle_tree_impact(hit.get_collider_shape_index(), contact_approach_velocity.slide(Vector3.UP), global_position): return
	var sfx := get_node("/root/Sfx")
	if sfx.listening_to(self): sfx.play_at(TREE_BREAK, hit.get_position())

## Steps aside when it wants to walk but stays on one spot.
func _watch_stall(motion: Vector3, delta: float) -> void:
	if motion.length() < 0.5 or _anchor == Vector3.INF or _flat_gap(_anchor) > STALL_DISTANCE:
		_anchor = global_position
		_anchor_seconds = 0.0
		return
	_anchor_seconds += delta
	if _anchor_seconds < STALL_SECONDS: return
	_anchor = Vector3.INF
	_detour_side = -_detour_side
	_detour = global_position + global_basis.z.rotated(Vector3.UP, 0.9 * _detour_side) * 4.0
	if giant_navigation_map.is_valid(): _detour = Route.surface(giant_navigation_map, _detour)
	_detour_seconds = 3.0

func receive_vehicle_body_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	if _stagger_wait > 0.0 or not WorldEntities.same_world(self, rv): return false
	var struck: Vector3 = rv.vehicle_impact_point_velocity(point) if rv.has_method("vehicle_impact_point_velocity") else ClimbMath.point_velocity(rv, point)
	if (struck - _contact_world_velocity()).dot(normal) < settings.impact_speed: return false
	_stagger_wait = settings.stagger_cooldown
	velocity = Vector3.ZERO
	_set_phase(Phase.STAGGER)
	return true

func _apply_vehicle_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	return receive_vehicle_body_contact(rv, normal, point)

func _on_hitbox_body_entered(_body: Node3D) -> void:
	pass # Only real body contacts count, as for the Slender Speaker.

# ----------------------------------------------------------------------- stomp

## Where the foot should come down on the target now.
func _stomp_goal() -> Vector3:
	if not RVConnection.is_rv(subject): return subject.global_position
	# An exit can happen between the last sight check and the commitment frame.
	var occupant: Node3D = _seen.get("player")
	if not is_instance_valid(occupant) or vehicle_around(occupant) != subject: return Vector3.INF
	if _seen.exposed: return occupant.execution_contact_position()
	return _roof_goal(subject)

func _roof_goal(rv: Node3D) -> Vector3:
	var best := Vector3.INF
	var nearest := INF
	var slots := rv.get_node_or_null("StructureSlots") as RVStructureSlots
	if slots == null: return best
	var preferred_z := _cabin_z
	if preferred_z == INF:
		var seat := rv.get_node_or_null("DriverSeat") as Node3D
		preferred_z = seat.position.z if seat != null else 0.0
	for slot in RVStructureSlots.layout():
		if slot.kind != "roof" or slots.occupant(slot.id) == null: continue
		var middle: Vector3 = rv.global_transform * slot.pose.origin
		var toward := (global_position - middle).slide(Vector3.UP).limit_length(0.8)
		var gap := absf(slot.pose.origin.z - preferred_z)
		if gap < nearest:
			nearest = gap
			best = middle + toward
	return best

## Once the near roof breaks the next panel may be unreachable from this
## end. Walk round the corner to its side rather than pushing into the RV.
func _approach_roof(goal: Vector3, delta: float) -> Vector3:
	var right := subject.global_basis.x.slide(Vector3.UP).normalized()
	if right.length_squared() < 0.5: return _walk_to(last_seen, _hunting_speed(), delta)
	var frame := Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.UP)), subject.global_position)
	var shape := VehicleShape.new()
	shape._refresh_shapes(subject)
	var box := shape._footprint(frame, true)
	var actor := (frame.affine_inverse() * global_position).slide(Vector3.UP)
	var local := (frame.affine_inverse() * goal).slide(Vector3.UP)
	var edge := box.grow(VEHICLE_MARGIN)
	var from_front := actor.z < box.position.z and local.z - edge.position.z <= settings.stomp_reach
	var from_back := actor.z > box.end.z and edge.end.z - local.z <= settings.stomp_reach
	if not _seen.exposed and (from_front or from_back):
		return _walk_to(goal, _hunting_speed(), delta)
	var right_side := actor.x >= 0.0
	if edge.end.x - local.x > settings.stomp_reach: right_side = false
	elif local.x - edge.position.x > settings.stomp_reach: right_side = true
	local.x = edge.end.x if right_side else edge.position.x
	# When the driver is only reachable from the far side, clear both
	# corners of the same end before turning back along the vehicle.
	if actor.x * local.x < 0.0:
		var corners := box.grow(VehicleShape.ROUTE_MARGIN)
		var front := actor.z + local.z < 2.0 * box.get_center().z
		var across := actor.z <= edge.position.z if front else actor.z >= edge.end.z
		var via_right := right_side if across else not right_side
		local.x = corners.end.x if via_right else corners.position.x
		local.z = corners.position.z if front else corners.end.z
	var waypoint := shape._route_point(actor, local, box)
	return _walk_to(frame * waypoint, minf(_hunting_speed(), settings.patrol_speed + subject.linear_velocity.length()), delta)

func _face_and_stomp(goal: Vector3, delta: float) -> void:
	var offset := (goal - global_position).slide(Vector3.UP)
	if (-global_basis.z).angle_to(offset.normalized()) > deg_to_rad(40.0):
		_turn_body(atan2(-offset.x, -offset.z), delta)
		return
	_landing = goal
	_landing_locked = false
	_set_phase(Phase.STOMP)

func _stomp_motion(delta: float) -> Vector3:
	# Someone in plain view keeps the light; over a closed roof it falls where the foot will.
	var watching: bool = not _landing_locked and _seen.get("exposed", false)
	_turn_lamp(last_seen if watching else _landing, settings.follow_lit_degrees, delta)
	if phase_elapsed >= settings.stomp_windup + settings.stomp_recovery:
		_set_phase(Phase.CHASE if subject != null else Phase.SEARCH)
		return Vector3.ZERO
	if _struck: return Vector3.ZERO
	var motion := Vector3.ZERO
	var on_foot := subject is CharacterBody3D
	if not _landing_locked and subject != null:
		var commit := settings.stomp_foot_lock_seconds if on_foot else settings.stomp_lock_seconds
		var goal := _stomp_goal()
		if goal == Vector3.INF:
			_set_phase(Phase.CHASE)
			return Vector3.ZERO
		var pace := Vector3.ZERO
		if RVConnection.is_rv(subject):
			# It walks along with a rolling RV and aims ahead of it, up to its own reach.
			pace = ClimbMath.point_velocity(subject, goal).slide(Vector3.UP)
			motion = _keep_off_vehicles(pace.limit_length(settings.vehicle_chase_speed))
		elif on_foot: pace = subject.velocity.slide(Vector3.UP)
		# Aims where they will be. After that only a turn or a stop gets someone on foot out from under it.
		goal += pace * commit
		var reach := settings.stomp_reach + 0.6
		if on_foot: reach += settings.foot_chase_speed * commit * STOMP_STRIDE
		var offset := (goal - global_position).slide(Vector3.UP).limit_length(reach)
		_turn_body(atan2(-offset.x, -offset.z), delta)
		_landing = Vector3(global_position.x + offset.x, goal.y, global_position.z + offset.z)
		_landing_locked = phase_elapsed >= settings.stomp_windup - commit
	if on_foot:
		# It strides on into the stomp, so a runner does not simply walk out of reach.
		var gap := (_landing - global_position).slide(Vector3.UP)
		motion = gap.normalized() * clampf((gap.length() - STOMP_STANCE) * 3.0, 0.0, settings.foot_chase_speed)
	if phase_elapsed >= settings.stomp_windup: _impact()
	return motion

## Highest solid thing under the pad, or the ground: {point, collider}.
func _under_pad() -> Dictionary:
	var best := {}
	var space := get_world_3d().direct_space_state
	for local: Vector3 in [Vector3.ZERO, Vector3(0.5, 0, 0), Vector3(-0.5, 0, 0), Vector3(0, 0, 0.5), Vector3(0, 0, -0.5)]:
		var query := PhysicsRayQueryParameters3D.create(_landing + local + Vector3.UP * 5.0, _landing + local + Vector3.DOWN * 4.0, collision_mask, [get_rid()])
		for player in get_tree().get_nodes_in_group(Groups.PLAYER):
			if player is CollisionObject3D: query.exclude += [player.get_rid()]
		var hit := space.intersect_ray(query)
		if not hit.is_empty() and (best.is_empty() or hit.position.y > best.point.y + 0.02): best = {"point": hit.position, "collider": hit.collider}
	return best

func _impact() -> void:
	_struck = true
	_landing_locked = true
	var contact := _under_pad()
	if not contact.is_empty(): _landing.y = contact.point.y
	get_node("/root/Sfx").play(LighthouseGiantAudio.STOMP, self, to_local(_landing))
	# Whoever stands under the pad with nothing above them. Checked before the roof breaks.
	for player in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not WorldEntities.same_world(self, player) or player.get("is_player_dead") == true: continue
		var chest: Vector3 = player.execution_contact_position()
		if (chest - _landing).slide(Vector3.UP).length() > settings.stomp_radius or not _open_above(player, chest): continue
		player.kill()
		attack_landed.emit(player, "lighthouse_giant_stomp")
	var struck: Node = contact.get("collider")
	if struck == null: return
	var rv := RVConnection.resolve(struck)
	if struck is RVStructurePanel: struck.take_damage(settings.stomp_panel_damage)
	elif struck is Item: struck.damage_from_giant_smash(settings.stomp_equipment_damage)
	elif struck == rv and rv != null: rv.take_damage(settings.stomp_chassis_damage)
	if rv is RigidBody3D: rv.apply_impulse(Vector3.DOWN * rv.mass * settings.stomp_jolt, contact.point - rv.global_position)
	if rv != null: attack_landed.emit(rv, "lighthouse_giant_stomp")

func _open_above(player: Node3D, chest: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(chest, chest + Vector3.UP * 5.0, collision_mask, [get_rid()])
	if player is CollisionObject3D: query.exclude += [player.get_rid()]
	var seat: Node = player.get("seated_in")
	if seat is CollisionObject3D: query.exclude += [seat.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

# ------------------------------------------------------------------- animation

func _animate(delta: float, turning: float) -> void:
	var speed := velocity.slide(Vector3.UP).length()
	var clip := "stomp" if phase == Phase.STOMP else ("gait" if speed > 0.15 else ("turn" if absf(turning) > 0.15 else "idle"))
	if clip != _clip:
		_blend_pose = visual.capture_pose()
		_blend_left = 1.0
		_clip = clip
		_clip_time = 0.0
		# The first step starts from standing legs: right foot under the body.
		if clip == "gait": _gait_phase = 0.31
	_clip_time += delta
	match clip:
		"gait": _sample_gait(speed, delta)
		"stomp": _sample_stomp()
		"turn": visual.sample("turn", fposmod(_clip_time * clampf(absf(turning), 0.5, 1.6), visual.duration("turn")))
		_: visual.sample("idle", fposmod(_clip_time, visual.duration("idle")))
	_blend_left = maxf(0.0, _blend_left - delta / 0.35)
	if _blend_left > 0.0: visual.blend_from(_blend_pose, smoothstep(0.0, 1.0, _blend_left))

func _sample_gait(speed: float, delta: float) -> void:
	var weight := smoothstep(GAIT_BLEND.x, GAIT_BLEND.y, speed)
	_gait_phase = fposmod(_gait_phase + speed * delta / lerpf(STRIDES.walk, STRIDES.chase, weight), 1.0)
	_gait_frame = Engine.get_physics_frames()
	visual.sample("walk", _gait_phase * visual.duration("walk"))
	if weight <= 0.0: return
	var slower := visual.capture_pose()
	visual.sample("chase", _gait_phase * visual.duration("chase"))
	visual.blend_from(slower, 1.0 - weight)

## The gait cycle in a physics frame that sampled it, else -1. The right foot lands at 0, the left at 0.5.
func gait_phase() -> float:
	return _gait_phase if _gait_frame == Engine.get_physics_frames() else -1.0

func _sample_stomp() -> void:
	# The clip's own contact time meets the tuned wind-up and recovery.
	var length := visual.duration("stomp")
	var time := phase_elapsed / settings.stomp_windup * STOMP_IMPACT
	if phase_elapsed > settings.stomp_windup: time = STOMP_IMPACT + (phase_elapsed - settings.stomp_windup) / settings.stomp_recovery * (length - STOMP_IMPACT)
	visual.sample("stomp", time)
	# The authored foot comes down in front; the last part lands on the real contact.
	var weight := smoothstep(STOMP_IMPACT - 0.4, STOMP_IMPACT, time) * (1.0 - smoothstep(STOMP_IMPACT + 0.45, STOMP_IMPACT + 1.0, time))
	if weight <= 0.0: return
	var sole := _landing + Vector3.UP * ANKLE_HEIGHT + global_basis.z * PAD_FORWARD
	if not _struck: sole.y = maxf(sole.y, visual.bone_world("foot.R").origin.y)
	LegReach.reach(visual.skeleton, "R", visual.bone_world("foot.R").origin.lerp(sole, weight), true)

func debug_text() -> String:
	var name_of := "none" if subject == null else String(subject.name)
	return "%s  %.1f s\nTarget %s  lit %s  lock %.0f%%\nSpeed %.1f km/h  lamp %.0f%%%s" % [Phase.keys()[phase], phase_elapsed, name_of,
		"yes" if subject != null and shows_light(subject) else "no", lock * 100.0, velocity.slide(Vector3.UP).length() * 3.6, lamp_power * 100.0, "  blocked" if _blocked else ""]
