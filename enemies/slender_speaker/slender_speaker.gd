extends Monster
class_name SlenderSpeaker
## Visual-only giant. Inherited Raker combat/boarding code is never processed.
enum Phase { PATROL, CONFIRM, CHASE, SEARCH, SMASH, GRAB, LIFT, HOLD, CRUSH, RECOVER, STAGGER, WATCH, LEAVE }
const Grab := preload("res://enemies/slender_speaker/slender_speaker_grab.gd")
const ArmIK := preload("res://enemies/slender_speaker/slender_speaker_arm_ik.gd")
const VehicleFollow := preload("res://enemies/slender_speaker/slender_speaker_vehicle_follow.gd")
const ParkedAttack := preload("res://enemies/slender_speaker/slender_speaker_parked_attack.gd")
const Encounter := preload("res://enemies/slender_speaker/slender_speaker_encounter.gd")
const HeadLook := preload("res://enemies/slender_speaker/slender_speaker_look.gd")
const FootContact := preload("res://enemies/slender_speaker/slender_speaker_foot_contact.gd")
const Route := preload("res://enemies/slender_speaker/slender_speaker_route.gd")
const Coverage := preload("res://enemies/slender_speaker/slender_speaker_coverage.gd")
const TREE_BREAK: SoundEvent = preload("res://assets/audio/events/slender_speaker/tree_break.tres")
## A falling tree must still be plainly audible this far away.
const TREE_HEARD_WITHIN := 200.0
const Loudspeaker := preload("res://enemies/slender_speaker/slender_speaker_loudspeaker.gd")
## Locomotion clips from slow to fast and the metres each covers per cycle.
## art_source/slender_speaker_motion/build.py authors them to these numbers.
const GAITS: Array[String] = ["walk_short", "walk", "run"]
const GAIT_STRIDES: Array[float] = [4.6, 9.6, 15.6]
## How far ahead of the body each clip's heel lands, in metres.
const GAIT_REACH: Array[float] = [1.5, 2.72, 2.52]
const TURN_CLIP_DEGREES := 60.0
const STANDING := ["idle_play", "scan"]
const SETTLE_SECONDS := 1.2
const TRANSITION_SECONDS := .4
## Cycle phase with the right foot under the body and the left one passing it.
const FIRST_STEP_PHASE := .33
const CAREFUL_SPEED := 2.0
const CAREFUL_SECONDS := 5.0
## Trying to walk without leaving a spot for this long is a navigation stall.
const NAVIGATION_ANCHOR_SECONDS := 2.5
const NAVIGATION_ANCHOR_DISTANCE := 1.5
@export var settings: SlenderSpeakerSettings = SlenderSpeakerSettings.new()
var _encounter := Encounter.new()
var _observation: Dictionary = {}
var _encounter_decision: Dictionary = {}
var _action_context: Dictionary = {}
var _decision_generation := -1
var phase: Phase = Phase.PATROL
var phase_elapsed := 0.0
var target_vehicle: Node3D
var last_seen_position := Vector3.ZERO
var home_position := Vector3.ZERO
var serial := 0 ## Seed of its unit number in the network's records.
## A staged encounter names the one survivor the giant always knows about, through
## cover, at any range and after a failed attack. Null leaves it to its own sight.
var quarry: Node3D
var giant_navigation_map: RID
## The same ground without tree trunks, for charging at a target. Optional: the
## giant weaves between trees while it is not set.
var charge_navigation_map: RID
## Whether that map covers both the giant and its goal, checked now and then:
## streamed worlds bake it only near the giant.
var _charge_covers := false
var _charge_check_seconds := 0.0
const CHARGE_CHECK_SECONDS := 0.5
## The map the current route was planned on.
var _route_map: RID
var _sense_remaining := 0.0
var _visible_target := false
var _lost_seconds := 0.0
var _patrol_index := 0
var _patrol_obstacle: Dictionary = {}
var _patrol_route: Dictionary = {}
var _route := Route.new()
var _navigation_stall_seconds := 0.0
var _navigation_map_iteration := 0
var _navigation_recovery_point := Vector3.INF
var _navigation_recovery_seconds := 0.0
## After catching on an obstacle, follow the route slowly and without cutting
## corners for a while. Repeats near one place step out in other directions.
var _navigation_careful_seconds := 0.0
var _navigation_recoveries := 0
var _navigation_recovery_origin := Vector3.INF
var _navigation_anchor := Vector3.INF
var _navigation_anchor_seconds := 0.0
var _animation_time := 0.0
var _animation_clip := ""
var _stagger_remaining := 0.0
var _stagger_cooldown := 0.0
var _strike_locked := false
var _strike_point := Vector3.ZERO
var _strike_correction := Vector3.ZERO
var _strike_resolved := false
var _strike_obstruction_pose: Array[Transform3D] = []
var _strike_contact_collider: Node
var _strike_contact_probe := Vector3.ZERO
var _smash_cleared_rids: Array[RID] = []
var _smash_damaged_item_rids: Array[RID] = []
var _smash_cleared_items: Array[String] = []
var _previous_strike: Dictionary = {}
var grab := Grab.new()
var _scan_direction := 1.0
var _last_target_refresh := 0.0
var _recovery_source: Phase = Phase.CRUSH
var _recovery_pose: Array[Transform3D] = []
var _recovery_lift_time := 0.0
var _gait_phase := 0.0
var _gait_frame := -1
## Position along GAITS: 0 is the first clip, 2 the last.
var _gait_blend := 1.0
var _transition_feet: Dictionary = {}
var _body_sway := Vector2.ZERO
var _sway_speed := 0.0
var _locomotion_clip := "idle_play"
var _locomotion_transition_pose: Array[Transform3D] = []
var _locomotion_transition_elapsed := 1.0
var _locomotion_transitions := 0
var _vehicle_follow := VehicleFollow.new()
var _follow_plan: Dictionary = {}
var _parked_attack := ParkedAttack.new()
var _parked_plan: Dictionary = {}
var _parked_approach_memory: Dictionary = {}
var _parked_approach_remaining := 0.0
var _parked_facing_waypoint := Vector3.INF
var _parked_move_goal := Vector3.INF
var _parked_progress_goal := Vector3.INF
var _parked_progress_distance := INF
var _parked_progress_angle := INF
var _parked_stall_seconds := 0.0
var _parked_recovery_point := Vector3.INF
var _parked_recovery_seconds := 0.0
var _parked_recovery_context: Dictionary = {}
var _parked_recoveries := 0
var _head_look := HeadLook.new()
var _foot_contact := FootContact.new()
var _body_turn_rate := 0.0
var _moving_smash := false
var _smash_entry_pose: Array[Transform3D] = []
var _attack_feet: Dictionary = {}
var _attack_gait_pose: Array[Transform3D] = []
var _strike_stopped_socket := Vector3.ZERO
var _strike_panel_socket := Vector3.ZERO
var _strike_panel_probe := Vector3.ZERO
## Liveness: tracking must keep producing travel, turning, damage or a capture.
## Why the last _navigate call stopped or continued: idle, no_map, moving,
## arrived, detour (walking to the nearest reachable point) or blocked.
var _navigation_status := "idle"
var _navigation_requery := false
var _liveness_anchor := Vector3.INF
var _liveness_anchor_yaw := 0.0
var _liveness_idle_seconds := 0.0
var _liveness_drought_seconds := 0.0
var _liveness_calm_seconds := 0.0
var _liveness_level := 0
var _liveness_escalations := 0
var _liveness_waiting := false
var _liveness_reason := ""
var _ineffective_attacks := 0
var _attack_anchor := Vector3.INF
var _attack_effect := false
var _reposition_point := Vector3.INF
var _reposition_seconds := 0.0
var _reposition_sign := 1.0
var _ground_blocked := false
var _patrol_blocked_skips := 0
var _coverage := Coverage.new()
var _watch_turning := false
var _leave_point := Vector3.INF
var _leave_detours := 0
var _leave_blocked := false
const LEAVE_STEP := 30.0
const OPEN_TURN_ROOM := 6.0 # Metres to the next corner that leave room to walk an arc.
const OPEN_TURN_PACE := .8 # Share of its turning speed it keeps while the corner is beside it.
const WATCH_TURN_DEGREES := Vector2(5.0, 40.0) # Stops and starts turning the body after the head.
const REPOSITION_ARC := 1.75 # About 100 degrees around a ground target.
const REPOSITION_MIN_RADIUS := 6.0
const REPOSITION_MAX_RADIUS := 16.0
@onready var visual: Node3D = get_node_or_null("BodyMesh")
@onready var execution_anchor: Node3D = get_node_or_null("ExecutionAnchor")
@onready var execution_focus: Node3D = get_node_or_null("ExecutionFocus")
## The head loudspeaker; it owns its distance mix and echo layer.
@onready var patrol_music: Loudspeaker = get_node_or_null("PatrolMusic")

func _ready() -> void:
	enable_boarding_visual = false
	if serial == 0: serial = hash(Vector2i(roundi(global_position.x), roundi(global_position.z)))
	contact_damage = 0.0
	super._ready()
	add_to_group("slender_speaker")
	home_position = global_position
	last_seen_position = global_position
	if nav_agent: nav_agent.path_height_offset = 0.0
	if nav_agent != null and giant_navigation_map.is_valid(): nav_agent.set_navigation_map(giant_navigation_map)
	_sample("idle_play", 0.0)
	_start_patrol_music()
	var footsteps := preload("res://enemies/slender_speaker/slender_speaker_footsteps.gd").new()
	footsteps.name = "Footsteps"
	add_child(footsteps)

func _enter_tree() -> void:
	if is_node_ready(): _start_patrol_music.call_deferred()

func _start_patrol_music() -> void:
	if not is_inside_tree() or patrol_music == null: return
	_update_audio_positions()
	patrol_music.start()

func set_giant_navigation_map(map: RID) -> void:
	if map == giant_navigation_map: return
	giant_navigation_map = map
	_navigation_map_iteration = 0
	_route.clear()
	if nav_agent: nav_agent.set_navigation_map(map)

func set_charge_navigation_map(map: RID) -> void:
	charge_navigation_map = map

## Weaves between trees until it hunts someone, then runs straight at them and
## lets the trees fall. Close work beside a parked RV and every recovery step
## keep the exact map.
func _travel_map(point: Vector3, delta: float) -> RID:
	if not charge_navigation_map.is_valid() or phase not in [Phase.CHASE, Phase.SEARCH, Phase.SMASH, Phase.RECOVER]:
		_charge_check_seconds = 0.0
		return giant_navigation_map
	if _parked_move_goal != Vector3.INF or _parked_recovery_point != Vector3.INF or _reposition_point != Vector3.INF or _navigation_recovery_point != Vector3.INF: return giant_navigation_map
	_charge_check_seconds -= delta
	if _charge_check_seconds <= 0.0:
		_charge_check_seconds = CHARGE_CHECK_SECONDS
		_charge_covers = NavigationServer3D.map_get_iteration_id(charge_navigation_map) > 0 and Route.covers(charge_navigation_map, global_position) and Route.covers(charge_navigation_map, point)
	return charge_navigation_map if _charge_covers else giant_navigation_map

func reset_after_restore() -> void:
	grab.cancel(self, "restore")
	_foot_contact.reset()
	_encounter.reset()
	_encounter_decision.clear()
	_observation.clear()
	_action_context.clear()
	_decision_generation = -1
	target_player = null
	target_vehicle = null
	_parked_attack.reset()
	_vehicle_follow.reset()
	_follow_plan.clear()
	_sense_remaining = 0.0
	_parked_plan.clear()
	_parked_approach_memory.clear()
	_parked_approach_remaining = 0.0
	_patrol_obstacle.clear()
	_patrol_route = {}
	_route.clear()
	_navigation_stall_seconds = 0.0
	_navigation_map_iteration = 0
	_navigation_recovery_point = Vector3.INF
	_navigation_recovery_seconds = 0.0
	_navigation_careful_seconds = 0.0
	_navigation_recoveries = 0
	_navigation_recovery_origin = Vector3.INF
	_navigation_anchor = Vector3.INF
	_navigation_anchor_seconds = 0.0
	_parked_facing_waypoint = Vector3.INF
	_parked_recovery_point = Vector3.INF
	_parked_recovery_seconds = 0.0
	_parked_recovery_context.clear()
	_reset_parked_progress()
	_head_look.reset()
	_body_turn_rate = 0.0
	_visible_target = false
	home_position = global_position
	_navigation_status = "idle"
	_navigation_requery = false
	_liveness_anchor = Vector3.INF
	_liveness_idle_seconds = 0.0
	_liveness_drought_seconds = 0.0
	_liveness_calm_seconds = 0.0
	_liveness_level = 0
	_liveness_escalations = 0
	_liveness_waiting = false
	_liveness_reason = ""
	_ineffective_attacks = 0
	_attack_anchor = Vector3.INF
	_attack_effect = false
	_reposition_point = Vector3.INF
	_reposition_seconds = 0.0
	_ground_blocked = false
	_patrol_blocked_skips = 0
	_leave_point = Vector3.INF
	_leave_detours = 0
	_set_phase(Phase.PATROL)

func is_execution_active() -> bool:
	return grab.has_player() or phase == Phase.GRAB

func is_pursuing(player: Node3D) -> bool:
	return target_player == player and phase in [Phase.CHASE, Phase.SMASH, Phase.GRAB, Phase.LIFT, Phase.HOLD, Phase.CRUSH]

func can_save() -> bool:
	return not is_execution_active()

func take_damage(_amount: float) -> void:
	pass # Deliberately invincible in the first release.

func die() -> void:
	pass

func _physics_process(delta: float) -> void:
	var starting_yaw := rotation.y
	_parked_move_goal = Vector3.INF
	_navigation_status = "idle"
	_liveness_waiting = false
	phase_elapsed += delta
	_parked_approach_remaining = maxf(0.0, _parked_approach_remaining - delta)
	_stagger_cooldown = maxf(0.0, _stagger_cooldown - delta)
	_sense_remaining -= delta
	if _sense_remaining <= 0.0:
		_refresh_sight()
		_coverage.refresh(self)
		_sense_remaining = 0.1
	_update_encounter(delta)
	_respect_coverage()
	var desired := Vector3.ZERO
	match phase:
		Phase.PATROL:
			if _encounter_decision.get("intent") == "search": _set_phase(Phase.SEARCH)
			elif _visible_target: _set_phase(Phase.CONFIRM)
			else:
				var point := _patrol_point()
				for skip in 8:
					if _coverage.gap(point) > Coverage.WATCH_WITHIN: break
					_patrol_index += 1
					point = _patrol_point()
				# A station can come up around the home of a giant that wandered out.
				if _coverage.gap(home_position) < -22.0: home_position = global_position
				if global_position.slide(Vector3.UP).distance_to(point.slide(Vector3.UP)) < 2.0:
					_patrol_index += 1
					_patrol_blocked_skips = 0
				desired = _navigate_around_vehicles(point, settings.patrol_speed, delta)
				# A destination beyond navigation can never satisfy arrival. Move
				# on from the nearest reachable place instead of waiting there.
				if _navigation_status == "blocked" or _liveness_idle_seconds >= settings.liveness_stall_seconds:
					_skip_patrol_point(_navigation_status == "blocked")
		Phase.CONFIRM:
			# It walks on while the head turns to what it saw.
			desired = -global_basis.z * velocity.slide(Vector3.UP).length()
			if not _visible_target: _set_phase(Phase.SEARCH if _encounter_decision.get("intent") == "search" else Phase.PATROL)
			elif phase_elapsed >= settings.confirm_time:
				_set_phase(Phase.CHASE)
				if CombatTargeting.hunts_local(target_player if is_instance_valid(target_player) else target_vehicle if is_instance_valid(target_vehicle) else null): get_node("/root/Sfx").accent(&"chase", self)
		Phase.CHASE:
			desired = _chase_encounter(delta)
		Phase.SEARCH:
			if _encounter_decision.get("intent", "none") == "none": _set_phase(Phase.PATROL)
			elif _encounter_decision.get("intent") != "search": _set_phase(Phase.CHASE)
			else: desired = _search_encounter(delta)
		Phase.SMASH:
			if _action_context.has("cabin_stance"): desired = _pace_cabin_attack()
			elif _moving_smash and _vehicle_is_observed(target_vehicle): desired = _follow_vehicle(delta)
		Phase.GRAB, Phase.LIFT, Phase.HOLD, Phase.CRUSH:
			if _action_context.has("cabin_stance"): desired = _pace_cabin_attack()
			else: grab.update(self, delta)
		Phase.RECOVER:
			if _action_context.has("cabin_stance"): desired = _pace_cabin_attack()
			elif _moving_smash and _recovery_source == Phase.SMASH and _vehicle_is_observed(target_vehicle): desired = _follow_vehicle(delta)
		Phase.STAGGER:
			if phase_elapsed >= settings.stagger_seconds: _set_phase(Phase.CHASE if _visible_target else Phase.SEARCH)
		Phase.WATCH: _face_watched(delta)
		Phase.LEAVE: desired = _walk_out(delta)
	_body_turn_rate = angle_difference(starting_yaw, rotation.y) / maxf(delta, .000001)
	if phase in [Phase.PATROL, Phase.CONFIRM, Phase.CHASE, Phase.SEARCH, Phase.WATCH, Phase.LEAVE]:
		var speed := velocity.slide(Vector3.UP).length()
		_animate_locomotion(delta, speed)
	_move_swept(desired, delta)
	_update_parked_progress(delta)
	_update_liveness(delta)
	# Sweep moving hands after world movement to include this tick's translation.
	if phase == Phase.SMASH: _advance_smash(delta)
	elif phase in [Phase.GRAB, Phase.LIFT, Phase.HOLD, Phase.CRUSH] and _action_context.has("cabin_stance"):
		grab.update(self, delta)
	elif phase == Phase.RECOVER:
		_advance_recovery(delta)
		if phase_elapsed >= settings.smash_recovery: _set_phase(Phase.CHASE if _visible_target else Phase.SEARCH)
	_update_head_look(delta)
	_foot_contact.update(self, delta)
	_update_audio_positions()

func _patrol_point() -> Vector3:
	var angle := float(_patrol_index) * 2.399963
	return home_position + Vector3(cos(angle), 0, sin(angle)) * 22.0

## Relay coverage ends every pursuit at its edge. An attack already under way finishes.
func _respect_coverage() -> void:
	if phase not in [Phase.PATROL, Phase.CONFIRM, Phase.CHASE, Phase.SEARCH, Phase.WATCH, Phase.LEAVE]: return
	var gap := _coverage.gap(global_position)
	var target_covered := _coverage.gap(last_seen_position) < 0.0
	if gap < 0.0:
		if phase != Phase.LEAVE: _leave_coverage()
	elif phase in [Phase.CHASE, Phase.SEARCH]:
		if not target_covered or gap > Coverage.WATCH_WITHIN: return
		_replan(true)
		_reposition_point = Vector3.INF
		_watch_turning = false
		_set_phase(Phase.WATCH)
	elif phase in [Phase.WATCH, Phase.LEAVE]:
		if _visible_target and not target_covered: _set_phase(Phase.CHASE)
		elif phase == Phase.WATCH:
			if phase_elapsed >= settings.edge_watch_seconds: _leave_coverage()
		elif gap >= settings.edge_leave_distance:
			home_position = global_position
			_set_phase(Phase.PATROL)

func _leave_coverage() -> void:
	_disengage("relay coverage")
	_leave_point = Vector3.INF
	_leave_detours = 0
	_leave_blocked = false
	_set_phase(Phase.LEAVE)

## The head follows at once; the body turns only when the head cannot reach.
func _face_watched(delta: float) -> void:
	var direction := (last_seen_position - global_position).slide(Vector3.UP).normalized()
	if direction.is_zero_approx(): return
	var yaw := atan2(-direction.x, -direction.z)
	var off := absf(rad_to_deg(angle_difference(rotation.y, yaw)))
	_watch_turning = off > (WATCH_TURN_DEGREES.x if _watch_turning else WATCH_TURN_DEGREES.y)
	if _watch_turning: rotation.y = rotate_toward(rotation.y, yaw, deg_to_rad(settings.near_turn_degrees) * delta)

## Walks away from the edge in stretches; a blocked one fans out left and right.
func _walk_out(delta: float) -> Vector3:
	var stuck := _leave_blocked or _liveness_idle_seconds >= settings.liveness_stall_seconds
	if _leave_point != Vector3.INF and global_position.slide(Vector3.UP).distance_to(_leave_point.slide(Vector3.UP)) < 2.0:
		_leave_point = Vector3.INF
		_leave_detours = 0
	elif stuck:
		_leave_point = Vector3.INF
		_leave_detours += 1
		_liveness_idle_seconds = 0.0
		_liveness_anchor = Vector3.INF
	if _leave_point == Vector3.INF:
		var turn := ceili((_leave_detours % 9) * .5) * deg_to_rad(40.0) * (1.0 if _leave_detours % 2 else -1.0)
		_leave_point = global_position + _coverage.way_out(global_position, settings.edge_leave_distance).rotated(Vector3.UP, turn) * LEAVE_STEP
		_navigation_requery = true
	var motion := _navigate_around_vehicles(_leave_point, settings.patrol_speed, delta)
	_leave_blocked = _navigation_status == "blocked"
	return motion

func _chase_encounter(delta: float) -> Vector3:
	var intent: String = _encounter_decision.get("intent", "none")
	if intent == "none":
		_set_phase(Phase.PATROL)
		return Vector3.ZERO
	if intent == "search":
		_set_phase(Phase.SEARCH)
		return _search_encounter(delta)
	if _reposition_point != Vector3.INF:
		var reposition := _follow_reposition(delta)
		if _reposition_point != Vector3.INF: return reposition
	if intent == "vehicle_assault":
		var motion := _follow_vehicle(delta)
		if _follow_plan.get("status") == "ready" and _facing_dot(_follow_plan.surface_point) > .85:
			_begin_smash("vehicle_assault")
		return motion
	if intent == "cabin":
		if _parked_recovery_point != Vector3.INF:
			_parked_recovery_seconds -= delta
			if global_position.slide(Vector3.UP).distance_to(_parked_recovery_point.slide(Vector3.UP)) > .3 and _parked_recovery_seconds > 0.0:
				return _navigate(_parked_recovery_point, 1.5, delta, .2)
			_parked_recovery_point = Vector3.INF
			_parked_recovery_context.clear()
		if not _vehicle_is_observed(target_vehicle): return _search_encounter(delta)
		var occupant: Node3D = target_player if _encounter_decision.get("player_visible", false) and can_see_player(target_player) else null
		# Losing current sight cannot turn a known survivor into an unknown
		# cabin/roof search during the sensory cache's remaining fraction.
		if is_instance_valid(target_player) and occupant == null: return _search_encounter(delta)
		_parked_plan = _parked_attack.update(self, target_vehicle, delta, occupant)
		if _parked_plan.get("status") in ["approach", "ready"]:
			_remember_cabin_plan()
			return _follow_parked_vehicle(delta)
		# A missing route, no visible occupant, or no selected roof is not
		# permission to damage a different part of the vehicle.
		return _follow_vehicle(delta) if _vehicle_is_observed(target_vehicle) else Vector3.ZERO
	if intent == "ground" and is_instance_valid(target_player) and can_see_player(target_player):
		var point := _player_contact(target_player)
		var gap := global_position.slide(Vector3.UP).distance_to(point.slide(Vector3.UP))
		var facing := _facing_dot(point)
		# Navigation that ends short of a visible survivor still leaves the arms'
		# physical reach. The real hand sweep decides whether that reach connects;
		# repeated misses from one place are recovered by the liveness ladder.
		var reach := ParkedAttack.GRAB_REACH if _ground_blocked else 2.7
		var in_reach := gap <= reach and facing > .985
		if in_reach and _player_can_be_executed():
			grab.begin(self)
			return Vector3.ZERO
		# Standing over a survivor who cannot be taken yet is deliberate.
		if in_reach: _liveness_waiting = true
		if gap <= reach + .3 and facing <= .985:
			var direction := (point - global_position).slide(Vector3.UP).normalized()
			rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), deg_to_rad(settings.near_turn_degrees) * delta)
			return Vector3.ZERO
		var motion := _navigate_visible_player(point, delta)
		_ground_blocked = _navigation_status == "blocked"
		return motion
	return _search_encounter(delta)

func _remember_cabin_plan() -> void:
	var occupant: Node3D = _parked_plan.occupant
	_parked_approach_memory = {
		"navigation_point": _parked_plan.navigation_point,
		"surface_point": _parked_plan.surface_point,
		"facing_point": _parked_plan.get("facing_point", _parked_plan.surface_point),
		"standoff_point": _parked_plan.standoff_point,
		"route_frame": _parked_plan.route_frame,
		"route_shell": _parked_plan.route_shell,
		"body_margin": _parked_plan.get("body_margin", VehicleFollow.BODY_MARGIN),
		"arrival_radius": _parked_plan.get("arrival_radius", .015),
		"release_radius": _parked_plan.get("release_radius", .045),
		"arrival_longitudinal": _parked_plan.get("arrival_longitudinal", .015),
		"release_longitudinal": _parked_plan.get("release_longitudinal", .045),
		"vehicle_id": target_vehicle.get_instance_id(),
		"occupant_id": occupant.get_instance_id() if is_instance_valid(occupant) else 0,
		"smash": is_instance_valid(_parked_plan.get("roof")),
		"alongside": _parked_plan.get("alongside", false),
	}
	if _parked_plan.get("turn_in_place", false) and not _parked_plan.get("pacing", false):
		# Record the observed place where this reachable survivor or roof
		# prompted a turn, rather than the RV's drifting waypoint.
		# Brief cone loss may complete that turn at this fixed point;
		# memory still cannot authorize any attack or read live targets.
		_parked_approach_memory.navigation_point = global_position
		_parked_approach_memory.standoff_point = global_position
		_parked_approach_memory.turn_in_place = true
	_parked_approach_remaining = settings.search_seconds

func _search_encounter(delta: float) -> Vector3:
	# A retained cabin observation can aim a smash at its exact last seen
	# point, clearing its visible roof first. Hidden players never aim a grab.
	_parked_plan.clear()
	if _reposition_point != Vector3.INF:
		var reposition := _follow_reposition(delta)
		if _reposition_point != Vector3.INF: return reposition
	if _parked_recovery_point != Vector3.INF:
		_parked_recovery_seconds -= delta
		if global_position.slide(Vector3.UP).distance_to(_parked_recovery_point.slide(Vector3.UP)) > .3 and _parked_recovery_seconds > 0.0:
			return _navigate(_parked_recovery_point, 1.5, delta, .2)
		_parked_recovery_point = Vector3.INF
		_parked_recovery_context.clear()
	var recent_grab_stance: bool = _parked_approach_memory.get("occupant_id", 0) != 0 and not _parked_approach_memory.get("smash", false) \
		and settings.search_seconds - _parked_approach_remaining < settings.cabin_grab_sight_grace
	if not recent_grab_stance and _encounter_decision.get("cabin_memory_attack", false) and _vehicle_is_observed(target_vehicle):
		var inspection := _parked_attack.update(self, target_vehicle, delta, null, _encounter_decision.point)
		if inspection.get("status") in ["approach", "ready"]:
			_parked_plan = inspection
			_remember_cabin_plan()
			return _follow_parked_vehicle(delta)
	if not _parked_approach_memory.is_empty() and _parked_approach_remaining > 0.0:
		if _vehicle_is_observed(target_vehicle) and _parked_approach_memory.has("route_frame"):
			var old_frame: Transform3D = _parked_approach_memory.route_frame
			var right := target_vehicle.global_basis.x.slide(Vector3.UP).normalized()
			var frame := Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.UP)), target_vehicle.global_position)
			for key in ["surface_point", "facing_point", "navigation_point", "standoff_point"]:
				if _parked_approach_memory.get("turn_in_place", false) and key in ["navigation_point", "standoff_point"]: continue
				_parked_approach_memory[key] = frame * (old_frame.affine_inverse() * Vector3(_parked_approach_memory[key]))
			_parked_approach_memory.route_frame = frame
			_parked_approach_memory.pacing = _cabin_rv_velocity().length() >= settings.cabin_pace_min_speed
		else:
			_parked_approach_memory.pacing = false
		return _follow_parked_approach(_parked_approach_memory, delta)
	if _vehicle_is_observed(target_vehicle): return _follow_vehicle(delta)
	if global_position.slide(Vector3.UP).distance_to(last_seen_position.slide(Vector3.UP)) < 3.0:
		var turn_speed := settings.fast_turn_degrees if velocity.slide(Vector3.UP).length() > 7.0 else settings.near_turn_degrees
		rotation.y += deg_to_rad(turn_speed) * delta * _scan_direction
		return Vector3.ZERO
	var yaw := rotation.y
	var motion := _navigate_visible_player(last_seen_position, delta)
	if _navigation_status == "blocked":
		# As close as navigation allows: look around from there, not at a wall.
		rotation.y = yaw + deg_to_rad(settings.near_turn_degrees) * delta * _scan_direction
	return motion

func _update_head_look(delta: float) -> void:
	var point := Vector3.INF
	if phase in [Phase.CONFIRM, Phase.CHASE, Phase.SEARCH, Phase.WATCH]:
		if is_instance_valid(target_player) and can_see_player(target_player):
			point = _player_contact(target_player)
		elif not _parked_approach_memory.is_empty() and _parked_approach_remaining > 0.0:
			point = _parked_approach_memory.surface_point
		elif _visible_target or phase in [Phase.SEARCH, Phase.WATCH]:
			point = last_seen_position
	_head_look.update(self, point, delta, phase in [Phase.PATROL, Phase.LEAVE])

func _set_phase(next: Phase) -> void:
	_navigation_stall_seconds = 0.0
	if next not in [Phase.PATROL, Phase.CHASE, Phase.SEARCH]:
		_navigation_recovery_point = Vector3.INF
	if next != Phase.PATROL:
		_patrol_obstacle.clear()
		_patrol_route.clear()
	if next in [Phase.PATROL, Phase.CONFIRM, Phase.CHASE, Phase.SEARCH, Phase.STAGGER, Phase.WATCH, Phase.LEAVE]:
		_action_context.clear()
	if next not in [Phase.CHASE, Phase.SEARCH, Phase.STAGGER]:
		_parked_recovery_point = Vector3.INF
		_parked_recovery_context.clear()
	_ground_blocked = false
	if next == Phase.PATROL: _reposition_point = Vector3.INF
	if next == Phase.RECOVER and phase in [Phase.SMASH, Phase.GRAB]: _record_attack_result()
	if next == Phase.RECOVER:
		_recovery_source = phase
		_recovery_lift_time = phase_elapsed if phase == Phase.LIFT else 0.0
		_recovery_pose = _capture_pose()
	phase = next
	phase_elapsed = 0.0
	_previous_strike.clear()
	grab.clear_sweep_origins()
	var moving_attack := (_moving_smash and (next == Phase.SMASH or (next == Phase.RECOVER and _recovery_source == Phase.SMASH))) \
		or _action_context.has("cabin_stance")
	if next in [Phase.SMASH, Phase.GRAB, Phase.LIFT, Phase.HOLD, Phase.CRUSH, Phase.RECOVER, Phase.STAGGER] and not moving_attack:
		velocity.x = 0.0
		velocity.z = 0.0
	if not next in [Phase.SMASH, Phase.RECOVER]: _moving_smash = false

func _capture_pose() -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	if visual == null or visual.get("available") != true: return result
	var s: Skeleton3D = visual.skeleton
	for i in s.get_bone_count(): result.append(Transform3D(Basis(s.get_bone_pose_rotation(i)), s.get_bone_pose_position(i)))
	return result

func _blend_from_pose(start: Array[Transform3D], weight: float) -> void:
	if start.is_empty() or visual == null or visual.get("available") != true: return
	var s: Skeleton3D = visual.skeleton
	for i in mini(start.size(), s.get_bone_count()):
		s.set_bone_pose_position(i, start[i].origin.lerp(s.get_bone_pose_position(i), weight))
		s.set_bone_pose_rotation(i, start[i].basis.get_rotation_quaternion().slerp(s.get_bone_pose_rotation(i), weight))
	s.force_update_all_bone_transforms()

func _advance_recovery(delta: float = 0.0) -> void:
	var walking_grab := _recovery_source != Phase.SMASH and _action_context.has("cabin_stance")
	if walking_grab: _capture_attack_feet(delta)
	match _recovery_source:
		Phase.SMASH:
			_sample_smash_motion(minf(settings.smash_windup + phase_elapsed, _duration("smash")), delta)
			var wrist := _bone_position("hand.R")
			var correction := _strike_correction * (1.0 - smoothstep(0.0, settings.smash_recovery, phase_elapsed))
			_adapt_smash_crouch(wrist + correction, correction.y)
			_correct_hand("R", wrist + correction - _bone_position("hand.R"))
		Phase.GRAB, Phase.LIFT:
			grab.sample_recovery(self, _recovery_source, _recovery_lift_time)
		_:
			_sample("retract", minf(phase_elapsed, _duration("retract")))
	var transition_seconds := settings.smash_recovery if _recovery_source == Phase.SMASH and not _strike_obstruction_pose.is_empty() and not _is_smash_vehicle_contact(_strike_contact_collider) else .22
	_blend_from_pose(_recovery_pose, smoothstep(0.0, transition_seconds, phase_elapsed))
	if _moving_smash or walking_grab:
		# The authored clip returns to a tall idle. While following a vehicle,
		# recover into the live gait instead, including its pelvis and torso.
		_blend_from_pose(_attack_gait_pose, 1.0 - smoothstep(0.0, settings.smash_recovery, phase_elapsed))
		_apply_attack_feet()

func _animate_locomotion(delta: float, speed: float) -> void:
	# Normalized leg phase survives the different walk/run clip durations.
	# Hysteresis keeps small acceleration/terrain fluctuations from restarting
	# transitions every frame around the previous 7m/s threshold.
	var clip := "run" if speed >= 8.0 or (_locomotion_clip == "run" and speed > 6.0) else "walk" if speed > .035 else "scan" if phase == Phase.SEARCH else "idle_play"
	if speed < .8 and absf(_body_turn_rate) > deg_to_rad(5.0):
		clip = "turn_left" if _body_turn_rate > 0.0 else "turn_right"
	var walking := clip in ["walk", "run"]
	if clip != _locomotion_clip or _animation_clip != clip:
		# Walk and run already blend inside the shared gait.
		if not (walking and _animation_clip in ["walk", "run"]):
			_locomotion_transition_pose = _capture_pose()
			_locomotion_transition_elapsed = 0.0
			_locomotion_transitions += 1
			for side in ["R", "L"]: _transition_feet[side] = to_local(_bone_position("foot." + side))
			if walking and _locomotion_clip not in ["walk", "run"]:
				_gait_phase = FIRST_STEP_PHASE
				_gait_blend = 0.0
		_locomotion_clip = clip
	_locomotion_transition_elapsed += delta
	if walking:
		_sample_gait(delta, speed)
	elif clip in ["turn_left", "turn_right"]:
		var authored_rate := deg_to_rad(TURN_CLIP_DEGREES) / _duration(clip)
		_animation_time += delta * clampf(absf(_body_turn_rate) / authored_rate, .25, 2.0)
		_sample(clip, fmod(_animation_time, _duration(clip)))
	else:
		_animation_time += delta
		_sample(clip, fmod(_animation_time, _duration(clip)))
	_blend_locomotion_transition(clip in STANDING)
	_sway_body(delta, speed)

## Blends out of the previous pose. Coming to rest, the feet step into the
## standing pose one after the other instead of sliding there.
func _blend_locomotion_transition(settling: bool) -> void:
	var progress := _locomotion_transition_elapsed / (SETTLE_SECONDS if settling else TRANSITION_SECONDS)
	if progress >= 1.0 or _transition_feet.size() < 2 or visual == null or visual.get("available") != true: return
	var ankles: Dictionary = {}
	for side: String in _transition_feet:
		var from: Vector3 = _transition_feet[side]
		var to := to_local(_bone_position("foot." + side))
		var step := progress
		if settling:
			# The trailing foot steps first; -Z is forward.
			var trailing: bool = from.z >= _transition_feet["L" if side == "R" else "R"].z
			step = clampf(progress / .55 if trailing else (progress - .45) / .55, 0.0, 1.0)
		var ankle := from.lerp(to, smoothstep(0.0, 1.0, step))
		if settling: ankle.y += minf(.35, from.distance_to(to) * .25) * sin(PI * step)
		ankles[side] = to_global(ankle)
	_blend_from_pose(_locomotion_transition_pose, smoothstep(0.0, 1.0, progress))
	_place_ankles(ankles)

## Moves the ankles, raised where the turned sole would sink into the ground.
func _place_ankles(ankles: Dictionary) -> void:
	var soles := _foot_contact.samples(self)
	for side: String in ankles:
		if not soles.has(side): continue
		var lowest := INF
		for i in FootContact.PROBES.size(): lowest = minf(lowest, soles[side][i].y - FootContact.PROBES[i].w)
		var ankle: Vector3 = ankles[side]
		ankle.y = maxf(ankle.y, global_position.y + _bone_position("foot." + side).y - lowest)
		ArmIK.reach(visual.skeleton, side, ankle, true)

## The tall torso leans into speeding up, back from braking and into turns.
func _sway_body(delta: float, speed: float) -> void:
	var acceleration := clampf((speed - _sway_speed) / maxf(delta, .000001), -settings.braking, settings.acceleration)
	_sway_speed = speed
	var target := Vector2(acceleration * .015, clampf(_body_turn_rate * speed * .035, -.12, .12))
	_body_sway = _body_sway.lerp(target, 1.0 - exp(-2.5 * delta))
	if _body_sway.length_squared() < .000001 or visual == null or visual.get("available") != true: return
	var skeleton: Skeleton3D = visual.skeleton
	var index := skeleton.find_bone("spine")
	var pose := skeleton.global_transform * skeleton.get_bone_global_pose(index)
	pose.basis = Basis(global_basis.x.normalized(), -_body_sway.x) * Basis(global_basis.z.normalized(), _body_sway.y) * pose.basis
	ArmIK._set_global(skeleton, index, skeleton.global_transform.affine_inverse() * pose)

func _sample_gait(delta: float, speed: float) -> void:
	# The clips share a continuous foot phase. Blend their authored stride
	# distances as well as their poses so a speed change cannot drop cadence.
	var previous_blend := _gait_blend
	_gait_blend = move_toward(_gait_blend, smoothstep(1.0, 3.5, speed) + smoothstep(settings.walk_chase_speed, 12.0, speed), delta * 2.0)
	var slower := mini(int(_gait_blend), GAITS.size() - 2)
	var weight := _gait_blend - slower
	var stride := lerpf(GAIT_STRIDES[slower], GAIT_STRIDES[slower + 1], weight)
	var gait_direction := -1.0 if velocity.slide(Vector3.UP).dot(-global_basis.z) < -.1 else 1.0
	# A longer stride also moves the planted foot. Advance the cycle by that
	# much more or less, so the foot stays put while the giant changes speed.
	var shift := 0.0
	var support := 0.0
	for offset: float in [0.0, .5]:
		var stance := fposmod(_gait_phase + offset, 1.0)
		var load := sin(PI * minf(stance / .6, 1.0))
		shift += load * (GAIT_REACH[slower + 1] - GAIT_REACH[slower] - (GAIT_STRIDES[slower + 1] - GAIT_STRIDES[slower]) * stance)
		support += load
	shift *= (_gait_blend - previous_blend) / maxf(.001, support)
	_gait_phase = fposmod(_gait_phase + (gait_direction * delta * speed + shift) / maxf(.001, stride), 1.0)
	_gait_frame = Engine.get_physics_frames()
	if weight < .9999: _sample(GAITS[slower], _gait_phase * _duration(GAITS[slower]))
	if weight > .0001:
		var slower_pose := _capture_pose()
		var ankles: Dictionary = {}
		for side in ["R", "L"]: ankles[side] = _bone_position("foot." + side)
		_sample(GAITS[slower + 1], _gait_phase * _duration(GAITS[slower + 1]))
		if weight < .9999:
			# Blended joint angles bend a leg off its path. Blend the ankles
			# themselves, so a planted foot keeps pace with the blended stride.
			for side in ["R", "L"]: ankles[side] = ankles[side].lerp(_bone_position("foot." + side), weight)
			_blend_from_pose(slower_pose, weight)
			_place_ankles(ankles)
	_animation_clip = _locomotion_clip

func _player_can_be_executed() -> bool:
	return is_instance_valid(target_player) and WorldEntities.same_world(self, target_player) and target_player.has_method("can_be_executed") and target_player.can_be_executed()

func _target_point() -> Vector3:
	if is_instance_valid(target_player) and can_see_player(target_player): return _player_contact(target_player)
	return _encounter_decision.get("point", last_seen_position)

func _player_contact(player: Node3D) -> Vector3:
	return player.execution_contact_position() if player.has_method("execution_contact_position") else player.global_position + Vector3.UP

func _facing_dot(point: Vector3) -> float:
	var direction := (point - global_position).slide(Vector3.UP).normalized()
	return (-global_basis.z).dot(direction)

func _refresh_sight() -> void:
	var best := INF
	var seen_player: Node3D
	var seen_vehicle: Node3D
	var player_vehicle: Node3D
	var player_point := Vector3.ZERO
	var vehicle_point := Vector3.INF
	var preferred: Variant = _encounter_decision.get("player") # Either may have left the game.
	for candidate in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not candidate is Node3D or not WorldEntities.same_world(self, candidate) or candidate.get("is_player_dead") == true: continue
		if not can_see_player(candidate): continue
		var point := _player_contact(candidate)
		var distance := global_position.distance_to(point)
		if candidate == preferred:
			seen_player = candidate
			player_point = point
			break
		if distance < best:
			seen_player = candidate
			player_point = point
			best = distance
	if seen_player != null:
		player_vehicle = _parked_attack.vehicle_for_visible_player(self, seen_player)
		seen_vehicle = player_vehicle
		if seen_vehicle != null: vehicle_point = _visible_vehicle_point(seen_vehicle)
	# Seeing a different survivor must not hide the RV already being pursued.
	# Player association and independently observed vehicle are separate facts.
	if seen_vehicle == null or vehicle_point == Vector3.INF or (is_instance_valid(preferred) and seen_player != preferred):
		best = INF
		var preferred_vehicle: Variant = _encounter_decision.get("vehicle")
		for candidate in get_tree().get_nodes_in_group(Groups.RV):
			if not candidate is Node3D or not WorldEntities.same_world(self, candidate): continue
			var point := _visible_vehicle_point(candidate)
			if point == Vector3.INF: continue
			if candidate == preferred_vehicle:
				seen_vehicle = candidate
				vehicle_point = point
				break
			var distance := global_position.distance_to(point)
			if distance < best:
				seen_vehicle = candidate
				vehicle_point = point
				best = distance
	var vehicle_visible := is_instance_valid(seen_vehicle) and vehicle_point != Vector3.INF
	_observation = {"player": seen_player, "player_vehicle": player_vehicle, "vehicle": seen_vehicle,
		"sample_time": float(Engine.get_physics_frames()) / float(Engine.physics_ticks_per_second),
		"player_point": player_point, "vehicle_point": vehicle_point,
		"player_in_cabin": _parked_attack.player_in_cabin(seen_player, player_vehicle),
		"vehicle_visible": vehicle_visible,
		"roof_visible": _visible_roof(seen_vehicle) if vehicle_visible else false,
		"vehicle_frame": seen_vehicle.global_transform if vehicle_visible else Transform3D.IDENTITY,
		"road_speed": float(seen_vehicle.road_speed()) if vehicle_visible and seen_vehicle.has_method("road_speed") else 0.0}

func _vehicle_is_observed(vehicle: Node3D) -> bool:
	return is_instance_valid(vehicle) and _observation.get("vehicle") == vehicle and _observation.get("vehicle_visible", false)

func _update_encounter(delta: float) -> void:
	var previous := _encounter_decision
	var locked := not _action_context.is_empty()
	_encounter_decision = _encounter.update(_observation, delta, settings, locked)
	var context := _action_context if locked else _encounter_decision
	for key in ["player", "vehicle"]:
		var body: Node3D = context.get(key) if is_instance_valid(context.get(key)) else null
		if body != null and (not body.is_inside_tree() or not WorldEntities.same_world(self, body)):
			reset_after_restore()
			return
	if not locked and _decision_generation != int(_encounter_decision.get("generation", 0)):
		_decision_generation = int(_encounter_decision.get("generation", 0))
		var changed_route: bool = previous.get("mode") != _encounter_decision.get("mode") or previous.get("vehicle") != _encounter_decision.get("vehicle")
		var changed_survivor: bool = is_instance_valid(previous.get("player")) and previous.get("player") != _encounter_decision.get("player")
		# Revealing the same RV's survivor must retain the reached side/stance.
		# Coverage/contact geometry decides whether that roof plan is obsolete.
		if changed_route or changed_survivor:
			_parked_attack.reset()
			_parked_plan.clear()
			_follow_plan.clear()
			_parked_approach_memory.clear()
			_parked_approach_remaining = 0.0
			_parked_facing_waypoint = Vector3.INF
			_parked_recovery_point = Vector3.INF
			_parked_recovery_context.clear()
			_reset_parked_progress()
			# A different target or route starts its own recovery attempts.
			_liveness_level = 0
			_ineffective_attacks = 0
			_attack_anchor = Vector3.INF
			_reposition_point = Vector3.INF
			_ground_blocked = false
	target_player = context.get("player") if is_instance_valid(context.get("player")) else null
	target_vehicle = context.get("vehicle") if is_instance_valid(context.get("vehicle")) else null
	_visible_target = bool(_encounter_decision.get("player_visible", false)) or bool(_encounter_decision.get("vehicle_visible", false))
	if _encounter_decision.get("intent", "none") == "none": _visible_target = false
	if _encounter_decision.has("point"): last_seen_position = _encounter_decision.point

func _visible_roof(vehicle: Node3D) -> bool:
	var frame := vehicle.global_transform
	for entry in _parked_attack._roof_bounds(vehicle, frame):
		var box: AABB = entry.box
		var point := box.get_center()
		point.y = box.end.y
		if can_see(entry.panel, frame * point): return true
	return false

func encounter_debug_text() -> String:
	var survivor := str(_encounter_decision.get("player")) if is_instance_valid(_encounter_decision.get("player")) else "none"
	var vehicle := str(_encounter_decision.get("vehicle")) if is_instance_valid(_encounter_decision.get("vehicle")) else "none"
	return "Target %s / RV %s\nMode %s | Intent %s | Action %s\n%s\nNav %s | Idle %.1fs | Recovery %d/%d%s%s\n%s" % [survivor, vehicle,
		_encounter_decision.get("mode", "none"), _encounter_decision.get("intent", "none"),
		_action_context.get("kind", "none"), _encounter_decision.get("reason", "no observation"),
		_navigation_status, _liveness_idle_seconds, _liveness_level, settings.liveness_attempts,
		" | Repositioning" if _reposition_point != Vector3.INF else "",
		" | Ignoring last target" if _encounter_decision.get("ignoring", false) else "",
		"Last stall: " + (_liveness_reason if not _liveness_reason.is_empty() else "none")]

func can_see_player(player: Node3D) -> bool:
	if not is_instance_valid(player) or not WorldEntities.same_world(self, player) or player.get("is_player_dead") == true: return false
	if is_instance_valid(quarry) and player == quarry: return true
	if TallGrass.conceals(player): return false
	# Visible head/shoulders count even when a console hides the chest.
	# Each posed point still needs the actual speaker cone and an unobstructed ray.
	for proxy in _seated_contact_proxies(player):
		if can_see(player, proxy.center): return true
	return false

func can_see(target: Node3D, point: Vector3) -> bool:
	var origin := _focus_position()
	var direction := point - origin
	if direction.length() > settings.sight_range: return false
	var forward := -global_basis.z
	if visual != null and visual.get("available") == true:
		forward = visual.bone_world("socket_focus").basis.y.normalized()
	# Preserve the ground-height allowance, but also respect the real pitched
	# cone: bending over a survivor must not hide them below/behind the eye's
	# horizontal projection while the speaker is actually looking down at them.
	var cone_cos := cos(deg_to_rad(settings.sight_half_angle_degrees))
	var horizontal_dot := forward.slide(Vector3.UP).normalized().dot(direction.slide(Vector3.UP).normalized())
	if horizontal_dot < cone_cos and forward.dot(direction.normalized()) < cone_cos: return false
	var query := PhysicsRayQueryParameters3D.create(origin, point, collision_mask, [get_rid()])
	# A turned speaker can overlap a wall beyond the body's capsule. Do not
	# let an origin inside that solid skip it and reveal targets behind it.
	query.hit_from_inside = true
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or _belongs_to(hit.collider, target) or (RVConnection.is_rv(target) and RVConnection.resolve(hit.collider) == target)

func _visible_vehicle_point(vehicle: Node3D) -> Vector3:
	# A long vehicle can remain visible ahead while its closest panel is
	# beside or behind the speaker. Test actual surfaces across its shell.
	var origin := _focus_position()
	var point := Vector3.INF
	var distance := INF
	for child in vehicle.find_children("*", "CollisionShape3D", true, false):
		var shape := child as CollisionShape3D
		if shape.disabled or shape.shape == null: continue
		var owner: Node = shape.get_parent()
		while owner != null and not owner is CollisionObject3D: owner = owner.get_parent()
		if owner != vehicle and not owner is RVStructurePanel: continue
		if owner is RVStructurePanel and owner.is_destroyed: continue
		var box: AABB = _vehicle_follow._shape_box(shape.shape)
		var surface: Vector3 = shape.to_global(shape.to_local(origin).clamp(box.position, box.end))
		var gap := origin.distance_squared_to(surface)
		if gap < distance and can_see(vehicle, surface):
			point = surface
			distance = gap
	return point

func _belongs_to(node: Node, ancestor: Node) -> bool:
	var cursor := node
	while is_instance_valid(cursor):
		if cursor == ancestor: return true
		cursor = cursor.get_parent()
	return false

func _vehicle_surface(vehicle: Node3D) -> Vector3:
	var nearest := vehicle.global_position + Vector3.UP
	var distance := INF
	for part in get_tree().get_nodes_in_group(Groups.MONSTER_DAMAGEABLE):
		if not part is RVStructurePanel or part.is_destroyed or part.get_connected_rv() != vehicle: continue
		var d := global_position.distance_squared_to(part.global_position)
		if d < distance:
			nearest = part.global_position
			distance = d
	return nearest

func _follow_vehicle(delta: float) -> Vector3:
	_follow_plan.clear()
	if not _vehicle_is_observed(target_vehicle) or not WorldEntities.same_world(self, target_vehicle): return Vector3.ZERO
	_follow_plan = _vehicle_follow.update(self, target_vehicle, delta)
	if _follow_plan.is_empty(): return Vector3.ZERO
	var vehicle_speed := ClimbMath.point_velocity(target_vehicle, target_vehicle.global_position).slide(Vector3.UP).length()
	if vehicle_speed <= .25 and global_position.slide(Vector3.UP).distance_to(_follow_plan.standoff_point.slide(Vector3.UP)) <= .15:
		# At a parked vehicle's slot, face the target rather than an arrival
		# point a few centimetres behind us. Otherwise tiny corrections turn
		# the giant away from a visible, reachable vehicle indefinitely.
		if phase == Phase.CHASE:
			var direction: Vector3 = (_follow_plan.surface_point - global_position).slide(Vector3.UP).normalized()
			rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), deg_to_rad(settings.near_turn_degrees) * delta)
		return Vector3.ZERO
	var speed := minf(float(_follow_plan.speed), _hunting_speed())
	var route_direction: Vector3 = (_follow_plan.navigation_point - global_position).slide(Vector3.UP).normalized()
	var target_direction: Vector3 = (_follow_plan.surface_point - global_position).slide(Vector3.UP).normalized()
	if route_direction.dot(target_direction) < -.5:
		# After sudden braking the slot can be behind us. Back away along the
		# navigation path while watching the RV, instead of turning out of sight.
		return _navigate(_follow_plan.navigation_point, speed, delta, .1, _follow_plan.surface_point, false)
	# The follower already matches a moving slot's speed; its steering lookahead
	# may leave navigation briefly without being a place to stop.
	return _navigate(_follow_plan.navigation_point, speed, delta, .1, Vector3.INF, false)

func _follow_parked_vehicle(delta: float) -> Vector3:
	_follow_plan.clear()
	if _parked_plan.is_empty(): return Vector3.ZERO
	if _parked_plan.action == "grab":
		target_player = _parked_plan.occupant
		grab.begin(self)
		return _pace_cabin_attack()
	if _parked_plan.action == "smash":
		_begin_smash(_parked_plan.get("smash_kind", "roof"))
		return _pace_cabin_attack()
	return _follow_parked_approach(_parked_plan, delta)

func _cabin_rv_velocity() -> Vector3:
	return ClimbMath.point_velocity(target_vehicle, global_position).slide(Vector3.UP)

func _pace_cabin_stance(point: Vector3, feedforward: Vector3) -> Vector3:
	var correction := (point - global_position).slide(Vector3.UP) * settings.cabin_pace_correction
	return (feedforward + correction).limit_length(settings.patrol_speed)

func _lock_cabin_stance() -> void:
	if _parked_plan.get("pacing", false) and _vehicle_is_observed(target_vehicle):
		_action_context.cabin_stance = target_vehicle.to_local(global_position)

func _pace_cabin_attack() -> Vector3:
	if not _action_context.has("cabin_stance") or not _vehicle_is_observed(target_vehicle): return Vector3.ZERO
	# A speed increase can pull the RV away before the locked action ends.
	var feedforward := _cabin_rv_velocity()
	if feedforward.length() > settings.pursuit_enter_speed: return feedforward.limit_length(settings.pursuit_enter_speed)
	return _pace_cabin_stance(target_vehicle.to_global(_action_context.cabin_stance), feedforward)

func _follow_parked_approach(plan: Dictionary, delta: float) -> Vector3:
	var pacing: bool = plan.get("pacing", false) and _vehicle_is_observed(target_vehicle)
	var feedforward := _cabin_rv_velocity() if pacing else Vector3.ZERO
	if (pacing and plan.get("alongside", false)) or plan.get("turn_in_place", false):
		# Turn toward the attack area while walking with the observed RV.
		# A turn-only memory never authorizes an attack.
		var direction := (Vector3(plan.surface_point) - global_position).slide(Vector3.UP).normalized()
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), deg_to_rad(settings.near_turn_degrees) * delta)
		if pacing: return _pace_cabin_stance(plan.standoff_point, feedforward)
		return Vector3.ZERO
	var waypoint: Vector3 = plan.navigation_point
	if plan.has("route_frame"):
		# Continue around all observed corners even if the player is occluded
		# from the first corner. Geometry here is a value snapshot, not an RV.
		var frame: Transform3D = plan.route_frame
		var local_actor := (frame.affine_inverse() * global_position).slide(Vector3.UP)
		var local_goal := (frame.affine_inverse() * Vector3(plan.standoff_point)).slide(Vector3.UP)
		waypoint = frame * _parked_attack._route_point(local_actor, local_goal, plan.route_shell)
		waypoint.y = global_position.y
	if pacing:
		_parked_move_goal = waypoint
		return _navigate(waypoint + feedforward * settings.cabin_pace_lookahead, settings.patrol_speed, delta, .005, Vector3.INF, false)
	var gap := global_position.slide(Vector3.UP).distance_to(waypoint.slide(Vector3.UP))
	var arrival := float(plan.get("arrival_radius", .015))
	var release := float(plan.get("release_radius", .045))
	var can_settle := true
	var must_leave_stance := false
	var braking_arrival := arrival
	if plan.has("route_frame") and plan.has("body_margin"):
		var frame: Transform3D = plan.route_frame
		var shell: AABB = plan.route_shell
		var local_actor := frame.affine_inverse() * global_position
		var local_goal := frame.affine_inverse() * waypoint
		var side_clearance := maxf(local_actor.x - shell.end.x, shell.position.x - local_actor.x)
		var longitudinal := absf(local_actor.z - local_goal.z)
		braking_arrival = minf(arrival, float(plan.get("arrival_longitudinal", arrival)))
		can_settle = side_clearance >= ParkedAttack.GRAB_CLEARANCE - .05 and longitudinal <= float(plan.get("arrival_longitudinal", arrival))
		must_leave_stance = longitudinal > float(plan.get("release_longitudinal", release))
	# Only the committed stance owns arrival. The visible contact may move
	# within reach without sending the feet back into navigation every tick.
	if _parked_facing_waypoint != Vector3.INF and (gap > release or _parked_facing_waypoint.distance_to(waypoint) > release or must_leave_stance):
		_parked_facing_waypoint = Vector3.INF
	if gap <= arrival and can_settle: _parked_facing_waypoint = waypoint
	if _parked_facing_waypoint != Vector3.INF:
		# Holding a reached stance over a survivor who cannot be taken yet is deliberate.
		if is_instance_valid(plan.get("occupant")) and not _player_can_be_executed(): _liveness_waiting = true
		var direction: Vector3 = (Vector3(plan.get("facing_point", plan.surface_point)) - global_position).slide(Vector3.UP).normalized()
		rotation.y = rotate_toward(rotation.y, atan2(-direction.x, -direction.z), deg_to_rad(settings.near_turn_degrees) * delta)
		return Vector3.ZERO
	# Walk toward the next corner/stance with the authored forward gait. Only
	# face the remembered attack point after arriving, instead of crab-walking.
	# Keep a visible step through the last approach, then brake inside the
	# arrival band rather than spending seconds creeping toward it.
	var approach_speed := minf(settings.patrol_speed, maxf(.3, gap * 3.0))
	var stopping_speed := sqrt(2.0 * settings.braking * maxf(0.0, gap - braking_arrival * .8))
	_parked_move_goal = waypoint
	return _navigate(waypoint, minf(approach_speed, stopping_speed), delta, .005)

func _reset_parked_progress() -> void:
	_parked_progress_goal = Vector3.INF
	_parked_progress_distance = INF
	_parked_progress_angle = INF
	_parked_stall_seconds = 0.0

func _update_parked_progress(delta: float) -> void:
	# Turning toward a route is real progress, and waiting in an attack stance
	# is intentional. Only a requested approach with neither gets recovered.
	if phase not in [Phase.CHASE, Phase.SEARCH] or _parked_move_goal == Vector3.INF:
		_reset_parked_progress()
		return
	var direction := (_parked_move_goal - global_position).slide(Vector3.UP)
	var distance := direction.length()
	var angle := absf((-global_basis.z).signed_angle_to(direction.normalized(), Vector3.UP))
	if _parked_progress_goal == Vector3.INF or _parked_progress_goal.distance_to(_parked_move_goal) > .25 \
		or distance < _parked_progress_distance - .04 or angle < _parked_progress_angle - deg_to_rad(5.0):
		_parked_progress_goal = _parked_move_goal
		_parked_progress_distance = distance
		_parked_progress_angle = angle
		_parked_stall_seconds = 0.0
		return
	_parked_stall_seconds += delta
	if _parked_stall_seconds < 1.5: return
	var plan := _parked_plan if not _parked_plan.is_empty() else _parked_approach_memory
	var outward := -global_basis.z
	if plan.has("route_frame"):
		var frame: Transform3D = plan.route_frame
		var local_actor := frame.affine_inverse() * global_position
		outward = frame.basis.x * (1.0 if local_actor.x >= 0.0 else -1.0)
	# A short forward-walk escape uses the last observed geometry. It never
	# teleports, disables collision, or learns a hidden occupant's position.
	var escape := global_position + outward * .9
	if giant_navigation_map.is_valid() and NavigationServer3D.map_get_iteration_id(giant_navigation_map) > 0:
		var reachable := NavigationServer3D.map_get_closest_point(giant_navigation_map, escape)
		if reachable.slide(Vector3.UP).distance_to(escape.slide(Vector3.UP)) <= .5:
			_parked_recovery_point = reachable
			_parked_recovery_seconds = 4.0
			_parked_recovery_context = {
				"vehicle_id": _parked_approach_memory.get("vehicle_id", 0),
				"occupant_id": _parked_approach_memory.get("occupant_id", 0),
			}
	_parked_attack.invalidate_approach()
	_parked_plan.clear()
	_parked_approach_memory.clear()
	_parked_approach_remaining = 0.0
	_parked_facing_waypoint = Vector3.INF
	_parked_recoveries += 1
	_reset_parked_progress()
	# This step-out is the first recovery attempt. Repeating it beside the same
	# RV without any effect must end in a different approach or disengagement.
	_escalate("stance approach stalled", true)

func _update_liveness(delta: float) -> void:
	# Every tracking state must keep producing travel, turning, damage or a
	# capture. Sight alone never counts: a visible target that cannot be reached
	# or hurt is recovered by a replan, a reposition and finally disengagement.
	_liveness_calm_seconds += delta
	if _liveness_level > 0 and _liveness_calm_seconds >= settings.liveness_calm_seconds: _liveness_level = 0
	if phase not in [Phase.PATROL, Phase.CONFIRM, Phase.CHASE, Phase.SEARCH, Phase.LEAVE]:
		_liveness_anchor = Vector3.INF
		_liveness_idle_seconds = 0.0
		if phase_elapsed > _action_budget():
			# Authored actions end on their own clocks; this bounds a broken one.
			_liveness_reason = "action timeout"
			print("SlenderSpeaker liveness: %s in phase %s" % [_liveness_reason, Phase.keys()[phase]])
			if grab.has_player(): grab.cancel(self, "liveness_timeout")
			_set_phase(Phase.CHASE if _visible_target else Phase.SEARCH)
		return
	var travelled := _liveness_anchor == Vector3.INF \
		or global_position.slide(Vector3.UP).distance_to(_liveness_anchor.slide(Vector3.UP)) >= settings.liveness_progress_distance
	var turned := absf(angle_difference(_liveness_anchor_yaw, rotation.y)) >= deg_to_rad(settings.liveness_progress_degrees)
	if travelled or turned or _liveness_waiting:
		_liveness_anchor = global_position
		_liveness_anchor_yaw = rotation.y
		_liveness_idle_seconds = 0.0
	else:
		_liveness_idle_seconds += delta
	if phase in [Phase.PATROL, Phase.LEAVE]:
		_liveness_drought_seconds = 0.0
		return
	# Turning and short steps reset the stall clock but achieve nothing alone.
	# Slow tracking that never damages or captures anything still has to end.
	if velocity.slide(Vector3.UP).length() < settings.patrol_speed * .5: _liveness_drought_seconds += delta
	if _liveness_drought_seconds >= settings.liveness_drought_seconds:
		_disengage("no damage or capture in %d s" % roundi(settings.liveness_drought_seconds))
		return
	if _reposition_point != Vector3.INF: return
	if _ineffective_attacks >= settings.liveness_ineffective_attacks:
		_escalate("%d attacks without effect" % _ineffective_attacks)
	elif _liveness_idle_seconds >= settings.liveness_stall_seconds:
		_escalate("no progress, navigation %s" % _navigation_status)

func _action_budget() -> float:
	match phase:
		Phase.SMASH: return settings.smash_windup + 1.0
		Phase.GRAB: return settings.grab_windup + 1.0
		Phase.LIFT: return settings.lift_seconds + 1.0
		Phase.HOLD: return settings.hold_seconds + 1.0
		Phase.CRUSH: return settings.crush_seconds + 1.0
		Phase.RECOVER: return settings.smash_recovery + 1.0
		Phase.STAGGER: return settings.stagger_seconds + 1.0
	return INF

func _note_effect() -> void:
	# Damage, capture or a visible dodge proves the current approach can reach.
	_liveness_level = 0
	_liveness_drought_seconds = 0.0
	_liveness_idle_seconds = 0.0
	_ineffective_attacks = 0
	_attack_anchor = Vector3.INF
	_liveness_reason = ""

func _record_attack_result() -> void:
	var effect := _attack_effect
	if phase == Phase.SMASH: effect = effect or not _smash_damaged_item_rids.is_empty()
	elif phase == Phase.GRAB:
		# A survivor who moves away during a reachable grab is evading it.
		effect = effect or not grab.cleared_obstacles.is_empty() or _action_context.get("survivor_dodged", false)
	_attack_effect = false
	if effect:
		_note_effect()
		return
	# A fleeing target makes a moving attacker miss legitimately. Only repeats
	# from the same place show that this stance cannot reach anything.
	if _attack_anchor != Vector3.INF and global_position.slide(Vector3.UP).distance_to(_attack_anchor.slide(Vector3.UP)) < settings.liveness_progress_distance:
		_ineffective_attacks += 1
	else:
		_ineffective_attacks = 1
		_attack_anchor = global_position

func _skip_patrol_point(unreachable: bool) -> void:
	_patrol_index += 1
	# Waiting for a navigation map says nothing about where home is.
	if unreachable: _patrol_blocked_skips += 1
	_liveness_idle_seconds = 0.0
	_liveness_anchor = Vector3.INF
	_navigation_requery = true
	if _patrol_blocked_skips >= settings.patrol_rehome_skips:
		# A chase can end far from a home whose navigation is no longer loaded
		# or connected. Patrol where it stands rather than toward that edge.
		home_position = global_position
		_patrol_blocked_skips = 0

func _escalate(reason: String, replanned := false) -> void:
	_liveness_level += 1
	_liveness_escalations += 1
	_liveness_calm_seconds = 0.0
	_liveness_idle_seconds = 0.0
	_liveness_anchor = Vector3.INF
	_ineffective_attacks = 0
	_attack_anchor = Vector3.INF
	_liveness_reason = reason
	if _liveness_level > settings.liveness_attempts:
		_disengage(reason)
		return
	print("SlenderSpeaker liveness: recovery %d/%d, %s" % [_liveness_level, settings.liveness_attempts, reason])
	# A parked RV first gets a fresh stance on the same side. Everything else,
	# and every later attempt, approaches from somewhere else.
	var same_side := _liveness_level == 1 and _vehicle_is_observed(target_vehicle)
	if not (replanned and same_side): _replan(not same_side)
	if not same_side: _begin_reposition(reason)

func _replan(clear_side: bool) -> void:
	_parked_attack.invalidate_approach(clear_side)
	_parked_plan.clear()
	_follow_plan.clear()
	_parked_approach_memory.clear()
	_parked_approach_remaining = 0.0
	_parked_facing_waypoint = Vector3.INF
	_parked_recovery_point = Vector3.INF
	_parked_recovery_context.clear()
	_reset_parked_progress()
	_navigation_recovery_point = Vector3.INF
	_navigation_stall_seconds = 0.0
	_navigation_requery = true

func _begin_reposition(reason: String) -> void:
	if not giant_navigation_map.is_valid() or NavigationServer3D.map_get_iteration_id(giant_navigation_map) <= 0:
		_disengage(reason + ", no navigation")
		return
	# Uses observed facts only: the visible RV's frame or the last seen point.
	var around_vehicle := _vehicle_is_observed(target_vehicle)
	var center := target_vehicle.global_position if around_vehicle else last_seen_position
	var offset := (global_position - center).slide(Vector3.UP)
	if offset.length() < .1: offset = global_basis.z.slide(Vector3.UP)
	var radius := clampf(offset.length(), REPOSITION_MIN_RADIUS, REPOSITION_MAX_RADIUS)
	# The far side of a vehicle first; otherwise another bearing on the survivor.
	# The direction alternates so two attempts do not return to the same place.
	var angles: Array[float] = [REPOSITION_ARC * _reposition_sign, -REPOSITION_ARC * _reposition_sign]
	if around_vehicle: angles = [PI, PI * .5 * _reposition_sign, -PI * .5 * _reposition_sign]
	for angle in angles:
		var candidate := center + offset.normalized().rotated(Vector3.UP, angle) * radius
		candidate.y = global_position.y
		var reachable := NavigationServer3D.map_get_closest_point(giant_navigation_map, candidate)
		if reachable.slide(Vector3.UP).distance_to(global_position.slide(Vector3.UP)) < settings.liveness_progress_distance * 2.0: continue
		_reposition_point = reachable
		_reposition_seconds = settings.liveness_reposition_seconds
		_reposition_sign = -_reposition_sign
		return
	_disengage(reason + ", nowhere to reposition")

func _follow_reposition(delta: float) -> Vector3:
	# Walks to the other vantage, then hands back to the ordinary pursuit.
	_reposition_seconds -= delta
	if _reposition_seconds > 0.0 and global_position.slide(Vector3.UP).distance_to(_reposition_point.slide(Vector3.UP)) > 1.5:
		var motion := _navigate_around_vehicles(_reposition_point, settings.patrol_speed, delta)
		if _navigation_status != "blocked": return motion
	_reposition_point = Vector3.INF
	_navigation_requery = true
	return Vector3.ZERO

func _disengage(reason: String) -> void:
	# Ends an engagement that cannot produce an effect. The encounter owner
	# ignores this target for a while, so plain sight does not restart it.
	_liveness_reason = "disengaged, " + reason
	print("SlenderSpeaker liveness: %s" % _liveness_reason)
	if is_instance_valid(quarry): _encounter.reset()
	else: _encounter.disengage(settings)
	_encounter_decision = _encounter.decision.duplicate()
	_replan(true)
	target_player = null
	target_vehicle = null
	_visible_target = false
	_liveness_level = 0
	_liveness_drought_seconds = 0.0
	_liveness_idle_seconds = 0.0
	_liveness_anchor = Vector3.INF
	_ineffective_attacks = 0
	_attack_anchor = Vector3.INF
	_set_phase(Phase.PATROL)

func _parked_body_margin() -> float:
	if not _parked_plan.is_empty():
		return float(_parked_plan.get("body_margin", 1.1 if _parked_plan.get("roof") == null else VehicleFollow.BODY_MARGIN))
	if not _parked_approach_memory.is_empty() and _parked_approach_remaining > 0.0:
		return float(_parked_approach_memory.get("body_margin", VehicleFollow.BODY_MARGIN))
	return VehicleFollow.BODY_MARGIN

func _attack_surface() -> Vector3:
	if not _action_context.is_empty():
		if _action_context.kind in ["roof", "cabin_memory"]:
			if _vehicle_is_observed(target_vehicle) and _action_context.has("local_point"):
				return target_vehicle.to_global(_action_context.local_point)
			return _action_context.point
		if _action_context.kind == "vehicle_assault" and _vehicle_is_observed(target_vehicle):
			if not _follow_plan.is_empty(): return _follow_plan.surface_point
			if _action_context.has("local_point"): return target_vehicle.to_global(_action_context.local_point)
		return _action_context.point
	return _strike_point

func _capture_attack_feet(delta: float) -> void:
	_attack_feet.clear()
	if not (_moving_smash or _action_context.has("cabin_stance")) or visual == null or visual.get("available") != true: return
	var speed := velocity.slide(Vector3.UP).length()
	var clip := "run" if speed >= 8.0 or (_locomotion_clip == "run" and speed > 6.0) else "walk"
	_locomotion_clip = clip
	_sample_gait(delta, speed)
	_attack_gait_pose = _capture_pose()
	for side in ["R", "L"]: _attack_feet[side] = _bone_position("foot." + side)

func _apply_attack_feet() -> void:
	if visual == null or visual.get("available") != true: return
	for side in _attack_feet: ArmIK.reach(visual.skeleton, side, _attack_feet[side], true)

func _sample_smash_motion(time: float, delta: float) -> void:
	_capture_attack_feet(delta)
	_sample("smash", time)
	if _moving_smash:
		if time < .22: _blend_from_pose(_smash_entry_pose, smoothstep(0.0, .22, time))
		var downswing := smoothstep(settings.smash_windup - settings.smash_lock_seconds, settings.smash_windup, time)
		_blend_attack_lower_body(downswing)
		if downswing > 0.0: _apply_attack_feet()

func _blend_attack_lower_body(attack_weight: float) -> void:
	if _attack_gait_pose.is_empty(): return
	var skeleton: Skeleton3D = visual.skeleton
	for bone_name in ["pelvis", "thigh.R", "shin.R", "foot.R", "thigh.L", "shin.L", "foot.L"]:
		var index := skeleton.find_bone(bone_name)
		if index < 0: continue
		var gait := _attack_gait_pose[index]
		skeleton.set_bone_pose_position(index, gait.origin.lerp(skeleton.get_bone_pose_position(index), attack_weight))
		skeleton.set_bone_pose_rotation(index, gait.basis.get_rotation_quaternion().slerp(skeleton.get_bone_pose_rotation(index), attack_weight))
	skeleton.force_update_all_bone_transforms()

func _navigate_visible_player(point: Vector3, delta: float) -> Vector3:
	return _navigate_around_vehicles(point, _hunting_speed(), delta)

## It runs only after a driving RV, also while that RV is briefly out of sight.
func _hunting_speed() -> float:
	return settings.chase_speed if _encounter_decision.get("mode") == "pursuit" else settings.walk_chase_speed

func _navigate_around_vehicles(point: Vector3, speed: float, delta: float) -> Vector3:
	# The streamed terrain map does not bake a live RV into its polygons.
	# A walking route through its live shell must go around observed geometry,
	# independently of encounter ownership, including a suppressed parked RV.
	var waypoint := point
	var nearest := INF
	_patrol_route = {}
	for candidate in get_tree().get_nodes_in_group(Groups.RV):
		if not candidate is Node3D or not WorldEntities.same_world(self, candidate): continue
		var geometry := VehicleFollow.new()
		var frame: Transform3D
		var shell: AABB
		var visible := _visible_vehicle_point(candidate) != Vector3.INF
		if visible:
			geometry._refresh_shapes(candidate)
			var right: Vector3 = candidate.global_basis.x.slide(Vector3.UP).normalized()
			if right.length_squared() < .5: continue
			frame = Transform3D(Basis(right, Vector3.UP, right.cross(Vector3.UP)), candidate.global_position)
			shell = geometry._footprint(frame, true)
		elif phase == Phase.PATROL and _patrol_obstacle.get("vehicle_id") == candidate.get_instance_id():
			# Retain observed collision geometry through an exterior corner turn.
			# This cannot reacquire the suppressed RV or read a hidden occupant.
			frame = _patrol_obstacle.frame
			shell = _patrol_obstacle.shell
		else: continue
		if shell.size.x <= 0.0 or shell.size.z <= 0.0: continue
		if visible and phase == Phase.PATROL and _patrol_obstacle.get("vehicle_id") == candidate.get_instance_id():
			# Keep the last observed pose even when the RV has moved clear.
			_patrol_obstacle = {"vehicle_id": candidate.get_instance_id(), "frame": frame, "shell": shell}
		var from := (frame.affine_inverse() * global_position).slide(Vector3.UP)
		var goal := (frame.affine_inverse() * point).slide(Vector3.UP)
		var blocked := shell.grow(ParkedAttack.ROUTE_CLEARANCE)
		blocked.position.y = -1.0
		blocked.size.y = 2.0
		if blocked.has_point(goal):
			# A ground survivor beside the far wall is not an RV occupant.
			# Stop outside the body radius on that survivor's side, so the
			# inflated route goal cannot itself be inside the blocked shell.
			var edge := geometry._nearest_footprint(goal, shell)
			if float(edge.clearance) <= 0.0 and phase != Phase.PATROL: continue
			if phase == Phase.PATROL:
				# Skip a patrol destination occupied by a vehicle; it can never
				# satisfy arrival and must not pin this waypoint forever.
				_patrol_index += 1
				return Vector3.ZERO
			goal = Vector3(edge.point) + (goal - Vector3(edge.point)).normalized() * (ParkedAttack.ROUTE_CLEARANCE + .05)
		if blocked.intersects_segment(from, goal) == null: continue
		var route: Vector3 = frame * _parked_attack._route_point(from, goal, shell)
		var distance := global_position.distance_squared_to(frame.origin)
		if distance < nearest:
			nearest = distance
			waypoint = route
			waypoint.y = global_position.y
			if phase == Phase.PATROL:
				_patrol_obstacle = {"vehicle_id": candidate.get_instance_id(), "frame": frame, "shell": shell}
				_patrol_route = _patrol_obstacle.duplicate(true)
	return _navigate(waypoint, speed, delta, .2 if nearest < INF else 1.5)

func _navigate(point: Vector3, speed: float, delta: float, arrival_distance := 1.5, facing_point := Vector3.INF, brake_at_path_end := true) -> Vector3:
	_navigation_status = "no_map"
	if not giant_navigation_map.is_valid() or nav_agent == null: return Vector3.ZERO
	if NavigationServer3D.map_get_iteration_id(giant_navigation_map) <= 0: return Vector3.ZERO
	var travel_map := _travel_map(point, delta)
	var map_iteration := NavigationServer3D.map_get_iteration_id(travel_map)
	var map_changed := map_iteration != _navigation_map_iteration or travel_map != _route_map
	_route_map = travel_map
	_navigation_map_iteration = map_iteration
	if _navigation_recovery_point != Vector3.INF:
		_navigation_recovery_seconds -= delta
		if global_position.slide(Vector3.UP).distance_to(_navigation_recovery_point.slide(Vector3.UP)) > .3 and _navigation_recovery_seconds > 0.0:
			point = _navigation_recovery_point
			speed = minf(speed, 1.5)
			arrival_distance = .2
			facing_point = Vector3.INF
		else:
			_navigation_recovery_point = Vector3.INF
			_navigation_requery = true
	_navigation_careful_seconds = maxf(0.0, _navigation_careful_seconds - delta)
	_route.radius = Route.CAREFUL_RADIUS if _navigation_careful_seconds > 0.0 else Route.WAYPOINT_RADIUS
	if _navigation_careful_seconds > 0.0: speed = minf(speed, CAREFUL_SPEED)
	# Only an actual final cabin approach needs centimetre precision. A stale
	# cabin memory must not force a moving pursuit to requery every tiny drift.
	var refresh_distance := .01 if _parked_move_goal != Vector3.INF else 1.0
	var stalled := _navigation_stall_seconds >= .5
	var target_shift := (_route.goal - point).slide(Vector3.UP).length() if _route.goal != Vector3.INF else INF
	if target_shift > refresh_distance or phase_elapsed < delta * 1.5 or stalled or map_changed or _navigation_requery or _route.strayed(global_position):
		_navigation_requery = false
		_route.plan(travel_map, global_position, point)
		# A moving RV may refresh this goal several times during one real stall.
		if stalled: _navigation_stall_seconds = 0.0
	var next := _route.advance(global_position)
	var path := _route.path
	# A path can end short of a goal that lies outside connected navigation.
	# Steering at that last point overshoots and orbits it, turning the body
	# away from the goal. Brake into it, then stop there facing the goal.
	var goal_gap := (point - global_position).slide(Vector3.UP).length()
	var path_end := path[path.size() - 1] if not path.is_empty() else global_position
	var unreachable := path.is_empty() or (path_end - point).slide(Vector3.UP).length() > arrival_distance + .5
	var end_band := maxf(arrival_distance, .5)
	var braking := VehicleFollow.FOLLOW_BRAKING if is_instance_valid(target_vehicle) and _visible_target else settings.braking
	if unreachable and goal_gap > arrival_distance:
		if (path_end - global_position).slide(Vector3.UP).length() <= end_band:
			_navigation_status = "blocked"
			var goal_direction := ((point if facing_point == Vector3.INF else facing_point) - global_position).slide(Vector3.UP).normalized()
			if goal_direction.length_squared() > .1:
				rotation.y = rotate_toward(rotation.y, atan2(-goal_direction.x, -goal_direction.z), deg_to_rad(settings.near_turn_degrees) * delta)
			return Vector3.ZERO
		_navigation_status = "detour"
		if brake_at_path_end:
			var remaining := _route.remaining(global_position)
			speed = minf(speed, maxf(.3, sqrt(2.0 * braking * maxf(0.0, remaining - end_band * .5))))
	else:
		_navigation_status = "arrived" if goal_gap <= arrival_distance else "moving"
	speed = _route.corner_speed(global_position, minf(speed, settings.chase_speed), braking)
	var direction := (next - global_position).slide(Vector3.UP).normalized()
	if direction.length_squared() < 0.1: return Vector3.ZERO
	var facing_direction := direction if facing_point == Vector3.INF else (facing_point - global_position).slide(Vector3.UP).normalized()
	var desired_angle := atan2(-facing_direction.x, -facing_direction.z)
	var turning := settings.fast_turn_degrees if velocity.slide(Vector3.UP).length() > 7.0 else settings.near_turn_degrees
	var previous_angle := rotation.y
	var open_ground := facing_point == Vector3.INF and _parked_move_goal == Vector3.INF and _navigation_recovery_point == Vector3.INF and not is_instance_valid(target_vehicle) and _parked_approach_memory.is_empty()
	if open_ground:
		# On open ground fifteen metres of body swing into a turn and out of it.
		var turn := rad_to_deg(angle_difference(rotation.y, desired_angle))
		var gained := maxf(0.0, rad_to_deg(_body_turn_rate) * signf(turn)) + settings.turn_acceleration_degrees * delta
		turning = minf(turning, minf(gained, sqrt(2.0 * settings.turn_acceleration_degrees * absf(turn))))
	rotation.y = rotate_toward(rotation.y, desired_angle, deg_to_rad(turning) * delta)
	# Turning demand reduces the target speed even after the body has aligned
	# with a curved path. Tiny steering corrections retain straight-line pace.
	var yaw_rate := absf(rad_to_deg(angle_difference(previous_angle, rotation.y))) / maxf(delta, .000001)
	var turn_weight := smoothstep(5.0, settings.fast_turn_degrees, yaw_rate)
	var corner_speed := minf(speed, settings.chase_speed) * lerpf(1.0, settings.turn_speed_ratio, turn_weight)
	var alignment := maxf(0.0, (-global_basis.z).dot(direction))
	if open_ground and velocity.slide(Vector3.UP).length() > 1.0 and (next - global_position).slide(Vector3.UP).length() > OPEN_TURN_ROOM:
		# With room ahead it walks through a turn. Stopping for it broke its stride.
		alignment = maxf(alignment, OPEN_TURN_PACE * smoothstep(-.9, -.1, (-global_basis.z).dot(direction)))
	if phase == Phase.CHASE and not _parked_approach_memory.is_empty():
		# Walk a slow forward arc through corners. The former .8 alignment
		# gate stopped a quarter turn for over half a second. Retain the strict
		# alignment only near the centimetre stance, where a wide arc can orbit.
		var waypoint_gap := global_position.slide(Vector3.UP).distance_to(point.slide(Vector3.UP))
		var steering_error := absf(angle_difference(rotation.y, desired_angle))
		if waypoint_gap > .4 and alignment > 0.0:
			alignment = maxf(.25, alignment)
		# A remaining yaw must fit in the remaining distance before advancing
		# past the stance; braking/swept motion still owns actual displacement.
		var turn_radius_speed := waypoint_gap * deg_to_rad(turning) * .5 / maxf(.15, steering_error)
		corner_speed = minf(corner_speed, turn_radius_speed)
	if facing_point != Vector3.INF:
		# Existing moving-vehicle retreat: permit forward/backward motion while
		# watching the vehicle, but suppress a route perpendicular to the body.
		return direction * corner_speed * absf((-global_basis.z).dot(direction))
	return -global_basis.z * corner_speed * alignment

func _move_swept(desired: Vector3, delta: float) -> void:
	var current := velocity.slide(Vector3.UP)
	var target := desired.slide(Vector3.UP).limit_length(settings.chase_speed)
	var rate := settings.braking if target.length_squared() < current.length_squared() else settings.acceleration
	if target.length_squared() < current.length_squared() and is_instance_valid(target_vehicle) and _visible_target and phase in [Phase.CHASE, Phase.SMASH, Phase.RECOVER] and _parked_approach_memory.is_empty():
		rate = minf(rate, VehicleFollow.FOLLOW_BRAKING)
	# Yaw steers locomotion; acceleration/braking controls speed, rather than
	# spending that budget slowly dragging sideways velocity behind the body.
	# An opposite travel request still brakes through zero before reversing.
	var axis := target.normalized() if target.length_squared() > .000001 else -global_basis.z
	var signed_speed := current.length() * (-1.0 if current.dot(axis) < 0.0 else 1.0)
	var next_speed := move_toward(signed_speed, target.length(), rate * delta)
	if signed_speed < 0.0 and target.length_squared() > .000001:
		# Finish braking before the next step accelerates in reverse.
		next_speed = move_toward(signed_speed, 0.0, settings.braking * delta)
	var horizontal := (axis * next_speed).limit_length(settings.chase_speed)
	if _vehicle_is_observed(target_vehicle):
		var body_margin := _parked_body_margin()
		horizontal = _vehicle_follow.constrain_velocity(self, target_vehicle, horizontal, delta, body_margin).limit_length(settings.chase_speed)
	elif _parked_approach_remaining > 0.0 and _parked_approach_memory.has("route_frame"):
		horizontal = _vehicle_follow.constrain_observed_velocity(self, _parked_approach_memory.route_frame, _parked_approach_memory.route_shell, horizontal, delta, _parked_body_margin()).limit_length(settings.chase_speed)
	elif phase == Phase.PATROL and not _patrol_route.is_empty():
		horizontal = _vehicle_follow.constrain_observed_velocity(self, _patrol_route.frame, _patrol_route.shell, horizontal, delta, 1.1).limit_length(settings.chase_speed)
	horizontal = _coverage.hold_back(global_position, horizontal, settings.braking)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if not is_on_floor(): velocity.y -= gravity * delta
	else: velocity.y = minf(velocity.y, 0.0)
	contact_approach_velocity = velocity
	contact_sample_frame = Engine.get_physics_frames()
	# CharacterBody motion uses a continuous shape sweep at the chase speed cap.
	var starting_position := global_position
	move_and_slide()
	var wall_normal := Vector3.ZERO
	var yielded := false
	var speed_retained := 1.0
	for index in get_slide_collision_count():
		var hit := get_slide_collision(index)
		var rv := RVConnection.resolve(hit.get_collider())
		if rv != null: receive_vehicle_body_contact(rv, hit.get_normal(), hit.get_position())
		elif _step_over_timber(hit.get_collider()): yielded = true
		elif _is_yielding_tree(hit):
			yielded = true
			if _break_contact_tree(hit): speed_retained *= settings.tree_speed_retained
		elif hit.get_collider() is StaticBody3D and absf(hit.get_normal().y) < cos(floor_max_angle):
			wall_normal = hit.get_normal().slide(Vector3.UP).normalized()
	# The sweep stopped the body dead at wood that gives way. Each tree it breaks
	# costs a share of the incoming speed; its logs cost nothing.
	if yielded and wall_normal.is_zero_approx():
		velocity.x = contact_approach_velocity.x * speed_retained
		velocity.z = contact_approach_velocity.z * speed_retained
	# Trees yield through their deferred destruction contract. Other solids
	# still require recovery from the actual blocked body position.
	var displacement := (global_position - starting_position).slide(Vector3.UP).length()
	if not wall_normal.is_zero_approx() and desired.slide(Vector3.UP).length() > .5 and displacement < .2 * delta:
		_navigation_stall_seconds += delta
	else: _navigation_stall_seconds = 0.0
	if _navigation_stall_seconds >= .5: _recover_navigation(wall_normal)
	_watch_navigation_anchor(desired, wall_normal, delta)

## Catches what no single contact shows, such as circling or creeping in place.
## Beside an observed RV the stance and liveness rules judge progress instead.
func _watch_navigation_anchor(desired: Vector3, wall_normal: Vector3, delta: float) -> void:
	if desired.slide(Vector3.UP).length() <= .5 or _parked_move_goal != Vector3.INF or _vehicle_is_observed(target_vehicle) \
		or _navigation_recovery_point != Vector3.INF or _navigation_anchor == Vector3.INF \
		or global_position.slide(Vector3.UP).distance_to(_navigation_anchor.slide(Vector3.UP)) > NAVIGATION_ANCHOR_DISTANCE:
		_navigation_anchor = global_position
		_navigation_anchor_seconds = 0.0
		return
	_navigation_anchor_seconds += delta
	if _navigation_anchor_seconds >= NAVIGATION_ANCHOR_SECONDS:
		_navigation_anchor = Vector3.INF
		_recover_navigation(wall_normal)

func _recover_navigation(wall_normal: Vector3) -> void:
	if _navigation_recovery_point != Vector3.INF or not giant_navigation_map.is_valid(): return
	if _navigation_recovery_origin == Vector3.INF or global_position.slide(Vector3.UP).distance_to(_navigation_recovery_origin.slide(Vector3.UP)) > 8.0:
		_navigation_recoveries = 0
		_navigation_recovery_origin = global_position
	_navigation_careful_seconds = CAREFUL_SECONDS
	_navigation_requery = true
	# Projecting a body pressed against a trunk can reproduce the same
	# blocked first segment. Walk out along the real contact normal before
	# resuming the route. Recovery still uses navigation, gravity and sweeps.
	var outward := wall_normal if not wall_normal.is_zero_approx() else global_basis.z.slide(Vector3.UP).normalized()
	# Fan out left and right of that, farther each time, until one place works.
	for attempt in range(_navigation_recoveries, _navigation_recoveries + 5):
		var turn := ceili(attempt * .5) * deg_to_rad(40.0) * (1.0 if attempt % 2 else -1.0)
		var escape := global_position + outward.rotated(Vector3.UP, turn) * minf(2.0 + _navigation_recoveries, 6.0)
		var reachable := Route.surface(giant_navigation_map, escape)
		if reachable.slide(Vector3.UP).distance_to(escape.slide(Vector3.UP)) >= .75: continue
		_navigation_recovery_point = reachable
		_navigation_recovery_seconds = 3.0
		break
	_navigation_recoveries += 1

## Fallen logs are absent from navigation and lie below the giant's knees.
func _step_over_timber(collider: Object) -> bool:
	if not collider is RigidBody3D or not collider.get_parent() is TreeFall: return false
	add_collision_exception_with(collider)
	return true

## A tree pushed into, whether it still stands or already broke this tick.
func _is_yielding_tree(hit: KinematicCollision3D) -> bool:
	# Use the incoming sweep velocity: the slide solver can already have
	# removed its inward component by the time the contact is inspected.
	var incoming := contact_approach_velocity.slide(Vector3.UP)
	var normal := hit.get_normal()
	if not incoming.is_finite() or not normal.is_finite() or absf(normal.y) > .65: return false
	if -incoming.dot(normal.normalized()) < .1: return false
	return TreeImpact.target_for(hit.get_collider()) != null

## Knocks a standing tree down; false when this contact's tree already broke.
func _break_contact_tree(hit: KinematicCollision3D) -> bool:
	# Shape ownership selects exactly one dense-forest trunk. Roadside trees
	# resolve through their parent; both retain falls, navigation and tombstones.
	var tree := TreeImpact.target_for(hit.get_collider())
	if not tree.vehicle_tree_impact(hit.get_collider_shape_index(), contact_approach_velocity.slide(Vector3.UP), global_position): return false
	var sfx := get_node("/root/Sfx")
	if sfx.listening_to(self): sfx.play_at(TREE_BREAK, hit.get_position())
	return true

func _begin_smash(kind := "vehicle_assault") -> void:
	var cabin: bool = kind in ["roof", "cabin_memory"]
	_moving_smash = _parked_plan.get("pacing", false) if cabin else velocity.slide(Vector3.UP).length() > .25 \
		or (is_instance_valid(target_vehicle) and ClimbMath.point_velocity(target_vehicle, target_vehicle.global_position).slide(Vector3.UP).length() > .25)
	var point: Vector3 = _parked_plan.get("surface_point", _strike_point) if cabin else _follow_plan.get("surface_point", _vehicle_surface(target_vehicle) if is_instance_valid(target_vehicle) else _strike_point)
	_action_context = {"kind": kind, "player": target_player, "vehicle": target_vehicle, "point": point, "moving": _moving_smash}
	if cabin: _lock_cabin_stance()
	if kind == "roof": _action_context.roof = _parked_plan.get("roof")
	if is_instance_valid(target_vehicle): _action_context.local_point = target_vehicle.to_local(point)
	_smash_entry_pose = _capture_pose()
	_attack_effect = false
	_set_phase(Phase.SMASH)
	_strike_locked = false
	_strike_resolved = false
	_strike_obstruction_pose.clear()
	_smash_cleared_rids.clear()
	_smash_damaged_item_rids.clear()
	_smash_cleared_items.clear()
	_strike_contact_collider = null
	_strike_point = _attack_surface()
	_sample("smash", settings.smash_windup)
	_strike_correction = _strike_point - _bone_position("socket_strike_R")
	_sample("smash", 0.0)
	if _moving_smash: _blend_from_pose(_smash_entry_pose, 0.0)
	_previous_strike["strike"] = _bone_position("socket_strike_R")

func _advance_smash(delta: float = 0.0) -> void:
	if not _strike_obstruction_pose.is_empty():
		# Every first collider stops the real hand path, including the chassis.
		# Once touched, the hand rides that physical surface until impact settles.
		# Aim remains fixed before contact; this is not a new target selection.
		if _moving_smash and _is_smash_damage_target(_strike_contact_collider) and _is_smash_vehicle_contact(_strike_contact_collider):
			var contact_socket: Vector3 = _strike_contact_collider.to_global(_strike_panel_socket)
			var obstruction := sweep_hand(_strike_stopped_socket, contact_socket, .34, [_strike_contact_collider.get_rid()])
			if not obstruction.is_empty():
				_strike_resolved = true
				_set_phase(Phase.RECOVER)
				return
			_strike_stopped_socket = contact_socket
			_strike_contact_probe = _strike_contact_collider.to_global(_strike_panel_probe)
		_capture_attack_feet(delta)
		_blend_from_pose(_strike_obstruction_pose, 0.0)
		if _moving_smash:
			_apply_attack_feet()
			_correct_hand("R", _strike_stopped_socket - _bone_position("socket_strike_R"))
			if _bone_position("socket_strike_R").distance_to(_strike_stopped_socket) > .35:
				_strike_resolved = true
				_set_phase(Phase.RECOVER)
				return
		if phase_elapsed >= settings.smash_windup:
			_resolve_stopped_smash()
			_set_phase(Phase.RECOVER)
		return
	if not _strike_locked:
		var observed := _vehicle_is_observed(target_vehicle)
		if observed: _strike_point = _attack_surface()
		if phase_elapsed >= settings.smash_windup - settings.smash_lock_seconds:
			_strike_locked = true
			if _moving_smash and observed:
				_strike_point += ClimbMath.point_velocity(target_vehicle, _strike_point) * settings.smash_lock_seconds
			_sample("smash", settings.smash_windup)
			_strike_correction = _strike_point - _bone_position("socket_strike_R")
	if _moving_smash:
		# The endpoint remains fixed in world space after locking even though
		# the actor keeps walking. Vehicle acceleration/steering can evade it.
		_sample("smash", settings.smash_windup)
		_strike_correction = _strike_point - _bone_position("socket_strike_R")
	_sample_smash_motion(minf(phase_elapsed, settings.smash_windup), delta)
	var reach_start := settings.smash_windup - settings.smash_lock_seconds if _moving_smash else .3
	var reach_weight := smoothstep(reach_start, settings.smash_windup, phase_elapsed)
	var wrist := _bone_position("hand.R")
	if reach_weight > 0.0:
		_adapt_smash_crouch(wrist + _strike_correction * reach_weight, _strike_correction.y * reach_weight, reach_weight)
	_correct_hand("R", wrist + _strike_correction * reach_weight - _bone_position("hand.R"))
	var current := _bone_position("socket_strike_R")
	var previous: Vector3 = _previous_strike.get("strike", current)
	var path_hit := _clear_smash_equipment_path(previous, current, 0.34)
	if not path_hit.is_empty():
		var safe := maxf(0.0, float(path_hit.get("safe_fraction", 0.0)) - .002)
		_correct_hand("R", previous.lerp(current, safe) - current)
		_strike_obstruction_pose = _capture_pose()
		_strike_stopped_socket = _bone_position("socket_strike_R")
		_strike_contact_collider = path_hit.get("collider")
		_strike_contact_probe = path_hit.get("point", current) + path_hit.get("normal", Vector3.ZERO) * .338
		if _is_smash_vehicle_contact(_strike_contact_collider):
			_strike_panel_socket = _strike_contact_collider.to_local(_strike_stopped_socket)
			_strike_panel_probe = _strike_contact_collider.to_local(_strike_contact_probe)
		# A first swept panel contact is the impact. Later obstruction while
		# holding the pose can end the swing, but cannot undo its damage.
		if _strike_contact_collider is RVStructurePanel: resolve_smash_hit(_strike_contact_collider)
		_previous_strike["strike"] = _bone_position("socket_strike_R")
		if phase_elapsed >= settings.smash_windup:
			_resolve_stopped_smash()
			_set_phase(Phase.RECOVER)
		return
	_previous_strike["strike"] = current
	if phase_elapsed >= settings.smash_windup:
		# Endpoint overlap is still a physical contact; no target proximity hit.
		if not _strike_resolved:
			var hit := _smash_sweep(current, current, 0.34)
			if not hit.is_empty(): resolve_smash_hit(hit.get("collider"))
		_set_phase(Phase.RECOVER)

func _resolve_stopped_smash() -> void:
	if _strike_resolved: return
	if _is_smash_damage_target(_strike_contact_collider):
		var hit := _smash_sweep(_strike_contact_probe, _strike_contact_probe, .34)
		if hit.get("collider") == _strike_contact_collider:
			resolve_smash_hit(_strike_contact_collider)
			return
	_strike_resolved = true

func resolve_smash_hit(collider: Node) -> bool:
	if _strike_resolved: return false
	_strike_resolved = true
	if not _is_smash_damage_target(collider): return false
	if collider is RVStructurePanel:
		var previous_health: float = collider.current_health
		collider.take_damage(settings.smash_wall_damage)
		if collider.current_health < previous_health and _action_context.get("kind") == "roof" \
			and _action_context.get("roof") == collider and _vehicle_is_observed(target_vehicle):
			_encounter.record_roof_damage(target_vehicle, settings)
	elif collider.is_in_group(Groups.PLAYER):
		if collider.has_method("blame"): collider.blame(monster_name.to_lower())
		collider.take_damage(settings.smash_player_damage)
	else:
		if _action_context.get("kind", "vehicle_assault") != "vehicle_assault": return false
		collider.take_damage(settings.smash_chassis_damage)
	_attack_effect = true
	attack_landed.emit(collider, "slender_speaker_smash")
	return true

func _is_smash_vehicle_contact(collider: Node) -> bool:
	return is_instance_valid(collider) and (collider is RVStructurePanel or (collider is Chassis and collider == target_vehicle))

func _smash_sweep(from: Vector3, to: Vector3, radius: float) -> Dictionary:
	return _player_contact_sweep(from, to, radius, _smash_cleared_rids)

func _player_contact_sweep(from: Vector3, to: Vector3, radius: float, excluded: Array[RID] = []) -> Dictionary:
	var hit := sweep_hand(from, to, radius, excluded)
	var first: float = float(hit.get("safe_fraction", 0.0)) if not hit.is_empty() else INF
	# Seat mode disables the locomotion capsule. The visible posed survivor
	# still occupies space, ordered against the same shell/furniture/world hit.
	# Body contact has no occupied-seat exception and never reaches through a block.
	for candidate in get_tree().get_nodes_in_group(Groups.PLAYER):
		if not candidate is Node3D or not _is_smash_damage_target(candidate): continue
		if not is_instance_valid(candidate.get("seated_in")): continue
		for proxy in _seated_contact_proxies(candidate):
			var entry := _sphere_entry(from, to, proxy.center, radius + proxy.radius)
			if entry > 1.0 or entry >= first: continue
			first = entry
			var center: Vector3 = from.lerp(to, entry)
			var normal: Vector3 = (center - Vector3(proxy.center)).normalized()
			hit = {"collider": candidate, "safe_fraction": entry,
				"point": center - normal * radius, "normal": normal}
	return hit

func _clear_smash_equipment_path(from: Vector3, to: Vector3, radius: float) -> Dictionary:
	# Damage each contacted item once per swing. Surviving equipment remains
	# solid; destruction opens the same path for this swing to continue.
	# Keep shell/player first-contact ordering and the one-panel strike rule.
	for attempt in 16:
		var hit := _smash_sweep(from, to, radius)
		var item := hit.get("collider") as Item
		if not is_instance_valid(item) or phase != Phase.SMASH: return hit
		# Releasing an occupied seat is owned by the validated player hit or
		# execution transition, not collateral removal during a roof swing.
		if is_instance_valid(item.get("current_driver")): return hit
		var rid := item.get_rid()
		if rid in _smash_damaged_item_rids: return hit
		_smash_damaged_item_rids.append(rid)
		var path := String(item.get_path())
		if not item.damage_from_giant_smash(settings.smash_equipment_damage): return hit
		_smash_cleared_rids.append(item.get_rid())
		_smash_cleared_items.append(path)
	return _smash_sweep(from, to, radius)

func _is_smash_damage_target(collider: Node) -> bool:
	if not is_instance_valid(collider) or not WorldEntities.same_world(self, collider): return false
	if collider.is_in_group(Groups.PLAYER):
		return collider.get("is_player_dead") != true and collider.has_method("take_damage")
	if not _is_smash_vehicle_contact(collider): return false
	if collider is RVStructurePanel: return not collider.is_destroyed
	return true

func _finish_grab(blocked: bool) -> void:
	# No remembered contact or target proximity may turn a missed reach into a grab.
	if blocked and not _action_context.get("survivor_dodged", false) and not _parked_approach_memory.is_empty():
		# A blocked attempt must not loop the identical stance/hand path forever.
		# Replan only after recovery and a fresh observation of the occupant.
		_parked_attack.invalidate_approach()
		_parked_plan.clear()
		_parked_approach_memory.clear()
		_parked_approach_remaining = 0.0
		_parked_facing_waypoint = Vector3.INF
	_set_phase(Phase.RECOVER)

func _seated_contact_proxies(player: Node3D = null) -> Array[Dictionary]:
	if not is_instance_valid(player): player = target_player
	if not is_instance_valid(player): return []
	var result: Array[Dictionary] = [{"center": _player_contact(player), "radius": .22}]
	var model := player.get_node_or_null("Visuals")
	if model == null or not model.has_method("bite_contact"): return result
	var body: RefCounted = player.get("body_state")
	for part in [&"head", &"left_arm", &"right_arm"]:
		if body != null and not body.has_part(part): continue
		var pose: Transform3D = model.bite_contact(part)
		result.append({"center": pose.origin, "radius": .14 if part == &"head" else .12})
	return result

func _sphere_entry(from: Vector3, to: Vector3, center: Vector3, radius: float) -> float:
	var offset := from - center
	var motion := to - from
	var c := offset.length_squared() - radius * radius
	if c <= 0.0: return 0.0
	var a := motion.length_squared()
	if a < 0.000001: return INF
	var b := offset.dot(motion)
	var discriminant := b * b - a * c
	if discriminant < 0.0: return INF
	var entry := (-b - sqrt(discriminant)) / a
	return entry if entry >= 0.0 and entry <= 1.0 else INF

func _exit_tree() -> void:
	grab.cancel(self, "owner_removed")
	reset_after_restore()
	if patrol_music != null: patrol_music.halt()

func _focus_position() -> Vector3:
	return _bone_position("socket_focus") if visual != null and visual.get("available") == true else global_position + Vector3.UP * 13.85

func execution_camera_ready() -> bool:
	return phase in [Phase.HOLD, Phase.CRUSH]

func execution_camera_frame(subject: Node3D) -> Dictionary:
	# Start on the survivor's side of the speaker, regardless of body facing.
	var chest: Vector3 = subject.execution_contact_position()
	var speaker := _focus_position()
	var behind := (chest - speaker).slide(Vector3.UP).normalized()
	if behind.length_squared() < .0001: behind = global_basis.z.slide(Vector3.UP).normalized()
	if behind.length_squared() < .0001: behind = Vector3.BACK
	var side := Vector3.UP.cross(behind).normalized()
	return {"pivot": chest, "focus": speaker,
		"offset": behind * 2.2 + side * 1.2 + Vector3.UP * 1.0}

func _bone_position(name: String) -> Vector3:
	return visual.bone_world(name).origin if visual != null and visual.get("available") == true else global_position + Vector3.UP

func _correct_hand(side: String, offset: Vector3) -> void:
	if visual == null or visual.get("available") != true or offset.length_squared() < 0.000001: return
	ArmIK.reach(visual.skeleton, side, _bone_position("hand." + side) + offset)

func _adapt_smash_crouch(world_wrist: Vector3, height_correction: float, weight := 1.0) -> void:
	if visual == null or visual.get("available") != true: return
	# A low deck requires room for both the vertical and horizontal reach.
	# Correcting only the target height can leave IK beyond the arm's length,
	# which legitimately refuses the solve and leaves the fist short of the RV.
	var shoulder := _bone_position("upper_arm.R")
	var elbow := _bone_position("forearm.R")
	var wrist := _bone_position("hand.R")
	var reach := shoulder.distance_to(elbow) + elbow.distance_to(wrist) - .04
	var horizontal := (world_wrist - shoulder).slide(Vector3.UP).length()
	var vertical_room := sqrt(maxf(0.0, reach * reach - horizontal * horizontal))
	var reach_drop := maxf(0.0, shoulder.y - world_wrist.y - vertical_room) * weight
	_adapt_crouch(-maxf(maxf(0.0, -height_correction), reach_drop), 2.5)

func _adapt_crouch(height_correction: float, maximum_drop := 1.1) -> void:
	if height_correction >= 0.0 or visual == null or visual.get("available") != true: return
	var s: Skeleton3D = visual.skeleton
	var index := s.find_bone("pelvis")
	if index < 0: return
	var feet := {"R": _bone_position("foot.R"), "L": _bone_position("foot.L")}
	var pelvis := s.get_bone_global_pose(index)
	pelvis.origin += s.global_basis.inverse() * Vector3.UP * maxf(-maximum_drop, height_correction)
	ArmIK._set_global(s, index, pelvis)
	for side in ["R", "L"]: ArmIK.reach(s, side, feet[side], true)

func _sample(clip: String, time: float) -> void:
	if visual != null and visual.get("available") == true:
		# IK can adjust joint origins that have rotation-only tracks.
		# Each authored sample starts from rest so that deformation cannot leak
		# into later frames, clips, or another survivor's grab.
		visual.skeleton.reset_bone_poses()
		visual.sample(clip, time)
	_animation_clip = clip

## The walk and run cycle, 0 to 1, in a physics frame that sampled it; else -1.
func gait_phase() -> float:
	return _gait_phase if _gait_frame == Engine.get_physics_frames() else -1.0

func _duration(clip: String) -> float:
	return maxf(0.01, visual.duration(clip)) if visual != null and visual.get("available") == true else 1.0

func sweep_hand(from: Vector3, to: Vector3, radius: float, extra_exclude: Array[RID] = []) -> Dictionary:
	var shape := SphereShape3D.new()
	shape.radius = radius
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = shape
	query.transform.origin = from
	query.collision_mask = collision_mask
	var excluded: Array[RID] = [get_rid()]
	excluded.append_array(extra_exclude)
	query.exclude = excluded
	var space := get_world_3d().direct_space_state
	var overlap := space.get_rest_info(query)
	if not overlap.is_empty(): return _with_collider(overlap)
	query.motion = to - from
	if query.motion.length_squared() < 0.000001: return {}
	var fractions := space.cast_motion(query)
	if fractions.size() < 2 or fractions[0] >= 1.0: return {}
	query.transform.origin = from.lerp(to, minf(1.0, fractions[1] + 0.002 / maxf(query.motion.length(), 0.002)))
	query.motion = Vector3.ZERO
	var hit := _with_collider(space.get_rest_info(query))
	if not hit.is_empty(): hit["safe_fraction"] = fractions[0]
	return hit

func _with_collider(hit: Dictionary) -> Dictionary:
	if not hit.is_empty() and hit.has("collider_id"): hit["collider"] = instance_from_id(hit.collider_id)
	return hit

func receive_vehicle_body_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	if grab.has_player() or _stagger_cooldown > 0.0 or not WorldEntities.same_world(self, rv): return false
	var relative := ClimbMath.point_velocity(rv, point) - _contact_world_velocity()
	if rv.has_method("vehicle_impact_point_velocity"): relative = rv.vehicle_impact_point_velocity(point) - _contact_world_velocity()
	if relative.dot(normal) < settings.impact_speed: return false
	_stagger_cooldown = settings.stagger_cooldown
	_set_phase(Phase.STAGGER)
	return true

func _apply_vehicle_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	return receive_vehicle_body_contact(rv, normal, point)

func _on_hitbox_body_entered(_body: Node3D) -> void:
	# Monster's predictive Area is wider than our physical capsule. Stagger
	# accepts only the chassis/CharacterBody's actual collision callbacks.
	pass

func _update_audio_positions() -> void:
	if patrol_music != null: patrol_music.global_position = _focus_position()
