extends Node
## Stages how a Slender Speaker finds the player: it waits past the fog, walks out of it on a slant across
## their way without a glance at them, stops close by, turns only its head, stares, and then hunts.
## So it never runs in from afar, where fifteen metres of giant look like a toy. Child of the giant it leads.
const FAR := 1.03 ## Of the fog's reach: where it waits, just out of sight.
const START_TURNS: Array[float] = [20.0, 14.0, 26.0, 8.0, 32.0, 40.0, 55.0, 75.0, 100.0, 130.0, 160.0] ## Degrees beside the player's way.
const PASS_TURNS: Array[float] = [45.0, 38.0, 52.0, 30.0, 22.0, 12.0, 0.0] ## Degrees it crosses in front of the player on its walk.
const HALTS: Array[float] = [35.0, 32.0, 39.0] ## Metres from the player where the walk ends.
const NOTICE := 31.0 ## A player this near is noticed at once.
const VIEW := 35.0 ## Degrees off the middle of the view at which it starts to walk.
const NEAR := 90.0 ## A player this near sets it walking, faced or not.
const PATIENCE := 15.0 ## Seconds it waits to be faced.
const WALK_LIMIT := 40.0
const REPLAN := 15.0 ## Metres the player moves before it picks a new place to stop.
const SETTLE := 1.2
const UNSEEN := 8.0 ## Seconds it stands there for a player who looks elsewhere.
const HEAD_DEGREES := 40.0 ## Per second. The game's own pace snaps round in half a second.
const BODY_DEGREES := 30.0 ## Per second, only for a player the head alone cannot reach.
const STARE := 1.5
const CLOSE := 20.0 ## A player who runs right up to it gets no long stare.
const LOST := 160.0 ## A player this far off has driven away. It hunts them from where it is.

enum Stage { WAIT, WALK, STOP, LOOK, HUNT }
var stage := Stage.WAIT
var giant: SlenderSpeaker
var player: CharacterBody3D
## True while the player is indoors. It starts over when they come out.
var suspended := false:
	set(value):
		if suspended == value or stage == Stage.HUNT: return
		suspended = value
		if stage == Stage.LOOK: giant._set_phase(SlenderSpeaker.Phase.PATROL)
		_enter(Stage.WAIT)
var _game_settings: SlenderSpeakerSettings
var _elapsed := 0.0
var _stared := 0.0
var _head := 0.0
var _side := 1.0
var _goal := Vector3.ZERO
var _planned_from := Vector3.ZERO
var _first_gap := 1.0


## Puts a giant past the fog beside the player's way. Null while the ground there has not streamed in.
static func bring(container: Node3D, map: RID, survivor: CharacterBody3D, way: Vector3, fog: float) -> Node:
	var from := survivor.global_position
	way = way.slide(Vector3.UP).normalized()
	for turn in START_TURNS:
		for side: float in [1.0, -1.0]:
			var place := _ground(survivor, map, from + way.rotated(Vector3.UP, deg_to_rad(turn * side)) * fog * FAR)
			if not place.is_finite() or place.distance_to(from) < fog: continue
			var route := NavigationServer3D.map_get_path(map, place, from, true)
			if route.is_empty() or route[-1].distance_to(from) > 12.0: continue
			var entrance := new()
			entrance.name = "Entrance"
			entrance.player = survivor
			entrance._side = -side
			entrance.giant = load(SlenderSpeakerSpawns.SCENE).instantiate()
			entrance.giant.transform = container.global_transform.affine_inverse() * Transform3D(Basis.looking_at((from - place).slide(Vector3.UP).normalized()), place + Vector3.UP * 0.1)
			entrance.giant.set_giant_navigation_map(map)
			entrance._blind()
			entrance.giant.add_child(entrance)
			container.add_child(entrance.giant)
			return entrance
	return null


## Standing room for the giant near a point, or INF.
static func _ground(survivor: Node3D, map: RID, wanted: Vector3) -> Vector3:
	var point := NavigationServer3D.map_get_closest_point(map, wanted)
	if (point - wanted).slide(Vector3.UP).length() > 6.0: return Vector3.INF
	var space := survivor.get_world_3d().direct_space_state
	var ground := space.intersect_ray(PhysicsRayQueryParameters3D.create(point + Vector3.UP * 4.0, point - Vector3.UP * 4.0, 1))
	if ground.is_empty(): return Vector3.INF
	var body := PhysicsShapeQueryParameters3D.new()
	body.shape = CapsuleShape3D.new()
	body.shape.height = SlenderSpeakerSpawns.HEIGHT
	body.shape.radius = SlenderSpeakerSpawns.RADIUS
	body.transform.origin = ground.position + Vector3.UP * (SlenderSpeakerSpawns.HEIGHT * 0.5 + 0.2)
	body.collision_mask = 1
	return ground.position if space.intersect_shape(body, 1).is_empty() else Vector3.INF


func _init() -> void:
	process_physics_priority = -1 # Before the giant reads where to go.


## Its own sight carries through fog and would find the player far too early.
func _blind() -> void:
	_game_settings = giant.settings
	giant.settings = _game_settings.duplicate()
	giant.settings.sight_range = 0.0
	giant.settings.edge_watch_seconds = INF
	giant.settings.head_turn_degrees = HEAD_DEGREES


func _enter(next: Stage) -> void:
	stage = next
	_elapsed = 0.0
	giant.settings.patrol_speed = _game_settings.patrol_speed if stage == Stage.WALK else 0.0
	match stage:
		Stage.WALK:
			_first_gap = maxf(gap(), HALTS[0] + 1.0)
			_plan()
		Stage.LOOK:
			_stared = 0.0
			_head = 0.0
			giant.last_seen_position = _contact()
			giant.settings.near_turn_degrees = BODY_DEGREES if _bearing() > giant.settings.head_yaw_degrees else 0.0
			giant._set_phase(SlenderSpeaker.Phase.WATCH)
		Stage.HUNT:
			giant.settings = _game_settings
			giant.quarry = player # Seeing them ends the watch.
			get_node("/root/Sfx").accent(&"chase", giant)
	print("GIANT_ENTRANCE %s %.0fm %s" % [Stage.keys()[stage], gap(), "in view" if shows() else "out of view"])


func _physics_process(delta: float) -> void:
	if stage == Stage.HUNT or suspended: return
	_elapsed += delta
	if gap() > LOST:
		_enter(Stage.HUNT)
		return
	match stage:
		Stage.WAIT:
			_lead(giant.global_position)
			if _elapsed >= PATIENCE or _faced() or gap() < NEAR: _enter(Stage.WALK)
		Stage.WALK:
			if player.global_position.distance_to(_planned_from) > REPLAN: _plan()
			_lead(_goal)
			var left := (_goal - giant.global_position).slide(Vector3.UP).length()
			if gap() <= NOTICE or left < 3.0 or _elapsed >= WALK_LIMIT: _enter(Stage.STOP)
		Stage.STOP:
			_lead(_goal)
			if gap() < CLOSE or (_elapsed >= SETTLE and (shows() or gap() < NOTICE or _elapsed >= UNSEEN)): _enter(Stage.LOOK)
		Stage.LOOK:
			giant.last_seen_position = _contact()
			var head: float = giant._head_look.yaw
			if _elapsed > 0.3 and absf(head - _head) < deg_to_rad(HEAD_DEGREES) * delta * 0.5: _stared += delta
			_head = head
			if _stared >= STARE or _elapsed >= 6.0 or (gap() < CLOSE and _elapsed >= 0.8): _enter(Stage.HUNT)


## A patrol walks to points around its home, so the home moves until the next point is the wanted one.
func _lead(point: Vector3) -> void:
	giant.home_position += (point - giant._patrol_point()).slide(Vector3.UP)


## A place on the other side of the player's view, less far across the later it is chosen.
func _plan() -> void:
	_planned_from = player.global_position
	var out := (giant.global_position - player.global_position).slide(Vector3.UP).normalized()
	var share := clampf((gap() - HALTS[0]) / (_first_gap - HALTS[0]), 0.0, 1.0)
	_goal = giant.global_position.lerp(player.global_position, 0.6)
	for turn in PASS_TURNS:
		for halt in HALTS:
			var place := _ground(player, giant.giant_navigation_map, player.global_position + out.rotated(Vector3.UP, deg_to_rad(turn * share * _side)) * halt)
			if not place.is_finite() or not _clear(place + Vector3.UP * SlenderSpeakerSpawns.HEIGHT * 0.9): continue
			var route := NavigationServer3D.map_get_path(giant.giant_navigation_map, giant.global_position, place, true)
			if route.is_empty() or route[-1].distance_to(place) > 3.0: continue
			_goal = place
			return


func gap() -> float:
	return (giant.global_position - player.global_position).slide(Vector3.UP).length()


func _contact() -> Vector3:
	return player.global_position + Vector3.UP


## Degrees between its body and the player.
func _bearing() -> float:
	return rad_to_deg((-giant.global_basis.z).slide(Vector3.UP).angle_to((player.global_position - giant.global_position).slide(Vector3.UP)))


func _faced() -> bool:
	var camera := player.get_viewport().get_camera_3d()
	var out := (giant.global_position - camera.global_position).slide(Vector3.UP)
	return rad_to_deg((-camera.global_basis.z).slide(Vector3.UP).angle_to(out)) < VIEW


## Its head and chest are on the screen with nothing solid in between.
func shows() -> bool:
	var camera := player.get_viewport().get_camera_3d()
	for height: float in [0.9, 0.6]:
		var part := giant.global_position + Vector3.UP * SlenderSpeakerSpawns.HEIGHT * height
		if not camera.is_position_in_frustum(part) or not _clear(part): return false
	return true


func _clear(point: Vector3) -> bool:
	var camera := player.get_viewport().get_camera_3d()
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	# From the driver's seat it is seen through the windshield.
	return hit.is_empty() or hit.collider == giant or RVConnection.is_rv(RVConnection.resolve(hit.collider))
