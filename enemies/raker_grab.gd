extends Node
signal bite_clamped

const GrabRules = preload("res://core/raker_grab_rules.gd")
## Authoritative grab clock and outcome. Player owns only input/camera lock.
enum Phase { NONE, REACH, HOLD, BITE, RELEASE, ESCAPE, MISS }
var actor: Raker
var victim: CharacterBody3D
var phase := Phase.NONE
var elapsed := 0.0
var variant := "stand"
var outcome := 0 # 0 escaped, 1 wounded, 2 fatal
var bite_part: StringName = &"" # Locked at the HOLD deadline; shared with the bite pose.
var resolved := false
var support: Node3D
var seat: Node3D
var had_support := false
var was_seated := false
var contact_failure := ""
var rng := RandomNumberGenerator.new()
const REACH_DURATION := .36
const MOVING_REACH_DURATION := .24
const MOVING_REACH_MIN_RETREAT_SPEED := 1.5
const REACH_FOLLOW_DISTANCE := .85
var reach_duration := REACH_DURATION
var reach_direction := Vector3.ZERO
# The bite lunges, clamps, then worries the victim before tearing free. Clips
# are authored to these times (art_source/raker_motion_v023/author_grab.py).
const BITE_CONTACT := .14 # Teeth close on the victim.
const BITE_TEAR := .52 # Thrashing while clamped.
const BITE_DURATION := BITE_CONTACT + BITE_TEAR # Damage, severing and release.
const THRASH_CYCLES := 3.0
# The hold hoists the victim off the ground, then the arms throw them from side
# to side: (seconds, side). They hang still again before the bite winds up.
const LIFT_START := .02
const LIFT_END := .24
const HOLD_SHAKES := [Vector2(.12, 0), Vector2(.22, 1), Vector2(.38, -1), Vector2(.54, 1), Vector2(.70, 0)]
const GRAB_RANGE := 1.25
const CROUCHED_GRAB_RANGE := 1.65
const GRAB_CONE := deg_to_rad(65)
const SNATCH_CONE := deg_to_rad(40) # How far aside the hands follow a dodge.
## Where the reaching hands close, relative to the Raker. It stops at the edge
## of what a grab can catch, so a dodged reach snatches the air beside the player.
var reach_anchor := Vector3.INF
var clamped := false
var resolving := false
const DURATIONS := {Phase.REACH: REACH_DURATION, Phase.HOLD: GrabRules.HOLD_DURATION, Phase.BITE: BITE_DURATION, Phase.RELEASE: .6, Phase.ESCAPE: 1.0, Phase.MISS: .45}
const CLIPS := {Phase.REACH: "reach", Phase.HOLD: "hold", Phase.BITE: "bite", Phase.RELEASE: "release", Phase.ESCAPE: "escape", Phase.MISS: "miss"}

func _ready() -> void:
	actor = get_parent()
	rng.randomize()

func busy() -> bool:
	return phase != Phase.NONE

func start(target: CharacterBody3D) -> bool:
	if busy() or not target.can_be_grabbed(): return false
	victim = target
	reach_anchor = Vector3.INF
	bite_part = &""
	outcome = 0
	resolved = false
	variant = "seat" if is_instance_valid(target.seated_in) else ("low" if actor.crouched else "stand")
	reach_direction = Vector3.ZERO
	reach_duration = REACH_DURATION
	if actor.is_foot_pursuit(target):
		var direction := -actor.global_basis.z
		if target.velocity.dot(direction) >= MOVING_REACH_MIN_RETREAT_SPEED:
			reach_direction = direction
			reach_duration = MOVING_REACH_DURATION
	_change(Phase.REACH)
	return true

func approach_velocity() -> Vector3:
	if phase != Phase.REACH or reach_direction == Vector3.ZERO or not is_instance_valid(victim) or not actor.is_foot_pursuit(victim):
		return Vector3.ZERO
	if not actor._has_attack_line_of_sight_to_target(victim): return Vector3.ZERO
	# One committed step. The player can still dodge laterally or use cover.
	var gap := (victim.global_position - actor.global_position).dot(reach_direction)
	if gap <= 0.0: return Vector3.ZERO
	var speed := victim.velocity.dot(reach_direction) + (gap - REACH_FOLLOW_DISTANCE) / reach_duration
	return reach_direction * clampf(speed, 0.0, actor.FOOT_PURSUIT_SPEED)

func _change(next: Phase) -> void:
	phase = next
	elapsed = 0
	if next == Phase.NONE: bite_part = &""
	if next != Phase.NONE:
		actor.attack_started.emit("grab_" + variant + "_" + CLIPS[next], reach_duration if next == Phase.REACH else DURATIONS[next])

func update_reach_anchor() -> Vector3:
	var at := actor.to_local(victim.grab_contact_origin())
	var flat := Vector2(at.x, -at.z)
	var angle := atan2(flat.x, flat.y)
	var reach := CROUCHED_GRAB_RANGE if actor.crouched else GRAB_RANGE
	if absf(angle) <= PI * .5 or not reach_anchor.is_finite():
		# A catchable player is followed exactly; the cone narrows as they get away.
		var cone := lerpf(GRAB_CONE, SNATCH_CONE, smoothstep(reach, reach * 1.6, flat.length()))
		angle = clampf(angle, -cone, cone)
		flat = Vector2(sin(angle), cos(angle)) * minf(flat.length(), reach)
		reach_anchor = Vector3(flat.x, at.y, -flat.y)
	return actor.to_global(reach_anchor)

static func tear_progress(seconds: float) -> float:
	return clampf((seconds - BITE_CONTACT) / BITE_TEAR, 0.0, 1.0)

static func _yank(x: float, attack: float, release: float) -> float:
	# A sharp heave, then a slower partial give back.
	if x <= 0.0 or x >= attack + release: return 0.0
	if x < attack: return smoothstep(0.0, attack, x)
	return 1.0 - smoothstep(0.0, release, x - attack)

static func lift(seconds: float) -> float:
	return smoothstep(LIFT_START, LIFT_END, seconds)

static func hold_shake(seconds: float) -> float:
	# Signed side the arms throw the victim to, -1..1. Only the arms and the
	# victim move; the Raker stands planted.
	for i in HOLD_SHAKES.size() - 1:
		var a: Vector2 = HOLD_SHAKES[i]
		var b: Vector2 = HOLD_SHAKES[i + 1]
		if seconds >= a.x and seconds < b.x: return lerpf(a.y, b.y, smoothstep(a.x, b.x, seconds))
	return 0.0

static func yank(seconds: float) -> float:
	# Unsigned strength of each clamped wrench, 0..1, growing to the rip and
	# back at rest between wrenches and at the tear.
	var tear := tear_progress(seconds)
	if tear <= 0.0 or tear >= 1.0: return 0.0
	var cycle := tear * THRASH_CYCLES
	return _yank(cycle - floorf(cycle), .3, .7) * lerpf(.6, 1.0, tear)

static func thrash(seconds: float) -> float:
	# Signed wrench: the hands throw the victim's body one way, then the other,
	# against jaws that stay shut and still on the wound.
	var cycle := floori(tear_progress(seconds) * THRASH_CYCLES)
	return yank(seconds) * (1.0 if cycle % 2 == 0 else -1.0)

static func classify(presses: int, required: int) -> int:
	if presses >= required: return 0
	return 1 if GrabRules.reaches_wounded_threshold(presses, required) else 2

func tick(delta: float) -> void:
	if not busy(): return
	if phase in [Phase.HOLD, Phase.BITE] and not valid_contact(true):
		cancel("contact_lost")
		return
	elapsed += delta
	match phase:
		Phase.REACH:
			if elapsed >= reach_duration:
				if not valid_contact(false) or not victim.begin_grab(actor, rng.randi_range(GrabRules.MIN_PRESSES, GrabRules.MAX_PRESSES)):
					victim = null
					_change(Phase.MISS)
					return
				support = actor.rv_support.rv
				had_support = is_instance_valid(support)
				seat = victim.seated_in
				was_seated = is_instance_valid(seat)
				_change(Phase.HOLD)
		Phase.HOLD:
			victim.grab_control.update_progress(GrabRules.HOLD_DURATION - elapsed)
			if elapsed >= GrabRules.HOLD_DURATION:
				victim.grab_control.accepting = false
				outcome = classify(victim.grab_control.presses, victim.grab_control.required)
				if outcome == 0:
					escape()
					return
				# A wounded result always tears the left arm. Once it is absent,
				# the same result becomes a fatal head bite, never another limb.
				if outcome == 1 and not victim.body_state.has_part(&"left_arm"):
					outcome = 2
				bite_part = &"head" if outcome == 2 else &"left_arm"
				resolved = false
				clamped = false
				_change(Phase.BITE)
		Phase.BITE:
			if not clamped and elapsed >= BITE_CONTACT:
				clamped = true
				bite_clamped.emit()
				victim.apply_grab_clamp(actor)
			if not resolved and elapsed >= BITE_DURATION:
				resolved = true
				resolving = true
				victim.apply_grab_bite(actor, outcome == 2)
				resolving = false
				# Damage can re-enter cleanup through player death, which has then
				# already broken both sides. Survivors regain control on this same
				# tearing tick; either way only the monster tears free and recovers.
				if phase == Phase.BITE:
					_release("bitten")
					_change(Phase.RELEASE)
		_:
			if elapsed >= DURATIONS[phase]: _change(Phase.NONE)

func escape() -> void:
	if phase != Phase.HOLD: return
	_release("escaped")
	actor.reaction_remaining = 1.0
	_change(Phase.ESCAPE)

func _release(reason: String) -> void:
	var target: CharacterBody3D = victim if is_instance_valid(victim) else null
	victim = null # Break both sides before callback (death/removal can re-enter).
	if is_instance_valid(target): target.end_grab(actor, reason)
	support = null
	seat = null

func cancel(reason: String = "interrupted") -> void:
	_release(reason)
	if resolving: return # A kill still ends in the rip: tick() continues into RELEASE.
	_change(Phase.NONE)
	if is_instance_valid(actor):
		actor.attack_timer = maxf(actor.attack_timer, .5)
		var visual := actor.get_node_or_null("BodyMesh")
		if visual: visual.locked = 0

func valid_contact(captured: bool) -> bool:
	return contact_possible(victim if is_instance_valid(victim) else null, captured)

func contact_possible(target: CharacterBody3D, captured: bool = false) -> bool:
	contact_failure = ""
	return _contact_possible(target, captured)

func _contact_possible(victim: CharacterBody3D, captured: bool) -> bool:
	if not is_instance_valid(victim) or victim.is_queued_for_deletion() or actor.is_dead:
		contact_failure = "participant_removed"
		return false
	if not WorldEntities.same_world(actor, victim) or victim.is_player_dead:
		contact_failure = "world_or_death"
		return false
	if actor.locomotion_state != Monster.LocomotionState.NORMAL or victim.locomotion_state != victim.LocomotionState.NORMAL:
		contact_failure = "climbing"
		return false
	if not captured and not victim.can_be_grabbed():
		contact_failure = "immune_or_owned"
		return false
	if captured and victim.grab_control.captor != actor:
		contact_failure = "owner_changed"
		return false
	var target_support: Node3D = ClimbMath.find_rv_ancestor(victim.seated_in) if is_instance_valid(victim.seated_in) else victim.rv_support.rv
	if actor.rv_support.rv != target_support:
		contact_failure = "different_support"
		return false
	if captured:
		if had_support and (not is_instance_valid(support) or actor.rv_support.rv != support):
			contact_failure = "support_lost"
			return false
		if was_seated and (not is_instance_valid(seat) or victim.seated_in != seat):
			contact_failure = "seat_lost"
			return false
	var offset := (victim.global_position - actor.global_position).slide(Vector3.UP)
	if offset.length() > (CROUCHED_GRAB_RANGE if actor.crouched else GRAB_RANGE):
		contact_failure = "distance"
		return false
	if offset.length() > .1 and (-actor.global_basis.z).dot(offset.normalized()) < cos(GRAB_CONE):
		contact_failure = "facing"
		return false
	return reach_clear_from(actor.global_position, actor.global_basis, victim)

func approach_clear(origin: Vector3, target: CharacterBody3D) -> bool:
	var offset := (target.global_position - origin).slide(Vector3.UP)
	var facing := Basis.looking_at(offset.normalized()) if offset.length() > .01 else actor.global_basis
	return reach_clear_from(origin, facing, target)

static func head_grip(origin: Vector3, facing: Basis, side: int) -> Vector3:
	# Wrists below the temples, fingers wrapping up around the back of the head.
	return origin - Vector3.UP * .12 + facing.x * float(side) * .19 + facing.z * .08

func reach_clear_from(origin: Vector3, facing: Basis, target: CharacterBody3D) -> bool:
	# The same two head-grip corridors constrain both path goals and capture.
	# A reachable route must go around a seatback, never grab through it.
	for side in [-1, 1]:
		var local := actor.to_local(actor.grab_shoulder_position(side))
		var start := origin + facing * local
		var contact := head_grip(target.grab_contact_origin(), facing, side)
		var lengths: Vector2 = actor.get_node("BodyMesh").arm_lengths(side)
		if start.distance_to(contact) > lengths.x + lengths.y - .005:
			contact_failure = "arm_reach"
			return false
		var path := arm_path(start, contact, lengths, facing, side, target)
		if not path.blocked.is_empty():
			contact_failure = "blocked:" + path.blocked
			return false
	return true

func arm_path(shoulder: Vector3, wrist: Vector3, lengths: Vector2, facing: Basis, side: int, target: Node3D) -> Dictionary:
	var outward := facing.x * float(side)
	var seated := is_instance_valid(target.seated_in)
	var poles: Array[Vector3] = [(Vector3.UP if seated else Vector3.DOWN) + outward * (.75 if seated else .25)]
	if seated:
		# The bite lowers the shoulders. The initial outward elbow can then
		# cross the seatback; try a higher bend before a wider route. Both
		# gameplay and the rendered arm use these same collision-checked paths.
		poles.append_array([Vector3.UP, Vector3.UP + outward * 1.5])
		var seat_outward: Vector3 = target.seated_in.global_basis.x * (-1.0 if target.seated_in.to_local(shoulder).x < 0.0 else 1.0)
		poles.append_array([Vector3.UP + seat_outward * 1.5, seat_outward])
	var result := {"elbow": solve_elbow(shoulder, wrist, lengths, poles[0]), "blocked": ""}
	for pole in poles:
		var elbow := solve_elbow(shoulder, wrist, lengths, pole)
		var blocked := ""
		for segment in [[shoulder, elbow], [elbow, wrist]]:
			var query := PhysicsRayQueryParameters3D.create(segment[0], segment[1], 1, [actor.get_rid(), target.get_rid()])
			var hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
			if not hit.is_empty():
				blocked = str(hit.collider.name)
				break
		if blocked.is_empty(): return {"elbow": elbow, "blocked": ""}
		result.blocked = blocked
	return result

static func solve_elbow(shoulder: Vector3, wrist: Vector3, lengths: Vector2, pole: Vector3) -> Vector3:
	var direction := (wrist - shoulder).normalized()
	var distance := clampf(wrist.distance_to(shoulder), .02, lengths.x + lengths.y - .001)
	var along := (lengths.x * lengths.x - lengths.y * lengths.y + distance * distance) / (2 * distance)
	var height := sqrt(maxf(0, lengths.x * lengths.x - along * along))
	return shoulder + direction * along + pole.slide(direction).normalized() * height

func _exit_tree() -> void:
	_release("monster_removed")
