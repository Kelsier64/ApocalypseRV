extends Node3D
## Real-time production print presentation on a frozen bench, without consuming materials.
var station: CraftingStation
var player: CharacterBody3D
var controls := PlaygroundControls.new()
var recipe: RecipeDefinition
var elapsed := 0.0
var paused := false
var active := false
var angle := -.6
var capturing := false
var crouching := false

func _ready() -> void:
	get_window().title = "Fabricator"
	PlaygroundStage.flat_lot(self, Vector2(30, 30))
	station = preload("res://equipment/crafting_station.tscn").instantiate()
	station.freeze = true
	add_child(station)
	add_child(controls)
	var names := PackedStringArray()
	for item in RecipeCatalog.all(): names.append(item.display_name)
	recipe = RecipeCatalog.find(PlaygroundControls.scenario("Player Body"))
	if recipe == null: recipe = RecipeCatalog.find("printed_player")
	print("PLAYGROUND scenario=%s" % recipe.display_name)
	crouching = "--crouch" in OS.get_cmdline_user_args()
	controls.choice("Print recipe", names, names.find(recipe.display_name), _select)
	controls.buttons([["Replay", _start], ["Cancel", _cancel]])
	controls.toggle("Pause print", false, func(on: bool): paused = on)
	controls.toggle("Crouched body", crouching, func(on: bool): crouching = on; _start())
	controls.buttons([["View left", _orbit.bind(-.5)], ["View right", _orbit.bind(.5)]])
	controls.readout("Job", func(): return "%s   %d%%" % [recipe.display_name, roundi(station.print_visual.progress * 100)])
	controls.note("The bench previews each recipe at its production duration. Walk around it to hear each axis.")
	capturing = "--capture" in OS.get_cmdline_user_args()
	if capturing:
		_capture.call_deferred()
	else:
		player = PlaygroundStage.player(self, Vector3.ZERO)
		_orbit(0)
		_start()

func _select(index: int) -> void:
	recipe = RecipeCatalog.all()[index]
	_start()

func _orbit(turn: float) -> void:
	angle += turn
	player.position = Vector3(sin(angle) * 2.1, .05, -cos(angle) * 2.1)
	player.look_at(Vector3(0, player.position.y, 0))
	player.camera.rotation.x = -.18

func _start() -> void:
	station.print_visual.clear()
	active = true
	elapsed = 0
	_show_progress(0)

func _cancel() -> void:
	active = false
	station.print_visual.clear()

func _physics_process(delta: float) -> void:
	if not active or paused or capturing: return
	elapsed = minf(elapsed + delta, recipe.duration)
	_show_progress(elapsed / recipe.duration)
	if elapsed >= recipe.duration: active = false

func _show_progress(amount: float) -> void:
	station.print_visual.sync_job({"id": recipe.recipe_id, "recipe": recipe.recipe_id,
		"remaining": recipe.duration * (1.0 - amount), "crouching": crouching}, station.spawn_marker.transform)

func _capture() -> void:
	var camera := Camera3D.new()
	add_child(camera)
	camera.current = true
	camera.fov = 36
	camera.position = Vector3(-1.8, 2.65, -2.8)
	camera.look_at(Vector3(0, 1.25, 0))
	DirAccess.make_dir_recursive_absolute("res://.godot/fabricator-preview")
	for index in [RecipeCatalog.all().find(RecipeCatalog.find("printed_player")), 7, 3, 1, 6]:
		_select(index)
		for amount: float in [0.0, .25, .5, .75, 1.0]:
			_show_progress(amount)
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			get_viewport().get_texture().get_image().save_png("res://.godot/fabricator-preview/recipe%d-%03d.png" % [index, roundi(amount * 100)])
	print("PASS: fabricator presentation captures")
	get_tree().quit()
