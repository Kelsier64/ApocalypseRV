extends SceneTree
## Two-process co-op prototype. See docs/plans/coop.md. Thrown away after measuring.
## -- role=host|guest scenario=ride_host|ride_guest|grab|monster|bunker port=N out=file
const PLAYER := preload("res://player/player.tscn")
const RV := preload("res://rv/new_rv.tscn")
const SCRAP := preload("res://props/scrap.tscn")
const RAKER := preload("res://enemies/raker.tscn")
const Link := preload("res://prototype/coop/link.gd")
enum { WORLD, CABIN, INDOOR }
const AISLE := Vector3(0, 0.6, 1.0)

var opt := {"role": "host", "scenario": "ride_host", "port": "24545", "out": ""}
var is_host := true
var net: Node
var world: Node3D
var me: CharacterBody3D
var other: CharacterBody3D
var rv: Chassis
var link := Link.new()
var items := {}
var container: Node3D
var clock := 0.0
var started := false
var start_unix := 0.0
var log_ticks: Array = []
var events: Array = []
var result := {}
var guest_controls := {}
var control_seq := 0
var guest_seq := 0
var raker: Raker
var raker_events: Array = []
var interior: PoiInterior
var frames_ms: Array = []
var finished := false

func _init() -> void:
	for argument in OS.get_cmdline_user_args():
		var pair := argument.split("=", true, 1)
		if pair.size() == 2: opt[pair[0]] = pair[1]
	is_host = opt.role == "host"
	Engine.max_fps = 60
	run.call_deferred()

func unix() -> float: return Time.get_unix_time_from_system()
func elapsed() -> float: return unix() - start_unix

func run() -> void:
	seed(7)
	world = Node3D.new()
	world.name = "ProtoWorld"
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	_ground()
	container = WorldEntities.get_container(world)
	var shell := RV.instantiate() as Node3D
	shell.position = Vector3(0, 1.8, 0)
	rv = shell.get_node("Chassis")
	world.add_child(shell)
	rv.allow_test_controls = true
	me = PLAYER.instantiate()
	me.name = "Me"
	me.position = Vector3(6, 0.1, 2.0 if is_host else 5.0)
	world.add_child(me)
	other = PLAYER.instantiate()
	other.name = "Other"
	other.position = Vector3(6, 0.1, 5.0 if is_host else 2.0)
	world.add_child(other)
	_make_puppet(other)
	eye = other.camera.position
	me.camera.current = true
	for player in [me, other]:
		player.drop_backpack_on_death = false
		player.survival = PlayerSurvival.new()
	if not is_host:
		rv.freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
		rv.freeze = true
		rv.set_physics_process(false)
	net = Node.new()
	net.name = "Net"
	net.set_script(load("res://prototype/coop/net.gd"))
	net.proto = self
	net.process_physics_priority = -100
	root.add_child(net)
	var late := Node.new()
	late.set_script(load("res://prototype/coop/late.gd"))
	late.proto = self
	late.process_physics_priority = 100
	root.add_child(late)
	var peer := ENetMultiplayerPeer.new()
	if is_host: check_ok(peer.create_server(int(opt.port), 3))
	else: check_ok(peer.create_client("127.0.0.1", int(opt.port)))
	root.multiplayer.multiplayer_peer = peer
	if is_host: await root.multiplayer.peer_connected
	else: await root.multiplayer.connected_to_server
	if is_host:
		for i in 120: await physics_frame
		start_unix = unix() + 1.5
		say("go", start_unix)
	else:
		while start_unix == 0.0: await process_frame
	while unix() < start_unix: await process_frame
	started = true
	await call("play_" + opt.scenario)
	finished = true
	if is_host: await wait(1.5)
	save()
	quit(0)

func check_ok(error: int) -> void:
	if error != OK:
		push_error("FAIL: network %d" % error)
		quit(1)

func wait(seconds: float) -> void:
	var until := unix() + seconds
	while unix() < until: await physics_frame

func until(mark: float) -> void:
	while elapsed() < mark: await physics_frame

## After every body has moved this tick, which is what the frame shows.
func late_tick() -> void:
	if started and not finished: _record()

func save() -> void:
	result.ticks = log_ticks
	result.events = events
	result.starved = link.starved
	result.link_ticks = link.ticks
	result.buffer = link.buffer
	result.frames_ms = frames_ms
	var target := FileAccess.open(opt.out, FileAccess.WRITE)
	target.store_string(JSON.stringify(result))
	target.close()
	print("PROTO DONE ", opt.role)

func _ground() -> void:
	var ground := StaticBody3D.new()
	_box(ground, Vector3(4000, 1, 4000), Vector3(0, -0.5, 0))
	# Low ridges across the whole plain keep the suspension busy.
	if opt.scenario.begins_with("ride"):
		for i in range(-30, 30): _box(ground, Vector3(900, 0.05, 0.5), Vector3(0, 0.025, i * 17.0 + 9.0))
	world.add_child(ground)
	var region := NavigationRegion3D.new()
	var mesh := NavigationMesh.new()
	mesh.vertices = PackedVector3Array([Vector3(-80, 0.1, -80), Vector3(-80, 0.1, 80), Vector3(80, 0.1, 80), Vector3(80, 0.1, -80)])
	mesh.add_polygon(PackedInt32Array([0, 1, 2, 3]))
	region.navigation_mesh = mesh
	world.add_child(region)

func _box(body: StaticBody3D, size: Vector3, at: Vector3) -> void:
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = size
	shape.position = at
	body.add_child(shape)

func _make_puppet(player: Node) -> void:
	player.set_physics_process(false)
	for node in [player] + player.find_children("*", "", true, false):
		node.set_process_input(false)
		node.set_process_unhandled_input(false)
		node.set_process_unhandled_key_input(false)
		if node is CanvasLayer: node.hide()
	player.interaction.process_mode = Node.PROCESS_MODE_DISABLED
	player.camera.current = false
	rv.add_collision_exception_with(player)

func say(kind: String, data: Variant = null) -> void: net.tell.rpc(kind, data)

# --- frames -----------------------------------------------------------------

func frame_of(player: CharacterBody3D) -> int:
	if player.get_parent() is PoiInterior: return INDOOR
	return CABIN if Chassis.CABIN.grow(0.6).has_point(rv.to_local(player.global_position + Vector3.UP * 0.5)) else WORLD

func to_frame(frame: int, pose: Transform3D) -> Transform3D:
	return rv.global_transform.affine_inverse() * pose if frame == CABIN else pose

func from_frame(frame: int, pose: Transform3D) -> Transform3D:
	return rv.global_transform * pose if frame == CABIN else pose

func player_state(player: CharacterBody3D) -> Array:
	var frame := frame_of(player)
	return [frame, to_frame(frame, player.global_transform), player.camera.rotation.x]

func apply_player(player: CharacterBody3D, a: Array, b: Array, w: float) -> void:
	# A change of frame is taken whole. Blending across frames would fling the body.
	var pose: Transform3D = Link.pose(a[1], b[1], w) if a[0] == b[0] else b[1]
	if b[0] == INDOOR and not player.get_parent() is PoiInterior: return
	player.global_transform = from_frame(b[0], pose)
	if player.is_grabbed(): return # The hold moves the view itself.
	# The view belongs to its owner. The copy's own recovery never runs, so a hold would leave it displaced.
	player.camera.position = eye
	player.camera.rotation = Vector3(lerpf(a[2], b[2], minf(w, 1.0)), 0.0, 0.0)

func tick(delta: float) -> void:
	clock += delta
	if root.multiplayer.multiplayer_peer == null or root.multiplayer.get_peers().is_empty(): return
	link.advance(delta)
	var s := link.sample()
	if is_host:
		if not s.is_empty():
			guest_seq = s[1][1].seq
			apply_player(other, s[0][1].me, s[1][1].me, s[2])
		var moving := {}
		for id: String in items:
			var item: Item = items[id]
			if not is_instance_valid(item) or not item.is_inside_tree(): continue
			var frame := INDOOR if interior != null and interior.is_ancestor_of(item) else (CABIN if Chassis.CABIN.has_point(rv.to_local(item.global_position)) else WORLD)
			moving[id] = [frame, to_frame(frame, item.global_transform)]
		var beast := []
		if is_instance_valid(raker):
			var animation: AnimationPlayer = raker.get_node("BodyMesh").animation_player
			beast = [raker.global_transform, animation.current_animation, animation.current_animation_position if animation.is_playing() else 0.0, _who(raker.target_player), raker.grab.phase]
		net.state.rpc([clock, {"rv": rv.global_transform, "lv": rv.linear_velocity, "me": player_state(me), "items": moving, "beast": beast, "seq": control_seen}])
	else:
		if not s.is_empty(): _apply_world(s)
		control_seq += 1
		net.state.rpc([clock, {"me": player_state(me), "controls": guest_controls, "seq": control_seq}])

var control_seen := 0
func on_state(data: Array) -> void:
	link.push(data[0], data[1])
	# Driving input is used at once. Only poses wait for playout.
	if is_host and data[1].seq > control_seen:
		control_seen = data[1].seq
		if opt.scenario == "ride_guest" and started: rv.control_override = data[1].controls

func _apply_world(s: Array) -> void:
	var a: Dictionary = s[0][1]
	var b: Dictionary = s[1][1]
	var w: float = s[2]
	var span: float = s[1][0] - s[0][0]
	var pose := Link.pose(a.rv, b.rv, w)
	if span > 0.0 and w <= 1.0: pose.origin = _hermite(a.rv.origin, a.lv * span, b.rv.origin, b.lv * span, w)
	elif w > 1.0: pose.origin = b.rv.origin + b.lv * span * (w - 1.0)
	rv.global_transform = pose
	apply_player(other, a.me, b.me, w)
	for id: String in b["items"]:
		var item: Item = items.get(id)
		if not is_instance_valid(item): continue
		var to: Array = b["items"][id]
		var from: Array = a["items"].get(id, to)
		item.global_transform = from_frame(to[0], Link.pose(from[1], to[1], w) if from[0] == to[0] else to[1])
	if not b.beast.is_empty() and is_instance_valid(raker):
		raker.global_transform = Link.pose(a.beast[0] if not a.beast.is_empty() else b.beast[0], b.beast[0], w)
		var animation: AnimationPlayer = raker.get_node("BodyMesh").animation_player
		if b.beast[1] != "" and animation.has_animation(b.beast[1]):
			if animation.current_animation != b.beast[1]: animation.play(b.beast[1])
			animation.seek(b.beast[2], true)

static func _hermite(p0: Vector3, m0: Vector3, p1: Vector3, m1: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return p0 * (2 * t3 - 3 * t2 + 1) + m0 * (t3 - 2 * t2 + t) + p1 * (-2 * t3 + 3 * t2) + m1 * (t3 - t2)

func _v(v: Vector3) -> Array: return [v.x, v.y, v.z]

func _record() -> void:
	var s := link.sample()
	var row := {"u": elapsed(), "rv": _v(rv.global_position), "yaw": rv.global_rotation.y,
		"me": _v(rv.to_local(me.global_position)), "other": _v(rv.to_local(other.global_position)),
		"cam": _v(rv.to_local(me.camera.global_position)), "play": link.play, "now": clock}
	if is_host: row["speed"] = rv.linear_velocity.length()
	elif not s.is_empty(): row["seq"] = s[0][1].seq
	if not is_host: row["sent"] = control_seq
	if not s.is_empty() and not is_host and not s[0][1].beast.is_empty(): row["beast"] = [s[0][1].beast[3], s[0][1].beast[4], s[0][1].beast[1]]
	elif is_host and is_instance_valid(raker): row["beast"] = [_who(raker.target_player), raker.grab.phase, raker.get_node("BodyMesh").animation_player.current_animation]
	for id: String in items:
		if is_instance_valid(items[id]) and items[id].is_inside_tree() and opt.scenario.begins_with("ride"): row["item"] = _v(rv.to_local(items[id].global_position))
	log_ticks.append(row)
	frames_ms.append([elapsed(), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0])

## "host" or "guest", the same word on both machines.
func _who(player: Node) -> String:
	if player == null: return ""
	return ("host" if is_host else "guest") if player == me else ("guest" if is_host else "host")

# --- items ------------------------------------------------------------------

func publish(item: Item) -> void:
	items[item.persistent_id] = item
	say("spawn", [item.persistent_id, item.scene_file_path, item.capture_item_state(), item.global_transform, interior != null and interior.is_ancestor_of(item)])

func inventory_of(player: CharacterBody3D) -> Array:
	return player.inventory.items.map(func(entry: Dictionary) -> String: return entry.state.id)

func take(player: CharacterBody3D, id: String) -> void:
	var item: Item = items.get(id)
	if is_instance_valid(item) and not item.is_queued_for_deletion() and WorldEntities.same_world(item, player): item.pickup(player)
	if not is_instance_valid(item) or item.is_queued_for_deletion():
		items.erase(id)
		say("gone", id)
	if player == other: say("bag", [other.inventory.items, other.inventory.active_slot])

func drop(player: CharacterBody3D) -> void:
	var before := container.get_children()
	player.drop_item()
	for child in container.get_children():
		if child is Item and child not in before: publish(child)
	if player == other: say("bag", [other.inventory.items, other.inventory.active_slot])

func on_tell(kind: String, data: Variant) -> void:
	match kind:
		"go": start_unix = data
		"take": take(other, data)
		"drop": drop(other)
		"clear":
			pass
		"spawn":
			var item := (load(data[1]) as PackedScene).instantiate() as Item
			item.restore_item_state(data[2])
			item.freeze = true
			(interior.entities if data[4] else container).add_child(item)
			item.global_transform = data[3]
			items[data[0]] = item
		"gone":
			if is_instance_valid(items.get(data)): items[data].queue_free()
			items.erase(data)
			events.append([elapsed(), "gone", data])
		"bag":
			me.inventory.items.assign(data[0])
			me.inventory.active_slot = data[1]
			me.refresh_inventory()
			events.append([elapsed(), "bag", inventory_of(me)])
		"health":
			# The host owns damage. The guest shows the value and never computes its own.
			events.append([elapsed(), "health", data[0], data[1]])
			me.current_player_health = data[0]
			me._update_health_bar()
		"beast_event": events.append([elapsed(), "beast", data[0], data[1]])
		"turn":
			me.rotation.y = data[0]
			me.camera.rotation.x = data[1]
		"struggle": other.submit_struggle()
		"grabbed": grab_call = data
		"enter": _enter_indoors(data)
		"report": report = data

var grab_call: Array = []
var eye := Vector3.ZERO
var report := {}

# --- 1. riding --------------------------------------------------------------

func drive_plan(t: float) -> Dictionary:
	if t < 8.0: return {"throttle": 1.0, "steering": 0.0, "brake": 0.0}
	if t < 12.0: return {"throttle": 0.6, "steering": 0.5, "brake": 0.0}
	if t < 15.0: return {"throttle": 0.6, "steering": -0.8, "brake": 0.0}
	if t < 17.5: return {"throttle": 0.0, "steering": 0.0, "brake": 1.0}
	if t < 25.0: return {"throttle": 1.0, "steering": 0.0, "brake": 0.0}
	if t < 29.0: return {"throttle": 0.6, "steering": 0.6, "brake": 0.0}
	if t < 31.5: return {"throttle": 0.0, "steering": 0.0, "brake": 1.0}
	return {"throttle": 0.0, "steering": 0.0, "brake": 1.0}

func board(player: CharacterBody3D, at: Vector3) -> void:
	player.velocity = Vector3.ZERO
	player.global_transform = Transform3D(Basis(Vector3.UP, rv.global_rotation.y), rv.to_global(at))

func walk(action: String, seconds: float) -> void:
	Input.action_press(action)
	await wait(seconds)
	Input.action_release(action)
	await wait(0.4)

func play_ride_host() -> void: await _ride(true)
func play_ride_guest() -> void: await _ride(false)

func shift(t: float) -> void:
	rv.gear = 1 if t < 3.0 or t > 14.9 and t < 20.0 or t > 29.0 else (2 if t < 6.0 or t > 14.0 and t < 23.0 else 3)

func _ride(host_drives: bool) -> void:
	var passenger := host_drives != is_host
	if is_host:
		rv.handbrake = false
		rv.gear = 1
		rv.energy.engine_running = true
		rv.control_override = {"throttle": 0.0}
	if passenger: board(me, AISLE)
	elif host_drives: board(me, AISLE + Vector3(0, 0, -2.0))
	else: me.enter_seat_mode(rv.get_node("DriverSeat"))
	await wait(1.5)
	var begin := elapsed()
	events.append([begin, "drive"])
	var script := func() -> void:
		while elapsed() - begin < 33.0:
			var controls := drive_plan(elapsed() - begin)
			if host_drives and is_host: rv.control_override = controls
			elif not host_drives and not is_host:
				if guest_controls != controls: events.append([elapsed(), "control", control_seq + 1])
				guest_controls = controls
			if is_host: shift(elapsed() - begin)
			await physics_frame
	script.call()
	# Loop one: stand still. Loop two: walk the aisle, jump, drop an item and take it back.
	if is_host:
		var cargo := SCRAP.instantiate() as Item
		container.add_child(cargo)
		cargo.global_position = rv.to_global(Vector3(0, 0.9, 2.5))
		cargo.linear_velocity = rv.linear_velocity
		publish(cargo)
	await wait(18.0)
	events.append([elapsed(), "walk"])
	if passenger:
		await walk("move_back", 0.45)
		await walk("move_forward", 0.45)
		if not is_host:
			var id: String = items.keys()[0]
			events.append([elapsed(), "ask", id])
			say("take", id)
			await wait(0.8)
			result.took = inventory_of(me) == [id]
			say("drop")
			await wait(1.2)
			result.dropped = inventory_of(me).is_empty() and items.has(id)
			say("take", id)
			await wait(0.8)
			result.retook = inventory_of(me) == [id]
			say("drop")
		Input.action_press("jump")
		await wait(0.1)
		Input.action_release("jump")
		await wait(1.0)
		await walk("move_back", 0.45)
		await walk("move_forward", 0.45)
	while elapsed() - begin < 33.0: await physics_frame
	result.mode = "passenger" if passenger else "driver"

# --- 2. contested pickup ----------------------------------------------------

func play_grab() -> void:
	var rounds: Array = []
	for i in 40:
		var mark := 1.0 + i * 1.0
		if is_host:
			await until(mark - 0.6)
			var item := SCRAP.instantiate() as Item
			container.add_child(item)
			item.global_position = Vector3(6, 0.4, 3.5)
			publish(item)
			await until(mark)
			take(me, item.persistent_id) if is_instance_valid(item) else null
			await until(mark + 0.3)
			var id := item.persistent_id if is_instance_valid(item) else ""
			rounds.append({"host": inventory_of(me), "guest": inventory_of(other), "left": container.get_children().filter(func(n: Node) -> bool: return n is Item and not n.is_queued_for_deletion()).size(), "id": id})
			me.inventory.items.clear()
			other.inventory.items.clear()
			me.refresh_inventory()
			other.refresh_inventory()
			say("bag", [[], 0])
		else:
			# Ask earlier and earlier, so the request lands on both sides of the host's own pickup.
			await until(mark - 0.15 + (i % 20) * 0.01)
			for id: String in items: say("take", id)
			await until(mark + 0.25)
			rounds.append({"guest": inventory_of(me), "left": items.size()})
	result.rounds = rounds

# --- 3. one monster, two players --------------------------------------------

func play_monster() -> void:
	raker = RAKER.instantiate()
	raker.position = Vector3(0, 0.1, 40)
	if not is_host: raker.process_mode = Node.PROCESS_MODE_DISABLED
	world.add_child(raker)
	if is_host:
		raker.attack_landed.connect(func(target: Node3D, source: String) -> void: _beast_event("landed:%s:%s" % [_who(target), source]))
		raker.attack_started.connect(func(clip: String, _seconds: float) -> void: _beast_event("clip:" + clip))
		_watch_health()
		_probe(other)
		_probe(me)
		# A hold turns the body to face the Raker. The owner has to be told, or its next frame turns it back.
		other.grab_control.released.connect(func(_reason: String) -> void: (func() -> void: say("turn", [other.rotation.y, other.camera.rotation.x])).call_deferred())
		other.grab_control.released.connect(func(reason: String) -> void: events.append([elapsed(), "released", reason, raker.grab.contact_failure, raker.grab.elapsed, raker.global_position.distance_to(other.global_position), other.grab_control.presses]))
	var host_first: bool = opt.scenario == "monster_solo"
	me.global_position = Vector3(0, 0.1, 20) if is_host != host_first else Vector3(4, 0.1, 26)
	if host_first and is_host:
		me.grab_control.released.connect(func(reason: String) -> void: events.append([elapsed(), "released", reason, raker.grab.contact_failure, raker.grab.elapsed, raker.global_position.distance_to(me.global_position), me.grab_control.presses]))
		_struggle_locally()
	# The guest is nearer first. It breaks free of the first hold and half fights the next.
	if not is_host: _struggle()
	await until(18.0)
	if is_host: me.global_position = raker.global_position + Vector3(6, 0.1, 0)
	else: me.global_position = Vector3(-60, 0.1, -60)
	await until(20.0)
	if is_host: me.god_mode = true
	await until(30.0)
	result.health = {"host": me.current_player_health if is_host else other.current_player_health, "guest": other.current_player_health if is_host else me.current_player_health}
	result.arms = other.usable_arms() if is_host else -1
	await wait(1.0)

func _beast_event(text: String) -> void:
	events.append([elapsed(), "beast", Link.now(), text])
	say("beast_event", [Link.now(), text])

func _watch_health() -> void:
	var before: float = other.current_player_health
	var phase := 0
	var holds := 0
	while not finished:
		if other.current_player_health != before:
			events.append([elapsed(), "health", other.current_player_health, before])
			say("health", [other.current_player_health, before])
			before = other.current_player_health
		if raker.grab.phase != phase:
			phase = raker.grab.phase
			if phase == raker.grab.Phase.HOLD and raker.grab.victim == other:
				holds += 1
				say("grabbed", [holds, other.grab_control.required])
		await physics_frame

func play_monster_solo() -> void: await play_monster()

func _probe(victim: Node3D) -> void:
	while not finished:
		if victim.is_grabbed() and raker.grab.phase == raker.grab.Phase.HOLD:
			var origin: Vector3 = victim.grab_contact_origin()
			var row := [snappedf(raker.grab.elapsed, 0.01), _v(raker.to_local(origin)), _v(raker.to_local(victim.global_position)), raker.velocity.length(), victim.camera.position.y, victim.velocity.length()]
			for side in [-1, 1]:
				var start: Vector3 = raker.grab_shoulder_position(side)
				var lengths: Vector2 = raker.get_node("BodyMesh").arm_lengths(side)
				row.append([_v(raker.to_local(start)), start.distance_to(raker.grab.head_grip(origin, raker.global_basis, side)), lengths.x + lengths.y])
			events.append([elapsed(), "probe", row])
		await physics_frame

func _struggle_locally() -> void:
	var holds := 0
	while not finished:
		if me.is_grabbed():
			holds += 1
			var need: int = me.grab_control.required
			for i in (need if holds == 1 and not opt.has("partial") else ceili(need * 0.7)):
				me.submit_struggle()
				await wait(0.05)
			while me.is_grabbed(): await physics_frame
		await physics_frame

func _struggle() -> void:
	var done := 0
	while not finished:
		if not grab_call.is_empty() and grab_call[0] != done:
			done = grab_call[0]
			events.append([elapsed(), "held", done, grab_call[1]])
			for i in (grab_call[1] if done == 1 else ceili(grab_call[1] * 0.7)):
				say("struggle")
				await wait(0.05)
		await physics_frame

# --- 4. one underground, one in the RV --------------------------------------

func build_interior() -> void:
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.size = Vector2i(64, 64)
	# The host never looks into this one. Physics and AI still run.
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	root.add_child(viewport)
	interior = PoiInterior.new()
	interior.profile_id = &"bunker"
	interior.instance_id = "proto"
	viewport.add_child(interior)
	result.built = await interior.build(42)
	result.structure = structure_hash(interior.navigation)
	result.contents = interior.entities.get_children().map(func(n: Node) -> String: return "%s@%s" % [n.scene_file_path, n.position.snappedf(0.01)])

func structure_hash(from: Node) -> Dictionary:
	var lines: Array[String] = []
	for node in from.find_children("*", "Node3D", true, false):
		lines.append("%s|%s|%s" % [node.get_class(), node.global_position.snappedf(0.001), node.global_basis.get_euler().snappedf(0.001)])
	lines.sort()
	return {"count": lines.size(), "hash": "\n".join(lines).md5_text()}

func play_bunker() -> void:
	if is_host:
		rv.handbrake = false
		rv.gear = 1
		rv.energy.engine_running = true
		board(me, AISLE)
		await wait(1.0)
		var begin := elapsed()
		var script := func() -> void:
			while elapsed() - begin < 50.0:
				var t := fmod(elapsed() - begin, 16.0)
				rv.control_override = {"throttle": 0.5 if t < 12.0 else 0.0, "steering": 0.5, "brake": 0.0 if t < 12.0 else 0.6}
				await physics_frame
		script.call()
		await until(8.0)
		events.append([elapsed(), "build"])
		await build_interior()
		events.append([elapsed(), "built"])
		other.reparent(interior)
		for actor in interior.entities.get_children():
			if actor is Item and not actor.is_fixed: publish(actor)
		for actor in interior.entities.get_children():
			if actor is Raker: raker = actor
		say("enter", {"spawn": interior.spawn_transform(), "beast": raker != null})
		await until(40.0)
		result.taken = inventory_of(other)
		result.left = items.size()
		other.reparent(world)
		await until(52.0)
		result.after = {"frame": frame_of(other), "bag": inventory_of(other), "items": items.size(), "other": _v(rv.to_local(other.global_position))}
	else:
		await until(8.0)
		await build_interior()
		for child in interior.entities.get_children(): child.free()
		result.ready_at = elapsed()
		while not entered: await process_frame
		me.reparent(interior)
		me.global_transform = spawn
		await wait(1.0)
		var here := me.global_position
		var ordered := items.keys().filter(func(id: String) -> bool: return is_instance_valid(items[id]))
		ordered.sort_custom(func(a: String, b: String) -> bool: return items[a].global_position.distance_to(here) < items[b].global_position.distance_to(here))
		for id: String in ordered.slice(0, 3):
			me.global_position = items[id].global_position + Vector3.UP * 0.2
			await wait(1.0)
			say("take", id)
			await wait(1.0)
		await until(40.0)
		result.taken = inventory_of(me)
		result.left = items.size()
		me.reparent(world)
		board(me, AISLE + Vector3(0, 0.2, 1.0))
		await until(52.0)
		result.after = {"frame": frame_of(me), "bag": inventory_of(me), "items": items.size(), "me": _v(rv.to_local(me.global_position))}

var entered := false
var spawn := Transform3D.IDENTITY
func _enter_indoors(data: Dictionary) -> void:
	spawn = data.spawn
	entered = true
