extends SceneTree
## Two processes in one generated world, over a delayed link: bodies, items, the seat and the drive.
var peer: RefCounted
var me: CharacterBody3D
var mate: CharacterBody3D
var rv: Chassis
var guest: bool

func _init() -> void: run.call_deferred()

func run() -> void:
	peer = load("res://tests/support/coop_peer.gd").new(self)
	guest = peer.is_guest()
	if await peer.begin("res://tests/test_coop_run.gd", 1, 4242, 24600):
		me = peer.me()
		rv = peer.rv()
		for id: int in peer.session.players:
			if id != peer.session.id: mate = peer.session.player_of(id)
		await peer.wait_for(func() -> bool: return not me.recovery.waking_in_printed_body and me.recovery.phase == me.recovery.Phase.IDLE, "the player wakes up", 30000)
		await peer.seconds(1.0)
		if await peer.meet("awake") and await same_cabin() and await carrying(): await driving()
	else: peer.check(false, "both worlds can be played")
	await peer.finish("two machines share one world, its RV and its players")

func key(code: Key, pressed: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()

func tap(code: Key, held := 0.1) -> void:
	key(code, true)
	await peer.seconds(held)
	key(code, false)
	await peer.seconds(0.4)

func look_at(point: Vector3) -> void:
	var view := Players.view_of(me)
	for i in 3: # Turning the body carries the eyes along.
		var flat := (point - view.global_position).slide(Vector3.UP)
		me.global_rotation = Vector3(0, atan2(-flat.x, -flat.z), 0)
		view.rotation = Vector3(atan2(point.y - view.global_position.y, flat.length()), 0, 0)
		me.force_update_transform()

func in_cabin(node: Node3D) -> Vector3: return rv.to_local(node.global_position)

func names() -> Array:
	var found := rv.find_children("*", "Item", true, false).filter(func(item: Item) -> bool: return item.is_fixed and not item.presentation_only).map(func(item: Item) -> String: return item.persistent_id)
	found.sort()
	return found

## What one machine holds, for the other to compare with.
func share(title: String, value: Variant) -> Variant:
	peer.meeting.publish(title, value)
	await peer.wait_for(func() -> bool: return peer.meeting.published(title) != null, "the other machine reports " + title, 20000)
	return peer.meeting.published(title)

func near(title: String, mine: Vector3, theirs: Variant, reach: float) -> void:
	peer.check(theirs is Vector3 and mine.distance_to(theirs) <= reach, "%s: %s here, %s there" % [title, mine, theirs])

func same_cabin() -> bool:
	peer.check(me.grounded(), "the player stands on something, at %s" % in_cabin(me))
	var fixtures: Variant = await share("fixtures", names())
	peer.check(fixtures == names() and names().size() > 5, "both RVs carry the same equipment: %s / %s" % [names().size(), fixtures.size()])
	if guest:
		look_at(rv.to_global(Vector3(0, 1.5, 6)))
		await tap(KEY_W, 0.3)
	await peer.seconds(1.0)
	var place: Variant = await share("places", [in_cabin(me), in_cabin(mate), me.current_player_health])
	near("the host player's place", in_cabin(mate if guest else me), place[0 if guest else 1], 0.03)
	near("the guest player's place", in_cabin(me if guest else mate), place[1 if guest else 0], 0.03)
	peer.check(mate.current_player_health == place[2], "health is the same on both machines")
	return peer.failures.is_empty()

func carrying() -> bool:
	var spot := rv.to_global(Vector3(0.0, 0.8, 0.0))
	if not guest:
		var cargo: Item = load("res://props/scrap.tscn").instantiate()
		WorldEntities.get_container(rv).add_child(cargo)
		cargo.global_position = spot
	await peer.seconds(1.5)
	await peer.meet("cargo")
	var cargo := loose("scrap.tscn")
	peer.check(cargo != null, "a loose item made by the host is here")
	if cargo == null: return false
	near("the loose item", in_cabin(cargo), await share("cargo", in_cabin(cargo)), 0.03)
	if guest:
		me.global_position = rv.to_global(Vector3(in_cabin(cargo).x, 0.62, in_cabin(cargo).z + 1.2))
		await peer.seconds(0.5)
		look_at(cargo.global_position)
		await peer.seconds(0.3)
		await tap(KEY_E)
		await peer.wait_for(func() -> bool: return me.inventory.item_count() == 1, "a guest's press picks the item up")
		await peer.meet("held")
		await tap(KEY_G)
		await peer.wait_for(func() -> bool: return me.inventory.item_count() == 0 and loose("scrap.tscn") != null, "a guest's press drops it again")
	else:
		await peer.wait_for(func() -> bool: return mate.inventory.item_count() == 1, "the host sees the guest take it", 15000)
		peer.check(loose("scrap.tscn") == null, "the item has left the floor")
		await peer.meet("held")
	await peer.meet("taken")
	await peer.seconds(1.5)
	cargo = loose("scrap.tscn")
	peer.check(cargo != null, "the dropped item is here")
	if cargo != null: near("the dropped item", in_cabin(cargo), await share("dropped", in_cabin(cargo)), 0.03)
	return peer.failures.is_empty()

func loose(scene: String) -> Item:
	for node in peer.world.find_children("*", "Item", true, false):
		if node.scene_file_path.ends_with(scene) and not node.presentation_only and not node.is_fixed and not node.is_queued_for_deletion(): return node
	return null

func driving() -> void:
	var seat: Node3D = rv.get_node("DriverSeat")
	if guest:
		me.inventory.items.clear()
		me.global_position = rv.to_global(rv.to_local(seat.global_position) + Vector3(0, -0.2, 1.4))
		await peer.seconds(0.5)
		look_at(seat.global_position + Vector3.UP * 0.5)
		await peer.seconds(0.3)
		await tap(KEY_E, 1.3)
		await peer.wait_for(func() -> bool: return me.seated_in == seat, "a guest sits in the driver's seat")
	else:
		me.global_position = rv.to_global(Vector3(0, 0.62, 2.5)) # Off the print bed it woke on.
		rv.current_fuel = 60.0
		rv.get_engine().health = 400.0
		rv.get_node("BatterySocket").installed_battery = BatteryState.new()
		rv.energy.engine_running = true
		rv.set_handbrake(false)
		await peer.wait_for(func() -> bool: return mate.seated_in == seat and rv.is_player_driving, "the host seats the guest", 15000)
	await peer.meet("seated")
	peer.check(rv.energy.engine_running, "the engine runs on both machines")
	var start := rv.global_position
	var standing := in_cabin(me)
	# Short of the nearest wall, which would throw everyone aboard.
	if guest: key(KEY_W, true)
	# By distance, since a busy computer runs fewer ticks in the same time.
	await peer.wait_for(func() -> bool: return rv.global_position.distance_to(start) > 1.0, "the guest's pedal moves the RV", 15000)
	if guest: key(KEY_W, false)
	if not guest: peer.check(in_cabin(me).distance_to(standing) < 0.3, "the host rides along, from %s to %s at %.1f m/s" % [standing, in_cabin(me), rv.linear_velocity.length()])
	if guest:
		await tap(KEY_S, 1.5)
		await tap(KEY_E)
	await peer.wait_for(func() -> bool: return (me if guest else mate).seated_in == null, "the guest gets up again", 15000)
	if not guest: rv.set_handbrake(true)
	await peer.seconds(4.0)
	var end: Variant = await share("end", [rv.global_position, in_cabin(me), in_cabin(mate)])
	near("the RV", rv.global_position, end[0], 0.1)
	near("the player", in_cabin(me), end[2], 0.05)
