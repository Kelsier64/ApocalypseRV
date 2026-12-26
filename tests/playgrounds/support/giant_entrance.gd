extends Node
## Brings a Slender Speaker out of fog too thick to see it: its melody and then its steps come closer, and a huge
## faint shape walks out, searching. It walks, looks and finds the player by its own rules: all this does is keep
## its patrol centred on the player while the fog hides it, and let the fog shorten its sight as it does theirs.
## Once it has found something it hunts the player to the end, because the demo ends in its hands.
## The fog hides it until close by, because from afar fifteen metres of giant look like a toy.
## Child of the giant it brings.
const FAR := 110.0 ## Metres off where it starts, so its melody has time to come closer.
const OUT_OF_SIGHT := 1.03 ## Of the fog's reach: the nearest it may start in thinner fog.
const START_TURNS: Array[float] = [20.0, 14.0, 26.0, 8.0, 32.0, 40.0, 55.0, 75.0, 100.0, 130.0, 160.0] ## Degrees beside the player's way.
const SIGHT := 0.75 ## Of the fog's reach: how far it sees. The player sees something this big from farther.
const PASS := 55.0 ## Degrees beside the player where its first patrol point should lie, so it walks past and not into them.
const LOST := 160.0 ## A player this far off has driven away. It hunts them from where it is.

enum Stage { WALK, HUNT }
var stage := Stage.WALK
var giant: SlenderSpeaker
var player: CharacterBody3D
## True while the player is indoors. It then searches where it is. A hunt never ends.
var suspended := false:
	set(value):
		if suspended == value or stage == Stage.HUNT: return
		suspended = value
		giant.home_position = giant.global_position
var _game_settings: SlenderSpeakerSettings
var _elapsed := 0.0
var _fog := 0.0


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
			entrance._fog = fog
			entrance.giant = load(SlenderSpeakerSpawns.SCENE).instantiate()
			entrance.giant.transform = container.global_transform.affine_inverse() * Transform3D(Basis.looking_at((from - place).slide(Vector3.UP).normalized()), place + Vector3.UP * 0.1)
			entrance.giant.set_giant_navigation_map(map)
			entrance._shorten_sight()
			entrance.giant._patrol_index = _first_point(entrance.giant, survivor, map, place, -side)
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
func _shorten_sight() -> void:
	_game_settings = giant.settings
	giant.settings = _game_settings.duplicate()
	giant.settings.sight_range = _fog * SIGHT


## The point of its patrol around the player to begin at: across their view, on the side it did not come from.
static func _first_point(walker: SlenderSpeaker, survivor: Node3D, map: RID, place: Vector3, side: float) -> int:
	var out := (place - survivor.global_position).slide(Vector3.UP)
	var best := 0
	var least := INF
	walker.home_position = survivor.global_position
	for index in 24:
		walker._patrol_index = index
		var point := walker._patrol_point()
		var off := absf(rad_to_deg(out.signed_angle_to(point - survivor.global_position, Vector3.UP)) * side - PASS)
		if off < least and _ground(survivor, map, point).is_finite():
			least = off
			best = index
	return best


func _physics_process(delta: float) -> void:
	if stage == Stage.HUNT: return
	_elapsed += delta
	if giant.phase != SlenderSpeaker.Phase.PATROL or gap() > LOST: _hunt()
	elif not suspended and gap() > _fog: giant.home_position = player.global_position


func _hunt() -> void:
	stage = Stage.HUNT
	giant.settings = _game_settings
	giant.quarry = player
	print("GIANT_ENTRANCE notices %.0fm away after %.0fs, %s" % [gap(), _elapsed, "in view" if shows() else "out of view"])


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
