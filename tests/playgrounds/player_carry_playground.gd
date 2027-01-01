extends Node3D
const ITEMS := [
	"food/canned_food", "food/canned_peaches", "food/instant_coffee", "food/energy_bar",
	"food/beef_jerky", "food/military_ration", "medical/bandage", "medical/painkillers",
	"medical/first_aid_kit", "lighting/road_flare", "lighting/chemical_lightstick", "flashlight",
	"scrap", "battery", "engine_repair_kit", "gas_can", "gas_can_empty", "wheel", "oil_barrel",
	"engine_standard", "scavenge_loot/copper_wire_spool", "scavenge_loot/broken_shortwave_radio",
	"scavenge_loot/salvaged_motor", "scavenge_loot/medical_tin", "scavenge_loot/industrial_valve",
	"scavenge_loot/enamel_kettle", "tomato_seeds", "food/tomatoes", "pistol_ammo",
	"repair/duct_tape", "repair/tire_patch_kit", "scavenge_loot/pharmacy_bottles", "strike_dud", "",
]
const VIEWS := ["First person", "Observer", "Hands"]
var actor: CharacterBody3D
var observer: Camera3D
var selected := 0
var moving := false
var phase := 0.0
var view := 0
var hand_angle := 0.0
var controls := PlaygroundControls.new()

func _ready() -> void:
	process_physics_priority = 2 # After locomotion, before the child carry overlay.
	DisplayServer.window_set_title("Player Carry Playground")
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color(.18, .21, .25)
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	environment.environment.ambient_light_energy = .7
	add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -25, 0)
	sun.light_energy = 1.6
	add_child(sun)
	var floor_body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = WorldBoundaryShape3D.new()
	floor_body.add_child(collision)
	var mesh := MeshInstance3D.new()
	mesh.mesh = PlaneMesh.new()
	mesh.mesh.size = Vector2(50, 50)
	var floor_material := StandardMaterial3D.new()
	floor_material.albedo_color = Color(.25, .28, .3)
	mesh.material_override = floor_material
	floor_body.add_child(mesh)
	add_child(floor_body)
	actor = preload("res://player/player.tscn").instantiate()
	add_child(actor)
	observer = Camera3D.new()
	observer.position = Vector3(2.1, 1.8, -2.8)
	add_child(observer)
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--item="):
			var index := ITEMS.find(argument.trim_prefix("--item="))
			if index >= 0: selected = index
		elif argument == "--hands": view = 2
	add_child(controls)
	var names := PackedStringArray()
	for key: String in ITEMS:
		if key.is_empty():
			names.append("Empty hands")
		else:
			var sample := (load("res://props/" + key + ".tscn") as PackedScene).instantiate() as Item
			names.append(sample.definition.display_name if sample.definition != null else sample.item_name)
			sample.free()
	controls.note("Select an item, then close the menu to walk, look down, or crouch with normal controls.")
	controls.choice("Item", names, selected, func(index: int): _equip(index, names[index]))
	controls.choice("Camera", VIEWS, view, _set_view)
	controls.toggle("Walk in place", moving, func(on: bool): moving = on)
	controls.slider("Look pitch", -75, 45, 1, 0, func(degrees: float): actor.camera.rotation.x = deg_to_rad(degrees))
	controls.slider("Hand close-up orbit", 0, 360, 5, 0, func(degrees: float): hand_angle = deg_to_rad(degrees))
	_equip(selected, names[selected])
	_set_view(view)
	if "--capture" in OS.get_cmdline_user_args(): _capture.call_deferred()

func _equip(index: int, display_name: String) -> void:
	selected = index
	actor.inventory.items.clear()
	actor.inventory.active_slot = 0
	var key: String = ITEMS[selected]
	if not key.is_empty():
		actor.add_item(display_name, key in ["oil_barrel", "engine_standard", "strike_dud"], "res://props/" + key + ".tscn")
	else:
		actor.refresh_inventory()
	print("PLAYGROUND item=%s" % key)

func _set_view(index: int) -> void:
	view = index
	if view == 0:
		actor.camera.make_current()
	else:
		observer.make_current()
		observer.global_position = actor.to_global(Vector3(2.1, 1.8, -2.8))
		observer.look_at(actor.to_global(Vector3(0, 1.15, 0)))

func _process(_delta: float) -> void:
	if view != 2 or not is_instance_valid(actor.held_item_node): return
	var carry: Node = actor.get_node("Visuals/Carry")
	var target: Vector3 = carry.grip_left if carry.active_hand == "L" else carry.grip_right
	if carry.left_weight > .5 and carry.right_weight > .5:
		target = (carry.grip_right + carry.grip_left) * .5
	var angle := hand_angle + PI / 4.0
	observer.global_position = target + Vector3(cos(angle) * .6, .25, sin(angle) * .6)
	observer.look_at(target)

func _capture() -> void:
	for frame in 30: await get_tree().physics_frame
	for frame in 2: await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	var name: String = ITEMS[selected].get_file()
	var result := image.save_png("res://.godot/carry-%s-%s.png" % [name, VIEWS[view].to_snake_case()])
	get_tree().quit(result)

func _physics_process(delta: float) -> void:
	# In-place visual sampling keeps both views framed; gameplay movement is
	# covered separately by test_player_carry with real controller input.
	if moving:
		phase += delta
		var driver: Node = actor.get_node("Visuals/Locomotion")
		driver._select("jog_forward", 0)
		driver.animation.seek(fmod(phase, driver.animation.current_animation_length), true)
