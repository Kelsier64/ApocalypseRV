extends SceneTree
## A teammate's body beside the local player: whose keys, whose view, whose HUD.
const PLAYER := preload("res://player/player.tscn")
const RV := preload("res://rv/new_rv.tscn")

var failures: Array[String] = []
var world: Node3D
var local: CharacterBody3D
var mate: CharacterBody3D
var keys: RemoteControls

func _init() -> void: run.call_deferred()
func check(ok: bool, note: String) -> void:
	if not ok: failures.append(note)

func ticks(count: int) -> void:
	for i in count: await physics_frame

func event(action: StringName, pressed := true) -> InputEventAction:
	var press := InputEventAction.new()
	press.action = action
	press.pressed = pressed
	return press

func hold(actions: Array[StringName]) -> void:
	var held: Dictionary[StringName, float] = {}
	for action in actions: held[action] = 1.0
	keys.hold(held)

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	var ground := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(200, 1, 200)
	shape.position.y = -0.5
	ground.add_child(shape)
	world.add_child(ground)
	local = PLAYER.instantiate()
	local.position = Vector3(10, 0.05, 0)
	world.add_child(local)
	mate = PLAYER.instantiate()
	keys = RemoteControls.new()
	mate.controls = keys
	mate.position = Vector3(14, 0.05, 0)
	world.add_child(mate)
	await ticks(40)
	check_screen()
	await check_walking()
	await check_keys()
	await check_driving()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: a teammate's body answers its own controls and leaves this screen alone")
	quit(0 if failures.is_empty() else 1)

func check_screen() -> void:
	check(local.camera.is_current() and not mate.camera.is_current(), "The local player keeps the view when a teammate appears")
	for layer: CanvasLayer in mate.find_children("*", "CanvasLayer", true, false):
		var gate := layer.get_node_or_null("HUDVisibility") as HUDVisibility
		check(gate != null and gate.color.a == 0.0, "%s of a teammate draws on this screen" % layer.name)
	check(local.get_node("InventoryUI/HUDVisibility").color.a == 1.0, "The local HUD is drawn")
	var controls := mate.find_children("*", "Control", true, false)
	check(controls.size() > 20, "The teammate's HUD exists")
	for control: Control in controls:
		if control.mouse_behavior_recursive != Control.MOUSE_BEHAVIOR_DISABLED: check(false, "%s of a teammate takes this screen's clicks" % control.name)
	check(local.get_node("InventoryUI").get_children().any(func(node: Node) -> bool: return node is Control and node.mouse_behavior_recursive == Control.MOUSE_BEHAVIOR_INHERITED), "The local HUD is left as it was")

func check_walking() -> void:
	var mine := local.global_position
	var theirs := mate.global_position
	Input.action_press("move_forward")
	await ticks(20)
	Input.action_release("move_forward")
	check(local.global_position.distance_to(mine) > 0.5, "The keyboard walks the local player")
	check(mate.global_position.distance_to(theirs) < 0.01, "The keyboard does not walk a teammate")
	mine = local.global_position
	hold([&"move_forward"])
	await ticks(20)
	hold([])
	check(mate.global_position.distance_to(theirs) > 0.5, "A teammate walks on their own controls")
	check(local.global_position.distance_to(mine) < 0.01, "A teammate's controls do not walk the local player")
	hold([&"jump"])
	await physics_frame
	keys.end_tick()
	hold([])
	await ticks(2)
	check(mate.velocity.y > 0.0, "A fresh press jumps")

func check_keys() -> void:
	await ticks(90)
	var light := "res://props/flashlight.tscn"
	check(mate.add_item("Flashlight", false, light) and local.add_item("Flashlight", false, light), "Both players carry a flashlight")
	await ticks(2)
	mate.feed_input(event(&"use_held_item"))
	check(mate._active_flashlight_state().get("on", false), "A teammate's press reaches their own item")
	check(not local._active_flashlight_state().get("on", false), "A teammate's press leaves the local item alone")
	Input.parse_input_event(event(&"use_held_item"))
	Input.flush_buffered_events()
	await ticks(2)
	check(local._active_flashlight_state().get("on", false) and mate._active_flashlight_state().get("on", false), "A local press toggles only the local item")
	mate.feed_input(event(&"use_held_item", false))
	mate.enter_ui_mode()
	check(not mate.controls.mouse_captured() and local.get_player_mode() == local.PlayerMode.NORMAL, "A teammate's menu does not take the local mouse")
	mate.exit_ui_mode()

func check_driving() -> void:
	var shell := RV.instantiate() as Node3D
	shell.position = Vector3(-20, 1.8, 0)
	world.add_child(shell)
	var rv: Chassis = shell.get_node("Chassis")
	await ticks(120)
	var seat: Node3D = rv.get_node("DriverSeat")
	mate.inventory.items.clear()
	mate.refresh_inventory()
	seat.interact_hold(mate)
	check(mate.seated_in == seat and rv.is_player_driving, "A teammate takes the driver's seat")
	check(local.camera.is_current(), "The local view stays when a teammate sits down")
	rv.energy.engine_running = true
	rv.set_handbrake(false)
	var start := rv.global_position
	Input.action_press("move_forward")
	await ticks(60)
	Input.action_release("move_forward")
	check(rv.global_position.distance_to(start) < 0.3, "The keyboard does not drive a teammate's RV")
	mate.feed_input(event(&"move_forward"))
	hold([&"move_forward"])
	await ticks(180)
	hold([])
	check(rv.global_position.distance_to(start) > 1.0, "A teammate's pedals drive the RV")
	mate.feed_input(event(&"drive_handbrake"))
	check(rv.handbrake, "A teammate's press sets the handbrake")
	await ticks(120)
	mate.feed_input(event(&"interact"))
	check(mate.seated_in == null and seat.current_driver == null, "A teammate leaves the seat")
