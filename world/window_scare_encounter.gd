class_name WindowScareEncounter
extends Node3D
## Some nights a hand pats a window of the parked RV, and the face of an earlier unit is
## already against the glass when the player turns. Harmless, session only, never explained.
## The night's roll comes from the world seed; where and when it can happen comes from rules.

const Perception := preload("res://core/apparition_perception.gd")
const PAT_SOUND: SoundEvent = preload("res://assets/audio/events/rv/window_pat.tres")
const NIGHT_CHANCE := 0.25
## Of the nights it comes, how many leave only prints to find in the morning.
const PRINTS_ONLY_SHARE := 0.3
## Seconds after noon between which the visit falls due. It then waits for its conditions
## until first light.
const EARLIEST := 8.0 * 3600.0
const LATEST := 16.0 * 3600.0
## Metres per second: parked, or rolling at a crawl.
const MAX_SPEED := 0.6
const FLEE_SPEED := 1.5
const MAX_TILT := deg_to_rad(20.0)
## The cabin has been quiet this long before anything happens.
const SETTLE_SECONDS := 6.0
const SEARCH_INTERVAL := 0.5
const MONSTER_DISTANCE := 20.0
## Share of visits that use a reachable face over hands alone, when the site allows both.
const FACE_SHARE := 0.8
## The player has this long to turn round, then it leaves unseen.
const WAIT_SECONDS := 9.0
## Long enough in view to have been noticed, then the look itself.
const NOTICE_SECONDS := 0.12
const LOOK_SECONDS := 2.0
const EXPOSURE_INTERVAL := 0.2
const RETREAT := 0.75
const MAX_RAIN_STEP := 900.0
const VIEW := Rect2(0.04, 0.04, 0.92, 0.92)

enum Phase {NONE, WAIT, LOOK, WITHDRAW}

var phase := Phase.NONE
var visitor: RVWindowVisitor
var pane: RVWindowPanes.Pane
var prints: Array[RVWindowPrint] = []
## The last night that had its visit, or -1.
var spent_night := -1

var _plan: Dictionary = {}
var _calm := 0.0
var _search := 0.0
var _phase_time := 0.0
var _noticed := 0.0
var _exposure := 0.0
var _rv: Chassis
var _player: CharacterBody3D
## The one aboard it looks at, once somebody has noticed it.
var _watcher: CharacterBody3D
var _palms: Dictionary = {}
var _rng := RandomNumberGenerator.new()
var _rain_clock := -1.0
var _field: WorldField

@onready var _domain := get_parent() as Node3D

func _ready() -> void:
	# After the player and vehicle moved, so nobody gets one frame of it from outside.
	process_priority = 100

## The chance that a night has a visit at all. Every factor on it belongs here.
static func nightly_chance(player: Node3D) -> float:
	return minf(1.0, NIGHT_CHANCE * PlayerSanity.strange_event_rate(player))

## Nights run from noon to noon, so one night is a single number across midnight.
static func night_of(elapsed_seconds: float) -> int:
	return floori((elapsed_seconds - WorldClock.DAY_SECONDS * 0.5) / WorldClock.DAY_SECONDS)

## What the seed holds for a night: {night, roll, due, prints_only, pick}.
static func plan(field: WorldField, night: int) -> Dictionary:
	var rng := field.rng_for(night, "window_scare")
	return {"night": night, "roll": rng.randf(),
		"due": (night + 0.5) * WorldClock.DAY_SECONDS + rng.randf_range(EARLIEST, LATEST),
		"prints_only": rng.randf() < PRINTS_ONLY_SHARE, "pick": rng.randi()}

func _process(_delta: float) -> void:
	if phase != Phase.NONE and _broken_off(): _end()

func _physics_process(delta: float) -> void:
	var clock := _clock()
	if clock == null: return
	_wash(clock)
	if phase != Phase.NONE:
		_advance(delta)
		return
	var player := Perception.subject(_domain, _player, func(other: Node3D) -> bool: return _occupied_rv(other) != null) as CharacterBody3D
	if player != _player:
		_calm = 0.0
		_player = player
	var rv := _occupied_rv(player)
	if rv == null or not _start_over() or not PlayerSurvival.simulation_active(player):
		_calm = 0.0
		return
	if not _due(clock, player):
		_calm = 0.0
		return
	if not _settled(rv, player):
		_calm = 0.0
		return
	_calm += delta
	_search -= delta
	if _calm < SETTLE_SECONDS and not player.sleep.active() or _search > 0.0: return
	_search = SEARCH_INTERVAL
	_rng.seed = _plan.pick
	# Someone asleep, or this night's draw, only leaves the prints.
	if _begin(rv, player, _choose(rv, player), _plan.prints_only or player.sleep.active()):
		spent_night = _plan.night

func _due(clock: WorldClock, player: Node3D) -> bool:
	if clock.daylight() > 0.0: return false
	var night := night_of(clock.elapsed_seconds)
	if night == spent_night: return false
	if _plan.get("night") != night: _plan = plan(_world_field(), night)
	return clock.elapsed_seconds >= _plan.due and _plan.roll < nightly_chance(player)

func _settled(rv: Chassis, player: Node3D) -> bool:
	if rv.road_speed() > MAX_SPEED or rv.global_basis.y.angle_to(Vector3.UP) > MAX_TILT: return false
	if player.is_grabbed(): return false
	for monster: Node3D in get_tree().get_nodes_in_group(Groups.MONSTERS):
		if monster.get("is_dead") != true and WorldEntities.same_world(rv, monster) \
			and monster.global_position.distance_to(rv.global_position) < MONSTER_DISTANCE: return false
	return true

## Every place on this RV where somebody could be right now. Each is {pane, reach, foot, palms, face}.
func candidates(rv: Chassis, player: CharacterBody3D) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	var lights := _outside_lights(rv, player)
	for option in RVWindowPanes.all(rv):
		var spot := spot_at(rv, option, player, lights)
		if not spot.is_empty(): found.append(spot)
	return found

## The best use of one pane, or empty. A face needs somewhere to stand that puts it level
## with the glass. Where the ground is too low for that, only hands get up there.
func spot_at(rv: Chassis, option: RVWindowPanes.Pane, player: CharacterBody3D, lights: Array[Light3D]) -> Dictionary:
	if not option.intact() or not RVWindowPanes.wall_closed(rv, option.panel): return {}
	if option.panel.mount_slot == "front" and rv.headlights_requested and rv.lamps_powered: return {}
	var half := option.size * 0.5
	var hands: Dictionary = {}
	for step in _spread(half.x):
		var feet := RVWindowPanes.footing(rv, option, step, player, _water_level)
		if is_nan(feet): continue
		var spot := _face_spot(option, step, feet)
		if spot.is_empty() and hands.is_empty(): spot = _hands_spot(option, step, feet)
		if spot.is_empty() or _lit(option, spot, lights): continue
		if spot.reach == RVWindowVisitor.Reach.FACE: return spot
		hands = spot
	return hands

## Places along a pane, middle first.
static func _spread(half_width: float) -> Array[float]:
	var steps: Array[float] = [0.0]
	var at := 0.1
	while at < half_width:
		steps.append(at)
		steps.append(-at)
		at += 0.1
	return steps

func _face_spot(option: RVWindowPanes.Pane, x: float, feet: float) -> Dictionary:
	var half := option.size.y * 0.5
	var lowest := -half + RVWindowPanes.MARGIN + RVWindowVisitor.FACE_HALF.y
	var face := Vector2(x, maxf(feet + RVWindowVisitor.FACE_HEIGHT, lowest + 0.001))
	var rise := face.y - feet - RVWindowVisitor.FACE_HEIGHT
	if rise > RVWindowVisitor.FACE_RISE or not option.fits(face, RVWindowVisitor.FACE_HALF): return {}
	var palms := _palms_beside(option, x, face.y + 0.05, RVWindowVisitor.FACE_HALF.x + RVWindowVisitor.PALM_HALF.x + 0.02)
	if palms.is_empty(): return {}
	return {"pane": option, "reach": RVWindowVisitor.Reach.FACE, "foot": Vector2(x, feet + rise), "palms": palms, "face": face}

func _hands_spot(option: RVWindowPanes.Pane, x: float, feet: float) -> Dictionary:
	var bottom := -option.size.y * 0.5
	var height := bottom + 0.09 # The heels of the hands rest on the sill.
	var lift := height - feet - RVWindowVisitor.PALM_HEIGHT
	if lift > RVWindowVisitor.CLIMB: return {}
	# Hanging from the sill with the head below it, or on bent knees where the ground is high.
	lift = minf(maxf(lift, 0.0), bottom - 0.05 - RVWindowVisitor.HOOD_HEIGHT - feet)
	if lift < -0.35: return {}
	var palms := _palms_beside(option, x, height, 0.17, 0.05)
	if palms.is_empty(): return {}
	return {"pane": option, "reach": RVWindowVisitor.Reach.HANDS, "foot": Vector2(x, feet + lift), "palms": palms, "face": Vector2(x, height)}

## One or two palms beside `x`, uneven like a person's, tilted a little outwards.
## `sunk` lets that much of the heel go below the clear glass.
func _palms_beside(option: RVWindowPanes.Pane, x: float, height: float, gap: float, sunk := 0.0) -> Dictionary:
	var palms: Dictionary = {}
	for side: String in ["L", "R"]:
		# The body looks into the cabin along +Z, so its left hand is towards +X.
		var way := 1.0 if side == "L" else -1.0
		var best := INF
		for outward: float in [0.0, 0.03, 0.06, 0.1, 0.15, 0.2, 0.25]:
			for up: float in [0.0, 0.05, 0.1, 0.15, 0.2, -0.03, -0.06, -0.09]:
				if outward + absf(up) >= best: continue
				var at := Vector2(x + way * (gap + outward), height + up + (0.025 if side == "R" else 0.0))
				if not option.fits(at + Vector2(0.0, sunk), RVWindowVisitor.PALM_HALF): continue
				best = outward + absf(up)
				var tilt := -way * deg_to_rad(9.0 if side == "L" else 13.0)
				palms[side] = Transform3D(Basis(Vector3.BACK, tilt), Vector3(at.x, at.y, 0.0))
	return palms

func _choose(rv: Chassis, player: CharacterBody3D) -> Dictionary:
	var camera := Perception.player_camera(_domain, player)
	if camera == null and not player.sleep.active() and not _plan.prints_only: return {}
	var eye := camera.global_position if camera != null else player.global_position
	var faces: Array[Dictionary] = []
	var hands: Array[Dictionary] = []
	for spot in candidates(rv, player):
		if camera != null and _pane_in_view(camera, spot.pane): continue
		if _others_watch(rv, player, spot): continue
		if spot.reach == RVWindowVisitor.Reach.FACE and (camera == null or _sees(camera, player, spot.pane, _at(spot.pane, spot.face))): faces.append(spot)
		elif spot.reach == RVWindowVisitor.Reach.HANDS: hands.append(spot)
	var pool := faces if not faces.is_empty() and (hands.is_empty() or _rng.randf() < FACE_SHARE) else hands
	if pool.is_empty(): return {}
	# Nearer windows are more likely; the pat should be close enough to hear.
	var total := 0.0
	for spot in pool: total += 1.0 / (1.0 + _at(spot.pane, spot.face).distance_to(eye))
	var pick := _rng.randf() * total
	for spot in pool:
		pick -= 1.0 / (1.0 + _at(spot.pane, spot.face).distance_to(eye))
		if pick <= 0.0: return spot
	return pool.back()

func _begin(rv: Chassis, player: CharacterBody3D, spot: Dictionary, prints_only: bool) -> bool:
	if spot.is_empty(): return false
	_rv = rv
	_player = player
	_watcher = player
	pane = spot.pane
	_palms = spot.palms
	if prints_only:
		_leave_prints()
		pane = null
		return true
	visitor = RVWindowVisitor.new()
	visitor.name = "WindowVisitor"
	visitor.transform = pane.frame
	visitor.configure(spot.reach, spot.foot, _palms)
	pane.glass.add_child(visitor)
	# The panel takes the body with it before its fragments fly.
	pane.panel.damaged.connect(_end)
	pane.panel.removing.connect(_end)
	_enter(Phase.WAIT)
	_noticed = 0.0
	_exposure = 0.0
	get_node("/root/Sfx").play(PAT_SOUND, pane.glass, pane.frame * (_palms.values()[0] as Transform3D).origin)
	return true

func _enter(next: Phase) -> void:
	phase = next
	_phase_time = 0.0

func _advance(delta: float) -> void:
	_exposure -= delta
	if _broken_off() or (_exposure <= 0.0 and _exposed_now()):
		_end()
		return
	_phase_time += delta
	if not is_instance_valid(_watcher): _watcher = _player
	var camera := Perception.player_camera(_domain, _watcher)
	match phase:
		Phase.WAIT:
			var point := visitor.witness_point()
			var seen := false
			for other in _aboard(_rv, _player):
				var view := Perception.player_camera(_domain, other)
				if view == null or not Perception.point_in_frame(view, point, VIEW) or not _sees(view, other, pane, point): continue
				seen = true
				_watcher = other
				camera = view
				break
			_noticed = _noticed + delta if seen else 0.0
			if _noticed >= NOTICE_SECONDS: _enter(Phase.LOOK)
			elif _phase_time >= WAIT_SECONDS: _enter(Phase.WITHDRAW)
		Phase.LOOK:
			if _phase_time >= LOOK_SECONDS: _enter(Phase.WITHDRAW)
		Phase.WITHDRAW:
			if visitor.withdrawn == 0.0: _leave_prints()
			visitor.withdrawn = minf(1.0, _phase_time / RVWindowVisitor.WITHDRAW_SECONDS)
			if visitor.withdrawn >= 1.0:
				_end()
				return
	visitor.pose(delta, camera.global_position if camera != null else Vector3.INF)

## Anything that would show it from outside, through a gap or in the light ends the visit at once.
func _broken_off() -> bool:
	if not is_instance_valid(visitor) or not is_instance_valid(_rv) or not is_instance_valid(_player): return true
	if _player.is_player_dead or _occupied_rv(_player) != _rv: return true
	if _rv.road_speed() > FLEE_SPEED: return true
	if not pane.intact() or not RVWindowPanes.wall_closed(_rv, pane.panel): return true
	if pane.panel.mount_slot == "front" and _rv.headlights_requested and _rv.lamps_powered: return true
	if _seen_outside(_rv, _player, _standing()): return true
	var clock := _clock()
	return clock == null or clock.daylight() > 0.0

func _exposed_now() -> bool:
	_exposure = EXPOSURE_INTERVAL
	return _lit(pane, _standing(), _outside_lights(_rv, _player))

func _standing() -> Dictionary:
	return {"pane": pane, "foot": visitor._foot, "face": Vector2(visitor._foot.x, visitor._foot.y + RVWindowVisitor.FACE_HEIGHT)}

## Gone between two frames. The hands were there, so their prints are too.
func _end() -> void:
	if phase == Phase.NONE: return
	var unmarked := phase == Phase.WAIT or phase == Phase.LOOK
	phase = Phase.NONE
	if pane != null and is_instance_valid(pane.panel):
		if pane.panel.damaged.is_connected(_end): pane.panel.damaged.disconnect(_end)
		if pane.panel.removing.is_connected(_end): pane.panel.removing.disconnect(_end)
	if unmarked and pane != null and is_instance_valid(pane.glass) and is_instance_valid(pane.panel) and not pane.panel.is_destroyed: _leave_prints()
	if is_instance_valid(visitor):
		if visitor.get_parent() != null: visitor.get_parent().remove_child(visitor)
		visitor.queue_free()
	visitor = null
	pane = null

func _leave_prints() -> void:
	var measure := visitor.skeleton if is_instance_valid(visitor) else null
	var body: Node3D
	if measure == null:
		body = RVWindowVisitor.BODY.instantiate()
		measure = body.get_node("PLAYER_Rig/Skeleton3D")
	for side: String in _palms:
		var hand := RVWindowHand.of(side, measure)
		prints.append(RVWindowPrint.leave(pane, _palms[side], hand.stamp(), _rng.randf() * 50.0))
	if body != null: body.free()

func _wash(clock: WorldClock) -> void:
	var passed := clampf(clock.elapsed_seconds - _rain_clock, 0.0, MAX_RAIN_STEP) if _rain_clock >= 0.0 else 0.0
	_rain_clock = clock.elapsed_seconds
	prints = prints.filter(func(mark): return is_instance_valid(mark) and not mark.is_queued_for_deletion())
	var rainfall := clock.weather.sample().y
	if rainfall <= 0.0 or passed <= 0.0: return
	for mark in prints:
		if mark.is_inside_tree() and mark.in_the_open(): mark.rain(rainfall * passed)

## Playground and test entry: skips the night's roll, the wait and the player's view, never the
## rules about real glass, footing, darkness and light. Returns why it could not, or "".
func force(pane_id: String, prints_only: bool) -> String:
	if phase != Phase.NONE: return "A visit is already under way"
	var player := Players.local(_domain) as CharacterBody3D
	var rv := _occupied_rv(player)
	if rv == null: return "Stand inside the RV"
	if _clock() == null or _clock().daylight() > 0.0: return "It has to be dark"
	for option in RVWindowPanes.all(rv):
		if option.id != pane_id: continue
		var spot := spot_at(rv, option, player, _outside_lights(rv, player))
		if spot.is_empty(): return "Nobody can reach that window here"
		_begin(rv, player, spot, prints_only)
		return ""
	return "That window is gone"

## The RV whose cabin holds the player's own view, or null.
func _occupied_rv(player: Node3D) -> Chassis:
	if not player is CharacterBody3D or player.is_queued_for_deletion() or player.get("is_player_dead") == true: return null
	if not WorldEntities.same_world(_domain, player): return null
	var view := Players.view_of(player)
	if view == null: view = player.get("camera") as Camera3D
	if view == null: return null
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if rv is Chassis and WorldEntities.same_world(rv, player) and Chassis.CABIN.has_point(rv.to_local(view.global_position)): return rv
	return null

## The player first, then everyone else in the same cabin.
func _aboard(rv: Chassis, player: CharacterBody3D) -> Array[Node3D]:
	return Perception.company(_domain, player).filter(func(other: Node3D) -> bool: return other == player or _occupied_rv(other) == rv)

## Whether anyone besides the player would see it arrive: the pane from inside, or the body from outside.
func _others_watch(rv: Chassis, player: CharacterBody3D, spot: Dictionary) -> bool:
	for other in _aboard(rv, player):
		var view := Players.view_of(other)
		if other != player and view != null and _pane_in_view(view, spot.pane): return true
	return _seen_outside(rv, player, spot)

func _seen_outside(rv: Chassis, player: CharacterBody3D, spot: Dictionary) -> bool:
	var others := Perception.others(_domain, player)
	if others.is_empty(): return false
	var pose: Transform3D = spot.pane.pose()
	var points := PackedVector3Array([pose * Vector3(spot.foot.x, spot.foot.y + 1.0, -RETREAT), pose * Vector3(spot.face.x, spot.face.y, -0.25)])
	return others.any(func(other: Node3D) -> bool: return _occupied_rv(other) != rv and Perception.sees_body(other, points, 1.0))

func _start_over() -> bool:
	var start := _domain.get_node_or_null("StartRun") as StartRun
	return start == null or start.phase in ["started", "closing", "sealed"]

func _clock() -> WorldClock:
	return _domain.get_node_or_null("WorldClock") as WorldClock

func _world_field() -> WorldField:
	if _field == null:
		var generator := _domain.get_node_or_null("WorldGenerator")
		_field = generator.field if generator != null and generator.get("field") is WorldField else WorldField.new()
	return _field

func _water_level(at: Vector3) -> float:
	var generator := _domain.get_node_or_null("WorldGenerator")
	if generator == null or not generator.get("field") is WorldField: return -INF
	return generator.field.surface(at.x, at.z).water_height

func _at(option: RVWindowPanes.Pane, point: Vector2) -> Vector3:
	return option.pose() * Vector3(point.x, point.y, 0.0)

func _pane_in_view(camera: Camera3D, option: RVWindowPanes.Pane) -> bool:
	for x in [-0.5, 0.0, 0.5]:
		for y in [-0.5, 0.5]:
			if camera.is_position_in_frustum(_at(option, option.size * Vector2(x, y))): return true
	return false

## Nothing in the cabin between the eye and the glass. The panel around it is a solid block to
## a ray, so it and the hull are left out.
func _sees(camera: Camera3D, player: Node3D, option: RVWindowPanes.Pane, point: Vector3) -> bool:
	var rv := option.panel.get_connected_rv() as Chassis
	var query := PhysicsRayQueryParameters3D.create(camera.get_camera_transform().origin, point, 1, [player.get_rid(), option.panel.get_rid(), rv.get_rid()])
	var seat := player.get("seated_in") as CollisionObject3D
	if is_instance_valid(seat): query.exclude = query.exclude + [seat.get_rid()]
	return camera.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

## Lights that could show the body from outside. The cabin's own and what the player holds only
## light it from the side the player is on.
func _outside_lights(rv: Chassis, player: Node3D) -> Array[Light3D]:
	var aboard := _aboard(rv, player)
	return ApparitionLightExposure.active_lights(rv).filter(func(light: Light3D) -> bool:
		return not aboard.any(func(holder: Node3D) -> bool: return holder.is_ancestor_of(light)) and not Chassis.CABIN.has_point(rv.to_local(light.global_position)))

func _lit(option: RVWindowPanes.Pane, spot: Dictionary, lights: Array[Light3D]) -> bool:
	if lights.is_empty(): return false
	var pose := option.pose()
	var points := PackedVector3Array()
	for distance in [0.25, RETREAT]:
		points.append(pose * Vector3(spot.face.x, spot.face.y, -distance))
		points.append(pose * Vector3(spot.foot.x, spot.foot.y + 1.0, -distance))
	return ApparitionLightExposure.is_exposed(option.panel, points, lights)
