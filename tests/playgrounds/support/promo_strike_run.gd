extends Node3D
## A dispatcher carries their own body down a road while the strike walks after them. The rounds follow the
## cue sheet, fall slower than in play so the eye catches them, and hurt nobody.

const SEED := 42
const HOUR := 8.4 ## The low sun stands behind the camera that backs away.
const SKY := Vector3(0.8, 0, 0)
const AIR := 420.0
const RADIUS := 3
const LENGTH := 190.0 ## Metres of straight road.
const PREROLL := 1.5 ## Seconds of running before the first frame.
const FALL := 0.4 ## Speed of a falling round against play.
const WHISTLE := 1.8 ## Seconds of falling sound before a hit.
const RUNNER := preload("res://player/player.gd").SPRINT_SPEED
const CORPSE := preload("res://props/corpse.tscn")
const INCOMING := preload("res://assets/audio/strike/incoming.wav")
## Second it starts and the angle.
const ANGLES := [[0.0, "front"], [5.0, "side"], [8.2, "eyes"], [10.7, "dud"]]
## Second of the hit, metres ahead of the runner and to the right of the road's middle.
const ROUNDS := [[0.8, -30.0, -4.0], [1.6, -22.0, 4.5], [2.4, -17.0, -1.0], [3.2, -13.0, 5.0], [3.9, -10.0, -5.0], [4.6, -8.0, 3.5],
	[5.5, -11.0, -4.0], [6.1, -9.0, 3.0], [6.7, -8.0, -5.5], [7.3, -7.0, 4.0], [7.9, -6.5, -4.0], [9.0, 14.0, 0.5], [10.2, -12.0, 4.5], [11.4, 2.6, 0.3]]
const DUD := 11.4 ## The one that does not go off.
const STARE := 1.7 ## Seconds the runner stands before it.
const LAST := 15.0 ## The hit that ends the shot.
const SILENCE := 1.6 ## Seconds of black after it.
## Second and metres right of the middle the runner heads for.
const LANES := [[0.0, 0.0], [8.9, 0.0], [9.1, -4.6], [10.5, 0.0], [DUD + STARE, -1.8]]

var stage: Node
var road: OpenRoad
var start := 0.0 ## Metres along the road at the first frame.
var along := 0.0
var time := -PREROLL
var rounds: Array[StrikeImpact] = []
var running := false
var _next := 0
var _whistles: Array[Dictionary] = []
var _eye := Vector3.ZERO
var _angle := ""
var _shake := 0.0


func film() -> void:
	var field := WorldField.new(SEED, WorldProfile.new())
	_find_road(field)
	along = start - PREROLL * RUNNER
	await stage.build_set(SEED, _place(along + LENGTH * 0.5, 0.0), AIR, RADIUS, HOUR, SKY)
	var player: CharacterBody3D = stage.player
	var rv: Chassis = stage.rv
	rv.get_parent().transform = Transform3D.IDENTITY
	rv.global_transform = _place(start + LENGTH - 30.0, 3.0).translated_local(Vector3(0, 1.7, 0))
	rv.freeze = false
	rv.handbrake = true
	rv.headlights_requested = true
	player.global_transform = _place(along, 0.0).translated_local(Vector3(0, 0.3, 0))
	player.reset_physics_interpolation()
	player.process_mode = Node.PROCESS_MODE_INHERIT
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var corpse: CorpseProp = CORPSE.instantiate()
	corpse.kind = "player"
	corpse.item_name = "Player remains"
	WorldEntities.get_container(player).add_child(corpse)
	corpse.global_position = player.global_position - player.global_basis.z * 1.2 + Vector3.UP
	for tick in 60: await get_tree().physics_frame
	corpse.interact(player)
	for tick in 60: await get_tree().physics_frame
	if not player.held_item_node is CorpseProp: push_error("The runner did not pick up the body")
	running = true
	while time < 0.0: await get_tree().process_frame
	stage.action()
	while time < LAST: await get_tree().process_frame
	stage.fade_out()
	while time < LAST + SILENCE: await get_tree().process_frame
	stage.cut()
	running = false
	for move in ["move_forward", "sprint"]: Input.action_release(move)


## The straightest and flattest stretch of trunk road near the opening.
func _find_road(field: WorldField) -> void:
	var least := INF
	for link: OpenRoad in field.locations.roads_in(Rect2(-2400, -2400, 4800, 4800)):
		if link.kind != OpenRoad.Kind.TRUNK: continue
		var s := 60.0
		while s < link.along[-1] - LENGTH - 60.0:
			if link.clear_of_crossings(s + LENGTH * 0.5, LENGTH * 0.5):
				var here := link.pose_at(s)
				var bend := 0.0
				for step in range(20, int(LENGTH), 20):
					var there := link.pose_at(s + step)
					bend += here.basis.z.angle_to(there.basis.z) * 8.0 + absf(there.origin.y - here.origin.y) * 0.2
				if bend < least:
					least = bend
					road = link
					start = s + 15.0
			s += 20.0
	print("PROMO_ROAD start=%.0f bend=%.2f" % [start, least])


## A pose on the road, facing along it: metres along, metres right of the middle.
func _place(s: float, side: float) -> Transform3D:
	return road.pose_at(s).translated_local(Vector3(side, 0, 0))


func _on_ground(s: float, side: float, up: float) -> Vector3:
	var at := _place(s, side).origin
	return Vector3(at.x, stage.ground(at.x, at.z)[0] + up, at.z)


func _lane() -> float:
	var lane := 0.0
	for row: Array in LANES:
		if time >= row[0]: lane = row[1]
	return lane


func _physics_process(delta: float) -> void:
	if not running: return
	time += delta
	var player: CharacterBody3D = stage.player
	along -= (road.pose_at(along).affine_inverse() * player.global_position).z
	player.current_stamina = player.MAX_STAMINA
	player.current_player_health = player.max_player_health
	var aim := _place(along + 7.0, _lane()).origin - player.global_position
	var staring := time >= DUD - 0.05 and time < DUD + STARE
	if staring: aim = _on_ground(along + 3.0, 0.3, 0.0) - player.global_position
	player.rotation.y = lerp_angle(player.rotation.y, atan2(-aim.x, -aim.z), 1.0 - exp(-9.0 * delta))
	player.camera.rotation.x = lerpf(player.camera.rotation.x, -0.35 if staring else -0.03, 1.0 - exp(-6.0 * delta))
	for move in ["move_forward", "sprint"]:
		if staring: Input.action_release(move)
		else: Input.action_press(move)
	while _next < ROUNDS.size() + 1 and time >= _hit(_next)[0] - WHISTLE: _send(_hit(_next))


func _hit(index: int) -> Array:
	return ROUNDS[index] if index < ROUNDS.size() else [LAST, 1.5, 0.5]


## The runner's speed is known, so a round can be laid for where they will be.
func _send(row: Array) -> void:
	_next += 1
	var left: float = row[0] - time
	var held := maxf(0.0, minf(row[0], DUD + STARE) - maxf(time, DUD)) if row[0] > DUD else 0.0
	var at := _place(along + (left - held) * RUNNER + row[1], row[2]).origin
	var height: float = stage.ground(at.x, at.z)[0]
	var item := StrikeImpact.new()
	add_child(item)
	var paved := OpenRoad.contact(stage.generator.field.road_query(at.x, at.z), height) == OpenRoad.Contact.ASPHALT
	item.setup(_next, Vector2(at.x, at.z), paved, row[0] == DUD, stage.ground, StrikeImpact.SEEN + (left - StrikeImpact.SEEN / FALL))
	rounds.append(item)
	var voice := AudioStreamPlayer3D.new()
	voice.stream = INCOMING
	voice.attenuation_filter_cutoff_hz = 20500.0
	voice.unit_size = 18.0
	voice.volume_db = -6.0
	add_child(voice)
	voice.global_position = Vector3(at.x, height + 6.0, at.z)
	voice.play(maxf(0.0, INCOMING.get_length() - left))
	_whistles.append({"voice": voice, "hit": row[0]})


func _process(delta: float) -> void:
	if not running: return
	for item in rounds:
		var before := item.time
		var falling := before >= -StrikeImpact.SEEN and before < 0.0
		item.advance(delta * FALL if falling else delta)
		if before < 0.0 and item.time >= 0.0:
			_shake = maxf(_shake, (0.3 if item.dud else 1.0) * clampf(1.2 - _camera().global_position.distance_to(item.crater.global_position) / 45.0, 0.0, 1.0))
	for entry in _whistles:
		if time >= entry.hit and entry.voice.playing: entry.voice.stop()
	_shake *= exp(-3.2 * delta)
	_point_camera(delta)


func _camera() -> Camera3D:
	return get_viewport().get_camera_3d()


func _point_camera(delta: float) -> void:
	var wanted: String = stage.angle
	if wanted.is_empty():
		for row: Array in ANGLES:
			if time >= row[0]: wanted = row[1]
	var fresh := wanted != _angle
	_angle = wanted
	var camera: Camera3D = stage.camera
	var player: CharacterBody3D = stage.player
	var chest := player.global_position + Vector3.UP * 1.05
	if wanted == "eyes":
		if fresh: player.camera.make_current()
		return
	if fresh: camera.make_current()
	var eye := Vector3.ZERO
	var target := chest
	match wanted:
		"front":
			# Backing away ahead of the runner, far enough to the side to tell the two bodies apart.
			camera.fov = 44.0
			eye = _on_ground(along + lerpf(5.6, 4.2, clampf(time / 5.0, 0.0, 1.0)), 3.3, 0.8)
			target = chest + road.pose_at(along).basis.z * 0.8 + Vector3.UP * 0.35
		"side":
			camera.fov = 52.0
			eye = _on_ground(along + 1.0, -13.0, 1.6)
			eye.y = maxf(eye.y, _place(along, 0.0).origin.y + 2.2)
			target = chest + road.pose_at(along).basis.z * 3.5 + Vector3.UP * 1.6
		"dud":
			# From the roadside, with the runner on one side of the round and nothing between them.
			camera.fov = 46.0
			if fresh: _eye = _on_ground(along + (DUD - time) * RUNNER + 2.4, 7.0, 1.4)
			eye = _eye
			target = chest - road.pose_at(along).basis.z * 1.3 + Vector3.UP * 0.2
	var noise := Vector3(sin(time * 71.0), sin(time * 83.0 + 1.0), sin(time * 59.0 + 2.0)) * _shake
	camera.global_position = eye + noise * 0.12
	camera.look_at(target + noise * 0.25)
