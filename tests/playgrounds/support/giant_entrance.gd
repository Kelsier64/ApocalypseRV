extends Node
## Stages how a Slender Speaker finds the player: in fog too thick to see it, its melody and then its steps
## come closer. It passes across their way as a huge faint shape, as if it only happened by, notices them in
## mid-stride and hunts them from then on, wherever they go.
## The fog hides it until close by, because from afar fifteen metres of giant look like a toy.
## Child of the giant it leads.
const FAR := 110.0 ## Metres off where it starts, so its melody has time to come closer.
const OUT_OF_SIGHT := 1.03 ## Of the fog's reach: the nearest it may start in thinner fog.
const START_TURNS: Array[float] = [20.0, 14.0, 26.0, 8.0, 32.0, 40.0, 55.0, 75.0, 100.0, 130.0, 160.0] ## Degrees beside the player's way.
const PASS_TURNS: Array[float] = [65.0, 55.0, 45.0, 38.0, 30.0, 22.0, 12.0, 0.0] ## Degrees it crosses in front of the player on its walk.
const PASS_FROM := 45.0 ## Metres off where it turns across. Any earlier and the fog hides the pass from a player who walks on.
const HALTS: Array[float] = [20.0, 18.0, 23.0] ## Metres from the player where the walk would end.
const NOTICE := 22.0 ## It notices a player this near who has it in view.
const NEAR := 18.0 ## And one this near who does not.
const WALK_LIMIT := 40.0
const REPLAN := 15.0 ## Metres the player moves before it picks a new place to walk to.
const LOST := 160.0 ## A player this far off has driven away. It hunts them from where it is.

enum Stage { WALK, HUNT }
var stage := Stage.WALK
var giant: SlenderSpeaker
var player: CharacterBody3D
## True while the player is indoors. The walk goes on when they come out. A hunt never ends.
var suspended := false:
	set(value):
		if suspended == value or stage == Stage.HUNT: return
		suspended = value
		giant.settings.patrol_speed = 0.0 if suspended else _game_settings.patrol_speed
var _game_settings: SlenderSpeakerSettings
var _elapsed := 0.0
var _side := 1.0
var _goal := Vector3.ZERO
var _planned_from := Vector3.INF
var _passing := false


## Puts a giant far past the fog beside the player's way. Null while the ground there has not streamed in.
static func bring(container: Node3D, map: RID, survivor: CharacterBody3D, way: Vector3, fog: float) -> Node:
	var from := survivor.global_position
	way = way.slide(Vector3.UP).normalized()
	var far := maxf(FAR, fog * OUT_OF_SIGHT)
	for turn in START_TURNS:
		for side: float in [1.0, -1.0]:
			var place := _ground(survivor, map, from + way.rotated(Vector3.UP, deg_to_rad(turn * side)) * far)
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


## Its own sight carries through fog and would find the player long before they can see it.
func _blind() -> void:
	_game_settings = giant.settings
	giant.settings = _game_settings.duplicate()
	giant.settings.sight_range = 0.0


## Knowing the player ends the walk by itself: the head snaps round, the body follows and the chase is on.
func _notice() -> void:
	stage = Stage.HUNT
	giant.settings = _game_settings
	giant.quarry = player
	print("GIANT_ENTRANCE notices %.0fm away after %.0fs, %s" % [gap(), _elapsed, "in view" if shows() else "out of view"])


func _physics_process(delta: float) -> void:
	if stage == Stage.HUNT or suspended: return
	_elapsed += delta
	if not _planned_from.is_finite() or player.global_position.distance_to(_planned_from) > REPLAN or (not _passing and gap() <= PASS_FROM): _plan()
	_lead(_goal)
	var left := (_goal - giant.global_position).slide(Vector3.UP).length()
	if left < 3.0 and gap() > HALTS.max() + 3.0: # The player stopped or turned off and is not where it headed.
		_plan()
		left = INF
	if gap() <= NEAR or (gap() <= NOTICE and shows()) or left < 3.0 or _elapsed >= WALK_LIMIT or gap() > LOST: _notice()


## A patrol walks to points around its home, so the home moves until the next point is the wanted one.
func _lead(point: Vector3) -> void:
	giant.home_position += (point - giant._patrol_point()).slide(Vector3.UP)


## Straight for the player while far off. Then a place on the other side of their view, less far across the later it is chosen.
## Both are measured from where a player on the move will be by then, or it would drift out of their view.
func _plan() -> void:
	_planned_from = player.global_position
	var pace := player.velocity.slide(Vector3.UP)
	var ahead := player.global_position + pace * maxf(gap() - HALTS[0], 0.0) / (_game_settings.patrol_speed + pace.length())
	var out := (giant.global_position - ahead).slide(Vector3.UP).normalized()
	if gap() <= PASS_FROM: _passing = true
	var share := 0.0 if not _passing else clampf((gap() - HALTS[0]) / (PASS_FROM - HALTS[0]), 0.0, 1.0)
	_goal = giant.global_position.lerp(player.global_position, 0.6)
	for turn in PASS_TURNS:
		for halt in HALTS:
			var place := _ground(player, giant.giant_navigation_map, ahead + out.rotated(Vector3.UP, deg_to_rad(turn * share * _side)) * halt)
			if not place.is_finite() or not _clear(place + Vector3.UP * SlenderSpeakerSpawns.HEIGHT * 0.9): continue
			var route := NavigationServer3D.map_get_path(giant.giant_navigation_map, giant.global_position, place, true)
			if route.is_empty() or route[-1].distance_to(place) > 3.0: continue
			_goal = place
			return


func gap() -> float:
	return (giant.global_position - player.global_position).slide(Vector3.UP).length()


## Its chest is on the screen with nothing solid in between. This close the head can be above the screen.
func shows() -> bool:
	var chest := giant.global_position + Vector3.UP * SlenderSpeakerSpawns.HEIGHT * 0.6
	return player.get_viewport().get_camera_3d().is_position_in_frustum(chest) and _clear(chest)


func _clear(point: Vector3) -> bool:
	var camera := player.get_viewport().get_camera_3d()
	var query := PhysicsRayQueryParameters3D.create(camera.global_position, point, 1, [player.get_rid()])
	var hit := player.get_world_3d().direct_space_state.intersect_ray(query)
	# From the driver's seat it is seen through the windshield.
	return hit.is_empty() or hit.collider == giant or RVConnection.is_rv(RVConnection.resolve(hit.collider))
