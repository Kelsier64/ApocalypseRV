extends "res://world/world_base.gd"
## Production scene replay. F6: exterior -> real E -> walk connector -> real E exit.
var running := false
var status: Label
const OPEN_SITES = preload("res://tests/support/open_sites.gd")
var site: Dictionary

func _enter_tree() -> void:
	super._enter_tree()
	var profile := WorldProfile.new()
	var field := WorldField.new($WorldGenerator.world_seed, profile)
	site = OPEN_SITES.bunker(field)
	if site.is_empty():
		push_error("No seeded bunker entrance near the opening")
		return
	$WorldGenerator.profile = profile
	$WorldGenerator.restore_keys.assign(ChunkLayout.new().covering(site.bounds.grow(60.0), profile))
	$Player.transform = site.building * Transform3D(Basis.IDENTITY, Vector3(0, 0.3, 14))
	$NewRv/Chassis.transform = OPEN_SITES.approach(field, site, 35.0)
	$NewRv/Chassis.position.y += 1.8

## The loaded entrance of the chosen bunker, or null when its chunk has none.
func _entrance() -> Node3D:
	if site.is_empty(): return null
	for building: Node3D in get_tree().get_nodes_in_group("poi_entrances"):
		if building.global_position.distance_to(site.building.origin) < 2.0: return building
	return null

func _ready() -> void:
	super._ready()
	var layer := CanvasLayer.new()
	layer.layer = 30
	add_child(layer)
	status = Label.new()
	status.position = Vector2(24, 64)
	status.add_theme_font_size_override("font_size", 20)
	status.text = "F6: production POI round trip replay"
	layer.add_child(status)
	if "--replay" in OS.get_cmdline_user_args():
		_replay.call_deferred()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F6 and not running:
		_replay()
	if event is InputEventKey and event.pressed and event.keycode == KEY_F7 and not running:
		_inspect_entrance()
	if event is InputEventKey and event.pressed and event.keycode == KEY_F8:
		get_viewport().get_texture().get_image().save_png("res://.godot/bunker-exterior.png")

func _inspect_entrance() -> void:
	if not $PoiInstances.active_id.is_empty(): return
	await wait_for_play()
	var building := _entrance()
	if building != null:
		var player := get_node("Player") as Node3D
		player.complete_world_transition(building.global_transform * Transform3D(Basis.IDENTITY, Vector3(6,0.05,14)))
		player.look_at(Vector3(building.global_position.x, player.global_position.y, building.global_position.z))
		player.camera.look_at(building.global_position + Vector3.UP * 2.5)
		status.text = "BUNKER exterior / F6 round trip / F8 capture"

func _frames(count: int) -> void:
	for i in range(count):
		await get_tree().physics_frame

func _press_e() -> void:
	await _frames(20)
	Input.action_press("interact")
	await _frames(15)
	Input.action_release("interact")

func _replay() -> void:
	if running or not $PoiInstances.active_id.is_empty():
		return
	running = true
	var player = get_node("Player")
	await wait_for_play()
	var building := _entrance()
	if building == null:
		_finish(false, "no bunker entrance loaded")
		return
	player.global_transform = building.get_node("ReturnPoint").global_transform
	player.global_basis = building.global_basis
	player.camera.rotation = Vector3.ZERO
	player.velocity = Vector3.ZERO
	status.text = "REPLAY / exterior door"
	await _press_e()
	while $PoiInstances.busy:
		await get_tree().process_frame
	if $PoiInstances.interior == null:
		_finish(false, "exterior E did not enter")
		return
	status.text = "REPLAY / walking authored room + connector"
	var inside: PoiInterior = $PoiInstances.interior
	var walker = preload("res://tests/playgrounds/bunker_replay.gd").new()
	walker.interior = inside
	walker.player = player
	var neighbor: int = inside.layout.edges[0].y
	var okay: bool = await walker.route(inside.navigation_anchor(neighbor))
	okay = await walker.route(inside.spawn_transform().origin) and okay
	player.rotation.y = PI
	status.text = "REPLAY / exit door"
	await _press_e()
	while $PoiInstances.busy:
		await get_tree().process_frame
	okay = okay and $PoiInstances.active_id.is_empty()
	_finish(okay, "entered, walked connector, returned to highway" if okay else "production POI replay")

## A `--replay` run closes the game with the result; an F6 run stays open.
func _finish(okay: bool, detail: String) -> void:
	status.text = ("PASS / " if okay else "FAIL / ") + detail
	print(status.text)
	if not okay: push_error("FAIL: " + detail)
	running = false
	if "--replay" in OS.get_cmdline_user_args(): get_tree().quit(0 if okay else 1)

func _exit_tree() -> void:
	Input.action_release("move_forward")
	Input.action_release("interact")
