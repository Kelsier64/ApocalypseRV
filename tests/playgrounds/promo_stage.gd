extends Node3D
## Films promotional shots of the production world without HUD. scripts/agent/promo-video.py runs it
## under the movie writer and keeps the frames between action() and cut(), listed in the --cuts file.
## A shot may bend the rules of play, but only in this scene.

const WAIT := preload("res://tests/support/test_wait.gd")
const WORLD := preload("res://world/test_world.tscn")
const SHOTS := {"strike-run": preload("res://tests/playgrounds/support/promo_strike_run.gd"),
	"station-tour": preload("res://tests/playgrounds/support/promo_station_tour.gd")}
const STARTER_PROPS := ["OilBarrel", "Scrap", "Scrap2", "Scrap3", "GasolineCan", "SpareBattery", "Flashlight"]
## The same picture on every machine, whatever the player's own settings are.
const CLEAN := {"render_mode": 1, "render_scale": 1.0, "aa": 3, "shadow_quality": 3, "fog_quality": 3}

var camera := Camera3D.new()
var world: Node3D
var generator: WorldGenerator
var clock: WorldClock
var player: CharacterBody3D
var rv: Chassis
## Holds one angle of a shot that cuts between several.
var angle := ""
var _ranges: Array[PackedInt64Array] = []
var _cuts := ""
var _first := -1
var _size := Vector2i(1280, 720)
var _black := ColorRect.new()


## The movie writer takes its size from the project settings once the scene stands but before it is ready.
func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		if not argument.begins_with("--size="): continue
		_size = Vector2i(int(argument.get_slice("=", 1).get_slice("x", 0)), int(argument.get_slice("x", 1)))
		ProjectSettings.set_setting("display/window/size/window_width_override", _size.x)
		ProjectSettings.set_setting("display/window/size/window_height_override", _size.y)


func _ready() -> void:
	# The picture has that size too, whatever the window's is.
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
	get_window().content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	get_window().content_scale_size = _size
	get_window().title = "ApocalypseRV - Promo stage"
	var title := "strike-run"
	var look := "clean"
	for argument in OS.get_cmdline_user_args():
		var value := argument.get_slice("=", 1)
		if argument.begins_with("--shot="): title = value
		elif argument.begins_with("--look="): look = value
		elif argument.begins_with("--angle="): angle = value
		elif argument.begins_with("--cuts="): _cuts = argument.trim_prefix("--cuts=")
	for key: String in GameSettings.DEFAULTS:
		if key not in ["window_mode", "vsync", "max_fps"]: GameSettings.set_setting(key, GameSettings.DEFAULTS[key], false)
	if look == "clean":
		for key: String in CLEAN: GameSettings.set_setting(key, CLEAN[key], false)
	add_child(camera)
	camera.make_current()
	var layer := CanvasLayer.new()
	layer.layer = 100
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.color = Color.BLACK
	layer.add_child(_black)
	add_child(layer)
	RenderingServer.frame_pre_draw.connect(_hide_hud)
	if not SHOTS.has(title):
		push_error("No shot named " + title)
		get_tree().quit(1)
		return
	var shot: Node = SHOTS[title].new()
	shot.stage = self
	add_child(shot)
	await shot.film()
	if not _cuts.is_empty(): FileAccess.open(_cuts, FileAccess.WRITE).store_string(JSON.stringify(_ranges))
	print("PROMO_DONE ", _ranges)
	strike_set()
	# Quitting in the frame that frees a world hung the process.
	for frame in 30: await get_tree().process_frame
	get_tree().quit()


## Loads the generated world around `at`, with nobody but the player and the RV in it, both put at that
## point. `air` is how far the view reaches and `radius` how many tiles around stand.
func build_set(world_seed: int, at: Transform3D, air: float, radius: int, hour: float, conditions: Vector3) -> void:
	strike_set()
	world = WORLD.instantiate()
	world.set_script(null)
	for prop: String in STARTER_PROPS: world.get_node(prop).free()
	generator = world.get_node("WorldGenerator")
	generator.world_seed = world_seed
	generator.profile = WorldProfile.new()
	generator.profile.stream_radius = radius
	generator.restoring_entities = true # No random actors.
	var layout := ChunkLayout.new()
	generator.restore_keys.assign(layout.window(layout.at(at.origin, generator.profile), generator.profile))
	clock = world.get_node("WorldClock")
	clock.running = false
	clock.weather_running = false
	var look: WorldAtmosphereProfile = clock.atmosphere.duplicate()
	look.landscape_end = air
	look.stream_reveal_speed = 100000.0 # The set stands before the first frame.
	clock.atmosphere = look
	player = world.get_node("Player")
	player.transform = at
	player.process_mode = Node.PROCESS_MODE_DISABLED
	var shell: Node3D = world.get_node("NewRv")
	shell.transform = at.translated_local(Vector3(0, 1.8, 0))
	rv = shell.get_node("Chassis")
	rv.freeze = true
	add_child(world)
	clock.set_time(1, hour)
	clock.weather.set_weather(conditions, true)
	camera.cull_mask = (player.camera.cull_mask | PlayerModelVisual.FULL_BODY_LAYER) & ~PlayerModelVisual.LOCAL_VIEW_LAYER
	camera.far = 2000.0
	camera.make_current()
	var ready := await WAIT.until(get_tree(), func() -> bool:
		return generator.restore_keys.all(func(key: Vector2i): return generator.active_chunks.any(func(entry): return entry.key == key)))
	if not ready: push_error("The set did not load")


func strike_set() -> void:
	if world != null: world.free()
	world = null


## [height, normal] of the generated ground.
func ground(x: float, z: float) -> Array:
	for entry in generator.active_chunks:
		var grid: TerrainGrid = entry.node.grid
		if grid and grid.probe(x, z): return [grid.height, grid.normal]
	return [generator.field.height_at(x, z), Vector3.UP]


func action() -> void:
	_black.hide()
	_first = Engine.get_frames_drawn()


func cut() -> void:
	_ranges.append(PackedInt64Array([_first, Engine.get_frames_drawn()]))
	_black.show()


## Black picture while the sound goes on. It belongs to the shot.
func fade_out() -> void:
	_black.show()


## Only the shot's own frame, the scene filter and the picture grade remain. HUD parts show themselves again.
func _hide_hud() -> void:
	if world == null: return
	for layer in world.find_children("*", "CanvasLayer", true, false): layer.visible = false
