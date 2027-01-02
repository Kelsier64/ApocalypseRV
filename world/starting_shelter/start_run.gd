extends Node
class_name StartRun
## One phase owner survives chunk reconstruction and checkpoint world transfers.
signal phase_changed(phase: String)
const STABLE_PHASES := ["preparing", "started", "sealed"]
const GATE_SCRIPT = preload("res://world/starting_shelter/garage_gate.gd")
const BUTTON_SCRIPT = preload("res://world/starting_shelter/garage_button.gd")
## Places side by side at PlayerSpawn, the first on the marker itself.
const SPOTS: Array[float] = [0.0, 1.2, -1.2, 2.4]
var home_supplied := false
var order_pending := false
var phase := "preparing"
var gate: ShelterGarageGate
var shelter: Node3D
var shelter_site: Dictionary = {}
var _spawn_applied := false
var _departure_check := 0.0
var _status: Label
var opening_order := ""
var _gate_state: Array = []
var _net_ready := false

func net_state() -> Dictionary:
	return {"phase": phase, "home_supplied": home_supplied, "order_pending": order_pending,
		"order": opening_order, "gate": [snappedf(gate.progress, 0.002), gate.target] if is_instance_valid(gate) else []}

func apply_net_state(state: Dictionary) -> void:
	home_supplied = state.get("home_supplied", home_supplied)
	order_pending = state.get("order_pending", order_pending)
	if state.has("gate"): _gate_state = state.gate
	if is_instance_valid(gate) and not _gate_state.is_empty(): gate.follow(_gate_state[0], _gate_state[1])
	if state.has("phase") and state.phase != phase:
		phase = state.phase
		if _net_ready: phase_changed.emit(phase)
		elif is_instance_valid(shelter) and shelter.has_node("GarageButton"): shelter.get_node("GarageButton").sync_phase()
	_net_ready = true
	if state.has("order") and opening_order != state.order:
		opening_order = state.order
		var player := Players.local(self)
		if player != null:
			if opening_order.is_empty(): player.health_bar.feed.clear_order()
			else: player.health_bar.feed.show_order(opening_order)

func show_gate_cue(path: String) -> void:
	if is_instance_valid(gate):
		get_node("/root/Sfx").play(load(path), gate, ShelterGarageGate.DRIVE_AT, 0.0, true)

static func valid_state(data: Variant) -> bool:
	return data is Dictionary and data.size() == 4 and data.get("version") == 2 and data.get("phase") in STABLE_PHASES \
		and data.get("home_supplied") is bool and data.get("order_pending") is bool

func capture() -> Dictionary:
	return {"version": 2, "phase": phase, "home_supplied": home_supplied, "order_pending": order_pending}

func restore(data: Dictionary) -> void:
	if not valid_state(data): return
	phase = data.phase
	home_supplied = data.home_supplied
	order_pending = data.order_pending
	_spawn_applied = true
	if is_inside_tree():
		_apply_simulation()
		_apply_gate()
		if is_instance_valid(shelter) and shelter.has_node("GarageButton"): shelter.get_node("GarageButton").sync_phase()

## Suppress new enemies during preparation. A garage still uses the gate and its paused actors.
static func quiet(world: Node) -> bool:
	var run := world.get_node_or_null("StartRun") as StartRun
	var generator := world.get_node_or_null("WorldGenerator")
	return run != null and run.phase == "preparing" and generator != null and generator.profile.opening_shelter_id() == "relay"

func _bind_engine() -> void:
	var rv := get_node_or_null("../NewRv/Chassis") as Chassis
	if rv and not rv.engine_started.is_connected(_engine_started):
		rv.engine_started.connect(_engine_started, CONNECT_ONE_SHOT)

func _engine_started() -> void:
	if phase == "preparing" and not Coop.guest(): _set_phase("started")

func save_block_reason() -> String:
	if phase in ["opening", "closing"] or (is_instance_valid(gate) and not gate.stable()):
		return "Wait for the garage gate to stop before saving"
	return ""

func _ready() -> void:
	if Coop.guest(): set_physics_process(false)
	_apply_simulation()
	if quiet(get_parent()):
		_bind_engine()
		return
	var layer := CanvasLayer.new()
	layer.layer = 18
	add_child(layer)
	HUDVisibility.attach(layer)
	_status = Label.new()
	_status.position = Vector2(24, 220)
	_status.add_theme_font_size_override("font_size", 18)
	_status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_status.visible = false
	layer.add_child(_status)

func bind_shelter(building: Node3D, site: Dictionary) -> void:
	if is_instance_valid(shelter) and shelter == building: return
	shelter = building
	shelter_site = site.duplicate(true)
	var gate_node := building.get_node("GarageGate")
	gate_node.set_script(GATE_SCRIPT)
	gate = gate_node as ShelterGarageGate
	gate.configure()
	gate.opened.connect(_on_opened)
	gate.closed.connect(_on_closed)
	gate.obstructed.connect(_on_obstructed)
	var button := building.get_node_or_null("GarageButton")
	if button != null:
		button.set_script(BUTTON_SCRIPT)
		button.configure(self)
	_apply_gate()
	if Coop.guest() and not _gate_state.is_empty(): gate.follow(_gate_state[0], _gate_state[1])
	var world := get_parent() as Node3D
	if not _spawn_applied and world.get("fresh_start") == true:
		_spawn_applied = true
		var spawn: Transform3D = building.get_node("PlayerSpawn").global_transform
		var crew := _players()
		if Coop.active():
			var roster: Array[int] = Coop.session.roster
			crew.sort_custom(func(a: Node3D, b: Node3D) -> bool: return roster.find(a.peer) < roster.find(b.peer))
		for i in crew.size(): crew[i].global_transform = spawn.translated_local(Vector3.RIGHT * SPOTS[i % SPOTS.size()])
		var rv: Chassis = world.get_node("NewRv/Chassis")
		rv.global_transform = building.get_node("RVSpawn").global_transform
		rv.linear_velocity = Vector3.ZERO
		rv.angular_velocity = Vector3.ZERO

## Players in the open world. Whoever is inside another building has already left the garage.
func _players() -> Array[Node3D]:
	var world := get_parent() as Node3D
	return Players.all(self).filter(func(player: Node3D) -> bool: return world.is_ancestor_of(player) and WorldEntities.same_world(world, player))

func unbind_shelter() -> void:
	gate = null
	shelter = null

func begin_run(player: Node3D) -> String:
	if Coop.guest(): return ""
	if phase != "preparing": return "Journey already started"
	var world := get_parent() as Node3D
	if not world.get("play_ready") or not is_instance_valid(gate): return "World is preparing. Please wait."
	if not world.is_ancestor_of(player) or not WorldEntities.same_world(world, player): return ""
	if player.has_method("get_player_mode") and player.get_player_mode() != player.PlayerMode.NORMAL: return "Finish the current interaction first"
	_set_phase("opening")
	gate.move_to(true)
	return "Exit opening."

func register_actor(actor: Monster) -> void:
	actor.process_mode = Node.PROCESS_MODE_DISABLED if phase == "preparing" else Node.PROCESS_MODE_INHERIT

func apply_actor_state() -> void:
	if quiet(get_parent()): _bind_engine()
	_apply_simulation()

func _apply_simulation() -> void:
	var clock: WorldClock = get_parent().get_node_or_null("WorldClock")
	if clock:
		clock.running = phase != "preparing"
		clock.weather_running = phase != "preparing"
	if is_inside_tree():
		for actor in get_tree().get_nodes_in_group(Groups.MONSTERS):
			if actor is Monster and get_parent().is_ancestor_of(actor) and WorldEntities.same_world(get_parent(), actor): register_actor(actor)

func _apply_gate() -> void:
	if not is_instance_valid(gate): return
	gate.snap(phase in ["opening", "started", "closing"])
	if phase == "opening":
		gate.snap(false)
		gate.move_to(true)
	elif phase == "closing": gate.move_to(false)

func _set_phase(value: String) -> void:
	phase = value
	_apply_simulation()
	phase_changed.emit(phase)

func _on_opened() -> void:
	if phase == "opening": _set_phase("started")

func _on_closed() -> void:
	if phase != "closing": return
	# A blocked sweep can retry several times. Score only the final closure.
	get_node("/root/Sfx").accent(&"depart", gate)
	_set_phase("sealed")

func _on_obstructed() -> void:
	if phase == "closing":
		_set_phase("started")
		_departure_check = 1.0
		_show_obstruction_feedback()
		Coop.tell(self, &"_show_obstruction_feedback")

func _show_obstruction_feedback() -> void:
	if not is_instance_valid(_status) or _status.visible: return
	_status.text = "Exit blocked. Move objects away from the gate."
	_status.visible = true
	_clear_obstruction_feedback()

func _clear_obstruction_feedback() -> void:
	await get_tree().create_timer(3.0).timeout
	if is_instance_valid(_status): _status.visible = false

func _physics_process(delta: float) -> void:
	if phase != "started" or not is_instance_valid(gate) or not gate.is_open(): return
	_departure_check -= delta
	if _departure_check > 0.0: return
	_departure_check = 0.25
	if departure_clear() and not gate.sweep_occupied():
		_set_phase("closing")
		gate.move_to(false)

func departure_clear() -> bool:
	if not is_instance_valid(gate): return false
	var world := get_parent() as Node3D
	var crew := _players()
	var living := crew.filter(func(player: Node3D) -> bool: return player.get("is_player_dead") != true)
	if not living.is_empty(): crew = living # A body left behind does not hold the gate.
	if crew.is_empty() or crew.any(func(player: Node3D) -> bool: return gate.to_local(player.global_position).z < 8.0): return false
	var vehicle_seen := false
	for vehicle in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not vehicle is Chassis or not world.is_ancestor_of(vehicle) or not WorldEntities.same_world(world, vehicle): continue
		vehicle_seen = true
		if not vehicle_clear(vehicle): return false
	return vehicle_seen

func vehicle_clear(vehicle: Chassis) -> bool:
	# Include every installed collision shape, even equipment protruding behind RV.
	var shapes := vehicle.find_children("*", "CollisionShape3D", true, false)
	for shape_node: CollisionShape3D in shapes:
		if shape_node.disabled or shape_node.shape == null: continue
		var bounds: AABB = shape_node.shape.get_debug_mesh().get_aabb()
		var pose := gate.global_transform.affine_inverse() * shape_node.global_transform
		for corner in range(8):
			if (pose * bounds.get_endpoint(corner)).z < 8.0: return false
	return gate.to_local(vehicle.global_position).z >= 8.0
