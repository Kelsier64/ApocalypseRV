extends CharacterBody3D
class_name Overprint
## The bunker's hunter: a mass of printed dispatchers that is blind and follows
## sound. It gathers speed on a straight, jams in every doorway, and lunges at
## whatever it touches. Who it catches is hauled into the body and killed there. It
## takes the dead into itself and grows. The collider stays narrower than a door;
## the spine carries the body.

const SCENE_PATH := "res://enemies/overprint/overprint.tscn"
const PathFollow := preload("res://enemies/raker_path_follow.gd")
const Perception := preload("res://core/apparition_perception.gd")
const REPATH_INTERVAL := 0.25
## Distance from the actor to the leading hands at rest.
const FRONT := 1.2
## How far past a doorway the actor gets before the shoulders are through.
const SHOULDERS := 1.2
## A doorway only holds the mass when it comes out of somewhere wider.
const DOORWAY_MARGIN := 0.8
const CHARGE_SPEED := 3.0
const ARRIVED := 0.8
const STUCK_SECONDS := 0.5
## After a stall it follows the bare path for this long, and gives up after this many in a row.
const DETOUR_SECONDS := 0.8
const MAX_STALLS := 4
## Noises closer together than this belong to one runner.
const TRAIL_STEP := 4.0
## A noise elsewhere has to be this much louder in its ears to pull it off a fresh trail.
const DISTRACTION := 0.5
## How far past a doorway it runs on a guess, and the longest way to one.
const GUESS_BEYOND := 2.5
const GUESS_RANGE := 20.0
## Another noise this close to a place it found empty is the same machine.
const EMPTY_RADIUS := 1.2
const SINK_SECONDS := 3.0
## Share of the strike clip in which its arms can close on someone.
const STRIKE_HITS := Vector2(OverprintVisual.STRIKE_WIND_UP, 0.75)
## Height at which it holds a caught player's chest inside the mass.
const HOLD_HEIGHT := 1.15
## A roaming trip is at least this long, and at most this long.
const PATROL_RANGE := Vector2(8.0, 70.0)
const PATROL_TRIES := 8
const PATROL_MEMORY := 4
const REMAINS_INTERVAL := 0.2
const SENSE_INTERVAL := 0.2
## Units on the supervisor's record before it takes anyone.
const FIRST_COUNT := Vector2i(24, 41)
## A player coming in never finds it a shorter walk away than this, nor on a trip that comes
## nearer, where the bunker has the room.
const RETURN_DISTANCE := 45.0
## Remains this close to the body are drawn in.
const REMAINS_GAP := 0.8
const REMAINS_SPEED := 4.0
## Bed clearance around the actor, which sits near the front of the mass.
const BED := AABB(Vector3(-1.5, 0.3, -1.4), Vector3(3.0, 1.9, 5.2))
const TIGHT_BED := AABB(Vector3(-0.9, 0.3, -0.9), Vector3(1.8, 1.7, 3.4))

enum Phase { ASLEEP, ROUSED, HUNTING, STRIKING, SEIZING, LISTENING, GROPING, CREEPING, PATROLLING, FUSING, DROWNED }

signal phase_changed(phase: Phase)
signal doorway_entered
signal remains_claimed
signal grown

@export var settings: OverprintSettings = preload("res://enemies/overprint/overprint_settings.tres")

@onready var visual: OverprintVisual = $Visual
@onready var _body: CollisionShape3D = $CollisionShape3D
var phase := Phase.ASLEEP
var speed := 0.0
## Doorways the mass has jammed in since it was placed.
var doorways_passed := 0
## Player bodies fused into the mass since it was placed.
var bodies_joined := 0
var spine := OverprintSpine.new()
var _interior: PoiInterior
var _player: CharacterBody3D # Whoever it heard, felt or caught last.
var _anchor := Node3D.new() # Where it holds a caught player's chest.
var _focus := Node3D.new() # What they are made to look at.
var _caught_at := Vector3.ZERO
var _roaming := false
var _layout_seed := 0
var _first_count := 0
var _was_woken := false # On an earlier visit, or up from the start.
var _traces: OverprintTraces
var _visited: Array[int] = []
var _unfold := 0.0 # Seconds the body still needs to settle while it lies asleep.
var _heading := Vector3.FORWARD
var _target := Vector3.ZERO
var _target_point := Vector3.ZERO # Where the noise really was, before the navmesh.
var _heard_ago := INF
var _heard_share := INF # Distance over loudness of that noise. Less is louder.
var _heard_loudness := 1.0
var _trail := Vector3.ZERO # Which way the runner it hears is going.
var _ignored_at := Vector3.INF
var _ignored_ago := INF
var _guesses := 0
## Places it found empty, each with the seconds left before it falls for them again.
var _empty: Dictionary[Vector3, float] = {}
var _clock := 0.0
var _rouse_time := 0.0
var _searched := 0
var _strike_wait := 0.0
var _sense_wait := 0.0
var _stuck := 0.0
var _stalls := 0
var _detour := 0.0
## After a kill it hears and takes nobody until a player who revived here has had a
## moment and is out of reach.
var _fed := false
var _taking := false # The body it killed still has to come loose.
var _spared := 0.0 # Seconds since that player revived.
## Remains on their way into the mass, each with the seconds since it was claimed.
var _claimed: Dictionary[CorpseProp, float] = {}
var _remains_wait := 0.0
var _path := PackedVector3Array()
var _path_index := 0
var _repath := 0.0
var _follow := PathFollow.new()
var _doors: Array[Dictionary] = []
var _door := {}
var _door_way := Vector3.ZERO
var _rng := RandomNumberGenerator.new()
## What every look for a wall ignores: itself, the player and the furniture, which it reaches and rolls over.
var _soft: Array[RID] = []

func _ready() -> void:
	add_to_group(Groups.PURSUERS)
	spine.set_probe(collision_mask, [get_rid()])
	for node: Node3D in [_anchor, _focus]:
		node.top_level = true
		add_child(node)
	_fit_spine()
	visual.follow(spine)
	var audio := preload("res://enemies/overprint/overprint_audio.gd").new()
	audio.name = "Audio"
	add_child(audio)

func is_pursuing(player: Node3D) -> bool:
	return player == _player and phase in [Phase.HUNTING, Phase.STRIKING, Phase.SEIZING]

## Call once it stands in the interior. It falls asleep where it is. The layout seed
## picks its size, in middles between head and tail, unless one is given.
func configure(interior: PoiInterior, player: CharacterBody3D, size := -1) -> void:
	_interior = interior
	_player = player
	_heading = (-global_basis.z).slide(Vector3.UP).normalized()
	if size >= 0 or visual.animation == null: build(int(interior.layout.seed), size)
	_fit_spine()
	_ignore_furniture()
	_read_doorways()
	spine.reset(get_world_3d().direct_space_state, global_position, _heading)
	_traces = OverprintTraces.of(interior)
	_report()
	if not interior.noise.heard.is_connected(_hear):
		interior.noise.heard.connect(_hear)
		interior.noise.faint.connect(_hear)
		interior.cargo_lifted.connect(_wake_to.bind(interior.noise.rules.cargo_loudness))
		interior.floor_powered.connect(_wake_to.bind(interior.noise.rules.generator_loudness))

## Its routes still lead round the furniture, but nothing in a room can hold up a body this size.
func _ignore_furniture() -> void:
	_soft = [get_rid(), _player.get_rid()]
	var pieces: Array[RID] = []
	for piece in furniture(_interior):
		add_collision_exception_with(piece)
		pieces.append(piece.get_rid())
	_soft.append_array(pieces)
	spine.set_probe(collision_mask, [get_rid()], pieces)

static func furniture(interior: PoiInterior) -> Array[StaticBody3D]:
	var pieces: Array[StaticBody3D] = []
	for room in interior.rooms:
		var furnishings := room.get_node_or_null("Furnishings")
		if furnishings != null: pieces.append_array(furnishings.find_children("*", "StaticBody3D", true, false))
	return pieces

## Middles the one in this layout starts out with.
static func first_size(layout_seed: int, largest: int) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("overprint:size:%d" % layout_seed).hash()
	return rng.randi_range(0, largest)

## Loads and assembles the body, which the bunker does before the player is let in.
func build(layout_seed: int, size := -1) -> void:
	_layout_seed = layout_seed
	_rng.seed = ("overprint:%d" % layout_seed).hash()
	_first_count = _rng.randi_range(FIRST_COUNT.x, FIRST_COUNT.y)
	if size < 0: size = first_size(layout_seed, settings.largest_start)
	visual.configure(layout_seed, mini(size, OverprintVisual.MAX_MIDDLES))
	visual.set_joined(bodies_joined)
	visual.play(&"sleep", 0.0, 0.0)

## Has it wander from the first visit on, instead of sleeping until something wakes it.
func start_awake() -> void:
	_was_woken = true

## Hands a bunker's own Overprint its player on every visit. One that is up already
## has moved on, and is never left waiting at the door.
func bind_bunker_player(player: CharacterBody3D, interior: PoiInterior) -> void:
	configure(interior, player)
	process_mode = Node.PROCESS_MODE_INHERIT
	if not _was_woken: return
	_rng.randomize()
	var map := get_world_3d().navigation_map
	var entry := player.global_position
	var best := _walk(map, entry, global_position)
	if best < RETURN_DISTANCE:
		var rooms := range(1, interior.rooms.size())
		rooms.shuffle()
		for index: int in rooms:
			if interior.flood_in(index) != null: continue
			var spot := NavigationServer3D.map_get_closest_point(map, interior.navigation_anchor(index))
			var distance := _walk(map, entry, spot)
			if distance <= best: continue
			best = distance
			global_position = spot
			if best >= RETURN_DISTANCE: break
		reset_physics_interpolation()
		spine.reset(get_world_3d().direct_space_state, global_position, _heading)
	_patrol(entry)

## What the bunker keeps between visits.
func capture_bunker_state() -> Dictionary:
	var size := visual.middles
	var joined := bodies_joined
	# What is on its way in has been taken off the bunker's own list already.
	for remains in _claimed:
		if not is_instance_valid(remains) or remains.is_queued_for_deletion(): continue
		size += 1
		joined += int(remains.kind == "player")
	return {"seed": _layout_seed, "size": mini(size, OverprintVisual.MAX_MIDDLES), "joined": joined, "woken": _was_woken or phase != Phase.ASLEEP}

func restore_bunker_state(state: Dictionary) -> void:
	bodies_joined = state.joined
	_was_woken = state.woken
	build(state.seed, state.size)

static func valid_bunker_state(state: Variant) -> bool:
	return state is Dictionary and state.size() == 4 and state.get("seed") is int and state.get("size") is int and state.get("joined") is int \
		and state.get("woken") is bool and state.size >= 0 and state.size <= OverprintVisual.MAX_MIDDLES and state.joined >= 0

## How many units the supervisor still counts in it.
func headcount() -> int:
	return _first_count + bodies_joined

func _report() -> void:
	if _interior.facility != null: _interior.facility.report_units(0 if phase == Phase.DROWNED else headcount())

func _fit_spine() -> void:
	var solid := visual.body_end()
	spine.set_length(solid, OverprintVisual.trail_of(solid))
	_unfold = 2.0

## How far it has grown, from 0 for a head and a tail to 1.
func growth() -> float:
	return float(visual.middles) / OverprintVisual.MAX_MIDDLES

## A tuning value for its present size. The range holds the shares of the smallest and largest.
func sized(value: float, size_range: Vector2) -> float:
	return value * lerpf(size_range.x, size_range.y, growth())

func _grow() -> void:
	if not visual.grow(settings.fuse_seconds): return
	_fit_spine()
	grown.emit()

## Where the bunker's own sleeps at first. Null where the deepest floor has no room for it.
static func find_bed(interior: PoiInterior) -> Variant:
	return OverprintBed.new(interior).find()

func squeezing() -> bool:
	return not _door.is_empty()

## The place it is heading for or listening at.
func target() -> Vector3:
	return _target

func _read_doorways() -> void:
	_doors = doorways(_interior)
	spine.doorways = doorway_middles(_doors)

## Every open doorway: the middle of its threshold, the ways through and across it, half
## its width, and how wide the rooms on both sides are.
static func doorways(interior: PoiInterior) -> Array[Dictionary]:
	var doors: Array[Dictionary] = []
	for link: Dictionary in interior.layout.links:
		var a := interior.rooms[link.a]
		var b := interior.rooms[link.b]
		var socket := a.get_socket(StringName(link.sa))
		if socket == null: continue
		var pose := a.global_transform * a.socket_transform(socket)
		doors.append({"at": pose.origin, "way": -pose.basis.z.normalized(), "across": pose.basis.x.normalized(),
			"half": socket.opening.x * 0.5, "width_a": _width_across(a, pose.basis.x), "width_b": _width_across(b, pose.basis.x)})
	return doors

static func doorway_middles(doors: Array[Dictionary]) -> PackedVector3Array:
	var middles := PackedVector3Array()
	for door in doors: middles.append(door.at)
	return middles

static func _width_across(room: PoiRoom, across: Vector3) -> float:
	var local := (room.global_basis.inverse() * across).abs()
	return room.footprint.x * local.x + room.footprint.y * local.z

func _hear(at: Vector3, loudness: float) -> void:
	if phase == Phase.DROWNED or _fed or not is_instance_valid(_interior): return
	if phase == Phase.ASLEEP and _interior.noise.from_building: return
	for spot in _empty:
		if spot.distance_to(at) < EMPTY_RADIUS: return
	var map := get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(map) == 0: return
	var distance := _sound_distance(map, at, loudness * _hearing())
	if distance > loudness * _hearing(): return
	var fresh := _heard_ago < settings.trail_seconds
	var step := at - _target_point
	if not fresh or step.length() > TRAIL_STEP:
		if phase == Phase.HUNTING and step.length() > TRAIL_STEP:
			# On its way somewhere, only what sounds louder from here turns it round.
			var holds := global_position.distance_to(_target_point) / _heard_loudness
			if fresh and not _trail.is_zero_approx(): holds = minf(holds, _heard_share) * DISTRACTION
			var on_trail := fresh and not _trail.is_zero_approx()
			if distance / loudness > holds and (on_trail or not _on_the_move(at)): return
		_trail = Vector3.ZERO
	elif step.length() > 0.3:
		_trail = (_trail + step.normalized()).normalized()
	_heard_share = distance / loudness
	_heard_loudness = loudness
	_notice(at)

## Taking the jackpot or starting a generator always wakes it, wherever the two lie.
func _wake_to(at: Vector3, loudness: float) -> void:
	if phase != Phase.ASLEEP or NavigationServer3D.map_get_iteration_id(get_world_3d().navigation_map) == 0: return
	_heard_loudness = loudness
	_heard_share = global_position.distance_to(at) / _heard_loudness
	_notice(at)

## Whether a noise it was about to ignore comes from someone running, not from a machine.
func _on_the_move(at: Vector3) -> bool:
	var step := at.distance_to(_ignored_at)
	var moving := _ignored_ago < settings.trail_seconds and step > 0.3 and step <= TRAIL_STEP
	_ignored_at = at
	_ignored_ago = 0.0
	return moving

func _notice(at: Vector3) -> void:
	_guesses = 0
	var nearest := Players.nearest(Players.here(self), at)
	if nearest != null and phase != Phase.SEIZING and not _taking: _player = nearest
	_target_point = at
	_target = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, at)
	_heard_ago = 0.0
	_searched = 0
	_repath = 0.0
	_roaming = false
	match phase:
		Phase.ASLEEP: _rouse(settings.wake_seconds)
		Phase.LISTENING, Phase.GROPING, Phase.FUSING: _rouse(settings.react_seconds)
		Phase.CREEPING, Phase.PATROLLING: _enter(Phase.HUNTING)

func _hearing() -> float:
	var share := settings.hunting_hearing
	if phase == Phase.ASLEEP: share = settings.sleeping_hearing
	elif _roaming or phase in [Phase.PATROLLING, Phase.FUSING]: share = settings.hearing
	return sized(share, settings.size_hearing)

## Floors muffle a noise, but a stairwell carries it along the way up or down. Awake it
## hears through the walls of its own floor. Asleep it hears only what comes round them.
func _sound_distance(map: RID, at: Vector3, limit: float) -> float:
	var floors := absi(_interior.floor_at(at) - _interior.floor_at(global_position))
	var distance := (at - global_position).slide(Vector3.UP).length() + floors * settings.floor_muffle
	if floors == 0 and phase == Phase.ASLEEP:
		if distance > limit: return distance
		# The noise may be above the floor or on a piece of furniture.
		var foot := NavigationServer3D.map_get_closest_point(map, at)
		var way := NavigationServer3D.map_get_path(map, global_position, foot, true)
		if way.is_empty() or way[-1].distance_to(foot) > 1.0: return INF
		return maxf(distance, _length(way) + (at - foot).slide(Vector3.UP).length())
	if floors == 0 or distance <= limit: return distance
	var route := NavigationServer3D.map_get_path(map, global_position, at, true)
	if route.is_empty() or route[-1].distance_to(at) > 1.0: return distance
	return minf(distance, _length(route))

func _rouse(seconds: float) -> void:
	_rouse_time = seconds
	_enter(Phase.ROUSED)

func _enter(next: Phase) -> void:
	phase = next
	_clock = 0.0
	_stuck = 0.0
	_stalls = 0
	_detour = 0.0
	_repath = 0.0
	_path.clear()
	phase_changed.emit(next)

func _physics_process(delta: float) -> void:
	if phase == Phase.DROWNED:
		_sink(delta)
		return
	_fuse(delta)
	if not is_instance_valid(_interior): return
	_mind_players()
	if not is_instance_valid(_player) or not WorldEntities.same_world(self, _player): return
	var dead: bool = _player.is_player_dead
	if not dead and not PlayerSurvival.simulation_active(_player): return
	_clock += delta
	_heard_ago += delta
	_ignored_ago += delta
	_strike_wait = maxf(0.0, _strike_wait - delta)
	for spot: Vector3 in _empty.keys():
		_empty[spot] -= delta
		if _empty[spot] <= 0.0: _empty.erase(spot)
	match phase:
		Phase.ASLEEP: _rest(delta)
		Phase.ROUSED:
			_rest(delta)
			_turn(_route(_target, delta), delta)
			if _clock >= _rouse_time: _enter(Phase.HUNTING)
		Phase.HUNTING: _hunt(delta)
		Phase.STRIKING: _strike(delta)
		Phase.SEIZING: _seize(delta)
		Phase.LISTENING:
			_rest(delta)
			if _clock >= settings.listen_seconds:
				if _roaming: _patrol()
				else: _enter(Phase.GROPING)
		Phase.GROPING:
			_rest(delta)
			if _clock >= settings.grope_seconds: _search_on()
		Phase.CREEPING:
			if _travel(_target, settings.creep_speed, delta): _enter(Phase.LISTENING)
		Phase.PATROLLING:
			if _travel(_target, settings.patrol_speed, delta): _enter(Phase.LISTENING)
		Phase.FUSING:
			_rest(delta)
			if _taking: _take()
			elif _clock >= settings.fuse_seconds and _claimed.is_empty():
				if _fed: _patrol()
				else: _enter(Phase.LISTENING)
	_unfold = maxf(0.0, _unfold - delta)
	if phase != Phase.ASLEEP or _unfold > 0.0: spine.advance(get_world_3d().direct_space_state, global_position, _heading, delta)
	look_at(global_position + _heading)
	_pose()
	_feel_for_remains(delta)
	if _fed: _settle(dead, delta)
	elif not dead:
		_sense_player(delta)
		_feel_player()

## Once it is done with someone who died or left, whoever is nearest matters next.
func _mind_players() -> void:
	var here := Players.here(self)
	for player in here:
		if player is CollisionObject3D and player.get_rid() not in _soft: _soft.append(player.get_rid())
	var around := is_instance_valid(_player) and WorldEntities.same_world(self, _player)
	if here.is_empty() or around and (not _player.is_player_dead or _taking or phase == Phase.SEIZING): return
	_player = Players.nearest(here, global_position)
	if around: return
	_taking = false
	if phase == Phase.SEIZING: _enter(Phase.LISTENING)

func _company() -> Array[Node3D]:
	return Perception.company(self, _player).filter(func(player: Node3D) -> bool: return player.has_method("feet_position"))

func _hunt(delta: float) -> void:
	var gap := (_target_point - global_position).slide(Vector3.UP)
	if _strike_wait <= 0.0 and not squeezing() and _heard_ago < 0.6 and gap.length() < settings.strike_range \
			and absf(_target_point.y - global_position.y) < 1.0 and gap.normalized().dot(_heading) > 0.8 \
			and _remaining() < gap.length() + 1.0 and _open_between(_target_point + Vector3.UP * 0.6):
		_enter(Phase.STRIKING)
		return
	if not _travel(_target, sized(settings.top_speed, settings.size_speed), delta): return
	if _heard_ago < 0.6 and gap.length() < settings.strike_range and _open_between(_target_point + Vector3.UP * 0.6):
		_turn(gap.normalized(), delta) # Out of its way but within its reach.
		return
	if _run_on(): return
	if _guesses == 0: _empty[_target_point] = settings.machine_seconds
	_enter(Phase.LISTENING)

## Where the sound ended it does not stop: it goes through the doorway the runner was making for.
func _run_on() -> bool:
	if _trail.is_zero_approx() or _guesses >= settings.guesses: return false
	var map := get_world_3d().navigation_map
	var best := 0.0
	var chosen := {}
	for door in _doors:
		if global_position.distance_to(door.at) > GUESS_RANGE: continue
		var way: Vector3 = door.way if (global_position - door.at).dot(door.way) < 0.0 else -door.way
		var beyond := NavigationServer3D.map_get_closest_point(map, door.at + way * GUESS_BEYOND)
		var route := NavigationServer3D.map_get_path(map, global_position, beyond, true)
		if route.size() < 2 or route[-1].distance_to(beyond) > 0.5: continue
		var length := _length(route)
		if length > GUESS_RANGE: continue
		var score := (_ahead(route, 1.5) - route[0]).normalized().dot(_trail) - length / GUESS_RANGE * 0.6
		if score <= best: continue
		best = score
		chosen = {"to": beyond, "way": way}
	if chosen.is_empty(): return false
	_guesses += 1
	_target = chosen.to
	_trail = chosen.way
	_repath = 0.0
	return true

func _ahead(route: PackedVector3Array, distance: float) -> Vector3:
	for i in range(1, route.size()):
		var length := route[i - 1].distance_to(route[i])
		if length >= distance: return route[i - 1].move_toward(route[i], distance)
		distance -= length
	return route[-1]

## It lunges at what it felt or heard. Its arms can close only in the middle of the
## clip, so whoever is out of reach by then gets away.
func _strike(delta: float) -> void:
	var share := _clock / visual.clip_length(&"strike")
	if share > STRIKE_HITS.x and share - delta / visual.clip_length(&"strike") <= STRIKE_HITS.x: speed = maxf(speed, settings.lunge_speed)
	if share > STRIKE_HITS.x: speed = move_toward(speed, 0.0, settings.braking * 0.6 * delta)
	_move(_heading, delta)
	var caught := _covered_player(settings.strike_reach) if share >= STRIKE_HITS.x and share <= STRIKE_HITS.y else null
	if caught != null:
		_player = caught
		_caught_at = _player.execution_contact_position()
		_anchor.global_position = _caught_at
		_aim_hold(0.0)
		_enter(Phase.SEIZING)
		if not _player.begin_execution(self, _anchor, _focus): _kill()
	elif share >= 1.0:
		_strike_wait = settings.strike_wait
		_enter(Phase.HUNTING if _heard_ago < _clock else Phase.LISTENING)

## Hauls the caught player into the thick of the body. They die inside it.
func _seize(delta: float) -> void:
	speed = move_toward(speed, 0.0, settings.braking * delta)
	_move(_heading, delta)
	_aim_hold(minf(_clock / settings.seize_seconds, 1.0))
	if _clock >= settings.seize_seconds or not _player.is_executing(): _kill()

## Bodies that do not stop it from hauling someone in, asked by the player's hold.
func execution_passes_through() -> Array[RID]:
	return _soft

func _aim_hold(share: float) -> void:
	var into := spine.nearest(_caught_at, true) + Vector3.UP * HOLD_HEIGHT
	_anchor.global_position = _caught_at.lerp(into, share * share)
	var way := (into - _caught_at).slide(Vector3.UP)
	_focus.global_position = into + (_heading if way.length() < 0.1 else way.normalized()) * 1.5 + Vector3.UP * 0.4

func _kill() -> void:
	_player.blame("unknown") # The network has no word for it.
	_player.kill_from(_player.DeathReason.OVERPRINT, true)
	if not _player.is_player_dead:
		_strike_wait = settings.strike_wait
		_enter(Phase.LISTENING)
		return
	_fed = true
	_taking = true
	_player.recovery.remark = "Record corrected. Units on duty: %d." % (headcount() + 1)
	_enter(Phase.FUSING)

## The body can only be taken once it has come loose from the player.
func _take() -> void:
	var remains: CorpseProp = _player.release_death_corpse()
	if remains == null and _player.is_player_dead and _clock < settings.fuse_seconds: return
	_taking = false
	_claim(remains)

func _search_on() -> void:
	_searched += 1
	if _searched > settings.searches:
		_patrol()
		return
	var map := get_world_3d().navigation_map
	_target = global_position
	var remains := _nearest_remains()
	if remains != null:
		_target = NavigationServer3D.map_get_closest_point(map, remains.global_position)
		_enter(Phase.CREEPING)
		return
	for _attempt in 12:
		var wish := global_position + Vector3.FORWARD.rotated(Vector3.UP, _rng.randf() * TAU) * _rng.randf_range(0.4, 1.0) * settings.search_radius
		var point := NavigationServer3D.map_get_closest_point(map, wish)
		if absf(point.y - global_position.y) > 0.6 or point.distance_to(global_position) < 2.5: continue
		var route := NavigationServer3D.map_get_path(map, global_position, point, true)
		if route.is_empty() or route[-1].distance_to(point) > 0.5 or _length(route) > settings.search_radius * 1.6: continue
		_target = point
		break
	_enter(Phase.CREEPING)

## Once woken it never goes back to bed. It wanders from room to room and listens in each.
## A trip never comes near the place to avoid.
func _patrol(avoid := Vector3.INF) -> void:
	_roaming = true
	_searched = 0
	var map := get_world_3d().navigation_map
	for _attempt in PATROL_TRIES:
		var index := _rng.randi_range(1, _interior.rooms.size() - 1)
		if index in _visited or _interior.flood_in(index) != null: continue
		var goal := NavigationServer3D.map_get_closest_point(map, _interior.navigation_anchor(index))
		var route := NavigationServer3D.map_get_path(map, global_position, goal, true)
		if route.is_empty() or route[-1].distance_to(goal) > 0.5: continue
		var length := _length(route)
		if length < PATROL_RANGE.x or length > PATROL_RANGE.y: continue
		if avoid.is_finite() and Array(route).any(func(at: Vector3) -> bool: return _walk(map, avoid, at) < RETURN_DISTANCE): continue
		_visited.append(index)
		if _visited.size() > PATROL_MEMORY: _visited.pop_front()
		_target = goal
		_enter(Phase.PATROLLING)
		return
	_enter(Phase.LISTENING)

## Metres on foot between two places. Zero where no way leads.
func _walk(map: RID, from: Vector3, to: Vector3) -> float:
	var route := NavigationServer3D.map_get_path(map, from, to, true)
	return 0.0 if route.is_empty() or route[-1].distance_to(to) > 1.0 else _length(route)

func _length(route: PackedVector3Array) -> float:
	var total := 0.0
	for i in range(1, route.size()): total += route[i - 1].distance_to(route[i])
	return total

## Moves along the route. True once it has arrived or can get no further.
func _travel(goal: Vector3, top: float, delta: float) -> bool:
	var toward := _route(goal, delta)
	var rush := phase == Phase.HUNTING and _over_water(goal)
	if rush: toward = (goal - global_position).slide(Vector3.UP).normalized()
	var remaining := (goal - global_position).slide(Vector3.UP).length() if rush or _path.is_empty() else _remaining()
	if remaining < ARRIVED or toward.is_zero_approx(): return true
	_turn(toward, delta)
	_doorway(toward)
	if not rush: top = minf(top, sqrt(2.0 * settings.braking * maxf(0.0, remaining - ARRIVED)) + 0.6)
	if squeezing(): top = minf(top, (FRONT + SHOULDERS) / sized(settings.doorway_seconds, settings.size_doorway))
	else:
		# It comes round before it sets off again.
		var facing := _heading.dot(toward)
		top *= lerpf(settings.turning_speed, 1.0, facing) if facing > 0.0 else settings.turning_speed * (1.0 + facing)
	speed = move_toward(speed, top, (settings.acceleration if speed < top else settings.braking * (4.0 if squeezing() else 1.0)) * delta)
	var before := global_position
	_move(toward, delta)
	var gained := (global_position - before).slide(Vector3.UP).length()
	_stuck = _stuck + delta if gained < speed * delta * 0.2 else 0.0
	_detour = maxf(0.0, _detour - delta)
	if _detour <= 0.0 and _stuck <= 0.0: _stalls = 0
	if _stuck > STUCK_SECONDS:
		_stuck = 0.0
		_door = {}
		_stalls += 1
		_detour = DETOUR_SECONDS
		_repath = 0.0
		return _stalls >= MAX_STALLS
	return false

func _move(toward: Vector3, delta: float) -> void:
	velocity.x = toward.x * speed
	velocity.z = toward.z * speed
	velocity.y = -0.5 if is_on_floor() else maxf(-24.0, velocity.y - 18.0 * delta)
	move_and_slide()
	for i in get_slide_collision_count():
		var other := get_slide_collision(i).get_collider()
		if other is Monster: add_collision_exception_with(other) # It rolls over anything alive in its way.
		var body := other as RigidBody3D
		if body == null: continue
		# Loose things never stop the mass. They are thrown clear once and then ignored.
		body.apply_central_impulse((toward + Vector3.UP * 0.3) * body.mass * maxf(1.5, speed * 0.6))
		add_collision_exception_with(body)

func _rest(delta: float) -> void:
	speed = move_toward(speed, 0.0, settings.braking * delta)
	_move(_heading, delta)

func _turn(toward: Vector3, delta: float) -> void:
	if toward.is_zero_approx(): return
	var angle := _heading.signed_angle_to(toward, Vector3.UP)
	var step := settings.turn_rate * delta
	_heading = _heading.rotated(Vector3.UP, clampf(angle, -step, step)).normalized()

func _route(goal: Vector3, delta: float) -> Vector3:
	var map := get_world_3d().navigation_map
	_repath -= delta
	if _repath <= 0.0:
		_repath = REPATH_INTERVAL
		_path = NavigationServer3D.map_get_path(map, global_position, goal, true)
		_path_index = 0
	# The flight above passes over this one, so a point only counts at its own height.
	var origin := NavigationServer3D.map_get_closest_point(map, global_position)
	while _path_index < _path.size() and absf(_path[_path_index].y - global_position.y) < 1.0:
		var gap := (_path[_path_index] - global_position).slide(Vector3.UP).length()
		if gap > 0.4: break
		# Dropping a corner early would steer it straight into the door frame.
		if gap > 0.1 and _path_index + 1 < _path.size() and not _follow.clear(map, origin, origin.move_toward(_path[_path_index + 1], 1.5)): break
		_path_index += 1
	if _path_index >= _path.size(): return Vector3.ZERO
	var steered := _follow.direction(map, _path, _path_index, origin, speed) if _detour <= 0.0 else Vector3.ZERO
	return steered if not steered.is_zero_approx() else (_path[_path_index] - global_position).slide(Vector3.UP).normalized()

func _remaining() -> float:
	if _path_index >= _path.size(): return 0.0
	var total := global_position.distance_to(_path[_path_index])
	for i in range(_path_index + 1, _path.size()): total += _path[i - 1].distance_to(_path[i])
	return total

## Blind, it runs straight at a noise across deep water instead of around it.
func _over_water(goal: Vector3) -> bool:
	var flood := _interior.flood_at(global_position)
	if flood == null or not flood.pit.has_area() or not flood.contains(flood.to_local(goal)): return false
	var ignored: Array[RID] = [get_rid()]
	for player in _company(): ignored.append(player.get_rid())
	var query := PhysicsRayQueryParameters3D.create(global_position + Vector3.UP * 0.7, goal + Vector3.UP * 0.7, collision_mask, ignored)
	return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _doorway(toward: Vector3) -> void:
	if squeezing():
		var progress: float = (global_position - _door.at).dot(_door_way)
		if progress > SHOULDERS or progress < -FRONT - 1.5 or toward.dot(_door_way) < -0.3: _door = {}
		return
	for door in _doors:
		var offset: Vector3 = global_position - door.at
		if absf(offset.y) > 1.0: continue
		var way: Vector3 = door.way if toward.dot(door.way) > 0.0 else -door.way
		var progress: float = offset.dot(way)
		if progress < -FRONT or progress > 0.0 or toward.dot(way) < 0.5: continue
		var crossing := offset + toward * (-progress / toward.dot(way))
		if absf(crossing.dot(door.across)) > door.half: continue
		var leaving: float = door.width_a if way.dot(door.way) > 0.0 else door.width_b
		if leaving < door.half * 2.0 + DOORWAY_MARGIN: continue
		_door = door
		_door_way = way
		doorways_passed += 1
		_traces.mark(door)
		doorway_entered.emit()
		return

func _pose() -> void:
	match phase:
		Phase.ASLEEP: visual.play(&"sleep", 0.0, 1.2)
		Phase.ROUSED, Phase.LISTENING: visual.play(&"listen")
		Phase.FUSING: visual.play(&"seize" if _taking or not _claimed.is_empty() else &"feel", 0.0, 0.5)
		Phase.GROPING: visual.play(&"feel", 0.0, 0.5)
		Phase.STRIKING: visual.play(&"strike", 0.0, 0.08)
		Phase.SEIZING: visual.play(&"seize", 0.0, 0.15)
		_:
			if squeezing(): visual.play(&"squeeze", maxf(speed, 0.4))
			else: visual.play(&"charge" if speed > CHARGE_SPEED else &"crawl", maxf(speed, 0.4), 0.4)

func _reach() -> float:
	if squeezing(): return settings.doorway_reach
	return settings.grope_reach if phase == Phase.GROPING else 0.0

## The player revives close by, so it stays harmless for a moment and until they step clear.
func _settle(dead: bool, delta: float) -> void:
	_spared = 0.0 if dead or phase == Phase.FUSING else _spared + delta
	if _spared < settings.spare_seconds: return
	for player in _company():
		var shape: CapsuleShape3D = player.body_collision_shape.shape
		if spine.covering(player.feet_position(), shape.radius + 0.4, 0.0).is_finite(): return
	_fed = false

## However quiet, nobody stays unnoticed this close to any part of it.
func _sense_player(delta: float) -> void:
	_sense_wait -= delta
	if _sense_wait > 0.0: return
	_sense_wait = SENSE_INTERVAL
	var found := _company().filter(_senses)
	if found.is_empty(): return
	var feet: Vector3 = found[0].feet_position()
	if _heard_ago > settings.trail_seconds: _trail = Vector3.ZERO
	elif feet.distance_to(_target_point) > 0.3: _trail = (_trail + (feet - _target_point).normalized()).normalized()
	_heard_share = 0.0
	_heard_loudness = _interior.noise.rules.gunshot_loudness
	var asleep := phase == Phase.ASLEEP
	_notice(feet)
	if asleep: _enter(Phase.HUNTING)

func _senses(player: Node3D) -> bool:
	var feet: Vector3 = player.feet_position()
	var gap := feet - spine.nearest(feet)
	if absf(gap.y) > 2.0 or gap.slide(Vector3.UP).length() > (settings.sleeping_sense if phase == Phase.ASLEEP else settings.sense): return false
	return _open_between(feet + Vector3.UP * 0.6)

## Asleep or awake, it lunges at whoever its body or a searching hand touches.
func _feel_player() -> void:
	if phase in [Phase.STRIKING, Phase.SEIZING] or _strike_wait > 0.0: return
	var felt := _covered_player(_reach())
	if felt == null: return
	_player = felt
	_target_point = _player.feet_position()
	_heard_ago = 0.0
	_roaming = false
	_enter(Phase.STRIKING)

## The living player within that reach of its body, whoever it is after first.
func _covered_player(reach: float) -> CharacterBody3D:
	for player in _company():
		if not player.is_player_dead and _covers_player(reach, player): return player as CharacterBody3D
	return null

func _covers_player(reach: float, player: Node3D = _player) -> bool:
	var feet: Vector3 = player.feet_position()
	var shape: CapsuleShape3D = player.body_collision_shape.shape
	var from := spine.covering(feet, shape.radius, reach)
	if not from.is_finite(): return false
	# The walls it presses against still protect whoever is behind them.
	var query := PhysicsRayQueryParameters3D.create(from + Vector3.UP * 0.9, feet + Vector3.UP * 0.6, collision_mask, _soft)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider is RigidBody3D

func _can_take(remains: CorpseProp) -> bool:
	return remains.initialized and not remains.held and not remains.is_fixed and not remains.is_being_placed and not remains.presentation_only \
		and not remains.is_queued_for_deletion() and not is_instance_valid(remains.processing_owner)

## Anything dead that it lies against joins it. A chase never stops for one.
func _feel_for_remains(delta: float) -> void:
	_remains_wait -= delta
	if _remains_wait > 0.0: return
	_remains_wait = REMAINS_INTERVAL
	for remains in _interior.entities.get_children():
		if not remains is CorpseProp or not _can_take(remains) or not spine.covering(remains.global_position, REMAINS_GAP, _reach()).is_finite(): continue
		if not _open_between(remains.global_position + Vector3.UP * 0.4): continue
		_claim(remains)
		if phase in [Phase.LISTENING, Phase.GROPING, Phase.CREEPING, Phase.PATROLLING, Phase.FUSING]: _enter(Phase.FUSING)

func _open_between(at: Vector3) -> bool:
	var query := PhysicsRayQueryParameters3D.create(spine.nearest(at) + Vector3.UP * 0.9, at, collision_mask, _soft)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.collider is RigidBody3D

func _nearest_remains() -> CorpseProp:
	var best: CorpseProp
	var map := get_world_3d().navigation_map
	for remains in _interior.entities.get_children():
		if not remains is CorpseProp or not _can_take(remains): continue
		var distance: float = remains.global_position.distance_to(global_position)
		if distance > settings.search_radius or (best != null and distance >= best.global_position.distance_to(global_position)): continue
		var route := NavigationServer3D.map_get_path(map, global_position, remains.global_position, true)
		if route.is_empty() or route[-1].distance_to(remains.global_position) > 1.2 or _length(route) > settings.search_radius * 1.6: continue
		best = remains
	return best

func _claim(remains: CorpseProp) -> void:
	if remains == null: return
	# Claimed like an item in a recycler: nobody can pick it up or save it any more.
	remains.processing_owner = self
	remains.collision_layer = 0
	_claimed[remains] = 0.0
	remains_claimed.emit()

func _fuse(delta: float) -> void:
	for remains: CorpseProp in _claimed.keys():
		if not is_instance_valid(remains) or remains.is_queued_for_deletion():
			_claimed.erase(remains)
			continue
		if not remains.initialized: continue
		_claimed[remains] += delta
		var into := spine.nearest(remains.global_position, true) + Vector3.UP
		for bone: PhysicalBone3D in remains.bodies.values():
			bone.collision_layer = 0
			bone.collision_mask = 0
			bone.linear_velocity = ((into - bone.global_position) * 5.0).limit_length(maxf(REMAINS_SPEED, speed * 1.5))
			bone.angular_velocity *= 0.9
		# Gone once it is buried, or when something has held it back for too long.
		if remains.global_position.distance_to(into) > 0.35 and _claimed[remains] < settings.fuse_seconds: continue
		if _claimed[remains] < settings.fuse_seconds * 0.4: continue
		_claimed.erase(remains)
		if remains.kind == "player":
			bodies_joined += 1
			visual.set_joined(bodies_joined, settings.fuse_seconds)
			_report()
		_grow()
		remains.queue_free()

func _exit_tree() -> void:
	if is_instance_valid(_player): _player.cancel_execution(self, "owner_removed")
	# Whatever was halfway in goes with it.
	for remains in _claimed:
		if is_instance_valid(remains): remains.queue_free()
	_claimed.clear()

## Called by the flooded room when it goes into the deep water.
func drown() -> void:
	if phase == Phase.DROWNED: return
	if is_instance_valid(_player): _player.cancel_execution(self, "owner_drowned")
	_enter(Phase.DROWNED)
	_body.set_deferred("disabled", true)
	velocity = Vector3.ZERO
	speed = 0.0
	_report()

func _sink(delta: float) -> void:
	_clock += delta
	global_position.y -= delta * 1.6
	spine.drop(delta * 1.6)
	visual.play(&"feel")
	if _clock >= SINK_SECONDS: queue_free()
