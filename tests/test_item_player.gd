extends SceneTree
## Item ownership transitions through production player inventory and gestures.
var failures: Array[String] = []
var world: Node3D
var actor: CharacterBody3D
var ray: RayCast3D
var entities: Node3D
var glove_contacts: Dictionary = {}
var glove_triangles := {}

class CompassGenerator extends Node3D:
	var field: WorldField
	var world_seed := 6

func check_compass() -> void:
	clear_bag()
	var path := "res://props/electronic_compass.tscn"
	var compass := make_item(path, Vector3(25, 1, 20)) as ElectronicCompass
	compass.freeze = true
	var saved := compass.capture_item_state()
	check(ItemState.valid(path, saved), "Compass uses the registered persistent Item contract")
	check(actor.add_prop_item(compass, path), "Compass can be picked up as a one-hand Item")
	compass.queue_free()
	var held := actor.held_item_node as ElectronicCompass
	check(held != null and held.presentation_only and held.persistent_id == saved.id, "Compass equip retains the physical Item identity")
	check(InventoryItemIcons.texture_for(path) != InventoryItemIcons.FALLBACK, "Compass has a dedicated inventory icon")
	# Resolve the two world poses separately, as the renderer does. Far from
	# the origin, rounding their translations can bury the LCD in the bezel.
	var bezel: MeshInstance3D = held.get_node("Visuals/Bezel")
	var lcd: MeshInstance3D = held.get_node("Visuals/Screen")
	for z in [0.0, 12000.0, -12000.0]:
		var pose := Transform3D(Basis.IDENTITY, Vector3(0, 0, z))
		var relative := (pose * bezel.transform).affine_inverse() * (pose * lcd.transform)
		check((relative * lcd.get_aabb().get_center()).z > bezel.get_aabb().end.z,
			"Compass LCD stays in front of its bezel at z = %s m" % z)
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		check(_compass_lit(lcd), "The first drawn frame already contains the compass readout")
	check(is_zero_approx(ElectronicCompass.bearing(Vector3.FORWARD, Vector3.FORWARD)), "Compass points up for a target ahead")
	check(is_equal_approx(ElectronicCompass.bearing(Vector3.RIGHT, Vector3.FORWARD), PI / 2.0), "Compass points right for an east target")
	check(is_equal_approx(absf(ElectronicCompass.bearing(Vector3.BACK, Vector3.FORWARD)), PI), "Compass points down for a target behind")
	check(is_zero_approx(ElectronicCompass.bearing(Vector3.RIGHT, Vector3.RIGHT)), "Compass bearing follows player turns")
	var generator := CompassGenerator.new()
	generator.name = "WorldGenerator"
	generator.field = WorldField.new(6)
	world.add_child(generator)
	actor.position = Vector3(0, 1, -1600)
	held.set_process(false)
	held._process(0.0)
	check(held._scan_thread != null, "Equipping schedules the cold search on a worker thread")
	var deadline := Time.get_ticks_msec() + 10000
	while held.target_site.is_empty() and Time.get_ticks_msec() < deadline:
		await steps(1)
		held._process(0.0)
	check(not held.target_site.is_empty() and held.screen.status == "BUILDING", "Held compass receives a real unloaded building target")
	check(generator.field.locations._relays.is_empty() and generator.field.regions.cache.is_empty(), "Worker planning leaves live world caches untouched")
	if not held.target_site.is_empty():
		var offset: Vector3 = held.target_site.building.origin - actor.global_position
		check(is_equal_approx(held.target_distance, Vector2(offset.x, offset.z).length()), "Screen distance measures the actual horizontal target distance")
		actor.rotation.y += PI / 2.0
		held._process(0.0)
		check(is_equal_approx(held.target_bearing, ElectronicCompass.bearing(offset, -actor.global_basis.z)), "Turning immediately updates the physical screen arrow")
	var indoor := Node3D.new()
	indoor.set_meta("entity_domain", true)
	world.add_child(indoor)
	# Remove the field during a cold scan without exiting the Item's tree.
	held._scan_remaining = 0.0
	held._locator = BuildingLocator.new(WorldField.new(7))
	held._process(0.0)
	var pending: WeakRef = weakref(held._request_locator)
	generator.name = "UnavailableGenerator"
	held._process(0.0)
	check(held.target_site.is_empty() and held.screen.status == "NO SIGNAL", "Losing the field clears a cached compass reading")
	check(pending.get_ref() != null, "Field loss retains the in-flight worker's locator")
	generator.name = "WorldGenerator"
	deadline = Time.get_ticks_msec() + 10000
	while held._scan_thread != null and held._scan_thread.is_alive() and Time.get_ticks_msec() < deadline:
		await steps(1)
	held._process(0.0)
	check(held.target_site.is_empty(), "Returning to a domain discards the previous in-flight target")
	check(held._scan_thread != null, "Returning schedules a fresh search in the current domain")
	actor.reparent(indoor)
	held._process(0.0)
	check(held.target_site.is_empty() and held.screen.status == "NO SIGNAL", "Compass does not borrow an outdoor target inside an independent domain")
	actor.reparent(world)
	held._process(0.0)
	indoor.queue_free()
	actor.drop_item()
	var dropped := find_item(saved.id)
	check(dropped is ElectronicCompass and dropped.capture_item_state() == saved, "Compass drop preserves identity and common saved state")
	if dropped: dropped.queue_free()
	generator.queue_free()
	actor.position = Vector3(20, 1, 20)
	actor.rotation = Vector3.ZERO
	clear_bag()
	await steps()

func _compass_lit(lcd: MeshInstance3D) -> bool:
	var view: Node = actor.get_node("Visuals/FirstPersonCarry")
	if not view.active: return false
	var image: Image = view.viewport.get_texture().get_image()
	var box := lcd.get_aabb()
	var area := Rect2(view.camera.unproject_position(lcd.to_global(box.get_center())), Vector2.ZERO)
	for i in 8:
		area = area.expand(view.camera.unproject_position(lcd.to_global(box.get_endpoint(i))))
	var pixels := Rect2i(area).intersection(Rect2i(Vector2i.ZERO, image.get_size()))
	for y in range(pixels.position.y, pixels.end.y):
		for x in range(pixels.position.x, pixels.end.x):
			var color := image.get_pixel(x, y)
			if color.g > 0.5 and color.g > color.r * 1.5: return true
	return false

func check_field_terminal() -> void:
	clear_bag()
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	clock.running = false
	world.add_child(clock)
	clock.set_time(3, 23.75)
	var home := actor.global_transform
	var navigation: PlayerNavigation = actor.navigation
	var rv := (load("res://rv/starter_rv.tscn") as PackedScene).instantiate()
	rv.position = Vector3(300, 0, 300)
	world.add_child(rv)
	var chassis := rv.get_node("Chassis") as Chassis
	chassis.freeze = true
	await steps()
	var parked := PlayerNavigation.flat(chassis.global_position)
	var walk := func(offset: Vector3) -> void:
		actor.global_position = chassis.global_position + offset
		navigation.refresh()
		navigation.advance(actor, 0.0)

	var terminal := make_item(FieldTerminal.SCENE, Vector3(25, 1, 20)) as FieldTerminal
	var state := terminal.capture_item_state()
	check(not terminal.screen.active, "An unheld terminal displays standby")
	check(actor.add_prop_item(terminal, FieldTerminal.SCENE), "The terminal fits a normal handheld slot")
	terminal.queue_free()
	var held := actor.held_item_node as FieldTerminal
	check(held != null and held.persistent_id == state.id, "Equipping keeps the terminal's Item identity")
	if held != null:
		var reader: Node = actor.read_held_terminal()
		check(reader != null and reader.ui_instance.current_page == "manual", "Field Terminal opens the searchable manual without training")
		if reader != null: reader._close_ui()
		var known := navigation.record(state.id)
		actor.global_position = chassis.global_position + Vector3(PlayerNavigation.LINK + 50.0, 0, 0)
		navigation.refresh()
		navigation.advance(actor, 0.0)
		await steps()
		check(held.screen.active and not known.rv.is_finite() and not known.live, "A terminal that never met an RV shows no marker")
		check(held.screen.time == "23:45", "The terminal displays the owning world's time")
		var hud = actor.health_bar
		hud._process(hud.LINK_SAMPLE)
		check(hud.day_text() == "day %d" % clock.day_number(), "The HUD shows the owning world's day")

		# Ground the receiver has observed reaches the map with the RV's position.
		var antenna := chassis.get_equipment().filter(func(item: Node) -> bool: return item is SurveyAntenna)[0] as SurveyAntenna
		antenna._atlas = {Vector2i.ZERO: {Vector2i.ZERO: Vector2(3, 0)}}
		actor.global_rotation = Vector3.ZERO
		walk.call(Vector3(0, 0, 60))
		await steps()
		check(known.live and known.rv.distance_to(parked) < 0.5, "In range the terminal takes the RV's position without being asked")
		check(is_same(known.terrain, antenna.terrain), "It carries the surveyed ground")
		check(held.screen.rv_in_view() and held.screen.rv_mark().y < held.screen.centre().y, "An RV ahead is drawn above the player")
		actor.global_rotation.y = PI
		await steps()
		navigation.advance(actor, 0.0)
		held._process(0.0)
		check(held.screen.rv_mark().y > held.screen.centre().y, "Turning around turns the map")
		actor.global_rotation = Vector3.ZERO

		# The trail grows while another item is in hand.
		actor.inventory.active_slot = 1
		actor.refresh_inventory()
		for z in range(60, int(PlayerNavigation.LINK) + 60, 10): walk.call(Vector3(0, 0, z))
		check(known.trail.size() > 10, "A stowed terminal keeps the trail")
		actor.inventory.active_slot = 0
		actor.refresh_inventory()
		held = actor.held_item_node as FieldTerminal
		await steps()
		check(navigation.record(held.persistent_id) == known and not known.live, "Out of range the same record turns stale")
		check(not held.screen.rv_in_view() and held.screen._frame().grow(0.5).has_point(held.screen.rv_mark()), "A distant RV stays marked at the map's edge")
		chassis.global_position.x += 10.0
		navigation.refresh()
		navigation.advance(actor, 0.0)
		check(known.rv.distance_to(parked) < 0.5, "An RV moved out of range leaves its last report on the map")

		var outside := navigation.at
		var interior := SubViewport.new()
		interior.own_world_3d = true
		world.add_child(interior)
		var room := PoiInterior.new()
		interior.add_child(room)
		actor.reparent(room)
		actor.global_position = Vector3(5, 0, 5)
		clock.advance_game_seconds(1200.0, 0.0)
		navigation.refresh()
		navigation.advance(actor, 0.0)
		await steps()
		check(not navigation.outdoors and navigation.at == outside, "Indoors the map waits at the entrance")
		check(held.screen.active and held.screen.time == "00:05", "Indoor time keeps updating across midnight")
		hud._process(hud.LINK_SAMPLE)
		check(clock.day_number() == 4 and hud.day_text() == "day 4", "The HUD's day turns over indoors")
		actor.reparent(world)
		interior.queue_free()

		# Coming back keeps the trail; driving off ends it.
		walk.call(Vector3(0, 0, 60))
		known.ride(known._parked)
		check(not known.trail.is_empty(), "Boarding the parked RV keeps the trail")
		known.ride(known._parked + Vector2(PlayerNavigation.DEPARTED + 1.0, 0))
		check(known.trail.is_empty(), "Driving away starts a new trail")

		actor.drop_item()
		var dropped := find_item(state.id) as FieldTerminal
		check(dropped != null and dropped.capture_item_state() == state and not dropped.screen.active, "Dropping preserves saved item state and returns the display to standby")
		if dropped != null: dropped.queue_free()
	check(InventoryItemIcons.texture_for(FieldTerminal.SCENE) != InventoryItemIcons.FALLBACK, "The terminal has an inventory icon")
	actor.global_transform = home
	rv.queue_free()
	clock.queue_free()
	clear_bag()
	await steps()

func check_driving_carry() -> void:
	clear_bag()
	var rv := (load("res://rv/starter_rv.tscn") as PackedScene).instantiate()
	rv.position = Vector3(20, 0, 30)
	world.add_child(rv)
	var chassis := rv.get_node("Chassis") as Chassis
	chassis.freeze = true
	var seat := chassis.get_node("DriverSeat")
	check(actor.add_item("Field Terminal", false, FieldTerminal.SCENE), "Add a one-hand terminal")
	check(actor.add_item("Scrapper", true, "res://equipment/scrapper.tscn"), "Add two-hand equipment")
	check(actor.add_item("Pistol", false, "res://props/pistol.tscn"), "Add a small item with a two-hand stance")
	await steps()
	seat.interact_hold(actor)
	check(seat.current_driver == null, "A selected two-hand item still prevents sitting")
	# A large item may remain in a different slot after losing an arm.
	actor.inventory.active_slot = 0
	actor.refresh_inventory()
	var terminal := actor.held_item_node as FieldTerminal
	seat.interact_hold(actor)
	await steps()
	check(seat.current_driver == actor and seat.seat_camera.is_current(), "Sitting with a small item activates driving")
	var skeleton: Skeleton3D = actor.get_node("Visuals").skeleton
	var head: Vector3 = seat.to_local(skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("head")).origin))
	var dash_hood := seat.get_node("CockpitVisual/InstrumentCluster/Hood") as MeshInstance3D
	var hood_in_seat: Transform3D = seat.global_transform.affine_inverse() * dash_hood.global_transform
	check(head.y > (hood_in_seat * dash_hood.get_aabb()).end.y, "The seated driver's head clears the dashboard hood")
	var camera: Camera3D = seat.seat_camera
	var rest_eye := camera.position
	var rest_fov := camera.fov
	var neck := skeleton.find_bone("neck_01")
	camera.fov = 100.0
	for pitch in [-45.0, -80.0]:
		for yaw in [-120.0, 120.0, 0.0]:
			camera.rotation_degrees = Vector3(pitch, yaw, 0.0)
			await steps()
			var neckline := skeleton.to_global(skeleton.get_bone_global_pose(neck).origin)
			check(not camera.is_position_in_frustum(neckline), "Looking down at pitch %s and yaw %s keeps the open neckline out of view" % [pitch, yaw])
	check(camera.position.z < rest_eye.z and camera.position.y < rest_eye.y, "Looking down moves the driver's eye forward and down")
	camera.fov = rest_fov
	camera.rotation = seat.REST_CAMERA_ROTATION
	await steps()
	check(camera.position.is_equal_approx(rest_eye), "Looking ahead returns the driver's eye to the road view")
	var toggle := InputEventAction.new()
	toggle.action = &"toggle_control_hints"
	toggle.pressed = true
	var hints = ray._control_hints
	check(not hints.visible, "The main-game driving guide starts hidden")
	ray._input(toggle)
	ray._update_control_hints()
	check(hints.visible and hints._bindings == {"B": "Start engine"}, "J shows the next driving key while seated")
	var previous_size := root.size
	root.size = Vector2i(960, 540)
	await steps()
	check(hints.visible and Rect2(Vector2.ZERO, Vector2(root.size)).encloses(hints._layout.get_global_rect()),
		"The driving guide fits the short window")
	root.size = previous_size
	ray._input(toggle)
	check(not hints.visible, "J hides the driving guide while seated")
	var carry := actor.get_node("Visuals/Carry")
	var wheel := seat.get_node("CockpitVisual/SteeringTilt/SteeringWheel") as Node3D
	await steps(20)
	var raised_palm: Vector3 = carry._palm_position("R")
	for direction in [&"move_right", &"move_left"]:
		Input.action_press(direction)
		await steps(30)
		Input.action_release(direction)
		var turn_sign := 1.0 if direction == &"move_left" else -1.0
		check(wheel.rotation.y * turn_sign > .25, "Steering input turns the wheel while holding an item")
		var rim := wheel.to_global(Vector3(-.211, .018, -.07))
		check(carry._palm_position("L").distance_to(rim) < .06, "Left hand follows the turning rim")
		check(terminal.is_visible_in_tree() and carry._palm_position("R").distance_to(terminal.get_node("GripRight").global_position) < .01, "Right hand retains the visible terminal on the turn")
		check(terminal.screen.active, "The held display continues to update in the seat")

	var hotbar := InputEventAction.new()
	hotbar.action = &"hotbar_2"
	hotbar.pressed = true
	seat._unhandled_input(hotbar)
	check(actor.inventory.active_slot == 0 and seat.current_driver == actor, "Seated hotbar refuses the large item without interrupting driving")
	await steps(35)
	var scroll := InputEventMouseButton.new()
	scroll.button_index = MOUSE_BUTTON_WHEEL_DOWN
	scroll.pressed = true
	seat._unhandled_input(scroll)
	check(actor.inventory.active_slot == 2 and actor.held_item_node is Pistol and not actor.held_item_node.visible, "Scrolling skips the large item and the pistol stays holstered")
	await steps(4)
	var rim_right := wheel.to_global(Vector3(.211, .018, -.07))
	var lowering_palm: Vector3 = carry._palm_position("R")
	check(lowering_palm.distance_to(raised_palm) < .12 and lowering_palm.distance_to(rim_right) > .12, "Stowing eases the right hand back toward the wheel")
	await steps(20)
	var steering_palm: Vector3 = carry._palm_position("R")
	check(steering_palm.distance_to(rim_right) < .06, "The right hand returns to the wheel after stowing")
	hotbar.action = &"hotbar_1"
	seat._unhandled_input(hotbar)
	terminal = actor.held_item_node as FieldTerminal
	check(carry._palm_position("R").distance_to(steering_palm) < .01, "Equipping between physics ticks leaves the hand in place")
	await steps(6)
	var lifting_palm: Vector3 = carry._palm_position("R")
	check(lifting_palm.distance_to(steering_palm) > .04 and lifting_palm.distance_to(raised_palm) > .12, "The right hand passes through an intermediate pose during the lift")
	check(terminal != null and terminal.visible and lifting_palm.distance_to(terminal.get_node("GripRight").global_position) < .01, "The terminal stays attached to the moving palm")
	await steps(20)
	check(carry._palm_position("R").distance_to(raised_palm) < .04, "The lift settles at the raised grip")

	actor.body_state.sever(&"left_arm")
	actor.refresh_inventory()
	await steps()
	check(seat.current_driver == actor and not actor.held_item_node.visible, "A driver with one arm keeps steering and stows the item")
	actor.body_state.reset()
	actor.refresh_inventory()
	terminal = actor.held_item_node as FieldTerminal
	seat.exit_seat(true)
	actor.set_physics_process(false)
	await steps()
	check(actor.seated_in == null and actor.camera.is_current() and terminal.visible, "Leaving the seat restores walking carry")
	rv.queue_free()
	actor.position = Vector3(20, 1, 20)
	actor.rotation = Vector3.ZERO
	clear_bag()
	await steps()

func _init() -> void: run.call_deferred()

func check(value: bool, note: String) -> void:
	if not value: failures.append(note)

func steps(count: int = 2) -> void:
	for index in count:
		await physics_frame
		await process_frame

func find_item(id: String) -> Item:
	for child in entities.get_children():
		if child is Item and child.persistent_id == id and not child.presentation_only and not child.is_queued_for_deletion(): return child
	return null

func make_item(path: String, at: Vector3) -> Item:
	var item := load(path).instantiate() as Item
	item.position = at
	entities.add_child(item)
	return item

func clear_bag() -> void:
	actor.cancel_equipment_placement()
	actor.inventory.items.clear()
	actor.inventory.active_slot = 0
	actor.refresh_inventory()

func check_drop_keeps_slot() -> void:
	clear_bag()
	const SCRAP := "res://props/scrap.tscn"
	for index in PlayerInventory.MAX_SLOTS:
		check(actor.add_item("Scrap", false, SCRAP), "Fill a hotbar slot for the drop test")
	var drop := InputEventAction.new()
	drop.action = &"drop_item"
	drop.pressed = true
	var middle := floori(PlayerInventory.MAX_SLOTS / 2.0)
	var last := PlayerInventory.MAX_SLOTS - 1
	var original: Array[Dictionary] = actor.inventory.items.duplicate(true)
	actor._set_active_slot(middle)
	actor._unhandled_input(drop)
	var released := find_item(original[middle].state.id)
	var slot: Control = actor.inventory_ui.slots_container.get_child(middle)
	check(actor.inventory.active_slot == middle and actor.inventory.active_item().is_empty()
		and actor.held_item_node == null, "Dropping from a middle slot leaves that slot selected and the player's hands empty")
	check(slot.get_node("Selection").visible and slot.get_node("EmptyMark").visible,
		"The HUD highlights the vacated slot")
	for index in PlayerInventory.MAX_SLOTS:
		if index != middle:
			check(actor.inventory.items[index] == original[index], "Dropping leaves the other items at their original indices")
	actor._unhandled_input(drop)
	check(actor.inventory.item_count() == last, "Dropping again from the empty slot keeps the remaining items")
	check(released != null and released.pickup(actor).begins_with("Picked up")
		and actor.inventory.active_item().get("state", {}).get("id") == original[middle].state.id
		and actor.held_item_node != null, "A pickup can refill and equip the vacated slot in an otherwise full bag")
	actor._set_active_slot(last)
	actor._unhandled_input(drop)
	check(actor.inventory.active_slot == last and actor.inventory.active_item().is_empty()
		and actor.held_item_node == null, "Dropping from the last slot keeps its selection")
	var last_item := find_item(original[last].state.id)
	if last_item != null: last_item.queue_free()
	clear_bag()

func check_corpse_preview_and_release() -> void:
	const CORPSE := "res://props/corpse.tscn"
	var corpse := make_item(CORPSE, actor.global_position + Vector3.RIGHT * 3.0) as CorpseProp
	var id := corpse.persistent_id
	await steps()
	if not actor.add_prop_item(corpse, CORPSE):
		check(false, "Pick up initialized remains")
		corpse.queue_free()
		return
	corpse.queue_free()
	if actor.enter_equipment_placement():
		var preview := actor.placement.placing_equipment as CorpseProp
		await steps()
		var pickup := preview.get_node("PickupShape") as CollisionShape3D
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = pickup.shape
		query.transform = pickup.global_transform
		query.collision_mask = 2
		var hits := preview.get_world_3d().direct_space_state.intersect_shape(query)
		check(preview.initialized and not hits.any(func(hit): return hit.collider == preview),
			"Deferred corpse preview setup leaves the pickup proxy out of layer 2 queries")
		actor.cancel_equipment_placement()
	else:
		check(false, "Enter placement with carried remains")
	var chassis := preload("res://rv/chassis.tscn").instantiate() as Chassis
	chassis.position = actor.global_position + Vector3.RIGHT * 4.0
	chassis.freeze = true
	world.add_child(chassis)
	var previous_velocity: Vector3 = actor.velocity
	actor.velocity = Vector3.ZERO
	actor.rv_support.rv = chassis
	for turn_rate in [0.0, 1.2]:
		chassis.linear_velocity = Vector3(4, 0, 1)
		chassis.angular_velocity = Vector3.UP * turn_rate
		var release_point: Vector3 = actor.held_item_node.global_position
		var carrier := chassis.linear_velocity + chassis.angular_velocity.cross(release_point - chassis.global_position)
		var toss := -actor.basis.z * 3.0
		actor.drop_item()
		var dropped := find_item(id) as CorpseProp
		if dropped == null:
			check(false, "Dropping held remains creates a world corpse")
			break
		dropped._initialize()
		check(dropped.initialized and not dropped.bodies.is_empty() and dropped.bodies.values().all(
			func(bone: PhysicalBone3D): return (bone.linear_velocity - toss).is_equal_approx(carrier)),
			"All dropped corpse bones inherit release-point velocity at turn rate %s" % turn_rate)
		var picked_up: bool = actor.add_prop_item(dropped, CORPSE)
		dropped.queue_free()
		if not picked_up:
			check(false, "Pick the released remains back up")
			break
	actor.rv_support.clear()
	actor.velocity = previous_velocity
	chassis.queue_free()
	clear_bag()
	await steps()

func right_mouse_event(pressed: bool) -> InputEventMouseButton:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.pressed = pressed
	return event

func food_button(pressed: bool) -> void:
	actor._input(right_mouse_event(pressed))

func check_survival() -> void:
	var whole := PlayerSurvival.new()
	var split := PlayerSurvival.new()
	var fed_seconds := PlayerSurvival.MAX_HUNGER / PlayerSurvival.DRAIN_PER_SECOND
	var starvation := PlayerSurvival.STARVATION_SECONDS
	check(whole.advance(fed_seconds) == 0 and is_zero_approx(whole.hunger), "Hunger reaches zero at its configured depletion time")
	check(whole.advance(starvation - 0.01) == 0 and whole.advance(.01) == 1, "Starvation first damages at its configured interval")
	var split_ticks := 0
	for step in 1205: split_ticks += split.advance((fed_seconds + starvation) / 1205.0)
	check(is_zero_approx(split.hunger) and split_ticks == 1 and is_zero_approx(split.starvation_elapsed), "Frame partition preserves zero crossing and starvation boundary")
	var crossed := PlayerSurvival.new()
	crossed.hunger = PlayerSurvival.DRAIN_PER_SECOND * 2.0
	var remainder := starvation * 0.2
	check(crossed.advance(2.0 + 2.0 * starvation + remainder) == 2 and is_equal_approx(crossed.starvation_elapsed, remainder), "Only the post-zero portion of a frame counts toward starvation")
	for invalid: Variant in [{}, {"hunger": NAN, "starvation_elapsed": 0.0}, {"hunger": -1.0, "starvation_elapsed": 0.0}, {"hunger": PlayerSurvival.MAX_HUNGER + 1.0, "starvation_elapsed": 0.0}, {"hunger": true, "starvation_elapsed": 0.0}, {"hunger": 0.0, "starvation_elapsed": starvation}, {"hunger": 1.0, "starvation_elapsed": .1}]:
		check(not PlayerSurvival.valid_state(invalid), "Malformed survival state is refused: " + str(invalid))
	var saved := crossed.capture()
	whole.restore(saved)
	whole.restore({"hunger": 999.0})
	check(whole.capture() == saved, "Validated survival restore is exact and refuses malformed replacement")
	whole.nourish(200.0)
	check(whole.hunger == 100.0 and whole.starvation_elapsed == 0.0, "Nutrition caps hunger and clears starvation progress")
	actor.survival.hunger = 40.0
	actor.current_stamina = 0.0
	actor._update_stamina(1.0, false)
	check(actor.current_stamina == 18.0, "Hunger 40 retains full stamina recovery")
	actor.survival.hunger = 39.99
	actor.current_stamina = 0.0
	actor._update_stamina(1.0, false)
	check(actor.current_stamina == 9.0, "Below 40 halves stamina recovery")
	var san_before_recovery_checks: float = actor.survival.san
	var stamina_before_recovery_checks: float = actor.current_stamina
	actor.survival.hunger = 40.0
	for sample in [Vector2(50.0, 18.0), Vector2(25.0, 11.25), Vector2(0.0, 9.0), Vector2(-50.0, 7.2)]:
		actor.survival.san = sample.x
		actor.current_stamina = 0.0
		actor._update_stamina(1.0, false)
		check(is_equal_approx(actor.current_stamina, sample.y), "Stamina recovers %.2f per second at %.0f SAN" % [sample.y, sample.x])
	actor.survival.hunger = 39.99
	actor.current_stamina = 0.0
	actor._update_stamina(1.0, false)
	check(is_equal_approx(actor.current_stamina, 3.6), "Low hunger halves the stamina recovery rate already reduced by negative SAN")
	actor.survival.san = san_before_recovery_checks
	actor.current_stamina = stamina_before_recovery_checks
	Input.action_press("sprint")
	actor.survival.hunger = 20.01
	check(actor._can_sprint(true), "Hunger above 20 permits sprint")
	actor.survival.hunger = 20.0
	check(not actor._can_sprint(true), "Hunger exactly 20 blocks sprint immediately")
	Input.action_release("sprint")
	var start := StartRun.new()
	start.name = "StartRun"
	world.add_child(start)
	actor.survival.reset()
	var survival_step := 60.0
	var hunger_drain := survival_step * PlayerSurvival.DRAIN_PER_SECOND
	var san_drain := survival_step / 60.0 * PlayerSanity.RATES.day
	actor._advance_survival(survival_step)
	check(actor.survival.hunger == PlayerSurvival.MAX_HUNGER, "Preparing opening stops hunger")
	check(actor.survival.san == PlayerSurvival.MAX_SAN, "Preparing opening stops passive SAN drain")
	start.phase = "started"
	actor.in_ui_mode = true
	actor.settings_open = true
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - hunger_drain), "World simulation continues hunger through UI and settings")
	actor.in_ui_mode = false
	actor.settings_open = false
	var manager := PoiInstanceManager.new()
	manager.name = "PoiInstances"
	world.add_child(manager)
	manager.busy = true
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - hunger_drain), "Outdoor POI transition stops hunger before reparent")
	var indoor := Node3D.new()
	manager.add_child(indoor)
	actor.reparent(indoor)
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - hunger_drain), "Owning POI transition stops hunger after reparent")
	manager.busy = false
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - 2.0 * hunger_drain), "Indoor exploration continues the same player survival state")
	check(is_equal_approx(actor.survival.san, PlayerSurvival.MAX_SAN - 2.0 * san_drain), "SAN shares hunger's UI, indoor, and transition simulation rules")
	actor.reparent(world)
	world.set_meta("checkpoint_staging", true)
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - 2.0 * hunger_drain), "Checkpoint staging cannot simulate hunger")
	world.remove_meta("checkpoint_staging")
	var checkpoint := root.get_node("Checkpoint")
	checkpoint.loading = true
	actor._advance_survival(survival_step)
	check(is_equal_approx(actor.survival.hunger, PlayerSurvival.MAX_HUNGER - 2.0 * hunger_drain), "Checkpoint loading stops hunger")
	check(is_equal_approx(actor.survival.san, PlayerSurvival.MAX_SAN - 2.0 * san_drain), "Staging and checkpoint loading stop SAN loss")
	checkpoint.loading = false
	actor.drain_san(actor.survival.san)
	check(actor.health_bar.values[3] == 0, "SAN HUD shows zero")
	var hud = actor.health_bar
	hud.set_stamina(0.0, actor.MAX_STAMINA)
	check(hud._ink(3) == RVTerminalTheme.FAULT and hud._ink(hud.STAMINA) == RVTerminalTheme.INK, "An empty reading turns red, spent stamina does not")
	hud.set_stamina(0.01, actor.MAX_STAMINA)
	check(hud.ticks[hud.STAMINA] == 1, "A bar keeps one tick until it is empty")
	hud.set_stamina(actor.current_stamina, actor.MAX_STAMINA)
	for factor: float in [1.0, 1.25, 1.5, 2.0, 3.0]:
		var dot := RVTerminalTheme.dot(factor)
		check(dot >= 1.0 and dot == roundf(dot), "Console font pixels cover whole screen pixels at HUD scale %s" % factor)
	actor.drain_san(0.25)
	actor._advance_survival(1.0)
	check(actor.survival.san == -0.25 and actor.health_bar.ticks[3] == 0 and actor.health_bar.values[3] == -1, "Hostile loss passes below zero, passive loss preserves debt, and HUD shows the negative value")
	actor.survival.restore({"hunger": 0.0, "starvation_elapsed": starvation - 1.0})
	actor.damage_cooldown = .4
	actor.current_player_health = 100.0
	actor._advance_survival(1.0)
	check(actor.current_player_health == 99.0 and actor.damage_cooldown == .4, "Starvation bypasses combat cooldown without changing immunity")
	check(actor.injury_effects._fatigue > 0.0 and actor.injury_effects._black_start < 0.0 and actor.injury_effects._ring_start < 0.0,
		"Starvation triggers fatigue without a sudden-injury blackout or ringing")
	actor.is_player_dead = true
	actor._advance_survival(10.0)
	check(actor.current_player_health == 99.0 and actor.survival.starvation_elapsed == 0.0, "Dead player stops hunger and starvation")
	actor.is_player_dead = false
	actor.damage_cooldown = 0.0
	actor.current_player_health = 100.0
	actor.current_stamina = 100.0
	actor.survival.reset()
	start.free()
	manager.free()

# Rendered runs hold the eyelids closed for one draw. Split the simulated
# advance there so the same reopening checks run with and without a GPU.
func _advance_blink(advance: Callable, past_end := .01) -> void:
	var effects: PlayerSanEffects = actor.san_effects
	if DisplayServer.get_name() != "headless":
		advance.call(effects._blink_remaining - effects._blink_open_duration() + .001)
		await process_frame
	advance.call(effects._blink_remaining + past_end)

func check_san_effects() -> void:
	var effects: PlayerSanEffects = actor.san_effects
	var walk := PlayerSanEffects.InputMode.WALK
	var drive := PlayerSanEffects.InputMode.DRIVE
	effects._rng.seed = 7
	actor.survival.san = 20.0
	actor._advance_san_effects(.01)
	check(not effects._overlay.visible and effects.walk_direction(Vector2.UP) == Vector2.UP, "SAN at exactly 20 leaves vision and movement clear")
	actor.survival.san = 19.99
	actor._advance_san_effects(.01)
	effects._blink_wait = 0.0
	actor._advance_san_effects(.01)
	check(effects._overlay.visible and effects.walk_direction(Vector2.UP) == Vector2.UP, "Blink can occur independently of directional disruption")
	effects._blink_wait = 1.0
	await _advance_blink(actor._advance_san_effects)
	check(not effects._overlay.visible, "Blink clears quickly")
	effects._blink_wait = 0.0
	actor._advance_san_effects(.01)
	check(effects._overlay.visible, "Blink can recur while SAN stays low")
	actor.settings_open = true
	actor._advance_san_effects(.01)
	check(not effects._overlay.visible and effects.walk_direction(Vector2.UP) == Vector2.UP, "Settings suspends blinking and input effects")
	actor.settings_open = false

	var previous_wait := Vector3.ONE
	for san in [19.0, 10.0, 0.0, -5.0, -30.0]:
		effects.reset()
		effects.advance(.01, san, walk)
		effects._delay_wait = 1.0
		effects._misdirection_wait = 1.0
		effects._blink_wait = 1.0
		effects.advance(.5, san, walk)
		var remaining := Vector3(effects._delay_wait, effects._misdirection_wait, effects._blink_wait)
		check(remaining.x < previous_wait.x and remaining.y < previous_wait.y and remaining.z < previous_wait.z, "Delay, misdirection, and blinking become more likely as SAN falls to %s" % san)
		previous_wait = remaining
	var previous_sample := Vector4.ZERO
	for san in [19.0, 0.0, -30.0]:
		effects.reset()
		effects.advance(.01, san, walk)
		effects._rng.seed = 23
		effects._blink_wait = 1.0
		effects._delay_wait = 0.0
		effects._misdirection_wait = 0.0
		effects.advance(.01, san, walk)
		var sample := Vector4(effects._delay_seconds, effects._delay_remaining, effects._misdirection_strength, effects._misdirection_duration)
		check(sample.x > previous_sample.x and sample.y > previous_sample.y and sample.z > previous_sample.z and sample.w > previous_sample.w, "Matched random draws yield longer and stronger directional effects at SAN %s" % san)
		previous_sample = sample
	effects.reset()

	effects.advance(.01, 0.0, walk)
	effects._delay_wait = 1.0
	effects._misdirection_wait = 1.0
	for sample in 20:
		effects.advance(.02, 0.0, walk)
		effects.walk_direction(Vector2.LEFT)
	effects._delay_wait = 0.0
	effects.advance(.01, 0.0, walk)
	effects._delay_wait = 1.0
	var delay := effects._delay_seconds
	check(effects.walk_direction(Vector2.RIGHT) == Vector2.LEFT, "Delayed movement briefly uses the earlier direction")
	effects.advance(delay * .9, 0.0, walk)
	check(effects.walk_direction(Vector2.RIGHT) == Vector2.LEFT, "The previous direction persists long enough for the delay to register")
	effects.advance(delay * .2, 0.0, walk)
	check(effects.walk_direction(Vector2.RIGHT) == Vector2.RIGHT, "Delayed movement delivers the new direction within the brief delay")
	effects._delay_remaining = .12
	check(effects.walk_direction(Vector2.UP) == Vector2.RIGHT, "The last part of a delay still queues new input")
	effects.advance(.1, 0.0, walk)
	check(effects.walk_direction(Vector2.ZERO) == Vector2.UP, "The shortened delay delivers a late tap before the episode ends")
	effects.advance(.01, 20.0, walk)
	check(effects.walk_direction(Vector2.RIGHT) == Vector2.RIGHT, "Recovering to 20 immediately clears delayed input")

	effects.advance(.01, -5.0, walk)
	effects._delay_wait = 1.0
	effects._misdirection_wait = 0.0
	effects.advance(.01, -5.0, walk)
	effects._misdirection_duration = 2.0
	effects._misdirection_strength = 1.0
	effects._sway_period = 1.0
	effects._sway_phase = PI / 2.0
	effects._side = 1.0
	effects._misdirection_remaining = 2.0
	check(effects.walk_direction(Vector2.UP).is_equal_approx(Vector2.UP), "Walking bias starts smoothly at zero")
	effects._misdirection_remaining = 1.9
	var onset := absf(effects.walk_direction(Vector2.UP).x)
	effects._sway_phase = -PI / 2.0
	effects._misdirection_remaining = 1.5
	var biased_direction := effects.walk_direction(Vector2.UP)
	check(onset > 0.0 and absf(biased_direction.x) > onset and biased_direction.y < 0.0, "A walking sway grows into a lateral bias while retaining forward movement")
	var idle_sway := absf(effects.walk_direction(Vector2.ZERO).x)
	check(idle_sway > 0.0 and idle_sway < absf(biased_direction.x), "The same sway gives an idle player a smaller sidestep")
	effects._misdirection_remaining = .01
	effects._sway_phase = PI / 2.0 - TAU * 1.99
	check(absf(effects.walk_direction(Vector2.UP).x) < onset, "Walking bias fades before the episode ends")
	effects.advance(0.0, -5.0, drive)
	check(effects.driving_input(.6, .4).is_equal_approx(Vector2(.6, .4)), "Walking disruption does not carry over to driving inputs")
	effects.driving_input(0.0, 0.0)
	effects._delay_wait = 0.0
	effects._misdirection_wait = 1.0
	effects.advance(.01, -5.0, drive)
	effects._delay_wait = 1.0
	check(is_zero_approx(effects.driving_input(.6, 1.0).y), "A delayed throttle tap starts with no acceleration")
	effects.advance(.1, -5.0, drive)
	check(is_zero_approx(effects.driving_input(.6, 0.0).y), "Releasing the throttle takes effect immediately")
	effects.advance(effects._delay_seconds - .05, -5.0, drive)
	check(effects.driving_input(.6, 0.0).is_equal_approx(Vector2(.6, 0.0)), "A released throttle tap cannot accelerate later while the steering sample still arrives")
	effects.advance(.01, -5.0, PlayerSanEffects.InputMode.NONE)
	check(effects.driving_input(.6, .4).is_equal_approx(Vector2(.6, .4)), "Leaving active controls clears the driving episode")
	effects.reset()
	actor.survival.reset()

func check_medium_san_vision() -> void:
	var effects: PlayerSanEffects = actor.san_effects
	var walk := PlayerSanEffects.InputMode.WALK
	var settings := root.get_node("GameSettings")
	var viewport := actor.get_viewport()
	settings.register_viewport(viewport)
	var grade: ColorRect = settings.viewport_effect(viewport)
	var vision_material := grade.material as ShaderMaterial
	var base_preferences := {&"retro": false, &"shadow_trim": 0.0, &"saturation": 1.0}
	var previous_preferences := {}
	for key in base_preferences:
		previous_preferences[key] = settings.get_setting(key)
		settings.set_setting(key, base_preferences[key], false)
	check(not grade.visible, "The shared filter starts hidden with neutral base preferences")
	settings.preview_shadow_trim(0.5)
	settings.set_san_vision(viewport, 0, 0.5, 0.0)
	settings.set_san_vision(viewport, 0, 0.0, 0.0)
	check(grade.visible and is_equal_approx(float(vision_material.get_shader_parameter("shadow_trim")), 0.5), "Clearing SAN vision keeps the shadow trim preview active")
	settings.clear_shadow_trim_preview()
	check(not grade.visible, "Clearing both effects hides the shared filter")
	var previous_blink := 0.0
	for san in [19.0, 0.0, -30.0]:
		effects.reset()
		effects.advance(.01, san, walk)
		effects._rng.seed = 23
		effects._long_blink_wait = 1.0
		effects._blink_wait = 0.0
		effects.advance(.01, san, walk)
		check(effects._overlay.visible and not effects._long_blink and effects._blink_duration > previous_blink, "A matched ordinary blink lasts longer at lower SAN %s" % san)
		previous_blink = effects._blink_duration

	var profile := PlayerSanEffects.VisionProfile.NEGATIVE
	var start_first_vision := func(severity: float) -> void:
		effects._start_vision(profile, severity)
	effects.reset()
	effects.advance(.01, 10.0, walk)
	effects.vision_blink_reopening.connect(start_first_vision, Object.CONNECT_ONE_SHOT)
	effects._blink_wait = 0.0
	effects._long_blink_wait = 0.0
	effects.advance(.01, 10.0, walk)
	check(effects._overlay.visible and not effects._long_blink and not grade.visible, "A blink above zero SAN starts normally with no grade change while closing")
	await _advance_blink(effects.advance.bind(10.0, walk))
	check(effects._vision_profile == profile and grade.visible, "Ordinary reopening below 20 SAN can enable vision distortion above zero")

	effects.reset()
	effects.advance(.01, 0.0, walk)
	effects.vision_blink_reopening.connect(start_first_vision, Object.CONNECT_ONE_SHOT)
	effects._blink_wait = 1.0
	effects._long_blink_wait = 0.0
	effects.advance(.01, 0.0, walk)
	check(effects._long_blink and effects._overlay.visible and effects._blink_duration > previous_blink, "A long blink becomes eligible at zero SAN")
	effects.advance(.25, 0.0, walk)
	var closure := float(effects._eyelids.get_shader_parameter("closure"))
	check(closure > .9 and not grade.visible and effects._vision_profile == -1, "Closed eyelids leave the normal grade in place until reopening")
	await _advance_blink(effects.advance.bind(0.0, walk), -.1)
	check(grade.visible and float(vision_material.get_shader_parameter("san_amount")) > 0.0, "Reopening the eyes can enable the shared filter")
	effects._blink_wait = 10.0
	effects._long_blink_wait = 10.0
	effects.advance(.6, 0.0, walk)
	check(not effects._overlay.visible and effects._vision_elapsed > 0.0 and grade.visible, "The filter persists and its duration advances between blinks")
	check(int(vision_material.get_shader_parameter("san_profile")) == profile and float(vision_material.get_shader_parameter("san_elapsed")) > 0.0, "The shared filter receives the active profile and elapsed time")
	for blink in 3:
		effects._blink_wait = 0.0
		effects.advance(.01, 10.0, walk)
		await _advance_blink(effects.advance.bind(10.0, walk))
		check(effects._vision_profile == profile and grade.visible, "An early reopening keeps the same filter even after SAN rises above zero")
	effects._blink_wait = 100.0
	effects._long_blink_wait = 100.0
	effects.advance(effects._vision_duration - effects._vision_elapsed + .5, 10.0, walk)
	check(not effects._overlay.visible and effects._vision_elapsed >= effects._vision_duration and effects._vision_profile == profile and grade.visible, "The expired filter stays until the next blink reopens")
	effects._blink_wait = 0.0
	effects.advance(.01, 0.0, walk)
	check(effects._vision_profile == profile and grade.visible, "Closing the next blink still leaves the expired filter in place")
	await _advance_blink(effects.advance.bind(0.0, walk))
	check(effects._vision_profile != profile, "The next reopening clears or replaces the expired filter")
	for key in base_preferences:
		check(settings.get_setting(key) == base_preferences[key], "SAN does not change the player's base filter preference for " + String(key))
	effects._start_vision(profile, .5)
	effects.advance(.01, 0.0, walk)
	check(grade.visible, "The shared filter is active before SAN recovery")
	effects._blink_wait = 1.0
	effects.advance(.01, 0.01, walk)
	check(not effects._long_blink and grade.visible, "Returning above zero preserves the active SAN grade")
	effects._blink_wait = 0.0
	effects.advance(.01, 0.01, walk)
	check(effects._overlay.visible and not effects._long_blink, "An ordinary blink remains eligible above zero SAN")
	var elapsed_before_suspend := effects._vision_elapsed
	effects.advance(2.0, 0.01, PlayerSanEffects.InputMode.NONE)
	check(not effects._overlay.visible and effects._vision_profile == profile and grade.visible and effects._vision_elapsed == elapsed_before_suspend, "Suspending controls stops the blink and pauses the active grade timer")
	effects.advance(.01, 0.01, walk)
	check(effects._vision_profile == profile and grade.visible and is_equal_approx(effects._vision_elapsed, elapsed_before_suspend + .01), "Resuming controls continues the same grade timer")
	actor.survival.san = 19.0
	actor.recover_san(1.0)
	check(actor.survival.san == 20.0 and grade.visible, "SAN recovery keeps the grade until the recovery blink")
	actor.survival.advance(.01)
	actor._advance_san_effects(.01)
	check(effects._overlay.visible and effects._vision_profile == profile and grade.visible, "A recovery blink closes with the active grade still in place")
	await _advance_blink(actor._advance_san_effects)
	check(effects._vision_profile == -1 and not grade.visible and is_zero_approx(float(vision_material.get_shader_parameter("san_amount"))), "Reopening the recovery blink clears the active grade")
	actor.survival.reset()

	var interior := SubViewport.new()
	viewport.add_child(interior)
	settings.register_viewport(interior, true)
	var interior_grade: ColorRect = settings.viewport_effect(interior)
	effects.advance(0.0, 0.0, walk)
	effects._start_vision(profile, .5)
	effects.advance(.01, 0.0, walk)
	check(grade.visible, "The source viewport has an active SAN grade")
	effects.reparent(interior)
	effects.advance(.1, 0.0, walk)
	check(not grade.visible and interior_grade.visible, "An active SAN grade follows its viewport and clears the source")
	effects.reparent(actor)
	check(not interior_grade.visible, "Leaving the interior clears its SAN grade")
	effects.reset()
	interior.free()
	for key in previous_preferences:
		settings.set_setting(key, previous_preferences[key], false)

func check_san_vision_chances() -> void:
	var effects: PlayerSanEffects = actor.san_effects
	var profile := PlayerSanEffects.VisionProfile.NEGATIVE
	var previous := Vector2i.ZERO
	var previous_duration := 0.0
	for severity in [0.05, 0.5, 0.9]:
		effects._rng.seed = 83
		effects._start_vision(profile, severity)
		check(effects._vision_duration >= 12.0 and effects._vision_duration <= 36.0 and effects._vision_duration > previous_duration, "The same random draw gives a longer grade at lower SAN within 12–36 seconds")
		previous_duration = effects._vision_duration
		effects._rng.seed = 83
		var counts := Vector2i.ZERO
		for draw in 1000:
			effects._end_vision()
			effects._advance_vision_on_blink(severity)
			if effects._vision_profile >= 0: counts.x += 1
			effects._start_vision(profile, severity)
			effects._vision_elapsed = effects._vision_duration
			effects._advance_vision_on_blink(severity)
			if effects._vision_profile >= 0: counts.y += 1
		check(counts.x > previous.x and counts.y > previous.y, "Starting and extending vision become likelier as SAN falls")
		if severity == 0.05:
			check(counts.x < 60 and counts.y < 60, "Vision changes stay rare near 20 SAN")
		if severity == 0.5:
			check(abs(counts.x - 405) < 55 and abs(counts.y - 350) < 55, "Zero SAN retains the 40.5% start and 35% continuation chances")
		previous = counts
	effects.reset()

func check_long_blink_distribution() -> void:
	var effects: PlayerSanEffects = actor.san_effects
	const DRAW_COUNT := 40000
	var averages: Array[float] = []
	for severity in [0.5, 0.9]:
		effects._rng.seed = 83
		var total := 0.0
		var shortest := INF
		var longest := -INF
		var rare_closures := 0
		var endpoint_draws := 0
		for draw in DRAW_COUNT:
			var duration := effects._sample_long_blink_duration(severity)
			total += duration
			shortest = minf(shortest, duration)
			longest = maxf(longest, duration)
			if duration >= 15.0: rare_closures += 1
			if duration == 1.5 or duration == 16.0: endpoint_draws += 1
		averages.append(total / DRAW_COUNT)
		check(shortest >= 1.5 and longest <= 16.0 and endpoint_draws == 0, "Long closures stay within 1.5–16 seconds without piling up at the limits")
		check(rare_closures < DRAW_COUNT * .001, "Closures of 15 seconds or more account for less than 0.1 percent")
		if severity == 0.9: check(rare_closures > 0, "Closures of 15–16 seconds are possible at very low SAN")
	check(averages[1] > averages[0] + .7, "Long closures last longer on average as SAN falls below zero")

func check_eating() -> void:
	clear_bag()
	var path: String = FoodCatalog.SCENES[0]
	check(actor.add_item("Renamed meal", false, path), "Food scene receives canonical inventory identity")
	food_button(false)
	food_button(true)
	check(not actor.consumables.using_item, "Full hunger refuses eating")
	var sfx := root.get_node("Sfx")
	sfx.stop_all()
	var eating := preload("res://assets/audio/events/actions/eat.tres")
	actor.survival.hunger = 80.0
	actor.current_player_health = 67.0
	actor.current_stamina = 53.0
	food_button(false)
	food_button(true)
	actor.crouching = true
	actor.consumables.advance(actor, 1.99)
	check(actor.consumables.using_item and actor.inventory.items.size() == 1, "Crouching allows hold progress without early consumption")
	check(not sfx._voices.any(func(v): return v.playing and v.stream in eating.samples), "Eating waits for commit")
	actor.consumables.advance(actor, .01)
	check(sfx._voices.any(func(v): return v.playing and v.stream in eating.samples), "Committed meal plays foley")
	check(actor.inventory.items.is_empty() and actor.survival.hunger == 100.0 and actor.current_player_health == 67.0 and actor.current_stamina == 53.0, "Two-second eat consumes exactly one and caps nutrition without healing")
	actor.crouching = false
	actor.add_item("Meal", false, path)
	actor.survival.hunger = 50.0
	food_button(true)
	check(not actor.consumables.using_item, "Held button cannot repeat after completion")
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, 1.0)
	actor.damage_cooldown = .1
	actor.take_damage(1.0)
	check(actor.consumables.using_item, "Rejected combat hit does not cancel eating")
	actor.damage_cooldown = 0.0
	actor.take_damage(1.0)
	check(not actor.consumables.using_item and actor.inventory.items.size() == 1, "Actual damage cancels eating without consuming")
	actor.consumables.advance(actor, 5.0)
	food_button(true)
	check(not actor.consumables.using_item, "Interrupted hold needs a fresh release and press")
	for reason: String in ["sprint", "jump", "settings", "ui", "climb", "seat", "dead", "arm", "slot", "identity", "remove", "placement"]:
		clear_bag()
		actor.add_item("Meal", false, path)
		actor.add_item("Second meal", false, path)
		food_button(false)
		food_button(true)
		actor.consumables.advance(actor, 1.0)
		match reason:
			"sprint", "jump":
				var event := InputEventAction.new()
				event.action = reason
				event.pressed = true
				actor._input(event)
			"settings": actor.set_settings_open(true)
			"ui": actor.enter_ui_mode()
			"climb": actor.locomotion_state = actor.LocomotionState.CLIMBING
			"seat": actor.seated_in = world
			"dead": actor.is_player_dead = true
			"arm":
				actor.body_state.sever(&"left_arm")
				actor.body_state.sever(&"right_arm")
			"slot": actor._set_active_slot(1)
			"identity": actor.inventory.items[0].state.id = "replacement-id"
			"remove": actor.inventory.items.remove_at(0)
			"placement": actor.enter_equipment_placement()
		actor.consumables.advance(actor, 2.0)
		check(not actor.consumables.using_item and actor.survival.hunger == 50.0, "Eating interruption is atomic: " + reason)
		actor.is_player_dead = false
		actor.locomotion_state = actor.LocomotionState.NORMAL
		actor.seated_in = null
		actor.in_ui_mode = false
		actor.set_settings_open(false)
		actor.body_state.reset()
		actor.cancel_equipment_placement()
		actor.damage_cooldown = 0.0
	clear_bag()
	actor.add_item("One-arm meal", false, path)
	actor.body_state.sever(&"left_arm")
	food_button(false)
	food_button(true)
	check(actor.consumables.using_item, "One available arm can eat")
	food_button(false)
	check(not actor.consumables.using_item and actor.inventory.items.size() == 1, "Release cancels an unfinished meal")
	actor.body_state.reset()
	for food_path in FoodCatalog.SCENES:
		clear_bag()
		actor.consumables.reset_effects()
		actor.survival.restore({"hunger": 0.0, "starvation_elapsed": 4.0})
		actor.add_item("Renamed food", false, food_path)
		food_button(false)
		food_button(true)
		var definition := FoodCatalog.definition_for(food_path)
		actor.consumables.advance(actor, definition.eat_seconds)
		var nutrition := definition.nutrition
		check(actor.survival.hunger == nutrition and actor.survival.starvation_elapsed == 0.0 and actor.inventory.items.is_empty(), "Food restores trusted nutrition and clears starvation: " + food_path)
		actor.current_stamina = 0.0
		actor.stamina_recovery_delay_remaining = 0.0
		actor._update_stamina(1.0, false)
		var recovery := 18.0 if nutrition >= 40.0 else 9.0
		check(is_equal_approx(actor.current_stamina, recovery * definition.stamina_recovery_multiplier), "Food uses the correct hunger and stamina recovery modifiers")
		Input.action_press("sprint")
		check(actor._can_sprint(true) == (nutrition > 20.0), "Eating across 20 immediately updates sprint permission")
		Input.action_release("sprint")
	actor.current_player_health = 100.0
	actor.current_stamina = 100.0
	actor.consumables.reset_effects()
	actor.survival.reset()
	clear_bag()

func check_timed_consumables() -> void:
	var bandage := "res://props/medical/bandage.tscn"
	var painkillers := "res://props/medical/painkillers.tscn"
	var bandage_def: MedicalDefinition = PlayerConsumables.MEDICINE[bandage]
	var pills_def: MedicalDefinition = PlayerConsumables.MEDICINE[painkillers]
	actor.add_item("Bandage", false, bandage)
	food_button(false)
	food_button(true)
	check(not actor.consumables.using_item and actor.inventory.items.size() == 1, "Full health refuses medicine")

	actor.current_player_health = 30.0
	actor.body_state.sever(&"left_arm")
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, bandage_def.use_seconds * 0.5)
	actor.take_damage(1.0)
	actor.consumables.advance(actor, bandage_def.use_seconds)
	check(actor.inventory.items.size() == 1 and actor.current_player_health == 29.0, "Damage interrupts treatment before consumption")
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, bandage_def.use_seconds)
	check(actor.inventory.items.is_empty() and actor.current_player_health == 29.0, "Treatment starts after the full hold and heals over time")
	actor.add_item("Painkillers", false, painkillers)
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, pills_def.use_seconds)
	actor.damage_cooldown = 0.0
	actor.take_damage(1.0)
	actor.consumables.advance_healing(actor, bandage_def.healing_seconds)
	var fraction := bandage_def.healing_fraction + pills_def.healing_fraction * bandage_def.healing_seconds / pills_def.healing_seconds
	check(is_equal_approx(actor.current_player_health, 28.0 + actor.max_player_health * fraction), "Healing stacks and continues through damage")
	check(not actor.body_state.has_part(&"left_arm"), "Medicine does not restore severed limbs")
	actor.current_player_health = actor.max_player_health - 0.1
	actor.consumables.advance_healing(actor, 1.0)
	actor.current_player_health -= 5.0
	actor.consumables.advance_healing(actor, 1.0)
	check(actor.current_player_health == actor.max_player_health - 5.0, "Full health discards the rest of the active healing")

	var coffee := "res://props/food/instant_coffee.tscn"
	var coffee_def := FoodCatalog.definition_for(coffee)
	var duration := coffee_def.stamina_boost_seconds
	var multiplier := coffee_def.stamina_recovery_multiplier
	for i in 2:
		actor.add_item("Instant Coffee", false, coffee)
		food_button(false)
		food_button(true)
		actor.consumables.advance(actor, coffee_def.eat_seconds)
		check(actor.inventory.items.is_empty(), "Coffee can be drunk at full satiety")
		check(is_equal_approx(actor.consumables.stamina_recovery_time(actor, duration * 0.5), duration * 0.5 * multiplier), "Coffee restores the full timer at the same multiplier")
	check(is_equal_approx(actor.consumables.stamina_recovery_time(actor, duration), duration * 0.5 * (multiplier + 1.0)), "Coffee bonus applies for only the remaining part of a tick")
	check(actor.consumables.stamina_recovery_time(actor, 1.0) == 1.0, "Coffee expires")
	food_button(false)
	actor.current_player_health = actor.max_player_health
	actor.damage_cooldown = 0.0
	actor.body_state.reset()
	actor.consumables.reset_effects()
	actor.survival.reset()
	clear_bag()

func check_san_food() -> void:
	var energy_bar := "res://props/food/energy_bar.tscn"
	var jerky := "res://props/food/beef_jerky.tscn"
	var canned := "res://props/food/canned_food.tscn"
	var bar_definition := FoodCatalog.definition_for(energy_bar)
	var jerky_definition := FoodCatalog.definition_for(jerky)
	var canned_definition := FoodCatalog.definition_for(canned)
	var initial_san := 13.0
	actor.survival.san = initial_san
	actor.add_item("Energy bar", false, energy_bar)
	food_button(false)
	food_button(true)
	check(actor.consumables.using_item, "Energy bar can be eaten at full hunger when SAN is missing")
	actor.consumables.advance(actor, bar_definition.eat_seconds * 0.5)
	food_button(false)
	check(actor.survival.san == initial_san and actor.inventory.items.size() == 1, "Interrupted snack leaves SAN and the inventory unchanged")
	food_button(true)
	actor.consumables.advance(actor, bar_definition.eat_seconds)
	check(is_equal_approx(actor.survival.san, minf(100.0, initial_san + bar_definition.san_recovery)) and actor.survival.hunger == 100.0 and actor.inventory.items.is_empty(),
		"Energy bar restores its configured SAN and consumes one item at full hunger")
	actor.add_item("Beef jerky", false, jerky)
	var san_debt := -5.0
	actor.survival.san = san_debt
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, jerky_definition.eat_seconds)
	check(is_equal_approx(actor.survival.san, minf(100.0, san_debt + jerky_definition.san_recovery)) and actor.inventory.items.is_empty(), "Jerky restores its configured SAN from below zero")
	actor.add_item("Energy bar", false, energy_bar)
	actor.survival.san = 100.0 - minf(bar_definition.san_recovery * 0.5, 1.0)
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, bar_definition.eat_seconds)
	check(actor.survival.san == 100.0 and actor.inventory.items.is_empty(), "Snack recovery caps SAN at 100")
	actor.add_item("Canned food", false, canned)
	actor.survival.san = initial_san
	food_button(false)
	food_button(true)
	check(not actor.consumables.using_item, "Missing SAN alone does not allow eating canned food")
	actor.survival.hunger = 20.0
	food_button(false)
	food_button(true)
	actor.consumables.advance(actor, canned_definition.eat_seconds)
	check(actor.survival.san == initial_san and actor.survival.hunger > 20.0 and actor.inventory.items.is_empty(), "Canned food still restores hunger only")
	food_button(false)
	actor.survival.reset()
	clear_bag()

func check_new_grants() -> void:
	check(actor.add_item(ItemNames.GAS_CAN_EMPTY, false, "res://props/gas_can_empty.tscn"), "Sparse new grant receives canonical Item state")
	var granted: Dictionary = actor.inventory.active_item().state.duplicate(true)
	check(ItemState.valid("res://props/gas_can_empty.tscn", granted), "New grant is immediately valid for v5 persistence")
	check(actor.add_item("Scrap", false, "res://props/scrap.tscn"), "Second new grant can fill another slot")
	actor._set_active_slot(1)
	actor._set_active_slot(0)
	check(actor.held_item_node.persistent_id == granted.id and actor.inventory.active_item().state == granted, "Re-equipping preserves inventory-owned new grant identity")
	var save_path := "res://.godot/test-item-grant.save"
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	file.store_var(actor.inventory.items, false)
	file.close()
	file = FileAccess.open(save_path, FileAccess.READ)
	var restored: Array = file.get_var(false)
	file.close()
	DirAccess.remove_absolute(save_path)
	check(restored[0].state == granted and ItemState.unique_ids(restored), "Disk serialization retains canonical granted identity and condition")
	actor.drop_item()
	var dropped := find_item(granted.id)
	check(dropped != null and dropped.capture_item_state() == granted, "Dropping a new grant preserves its complete Item state")
	if dropped: dropped.queue_free()
	clear_bag()
	check(not actor.add_item("Scrap", false, "res://props/scrap.tscn", {"id": "", "condition": 100}), "Grant boundary refuses malformed complete state")
	check(actor.inventory.items.is_empty(), "Malformed state refusal does not insert inventory record")
	var battery := BatteryState.new({"id": "grant-battery", "capacity": 160.0, "charge": 21.0, "weight": 18.0, "condition": 37.0})
	check(actor.add_item(ItemNames.BATTERY, false, "res://props/battery.tscn", {"battery": battery.snapshot()}), "Sparse battery grant accepts existing subtype data")
	check(actor.inventory.active_item().state.id == battery.id and actor.inventory.active_item().state.battery == battery.snapshot() and actor.inventory.active_item().state.condition == 37.0, "Battery grant retains embedded ID, charge and durability")
	clear_bag()
	var authored_battery := {"id": "authored-battery", "capacity": 100.0, "charge": 19.0, "weight": 15.0}
	check(actor.add_item(ItemNames.BATTERY, false, "res://props/battery.tscn", {"battery": authored_battery}), "Authored sparse battery payload defaults missing condition")
	check(actor.inventory.active_item().state.id == authored_battery.id and actor.inventory.active_item().state.battery.charge == 19.0 and actor.inventory.active_item().state.condition == 100.0, "Authored battery grant preserves charge and ID with full default durability")
	check(not authored_battery.has("condition"), "Grant initialization leaves caller-authored sparse data unchanged")
	clear_bag()
	check(not actor.add_item(ItemNames.BATTERY, false, "res://props/battery.tscn", {"id": authored_battery.id, "condition": 100.0, "battery": authored_battery}), "Complete saved-style state with missing subtype durability is refused, not repaired")
	var engine := EngineState.new({"id": "grant-engine", "model": "standard", "health": 217.0})
	check(actor.add_item(engine.definition().display_name, true, "res://props/engine_standard.tscn", {"engine": engine.snapshot()}), "Sparse engine grant accepts existing subtype data")
	check(actor.inventory.active_item().state.id == engine.id and actor.inventory.active_item().state.engine == engine.snapshot(), "Engine grant retains embedded ID and health")
	clear_bag()
	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	shell.position = Vector3(100, 1, 100)
	world.add_child(shell)
	var rv := shell.get_node("Chassis") as Chassis
	rv.freeze = true
	rv.set_physics_process(false)
	await steps()
	rv.current_fuel = 0.0
	check(actor.add_item(ItemNames.GAS_CAN, false, "res://props/gas_can.tscn"), "Gas-can grant receives canonical state")
	var full_id: String = actor.inventory.active_item().state.id
	var fuel_port := rv.get_node("FuelPort") as Item
	check(fuel_port.interact(actor).contains("Empty can returned"), "Fuel-port conversion produces empty can through grant boundary")
	var empty: Dictionary = actor.inventory.active_item().state.duplicate(true)
	check(actor.inventory.active_item().scene_path == "res://props/gas_can_empty.tscn" and ItemState.valid("res://props/gas_can_empty.tscn", empty) and empty.id != full_id, "Converted empty can owns one valid new identity")
	file = FileAccess.open(save_path, FileAccess.WRITE)
	file.store_var(actor.inventory.items, false)
	file.close()
	file = FileAccess.open(save_path, FileAccess.READ)
	restored = file.get_var(false)
	file.close()
	DirAccess.remove_absolute(save_path)
	check(restored[0].scene_path == "res://props/gas_can_empty.tscn" and restored[0].state == empty, "Refueled empty-can disk save retains its scene path, ID and complete state")
	actor.inventory.items.assign(restored)
	actor.refresh_inventory()
	check(actor.held_item_node.scene_file_path == "res://props/gas_can_empty.tscn" and actor.held_item_node.get_node("gas_can").scene_file_path == "res://assets/models/gas_can/gas_can.glb", "Reloaded converted empty can instantiates its gameplay scene and shared visual")
	check(actor.held_item_node.persistent_id == empty.id, "Converted empty-can identity survives held-model refresh")
	actor.drop_item()
	dropped = find_item(empty.id)
	check(dropped != null and dropped.capture_item_state() == empty, "Converted empty-can throw retains canonical state")
	if dropped: dropped.queue_free()
	shell.queue_free()
	clear_bag()
	await steps()

func triangle_distance(point: Vector3, a: Vector3, b: Vector3, c: Vector3) -> float:
	var ab := b - a
	var ac := c - a
	var normal := ab.cross(ac)
	var area_squared := normal.length_squared()
	if area_squared > 1e-14:
		var projected := point - normal * normal.dot(point - a) / area_squared
		var ap := projected - a
		var d00 := ab.dot(ab)
		var d01 := ab.dot(ac)
		var d11 := ac.dot(ac)
		var v := (d11 * ap.dot(ab) - d01 * ap.dot(ac)) / area_squared
		var w := (d00 * ap.dot(ac) - d01 * ap.dot(ab)) / area_squared
		if v >= 0.0 and w >= 0.0 and v + w <= 1.0: return point.distance_to(projected)
	return minf(point.distance_to(Geometry3D.get_closest_point_to_segment(point, a, b)), minf(point.distance_to(Geometry3D.get_closest_point_to_segment(point, b, c)), point.distance_to(Geometry3D.get_closest_point_to_segment(point, c, a))))

func visible_surface_distance(held: Node3D, palm: Vector3) -> float:
	var nearest := INF
	for mesh: MeshInstance3D in held.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree() or mesh.is_queued_for_deletion(): continue
		if mesh.has_meta(&"first_person_render_copy") or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		# World-space triangles account for nested model scale and authored hold rotation.
		var faces := mesh.mesh.get_faces()
		var pose := mesh.global_transform
		for index in range(0, faces.size(), 3):
			nearest = minf(nearest, triangle_distance(palm, pose * faces[index], pose * faces[index + 1], pose * faces[index + 2]))
	return nearest

func carry_hand(side: String) -> Transform3D:
	var skeleton: Skeleton3D = actor.get_node("Visuals/Carry").skeleton
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("hand_" + side))

func carry_palm(side: String) -> Vector3:
	var carry: Node = actor.get_node("Visuals/Carry")
	var skeleton: Skeleton3D = carry.skeleton
	var hand := skeleton.find_bone("hand_" + side)
	var rest := skeleton.get_bone_global_rest(hand)
	var middle := skeleton.get_bone_global_rest(skeleton.find_bone("middle_01_" + side)).origin
	var frame: Basis = carry.hand_frames[side]
	var normal := frame.y.cross(frame.x) * (1.0 if side == "L" else -1.0)
	var offset := rest.basis.inverse() * ((middle - rest.origin) * .72 + normal * .014)
	return carry_hand(side) * offset

func carry_gap(sides: Array[String]) -> float:
	var carry: Node = actor.get_node("Visuals/Carry")
	var gap := 0.0
	for side in sides: gap = maxf(gap, carry_palm(side).distance_to(carry.grip_right if side == "R" else carry.grip_left))
	return gap

func check_carry_motion() -> void:
	clear_bag()
	var original_pose := actor.global_transform
	actor.camera.rotation = Vector3.ZERO
	# Ground the real controller before freezing it, so this samples jog rather
	# than an airborne fallback animation.
	var floor := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(10, .2, 10)
	collision.shape = box
	floor.add_child(collision)
	world.add_child(floor)
	var capsule: CollisionShape3D = actor.get_node("CollisionShape3D")
	floor.global_position = Vector3(actor.global_position.x, capsule.global_position.y - (capsule.shape as CapsuleShape3D).height * .5 - .1, actor.global_position.z)
	await steps()
	actor.velocity = Vector3.DOWN
	actor.move_and_slide()
	check(actor.is_on_floor(), "Carry motion fixture establishes real grounded locomotion")
	var carry: Node = actor.get_node("Visuals/Carry")
	for record: Array in [["radio", "res://props/scavenge_loot/broken_shortwave_radio.tscn", false], ["scrap", "res://props/scrap.tscn", false], ["motor", "res://props/scavenge_loot/salvaged_motor.tscn", false], ["flashlight", "res://props/flashlight.tscn", false]]:
		clear_bag()
		actor.velocity = Vector3.ZERO
		await steps(15)
		actor.add_item(record[0], record[2], record[1])
		var held: Node3D = actor.held_item_node
		var sides: Array[String] = ["R"]
		if record[2]: sides.append("L")
		check(held.is_visible_in_tree() and carry.item == held and carry_gap(sides) <= .001, "First visible equip is already solved against its hands: " + record[0])
		var maximum_gap := carry_gap(sides)
		for frame in 10:
			await steps(1)
			maximum_gap = maxf(maximum_gap, carry_gap(sides))
		check(maximum_gap <= .001, "Every visible equip frame remains seated within one millimeter: " + record[0] + " gap=" + str(maximum_gap))
		actor.velocity = actor.global_basis * Vector3(0, 0, -3)
		for frame in 20:
			await steps(1)
			maximum_gap = maxf(maximum_gap, carry_gap(sides))
		var reference: Dictionary = {}
		for side in sides: reference[side] = carry_hand(side).affine_inverse() * held.global_transform
		var drift := 0.0
		var angle := 0.0
		for frame in 120:
			actor.rotation.y += .008
			actor.velocity = actor.global_basis * Vector3(0, 0, -3)
			await steps(1)
			maximum_gap = maxf(maximum_gap, carry_gap(sides))
			for side in sides:
				var relative := carry_hand(side).affine_inverse() * held.global_transform
				drift = maxf(drift, reference[side].origin.distance_to(relative.origin))
				angle = maxf(angle, reference[side].basis.orthonormalized().get_rotation_quaternion().angle_to(relative.basis.orthonormalized().get_rotation_quaternion()))
		check(actor.get_node("Visuals/Locomotion").current_clip == "jog_forward", "Carry regression samples a full grounded jog cycle: " + record[0])
		check(maximum_gap < .035, "Visible equip and jogging preserve palm contact: " + record[0] + " gap=" + str(maximum_gap))
		check(drift < .002 and angle < deg_to_rad(1.0), "Jogging and turning preserve the hand-relative item transform: " + record[0] + " drift=" + str(drift) + " angle=" + str(rad_to_deg(angle)))
		actor.refresh_inventory()
		held = actor.held_item_node
		check(held.is_visible_in_tree() and carry.item == held and carry_gap(sides) <= .001, "Equipping during a jog is already seated before the next physics tick: " + record[0])
		await steps(1)
		check(carry_gap(sides) <= .001, "The first moving equip frame keeps both contacts seated: " + record[0])
		var held_pose := held.global_transform
		var hand_pose := carry_hand("R")
		actor.camera.rotation.x = .20
		actor.get_node("Visuals/FirstPersonCarry").update_view()
		check(held.global_transform.is_equal_approx(held_pose) and carry_hand("R").is_equal_approx(hand_pose), "Mouse pitch between physics frames cannot move the item apart from its hand: " + record[0])
		actor.camera.rotation.x = 0.0
	await check_carry_grip_styles()
	clear_bag()
	actor.velocity = Vector3.ZERO
	actor.global_transform = original_pose
	floor.queue_free()
	await steps(15)

func check_carry_grip_styles() -> void:
	var carry: Node = actor.get_node("Visuals/Carry")
	var records := {
		"food/canned_food": Item.GripStyle.WRAP,
		"food/canned_peaches": Item.GripStyle.WRAP,
		"food/instant_coffee": Item.GripStyle.WRAP,
		"medical/bandage": Item.GripStyle.WRAP,
		"lighting/road_flare": Item.GripStyle.WRAP,
		"lighting/chemical_lightstick": Item.GripStyle.WRAP,
		"medical/painkillers": Item.GripStyle.PINCH,
		"tomato_seeds": Item.GripStyle.PINCH,
		"electronic_compass": Item.GripStyle.PALM,
		"food/energy_bar": Item.GripStyle.GRASP,
		"food/military_ration": Item.GripStyle.GRASP,
		"food/tomatoes": Item.GripStyle.CRADLE,
		"pistol_ammo": Item.GripStyle.GRASP,
		"food/beef_jerky": Item.GripStyle.GRASP,
		"repair/duct_tape": Item.GripStyle.GRASP,
		"repair/tire_patch_kit": Item.GripStyle.CRADLE,
		"medical/first_aid_kit": Item.GripStyle.CRADLE,
		"scavenge_loot/pharmacy_bottles": Item.GripStyle.CRADLE,
	}
	check(carry.resolve_grip_style(Item.GripStyle.PALM, AABB(Vector3.ZERO, Vector3(.04, .12, .04))) == Item.GripStyle.PALM, "An explicit grip style overrides automatic classification")
	for slug: String in records:
		clear_bag()
		actor.velocity = Vector3.ZERO
		actor.add_item(slug, false, "res://props/" + slug + ".tscn")
		check(carry.grip_style == records[slug], "Visible mesh geometry selects the expected grip: " + slug + " actual=" + str(carry.grip_style) + " bounds=" + str(carry.item_bounds.size))
		if slug == "electronic_compass":
			check(carry.grip_kind == "small", "An AUTO palm grip retains its ordinary carry pose")
			continue
		var held: Item = actor.held_item_node
		for state: String in ["standing", "jogging", "looking down", "crouching"]:
			actor.velocity = actor.global_basis * Vector3(0, 0, -3) if state == "jogging" else Vector3.ZERO
			actor.camera.rotation.x = -.65 if state == "looking down" else 0.0
			actor.crouching = state == "crouching"
			actor._apply_body_collision()
			await steps(25)
			if state == "jogging":
				check(actor.get_node("Visuals/Locomotion").current_clip == "jog_forward", "Carry fixture samples grounded jogging: " + slug)
			if records[slug] == Item.GripStyle.WRAP: check_wrap_contacts(carry, held, slug + " " + state)
			elif records[slug] == Item.GripStyle.CRADLE: check_cradle(carry, held, slug + " " + state)
			elif records[slug] == Item.GripStyle.GRASP: check_grasp(carry, held, slug + " " + state)
			else: check_packet_contacts(carry, held, slug + " " + state)
		actor.crouching = false
		actor._apply_body_collision()
		actor.camera.rotation.x = 0.0
		await steps(25)
	clear_bag()
	actor.add_item("Canned Food", false, "res://props/food/canned_food.tscn")
	var canned: Item = actor.held_item_node
	var marker := Marker3D.new()
	marker.name = "GripRight"
	marker.position = carry.wrap_tube.get_center() - Vector3.RIGHT * (carry.wrap_radius + .005)
	canned.add_child(marker)
	await steps(2)
	check(carry_palm("R").distance_to(marker.global_position) < .001, "An authored contact takes priority over automatic wrap contact")
	check_wrap_contacts(carry, canned, "authored marker")
	actor.body_state.sever(&"right_arm")
	actor._apply_body_capabilities()
	await steps(20)
	check(carry.active_hand == "L", "A one-armed player uses the left wrap grip")
	check_wrap_contacts(carry, actor.held_item_node, "left hand")
	for slug: String in ["tomato_seeds", "medical/painkillers"]:
		clear_bag()
		actor.add_item(slug, false, "res://props/" + slug + ".tscn")
		await steps(2)
		check_packet_contacts(carry, actor.held_item_node, slug + " left hand")
	for slug: String in records:
		if records[slug] not in [Item.GripStyle.CRADLE, Item.GripStyle.GRASP]: continue
		clear_bag()
		actor.add_item(slug, false, "res://props/" + slug + ".tscn")
		await steps(2)
		if records[slug] == Item.GripStyle.CRADLE: check_cradle(carry, actor.held_item_node, slug + " left hand")
		else: check_grasp(carry, actor.held_item_node, slug + " left hand")
	actor.body_state.reset()
	actor._apply_body_capabilities()

## The item lies on an upturned palm.
func check_cradle(carry: Node, held: Item, note: String) -> void:
	var side: String = carry.active_hand
	var rig: Skeleton3D = carry.skeleton
	var hand := rig.find_bone("hand_" + side)
	var posed := carry_hand(side).basis * rig.get_bone_global_rest(hand).basis.inverse() * (carry.hand_frames[side] as Basis)
	var palm_normal := posed.z.normalized() if side == "R" else -posed.z.normalized()
	check(palm_normal.dot(actor.global_basis.y) > .5, "The cradling palm faces up: " + note)
	check(palm_normal.dot(held.to_global(carry.item_bounds.get_center()) - carry_palm(side)) > 0.0, "The item lies on the palm side of the hand: " + note)
	check_glove_clearance(carry, held, note)

## The item shows its front between the thumb and the fingers behind it.
func check_grasp(carry: Node, held: Item, note: String) -> void:
	var side: String = carry.active_hand
	var rig: Skeleton3D = carry.skeleton
	var size: Vector3 = carry.item_bounds.size
	var front := Vector3.BACK if size.z < minf(size.x, size.y) else Vector3.UP
	var center := held.to_global(carry.item_bounds.get_center())
	var view: Node = actor.get_node("Visuals/FirstPersonCarry")
	var eye: Camera3D = view.camera if view.active else actor.camera
	var facing := (held.global_basis * front).normalized().dot((eye.global_position - center).normalized())
	check(facing > .5, "The held front faces the player: %s facing=%.2f" % [note, facing])
	var depths := {}
	for digit: String in ["thumb", "index", "middle", "ring", "pinky"]:
		var bone := rig.get_bone_global_pose(rig.find_bone(digit + "_02_" + side))
		depths[digit] = (held.to_local(rig.to_global(bone.origin)) - carry.item_bounds.get_center()).dot(front)
	for digit: String in ["index", "middle", "ring", "pinky"]:
		check(depths.thumb > 0.0 and depths[digit] < 0.0, "The thumb and fingers hold opposite faces: %s %s thumb=%.4f finger=%.4f" % [note, digit, depths.thumb, depths[digit]])
	check_glove_clearance(carry, held, note)

## No part of the glove enters the item's mesh, and the item touches the glove.
func check_glove_clearance(carry: Node, held: Item, note: String) -> void:
	var side: String = carry.active_hand
	var rig: Skeleton3D = carry.skeleton
	if not glove_triangles.has(side): glove_triangles[side] = find_glove_triangles(rig, side)
	check(not glove_triangles[side].is_empty(), "Rendered glove triangles exist: " + side)
	var faces := PackedVector3Array()
	for mesh: MeshInstance3D in carry._source_meshes(held):
		faces.append_array((held.global_transform.affine_inverse() * mesh.global_transform) * mesh.mesh.get_faces())
	var nearby: AABB = carry.item_bounds.grow(.02)
	var gap := INF
	var depth := 0.0
	var deepest := ""
	for triangle: Array in glove_triangles[side]:
		var corners := []
		for influences: Array in triangle[1]:
			var vertex := Vector3.ZERO
			for influence: Array in influences:
				vertex += (rig.get_bone_global_pose(influence[0]) * (influence[1] as Vector3)) * float(influence[2])
			corners.append(held.to_local(rig.to_global(vertex)))
		# Edges and centers catch a corner of the item poking between vertices.
		for point: Vector3 in [corners[0], corners[1], corners[2], (corners[0] + corners[1]) * .5, (corners[1] + corners[2]) * .5, (corners[2] + corners[0]) * .5, (corners[0] + corners[1] + corners[2]) / 3.0]:
			if not nearby.has_point(point): continue
			var inside: bool = carry.item_bounds.has_point(point)
			# A ray through a shared edge can miscount, so two must agree.
			for ray: Vector3 in [Vector3(.123, .97, .211).normalized(), Vector3(-.31, .87, -.17).normalized()]:
				if not inside: break
				var crossings := 0
				for i in range(0, faces.size(), 3):
					if Geometry3D.ray_intersects_triangle(point, ray, faces[i], faces[i + 1], faces[i + 2]) is Vector3: crossings += 1
				inside = crossings % 2 == 1
			if not inside and gap < .006: continue
			var nearest := INF
			for i in range(0, faces.size(), 3):
				nearest = minf(nearest, triangle_distance(point, faces[i], faces[i + 1], faces[i + 2]))
			gap = minf(gap, nearest)
			if inside and nearest > depth:
				depth = nearest
				deepest = triangle[0]
	check(depth < .001, "No part of the glove enters the held item: %s %s depth=%.4f" % [note, deepest, depth])
	check(gap < .006, "The held item rests on the glove: %s gap=%.4f" % [note, gap])

## Every triangle of one glove and sleeve as [bone, three lists of influences].
func find_glove_triangles(rig: Skeleton3D, side: String) -> Array:
	var glove := rig.get_node("PLAYER_Mesh") as MeshInstance3D
	var skin := glove.skin
	var parts := ["hand_" + side, "forearm_" + side]
	for digit: String in ["thumb", "index", "middle", "ring", "pinky"]:
		parts.append(digit + "_01_" + side)
		parts.append(digit + "_02_" + side)
	var result := []
	for surface in glove.mesh.get_surface_count():
		var arrays := glove.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		for triangle in range(0, indices.size(), 3):
			var corners := []
			var main := ""
			for corner in 3:
				var vertex := indices[triangle + corner]
				var influences := []
				var strongest := 0.0
				for joint in 4:
					var weight := weights[vertex * 4 + joint]
					if weight <= 0.0: continue
					var bind := bones[vertex * 4 + joint]
					var bone := rig.find_bone(skin.get_bind_name(bind))
					influences.append([bone, skin.get_bind_pose(bind) * vertices[vertex], weight])
					if corner == 0 and weight > strongest:
						strongest = weight
						main = rig.get_bone_name(bone)
				corners.append(influences)
			if main in parts: result.append([main, corners])
	return result

func check_packet_contacts(carry: Node, held: Item, note: String) -> void:
	var side: String = carry.active_hand
	var rig: Skeleton3D = carry.skeleton
	if not glove_contacts.has(side): glove_contacts[side] = find_glove_contacts(rig, carry.hand_frames[side], side)
	var faces := PackedVector3Array()
	for mesh: MeshInstance3D in carry._source_meshes(held):
		var relative := held.global_transform.affine_inverse() * mesh.global_transform
		faces.append_array(relative * mesh.mesh.get_faces())
	var seal := held.get_node_or_null("PinchContact") as Marker3D
	var pinch_point := Vector3.ZERO
	if seal:
		pinch_point = held.to_local(seal.global_position)
		if side == "L": pinch_point.x = -pinch_point.x
	var touching_pads := {}
	for digit: String in ["thumb", "thumb pad", "index", "middle", "ring", "pinky"]:
		var outward := Vector3.UP if digit.begins_with("thumb") else Vector3.DOWN
		var nearest := INF
		var clearance := INF
		var patch_points := PackedVector2Array()
		check(not glove_contacts[side][digit].is_empty(), "Rendered glove samples exist: " + digit)
		for influences: Array in glove_contacts[side][digit]:
			var vertex := Vector3.ZERO
			for influence: Array in influences:
				vertex += (rig.get_bone_global_pose(influence[0]) * (influence[1] as Vector3)) * float(influence[2])
			vertex = held.to_local(rig.to_global(vertex))
			var start := vertex + outward * .25
			var distance := INF
			for i in range(0, faces.size(), 3):
				var hit: Variant = Geometry3D.ray_intersects_triangle(start, -outward, faces[i], faces[i + 1], faces[i + 2])
				if hit is Vector3: distance = minf(distance, start.distance_to(hit))
			if is_finite(distance):
				clearance = minf(clearance, distance - .25)
				nearest = minf(nearest, absf(distance - .25))
				if seal and absf(distance - .25) < .005:
					patch_points.append(Vector2(vertex.x, vertex.z))
		var spare := digit in ["ring", "pinky"] or (seal != null and digit == "middle")
		check(clearance >= -.002 and (spare or nearest < .008), "Skinned packet finger stays on its side: %s %s gap=%.4f clearance=%.4f" % [note, digit, nearest, clearance])
		touching_pads[digit] = patch_points
	if seal:
		var opposed := INF
		var seal_center := Vector2(pinch_point.x, pinch_point.z)
		for thumb: Vector2 in touching_pads["thumb pad"]:
			if thumb.distance_to(seal_center) > .009: continue
			for index: Vector2 in touching_pads["index"]:
				if index.distance_to(seal_center) <= .009:
					opposed = minf(opposed, thumb.distance_to(index))
		check(opposed < .005, "Glove pads oppose across the empty blister seal: %s gap=%.4f" % [note, opposed])

func check_wrap_contacts(carry: Node, held: Item, note: String, thumb_direction := Vector3.ZERO) -> void:
	var rig: Skeleton3D = carry.skeleton
	var side: String = carry.active_hand
	var hand := rig.find_bone("hand_" + side)
	var rest := rig.get_bone_global_rest(hand)
	var reference: Basis = carry.hand_frames[side]
	var posed := carry_hand(side).basis * rest.basis.inverse() * reference
	var center := held.to_global(carry.wrap_tube.get_center())
	var palm := carry_palm(side)
	var palm_normal := posed.z if side == "R" else -posed.z
	var cylinder_axis := held.global_basis[carry.wrap_axis].normalized()
	check(palm_normal.dot((center - palm).slide(cylinder_axis).normalized()) > .9, "Wrap palm faces the tube: " + note)
	check(visible_surface_distance(held, palm) < .015, "Wrap palm contacts the visible item: " + note)
	var faces := PackedVector3Array()
	for mesh: MeshInstance3D in held.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or not mesh.is_visible_in_tree() or mesh.is_queued_for_deletion(): continue
		if mesh.has_meta(&"first_person_render_copy") or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		for vertex in mesh.mesh.get_faces(): faces.append(mesh.global_transform * vertex)
	if not glove_contacts.has(side): glove_contacts[side] = find_glove_contacts(rig, reference, side)
	var contacts := {}
	for contact: String in glove_contacts[side]:
		var points: Array = glove_contacts[side][contact]
		check(not points.is_empty(), "The rendered glove has vertices for " + contact + " " + side)
		if points.is_empty(): return
		var nearest := INF
		var clearance := INF
		var centroid := Vector3.ZERO
		for influences: Array in points:
			var vertex := Vector3.ZERO
			for influence: Array in influences:
				vertex += (rig.get_bone_global_pose(influence[0]) * (influence[1] as Vector3)) * float(influence[2])
			vertex = rig.to_global(vertex)
			centroid += vertex
			var radial := (vertex - center).slide(cylinder_axis)
			var axis_point := vertex - radial
			var outward := radial.normalized()
			for triangle in range(0, faces.size(), 3):
				var a := faces[triangle]
				var b := faces[triangle + 1]
				var c := faces[triangle + 2]
				nearest = minf(nearest, triangle_distance(vertex, a, b, c))
				var surface: Variant = Geometry3D.ray_intersects_triangle(axis_point, outward, a, b, c)
				if surface is Vector3: clearance = minf(clearance, (vertex - (surface as Vector3)).dot(outward))
		contacts[contact] = centroid / points.size()
		# Allow mesh faceting and blended glove weights at contact.
		check(clearance >= -.002 and nearest < .008, "Skinned wrap contact stays outside and near the visible surface: %s %s gap=%.4f clearance=%.4f" % [note, contact, nearest, clearance])
	var thumb: Vector3 = contacts.thumb
	var index: Vector3 = contacts.index
	var thumb_pad: Vector3 = contacts["thumb pad"]
	var opposition := rad_to_deg((thumb - center).slide(cylinder_axis).angle_to((index - center).slide(cylinder_axis)))
	check(opposition > 120.0, "Skinned thumb tip opposes index across the tube: %s angle=%.1f" % [note, opposition])
	# Authored sticks may use either end of their local long axis as the top.
	var up := cylinder_axis if cylinder_axis.dot(actor.global_basis.y) > 0.0 else -cylinder_axis
	if thumb_direction != Vector3.ZERO: up = thumb_direction
	check((thumb - thumb_pad).dot(up) > .003, "Skinned thumb points up along the tube from its pad: " + note)
	if thumb_direction != Vector3.ZERO: return # A level barrel hides its thumb pad from some eye heights.
	var view: Node = actor.get_node("Visuals/FirstPersonCarry")
	var eye: Camera3D = view.camera if view.active else actor.camera
	var toward_eye := (eye.global_position - center).slide(cylinder_axis).normalized()
	var facing := (thumb_pad - center).slide(cylinder_axis).normalized().dot(toward_eye)
	check(facing > .3, "Skinned thumb pad closes on the camera-facing side: %s facing=%.2f" % [note, facing])

func find_glove_contacts(rig: Skeleton3D, reference: Basis, side: String) -> Dictionary:
	var glove := rig.get_node("PLAYER_Mesh") as MeshInstance3D
	var skin := glove.skin
	var result := {}
	var bind_bones: Array[int] = []
	for bind in skin.get_bind_count(): bind_bones.append(rig.find_bone(skin.get_bind_name(bind)))
	for digit: String in ["index", "middle", "ring", "pinky", "thumb"]:
		var distal := rig.find_bone(digit + "_02_" + side)
		var palm_normal := reference.z if side == "R" else -reference.z
		# The thumb pad faces the palm and across the hand toward the fingers.
		var pad_normal := (palm_normal - reference.x).normalized()
		var samples := {}
		var tip_extent := 0.0
		for surface in glove.mesh.get_surface_count():
			var arrays := glove.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			for vertex in vertices.size():
				var length := -INF
				var influences := []
				for joint in 4:
					var index := vertex * 4 + joint
					if weights[index] <= 0.0: continue
					var bind := bones[index]
					var local := skin.get_bind_pose(bind) * vertices[vertex]
					influences.append([bind_bones[bind], local, weights[index]])
					if bind_bones[bind] == distal and weights[index] > .5: length = local.y
				if length <= 0.0: continue
				tip_extent = maxf(tip_extent, length)
				samples[vertices[vertex]] = [length, normals[vertex].dot(pad_normal), influences]
		result[digit] = []
		if digit == "thumb": result["thumb pad"] = []
		for sample: Array in samples.values():
			if sample[0] >= tip_extent * .88: result[digit].append(sample[2])
			if digit == "thumb" and sample[0] >= tip_extent * .55 and sample[1] > .7:
				result["thumb pad"].append(sample[2])
	return result

func check_carry_frame(note: String, large: bool = false, require_world_frame: bool = true) -> void:
	var carry: Node = actor.get_node("Visuals/Carry")
	var held: Node3D = actor.held_item_node
	var center: Vector3 = held.get_parent().to_global(carry.bounds.get_center())
	var screen: Vector2 = actor.camera.unproject_position(center) / root.get_visible_rect().size
	var eye: Vector3 = held.get_parent().to_local(actor.camera.global_position)
	check(not carry.bounds.has_point(eye), "Held mesh bounds stay clear of the eye: " + note + " eye=" + str(eye) + " bounds=" + str(carry.bounds))
	var left: bool = carry.active_hand == "L"
	var min_x := .35 if large else (.05 if left else .60)
	var max_x := .65 if large else (.40 if left else .95)
	check(not require_world_frame or (not actor.camera.is_position_behind(center) and screen.x > min_x and screen.x < max_x and screen.y > .30 and screen.y < .95), "Carry center stays visible on its holding side: " + note + " screen=" + str(screen) + " fov=" + str(actor.camera.fov))
	for side: String in (["R", "L"] if large else [carry.active_hand]):
		var palm := carry_palm(side)
		var grip: Vector3 = carry.grip_right if side == "R" else carry.grip_left
		check(palm.distance_to(grip) < .035, "Visible carry retains palm contact on " + side + ": " + note)
		var surface_gap := visible_surface_distance(held, palm)
		check(surface_gap <= .025, "Palm reaches actual visible item surface on " + side + ": " + note + " gap=" + str(surface_gap))

func check_viewmodel_frame(note: String, large: bool = false) -> void:
	var view: Node = actor.get_node("Visuals/FirstPersonCarry")
	var carry: Node = actor.get_node("Visuals/Carry")
	var crouch_drop: float = actor.get_node("Visuals/Locomotion").crouch_eye_drop
	var hide_pitch := -.35 if large else -.57
	if actor.camera.rotation.x < hide_pitch or is_equal_approx(actor.camera.rotation.x, hide_pitch) or crouch_drop > .16 or is_equal_approx(crouch_drop, .16):
		check(not view.active and actor.get_node("Visuals").local_body.mesh == view.original_body, "Body-view posture restores the complete local body: " + note)
		for arm: MeshInstance3D in view.arm_meshes.values():
			check(not arm.visible, "Body-view posture hides every separate viewmodel arm: " + note)
		for mesh: MeshInstance3D in actor.held_item_node.find_children("*", "MeshInstance3D", true, false):
			if not mesh.is_visible_in_tree() or mesh.has_meta(&"first_person_render_copy") or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
			check(mesh.layers & actor.camera.cull_mask != 0, "Body-view posture restores held source rendering with the body: " + note)
		return
	check(view.active, "Ordinary carry enables the first-person view: " + note)
	if not view.active: return
	var camera: Camera3D = view.camera
	var viewport: SubViewport = view.viewport
	var center: Vector3 = actor.held_item_node.get_parent().to_global(carry.bounds.get_center())
	var screen := camera.unproject_position(center) / Vector2(viewport.size)
	var left: bool = carry.active_hand == "L"
	var min_x := .465 if large else (.02 if left else .50)
	var max_x := .535 if large else (.50 if left else .98)
	check(not camera.is_position_behind(center) and screen.x > min_x and screen.x < max_x and screen.y > .20 and screen.y < .98, "Viewmodel item stays on its holding side: " + note + " screen=" + str(screen))
	var skeleton: Skeleton3D = carry.skeleton
	var forearms: Dictionary = {}
	for side: String in (["R", "L"] if large else [carry.active_hand]):
		var wrist: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("hand_" + side)).origin
		var elbow: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("forearm_" + side)).origin
		forearms[side] = camera.unproject_position(elbow.lerp(wrist, .5)) / Vector2(viewport.size)
		for point: Vector3 in [wrist, elbow.lerp(wrist, .5)]:
			var projected := camera.unproject_position(point) / Vector2(viewport.size)
			check(not camera.is_position_behind(point) and Rect2(Vector2.ZERO, Vector2.ONE).has_point(projected), "Viewmodel shows wrist and forearm on " + side + ": " + note + " screen=" + str(projected))

	if large:
		var left_x: float = forearms["L"].x
		var right_x: float = forearms["R"].x
		check(left_x < screen.x and screen.x < right_x and absf((left_x + right_x) * .5 - .5) < .04 and right_x - left_x >= (.22 if actor.is_crouching() else .28), "Two-hand forearms bracket the centered item with balanced spacing: " + note + " left=" + str(left_x) + " right=" + str(right_x))

func check_first_person_carry() -> void:
	clear_bag()
	var view: Node = actor.get_node_or_null("Visuals/FirstPersonCarry")
	check(view != null, "Production player owns the first-person carry component")
	if view == null: return
	actor.camera.rotation = Vector3.ZERO
	var observer := Camera3D.new()
	world.add_child(observer)
	observer.make_current()
	actor.add_item("Scrap", false, "res://props/scrap.tscn")
	await steps(20)
	view.update_view()
	var held: Node3D = actor.held_item_node
	var original_layers: Dictionary = {}
	for mesh: MeshInstance3D in held.find_children("*", "MeshInstance3D", true, false):
		original_layers[mesh] = mesh.layers
	var local_body: MeshInstance3D = actor.get_node("Visuals").local_body
	var original_body_mesh := local_body.mesh
	check(not view.active, "An observer camera leaves the world carry authoritative")
	var held_pose := held.global_transform
	var camera_pose: Transform3D = actor.camera.global_transform
	var camera_fov: float = actor.camera.fov
	actor.camera.make_current()
	view.update_view()
	check_viewmodel_frame("right-hand scrap")
	check(held.global_transform.is_equal_approx(held_pose), "Activating viewmodel preserves the world-held transform")
	check(actor.camera.global_transform.is_equal_approx(camera_pose) and is_equal_approx(actor.camera.fov, camera_fov), "Viewmodel leaves the gameplay lens and transform unchanged")
	check(is_equal_approx(view.camera.fov, 70.0) and view.camera.cull_mask == 1 << 21 and actor.camera.cull_mask & (1 << 21) == 0, "The independent 70-degree camera alone renders layer 22")
	check(local_body.mesh != original_body_mesh, "Local body removes its original arms while the viewmodel draws them")
	for mesh: MeshInstance3D in original_layers:
		check(mesh.layers & actor.camera.cull_mask == 0 and mesh.layers & observer.cull_mask != 0, "Held mesh renders once locally and remains available to observers")
	# Cross the handoff synchronously to isolate view changes from carry animation.
	for sample: Array in [[-.35, true], [-.52, true], [-.57, false], [-.55, false], [-.52, false], [-.51, true], [0.0, true]]:
		actor.camera.rotation.x = sample[0]
		var before_view := held.global_transform
		view.update_view()
		check(view.active == sample[1], "Lookdown handoff hysteresis at pitch " + str(sample[0]) + " active=" + str(sample[1]))
		check(held.global_transform.is_equal_approx(before_view), "Lookdown handoff preserves the world-held pose")
		if sample[0] == -.52 and sample[1]:
			check(view.camera.global_transform.is_equal_approx(actor.camera.get_camera_transform()) and is_equal_approx(view.camera.fov, actor.camera.fov), "The active handoff camera exactly joins the gameplay body camera")
		if not sample[1]:
			check(local_body.mesh == original_body_mesh, "Lookdown handoff restores the original local skin")
			for arm: MeshInstance3D in view.arm_meshes.values(): check(not arm.visible, "Lookdown handoff hides separate arms")
			for mesh: MeshInstance3D in original_layers: check(mesh.layers == original_layers[mesh], "Lookdown handoff restores exact source layers")
	actor.crouching = true
	actor._apply_body_collision()
	await steps(45)
	view.update_view()
	check(actor.get_node("Visuals/Locomotion").crouch_eye_drop >= .16 and not view.active and local_body.mesh == original_body_mesh, "Settled crouch restores the contiguous original local body")
	for arm: MeshInstance3D in view.arm_meshes.values(): check(not arm.visible, "Crouching hides separate viewmodel arms")
	for mesh: MeshInstance3D in original_layers: check(mesh.layers == original_layers[mesh], "Crouching restores exact held source layers")
	actor.crouching = false
	actor._apply_body_collision()
	await steps(45)
	view.update_view()
	check(actor.get_node("Visuals/Locomotion").crouch_eye_drop < .14 and view.active, "Standing restores the viewmodel after the crouch handoff")
	check_viewmodel_frame("standing after crouch handoff")
	# Moving a live actor between worlds does not rerun the component's _ready.
	var interior := SubViewport.new()
	interior.own_world_3d = true
	interior.size = Vector2i(1280, 720)
	root.add_child(interior)
	var host := Node3D.new()
	interior.add_child(host)
	actor.reparent(host)
	actor.camera.make_current()
	await steps()
	view.update_view()
	check(view.active and view.viewport.world_3d == actor.get_world_3d(), "Reparented carry rebinds to the interior World3D without reinitializing")
	var light := OmniLight3D.new()
	world.add_child(light)
	light.global_position = actor.camera.global_position
	var adaptation := preload("res://world/night_vision_effect.gd").new()
	adaptation.name = "DarkAdaptation"
	world.add_child(adaptation)
	actor.reparent(world)
	actor.camera.make_current()
	await steps()
	adaptation._prepare_views()
	view.update_view()
	check(view.active and view.viewport.world_3d == actor.get_world_3d(), "Returning carry rebinds to its original World3D")
	check(light.layers == NightVisionEffect.LIGHT_LAYER, "Night adaptation routes the real world light to its lighting layer")
	check(view.light_copies.has(light.get_instance_id()), "Returning carry discovers and copies the real world light")
	for entry: Dictionary in view.light_copies.values():
		check(entry.copy.layers == 1 << 21 and entry.copy.has_meta(&"first_person_light_copy"), "Night adaptation leaves cosmetic carry lights on layer 22")
	check(root.get_node("GameSettings").viewport_effect(view.viewport) == null, "Carry viewport does not receive a second fullscreen display effect")
	adaptation.queue_free()
	light.queue_free()
	interior.queue_free()
	await steps()
	view.update_view()
	# Change ownership synchronously so a generic fixture never enters grab animation.
	actor.grab_control.captor = world
	view.update_view()
	check(not view.active and local_body.mesh == original_body_mesh, "Grab ownership immediately restores the normal world presentation")
	actor.grab_control.captor = null
	view.update_view()
	check(view.active, "Releasing grab ownership restores first-person carry")
	observer.make_current()
	view.update_view()
	check(not view.active and local_body.mesh == original_body_mesh, "Observer takeover removes the overlay and restores the original local skin")
	for mesh: MeshInstance3D in original_layers:
		check(mesh.layers == original_layers[mesh], "Observer fallback restores exact held-mesh layers")
	actor.camera.make_current()
	view.update_view()
	check(actor.enter_equipment_placement(), "Ordinary viewmodel item can enter placement")
	view.update_view()
	check(not view.active and not held.visible and local_body.mesh == original_body_mesh, "Placement hides the overlay and original held model together")
	actor.cancel_equipment_placement()
	view.update_view()
	check(view.active and actor.held_item_node == held, "Cancelling placement restores the same held item and viewmodel")
	actor.add_item("Scrap", false, "res://props/scrap.tscn")
	actor._set_active_slot(1)
	await steps(20)
	view.update_view()
	check(view.active and actor.held_item_node != held, "Slot switching follows the new ordinary held item")
	actor._set_active_slot(2)
	view.update_view()
	check(not view.active and local_body.mesh == original_body_mesh, "An empty slot clears the previous viewmodel immediately")
	clear_bag()
	actor.add_item("Scrap", false, "res://props/scrap.tscn")
	await steps(20)
	view.update_view()
	var state: Dictionary = actor.inventory.active_item().state.duplicate(true)
	held_pose = actor.held_item_node.global_transform
	actor.drop_item()
	view.update_view()
	var dropped := find_item(state.id)
	check(not view.active and local_body.mesh == original_body_mesh, "Dropping clears the viewmodel and restores the local body")
	check(dropped != null and dropped.global_transform.is_equal_approx(held_pose), "Viewmodel release drops from the unchanged world-held pose")
	if dropped: dropped.queue_free()
	clear_bag()
	for path: String in ["res://props/scavenge_loot/salvaged_motor.tscn", "res://props/oil_barrel.tscn"]:
		var name := path.get_file().get_basename()
		var large: bool = name == "oil_barrel"
		actor.add_item(name, large, path)
		for pitch: float in [0.0, -.35, .35]:
			actor.camera.rotation.x = pitch
			await steps(20)
			view.update_view()
			check_carry_frame(name + " pitch=" + str(pitch), large, not large)
			check_viewmodel_frame(name + " pitch=" + str(pitch), large)
		actor.camera.rotation.x = 0.0
		if name == "salvaged_motor":
			actor.crouching = true
			actor._apply_body_collision()
			await steps(45)
			view.update_view()
			check_carry_frame("crouched motor")
			check_viewmodel_frame("crouched motor")
			actor.crouching = false
			actor._apply_body_collision()
		clear_bag()
	actor.add_item("Scrapper", true, "res://equipment/scrapper.tscn")
	await steps(20)
	view.update_view()
	check(not view.active, "Service machinery retains world carry instead of receiving a viewmodel")
	clear_bag()
	observer.queue_free()
	await steps()

func check_flashlight_viewmodel() -> void:
	clear_bag()
	var view: Node = actor.get_node("Visuals/FirstPersonCarry")
	var observer := Camera3D.new()
	world.add_child(observer)
	observer.make_current()
	check(actor.add_item("Flashlight", false, "res://props/flashlight.tscn", {"flashlight": {"charge": 30.0, "on": false}}), "Grant flashlight with known battery charge")
	await steps(20)
	var held: Flashlight = actor.held_item_node
	var beam: SpotLight3D = held.get_node("Beam")
	var emitters: Array[Light3D] = []
	for emitter: Light3D in held.find_children("*", "Light3D", true, false): emitters.append(emitter)
	var lens := held.get_node("Model/Lens") as MeshInstance3D
	var lens_material := lens.get_active_material(0) as StandardMaterial3D
	var lens_copy: MeshInstance3D
	var held_pose := held.global_transform
	var beam_pose := beam.global_transform
	actor.camera.make_current()
	view.update_view()
	check(view.active and held.global_transform.is_equal_approx(held_pose) and beam.global_transform.is_equal_approx(beam_pose), "Flashlight view activation preserves its real body and beam transforms")
	for mesh_entry: Dictionary in view.item_meshes:
		if mesh_entry.source != lens: continue
		for copy: MeshInstance3D in mesh_entry.copies:
			if copy.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
				lens_copy = copy
				break
	check(emitters.size() >= 2 and view.held_light_copies.size() == emitters.size() and view.held_light_copies.has(beam.get_instance_id()), "Flashlight and spill emitters each receive one persistent viewmodel copy while switched off")
	check(not lens_material.emission_enabled and is_instance_valid(lens_copy) and not (lens_copy.get_active_material(0) as StandardMaterial3D).emission_enabled, "Off flashlight lens stays dark in both body and first-person copies")
	if view.held_light_copies.has(beam.get_instance_id()):
		var light_copy: Light3D = view.held_light_copies[beam.get_instance_id()].copy
		var all_copies_off := true
		for source: Light3D in emitters:
			var off_entry: Dictionary = view.held_light_copies.get(source.get_instance_id(), {})
			var copy := off_entry.get("copy") as Light3D
			all_copies_off = all_copies_off and copy != null and not copy.is_visible_in_tree()
		check(all_copies_off and not light_copy.visible, "Off flashlight beam and spill do not illuminate the viewmodel")
		Input.parse_input_event(right_mouse_event(true))
		Input.parse_input_event(right_mouse_event(false))
		await steps()
		view.update_view()
		var emitters_match := true
		var projector_matches := true
		for source: Light3D in emitters:
			var on_entry: Dictionary = view.held_light_copies.get(source.get_instance_id(), {})
			var copy := on_entry.get("copy") as Light3D
			emitters_match = emitters_match and copy != null and source.is_visible_in_tree() and copy.is_visible_in_tree() and copy.layers == 1 << 21 and copy.global_transform.is_equal_approx(source.global_transform) and is_equal_approx(copy.light_energy, source.light_energy)
			if source.get("light_projector") != null:
				projector_matches = projector_matches and copy != null and copy.get("light_projector") == source.get("light_projector")
		check(beam.visible and light_copy.visible and emitters_match and projector_matches, "Flashlight beam and spill copies switch on with matching transforms and projector")
		check(lens_material.emission_enabled and (lens_copy.get_active_material(0) as StandardMaterial3D).emission_enabled, "Flashlight lens and first-person copy illuminate with the active beam")
		actor._advance_flashlight(3.0)
		actor._advance_flashlight(0.0)
		var charge: float = actor.inventory.active_item().state.flashlight.charge
		view.update_view()
		view.update_view()
		check(is_equal_approx(charge, 29.0) and is_equal_approx(actor.inventory.active_item().state.flashlight.charge, charge) and is_equal_approx(held.charge, charge), "Only the flashlight authority drains charge; view updates do not consume battery")
		var copies_before_grab: Array[Light3D] = []
		for source: Light3D in emitters:
			var entry_before_grab: Dictionary = view.held_light_copies.get(source.get_instance_id(), {})
			var copy_before_grab := entry_before_grab.get("copy") as Light3D
			if copy_before_grab != null: copies_before_grab.append(copy_before_grab)
		Input.parse_input_event(right_mouse_event(true))
		Input.parse_input_event(right_mouse_event(false))
		await steps()
		view.update_view()
		var all_copies_off_after_toggle := true
		for source: Light3D in emitters:
			var copy := (view.held_light_copies.get(source.get_instance_id(), {}).get("copy") as Light3D)
			all_copies_off_after_toggle = all_copies_off_after_toggle and copy != null and not copy.is_visible_in_tree() and not source.is_visible_in_tree()
		check(not beam.visible and not lens_material.emission_enabled and not light_copy.visible and all_copies_off_after_toggle and view.held_light_copies[beam.get_instance_id()].copy == light_copy, "The same flashlight and spill copies switch off immediately with the lens")
		actor._toggle_flashlight()
		actor.grab_control.captor = world
		actor.grab_control.keep_flashlight = true
		actor._advance_flashlight(0.0)
		view.update_view()
		var grab_copies_hidden := true
		for copy: Light3D in copies_before_grab:
			grab_copies_hidden = grab_copies_hidden and (copy.is_queued_for_deletion() or not copy.is_visible_in_tree())
		check(not view.active and beam.visible and beam.is_visible_in_tree() and view.held_light_copies.is_empty() and grab_copies_hidden and beam.global_transform.is_equal_approx(beam_pose), "Grab fallback preserves the real flashlight beam while retiring hidden beam and spill copies")
		actor.grab_control.captor = null
		actor.grab_control.keep_flashlight = false
		view.update_view()
		check(view.active, "Flashlight returns to its viewmodel after grab ownership ends")
	var level_height: float = actor.to_local(held.global_position).y
	var spill := beam.get_node("Spill") as SpotLight3D
	check(beam.light_volumetric_fog_energy == 0.0 and spill.light_volumetric_fog_energy > 0.0, "Only the flashlight spill illuminates volumetric fog")
	var level_yaw := actor.rotation.y
	actor.rotation.y += deg_to_rad(29)
	for pitch in [0.0, 12.0, 32.0, 55.0, 79.0, -25.0, -65.0]:
		actor.camera.rotation.x = deg_to_rad(pitch)
		await steps()
		var view_axis: Vector3 = actor.camera.get_camera_transform().basis.z.normalized()
		check(beam.global_basis.z.normalized().dot(view_axis) > .9999 and spill.global_basis.z.normalized().dot(view_axis) > .9999, "The flashlight beam and spill follow the viewing direction at %d degrees" % pitch)
	actor.rotation.y = level_yaw
	actor.camera.rotation.x = -1.0
	await steps(20)
	check(not view.active and actor.to_local(held.global_position).y < level_height - .25, "Looking down lowers the real flashlight after the body-view handoff")
	actor.camera.rotation.x = 0.0
	await steps(20)
	check(view.active and absf(actor.to_local(held.global_position).y - level_height) < .02, "Returning to level restores the original flashlight grip height")
	await check_flashlight_grip()
	clear_bag()
	observer.queue_free()
	await steps()

func check_flashlight_grip() -> void:
	var carry: Node = actor.get_node("Visuals/Carry")
	for side: String in ["R", "L"]:
		if side == "L":
			actor.body_state.sever(&"right_arm")
			actor._apply_body_capabilities()
		for state: String in ["standing", "jogging", "looking down", "crouching"]:
			actor.velocity = actor.global_basis * Vector3(0, 0, -3) if state == "jogging" else Vector3.ZERO
			actor.camera.rotation.x = -.65 if state == "looking down" else 0.0
			actor.crouching = state == "crouching"
			actor._apply_body_collision()
			await steps(25)
			check(carry.active_hand == side, "The remaining hand holds the flashlight: " + side)
			var lens_direction: Vector3 = actor.held_item_node.global_basis.y.normalized()
			check_wrap_contacts(carry, actor.held_item_node, "flashlight %s %s" % [side, state], lens_direction)
			check(actor.held_item_node.global_basis.z.dot(actor.camera.global_basis.y) > .9, "The flashlight switch faces up: %s %s" % [side, state])
	actor.velocity = Vector3.ZERO
	actor.crouching = false
	actor.camera.rotation.x = 0.0
	actor._apply_body_collision()
	actor.body_state.reset()
	actor._apply_body_capabilities()
	await steps(20)

func check_disposable_lights(wall: StaticBody3D) -> void:
	clear_bag()
	actor.add_item("Road Flare", false, DisposableLight.FLARE)
	actor.add_item("Chemical Lightstick", false, DisposableLight.LIGHTSTICK)
	var flare := actor.held_item_node as DisposableLight
	if flare == null:
		check(false, "Road Flare equips through the normal hotbar")
		return
	var flare_id := flare.persistent_id
	check(not flare.emitter.visible and not flare.enabled, "Flare starts unlit")
	check(flare._hiss == null, "Unlit flare allocates no loop")
	actor._unhandled_input(right_mouse_event(true))
	actor._advance_disposable_lights(DisposableLight.FLARE_SECONDS / 3.0)
	actor._unhandled_input(right_mouse_event(true))
	check(flare.emitter.is_visible_in_tree() and is_equal_approx(flare.condition, 200.0 / 3.0), "A second right-click leaves the flare lit without restarting its burn")
	check(flare._hiss != null and flare._hiss.playing, "Held flare hisses while burning")
	actor.drop_item()
	var thrown := find_item(flare_id) as DisposableLight
	check(thrown != null and thrown.emitter.is_visible_in_tree() and is_equal_approx(thrown.condition, 200.0 / 3.0), "The real toss carries the flare's current light and item identity")
	if thrown != null:
		check(thrown._hiss != null and thrown._hiss.playing, "Flare loop follows a throw")
		thrown._physics_process(DisposableLight.FLARE_SECONDS * 2.0 / 3.0)
		check(thrown._hiss != null and not thrown._hiss.playing, "Burnout ends the hiss")
		check(thrown.is_queued_for_deletion() and not thrown.emitter.visible, "A thrown flare disappears at the end of its original burn")

	actor._set_active_slot(1)
	var stick := actor.held_item_node as DisposableLight
	check(stick != null and not stick.emitter.visible, "Flare use leaves the lightstick unlit")
	actor._unhandled_input(right_mouse_event(true))
	var stick_id := stick.persistent_id
	actor.add_item("Road Flare", false, DisposableLight.FLARE)
	actor._set_active_slot(0)
	actor._unhandled_input(right_mouse_event(true))
	actor._set_active_slot(1)
	check(actor.inventory.items.size() == 1 and actor.inventory.active_item().state.id == stick_id, "Switching items consumes the lit flare and selects the intended item")
	actor._set_active_slot(2)
	actor._advance_disposable_lights(DisposableLight.LIGHTSTICK_SECONDS / 2.0)
	actor._set_active_slot(0)
	stick = actor.held_item_node as DisposableLight
	check(stick.emitter.is_visible_in_tree() and is_equal_approx(stick.condition, 50.0), "A stowed lightstick continues its timer without lighting the world")
	check(actor.enter_equipment_placement(), "A lit lightstick enters ordinary placement")
	var ghost := actor.placement.placing_equipment as DisposableLight
	check(ghost != null and not ghost.emitter.visible and not stick.emitter.is_visible_in_tree(), "Placement preview casts no ghost light")
	actor.placement.target_support = wall
	actor.placement.can_place_equipment = true
	var previous_position: Vector3 = actor.global_position
	actor.global_position = Vector3(2, 1, 0)
	actor.placement.placing_equipment.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.3, 2, 0))
	check(actor.placement.commit(actor), "A lit lightstick confirms on the normal mounting path")
	actor.global_position = previous_position
	var placed := find_item(stick_id) as DisposableLight
	if placed != null:
		check(placed.is_fixed and placed.emitter.is_visible_in_tree(), "The fixed lightstick retains its world light")
		placed._physics_process(DisposableLight.LIGHTSTICK_SECONDS / 2.0)
		check(not placed.is_queued_for_deletion() and not placed.emitter.visible and placed.activation_hint().is_empty() and placed.scrap_yields.has(ItemNames.RUBBER_PLASTIC), "Spent lightstick stays inert and recyclable")
		placed.queue_free()
	else:
		check(false, "Placed lightstick retains its original item ID")
	clear_bag()

	var loose := make_item(DisposableLight.FLARE, Vector3(24, 1, 20)) as DisposableLight
	loose.show_record({"enabled": true, "condition": 100.0})
	check(loose.pickup(actor) == "Road Flare burned out" and actor.inventory.items.is_empty(), "Picking up a burning world flare consumes it without adding an inventory record")
	await steps()

	var shell: Node3D = load("res://rv/new_rv.tscn").instantiate()
	shell.position = Vector3(90, 1, 90)
	world.add_child(shell)
	var rv := shell.get_node("Chassis") as Chassis
	rv.freeze = true
	rv.set_physics_process(false)
	await steps()
	rv.stored_items.clear()
	actor.add_item("Road Flare", false, DisposableLight.FLARE)
	check(rv.store_player_item(actor, 0) and rv.stored_items.size() == 1, "An unlit flare can be stashed in onboard storage")
	check(rv.take_stored_item(actor, 0), "The unlit flare can be withdrawn")
	actor._unhandled_input(right_mouse_event(true))
	check(rv.store_player_item(actor, 0) and rv.stored_items.is_empty() and actor.inventory.items.is_empty(), "Stashing a lit flare burns it away instead of creating a storage record")
	actor.add_item("Chemical Lightstick", false, DisposableLight.LIGHTSTICK)
	actor._unhandled_input(right_mouse_event(true))
	check(rv.store_player_item(actor, 0), "A lit lightstick can enter onboard storage")
	var stored_id: String = rv.stored_items[0].state.id
	var box := rv.get_node("ItemBox")
	check(box.interact(actor).is_empty(), "Mounted storage opens through its interaction")
	var ui: CanvasLayer = box.storage_ui
	var take := ui.storage_grid.get_child(0) as Button
	var condition: float = rv.stored_items[0].state.condition
	rv.set_physics_process(true)
	await steps(2)
	rv.set_physics_process(false)
	check(rv.stored_items[0].state.condition < condition, "Stored lightstick burns after the Take button is built")
	var live_condition: float = rv.stored_items[0].state.condition
	take.pressed.emit()
	check(rv.stored_items.is_empty() and actor.inventory.items.size() == 1 and actor.inventory.active_item().state.id == stored_id and is_equal_approx(actor.inventory.active_item().state.condition, live_condition), "Take transfers the same lightstick with its live durability")
	ui.close()
	if rv.stored_items.is_empty():
		check(rv.store_player_item(actor, 0), "The lightstick can be stored again")
	rv._physics_process(DisposableLight.LIGHTSTICK_SECONDS)
	check(rv.take_stored_item(actor, 0) and is_zero_approx(actor.inventory.active_item().state.condition), "A stored lightstick comes out spent after its remaining play time")
	shell.queue_free()
	clear_bag()
	await steps()

func check_carry_postures() -> void:
	clear_bag()
	actor.camera.rotation = Vector3.ZERO
	for key: String in ["gas_can", "gas_can_empty", "battery", "engine_repair_kit"]:
		actor.add_item(key, false, "res://props/" + key + ".tscn")
		await steps(20)
		check_carry_frame(key)
		clear_bag()
	actor.add_item("Wheel", false, "res://props/wheel.tscn")
	await steps(20)
	check_carry_frame("intact wheel", false, false)
	actor.held_item_node.condition = 0.0
	await steps(20)
	check_carry_frame("flat wheel", false, false)
	clear_bag()
	actor.add_item("Scrap", false, "res://props/scrap.tscn")
	actor.crouching = true
	actor._apply_body_collision()
	await steps(45)
	check_carry_frame("crouched scrap")
	actor.get_node("Visuals/FirstPersonCarry").update_view()
	check_viewmodel_frame("crouched scrap")
	actor.crouching = false
	actor._apply_body_collision()
	await steps(45)
	actor.body_state.sever(&"right_arm")
	actor._apply_body_capabilities()
	await steps(20)
	check_carry_frame("left-hand fallback")
	actor.get_node("Visuals/FirstPersonCarry").update_view()
	check_viewmodel_frame("left-hand fallback")
	actor.body_state.reset()
	actor._apply_body_capabilities()
	clear_bag()
	await steps(20)

func check_scavenge_selection() -> void:
	var seen := {}
	for index in 128:
		var key := "selection-contract:%d" % index
		var selected := ScavengeLoot.scene_for(key)
		seen[selected] = key
		check(selected in ScavengeLoot.SCENES and selected == ScavengeLoot.scene_for(key), "Fresh scrap selection is deterministic and catalogued")
	check(seen.size() == ScavengeLoot.SCENES.size() and seen.has(ScavengeLoot.LEGACY), "Fresh scrap pool reaches all six props and retains legacy scrap")
	var point := PoiLootPoint.new()
	point.point_id = &"placement_contract"
	point.spawn_chance = 1.0
	point.candidates = [load(ScavengeLoot.LEGACY)]
	world.add_child(point)
	point.transform = Transform3D(Basis.from_euler(Vector3(0.2, 0.5, -0.1)), Vector3(25, 5, 25))
	for selected: String in ScavengeLoot.SCENES:
		if not seen.has(selected): continue
		var actual := RandomNumberGenerator.new()
		actual.seed = 193
		var reference := RandomNumberGenerator.new()
		reference.seed = 193
		point.roll_scene(reference)
		var item := WalkInSites._spawn_loot(point, actual, entities, seen[selected])
		check(item != null and item.scene_file_path == selected and actual.state == reference.state, "POI scrap substitution keeps the selected scene and original marker RNG draws")
		if item == null: continue
		var bounds := item.get_placement_bounds()
		check(item.global_basis.is_equal_approx(point.global_basis), "POI scrap substitution keeps the authored orientation")
		if selected == ScavengeLoot.LEGACY:
			check(item.global_transform.is_equal_approx(point.global_transform) and ScavengeLoot.bottom_offset(item, 0.35) == 0.35, "Legacy scrap keeps its original marker and bunker placement")
		else:
			var bottom := item.global_transform * Vector3(0, bounds.position.y, 0)
			var original_bottom := point.global_transform * Vector3(0, -0.15, 0)
			check(bottom.is_equal_approx(original_bottom), "New POI props align with the original scrap bottom along marker local up")
			check(is_zero_approx(ScavengeLoot.bottom_offset(item, 0.35) + bounds.position.y), "New bunker props rest their collision bottom exactly on the floor")
		item.free()
	point.candidates = [load("res://props/battery.tscn")]
	var other := WalkInSites._spawn_loot(point, RandomNumberGenerator.new(), entities, "non-scrap")
	check(other != null and other.scene_file_path == "res://props/battery.tscn" and other.global_transform.is_equal_approx(point.global_transform), "POI substitution preserves non-scrap scene and placement")
	if other != null: other.free()
	point.free()

func check_scavenge_loot() -> void:
	check_scavenge_selection()
	var loot := ["copper_wire_spool", "broken_shortwave_radio", "salvaged_motor", "medical_tin", "industrial_valve", "enamel_kettle", "field_pot", "field_ladle",
		"bent_steel_plate", "broken_pipe_elbow", "rusted_brake_drum", "old_exhaust_muffler", "dented_paint_bucket", "discarded_electric_iron",
		"plastic_water_drum"]
	# Too big for one hand until remodelled with a grip.
	for slug in ["circuit_board_rack", "vending_machine_core"]:
		var bulky := load("res://props/scavenge_loot/%s.tscn" % slug).instantiate() as Item
		world.add_child(bulky)
		check(bulky.is_large, "Waist-high salvage still takes two hands: " + slug)
		bulky.free()
	var save_path := "res://.godot/test-scavenge-loot.save"
	var camera_pose: Transform3D = actor.camera.transform
	ray.set_physics_process(true)
	for slug in loot:
		var path: String = "res://props/scavenge_loot/" + slug + ".tscn"
		check(InventoryItemIcons.texture_for(path) != InventoryItemIcons.FALLBACK, "Scavenge loot has its own inventory icon: " + slug)
		var scene := load(path) as PackedScene
		check(scene != null, "Scavenge loot scene loads: " + slug)
		if scene == null: continue
		var item := scene.instantiate() as Item
		check(item != null, "Scavenge loot uses the production Item contract: " + slug)
		if item == null: continue
		item.freeze = true
		entities.add_child(item)
		item.global_position = actor.camera.global_position + Vector3(1.5, -0.2, 0)
		actor.camera.look_at(item.global_position, Vector3.UP)
		var large := false
		check(item.is_large == large, "Scavenge loot takes one hand: " + slug)
		check(not item.scrap_yields.is_empty(), "Scavenge loot has recycling output outside the opening: " + slug)
		item.condition = 47.0
		item.set_meta("recycle_result", {ItemNames.METAL_PARTS: 3})
		var state := item.capture_item_state()
		check(ItemState.valid(path, state), "Scavenge loot state is accepted by the save catalog: " + slug)
		await steps()
		ray.force_raycast_update()
		check(ray.get_collider() == item, "Native interaction ray hits the loot collision: " + slug)
		var key := InputEventKey.new()
		key.physical_keycode = KEY_E
		key.pressed = true
		Input.parse_input_event(key)
		await steps()
		key.pressed = false
		Input.parse_input_event(key)
		await steps()
		var owned: Dictionary = actor.inventory.active_item()
		check(owned.get("scene_path") == path and owned.get("is_large") == large and owned.get("state") == state, "Physical E input through the native interaction ray preserves loot scene, size, identity and recycling state: " + slug)
		if owned.is_empty():
			if is_instance_valid(item): item.queue_free()
			continue
		var file := FileAccess.open(save_path, FileAccess.WRITE)
		file.store_var(actor.inventory.items, false)
		file.close()
		file = FileAccess.open(save_path, FileAccess.READ)
		var inventory: Array = file.get_var(false)
		file.close()
		actor.inventory.items.assign(inventory)
		actor.refresh_inventory()
		check(actor.held_item_node != null and actor.held_item_node.scene_file_path == path and actor.held_item_node.capture_item_state() == state, "Saved loot inventory recreates the same held Item: " + slug)
		actor.camera.transform = camera_pose
		for pitch in [0.0, -.35, .35]:
			actor.camera.rotation.x = pitch
			await steps(20)
			check_carry_frame(slug + " pitch=" + str(pitch), large)
		var held_pose: Transform3D = actor.held_item_node.global_transform
		actor.drop_item()
		var dropped := find_item(state.id)
		check(dropped != null and dropped.global_transform.is_equal_approx(held_pose), "Drop starts at the visible held transform: " + slug)
		check(dropped != null and dropped.scene_file_path == path and dropped.is_large == large and dropped.capture_item_state() == state, "Native drop preserves the saved loot Item: " + slug)
		if dropped != null:
			var snapshot := WorldActorSnapshot.capture(dropped)
			check(WorldActorSnapshot.validation_error(snapshot, slug).is_empty(), "Dropped loot forms a valid checkpoint actor: " + slug)
			dropped.free()
			var restored := WorldActorSnapshot.restore(snapshot, entities) as Item
			check(restored.scene_file_path == path and restored.is_large == large and restored.capture_item_state() == state, "World restoration preserves loot scene and state: " + slug)
			restored.queue_free()
		clear_bag()
		await steps()
	if FileAccess.file_exists(save_path): DirAccess.remove_absolute(save_path)
	ray.set_physics_process(false)
	actor.camera.transform = camera_pose

func check_hud_toggle() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_F12
	key.pressed = true
	Input.parse_input_event(key)
	await steps()
	actor.refresh_inventory()
	check(HUDVisibility.hud_hidden and actor.get_player_mode() == actor.PlayerMode.NORMAL, "F12 hides HUD without changing gameplay mode")
	for gate in get_nodes_in_group(HUDVisibility.GROUP):
		check(gate.color.a == 0.0, "HUD stays hidden across display refreshes: " + str(gate.get_path()))
	key.echo = true
	Input.parse_input_event(key)
	await steps()
	check(HUDVisibility.hud_hidden, "Holding F12 does not repeatedly toggle HUD")
	var later_layer := CanvasLayer.new()
	world.add_child(later_layer)
	HUDVisibility.attach(later_layer)
	check(later_layer.get_node("HUDVisibility").color.a == 0.0, "New HUD inherits hidden state across scene creation")
	later_layer.hide()
	var menu := actor.get_node("SettingsMenu")
	check(menu.open_menu(), "Settings remain accessible with HUD hidden")
	key.echo = false
	Input.parse_input_event(key)
	await steps()
	check(not HUDVisibility.hud_hidden and menu.visible, "F12 restores HUD while settings retain visibility")
	for gate in get_nodes_in_group(HUDVisibility.GROUP):
		check(gate.color.a == 1.0, "F12 restores HUD presentation: " + str(gate.get_path()))
	check(not later_layer.visible, "Restoring HUD preserves locally hidden layers")
	menu.close_menu()
	later_layer.queue_free()
	key.pressed = false
	Input.parse_input_event(key)
	await steps()

func check_control_hints() -> void:
	ray.set_physics_process(true)
	var hints = ray._control_hints
	var layout: VBoxContainer = hints._layout
	var key := InputEventKey.new()
	key.physical_keycode = KEY_J
	key.pressed = true
	check(not hints.visible, "Control hints start hidden")
	var target := make_item("res://props/food/canned_food.tscn", actor.camera.to_global(Vector3(0, 0, -1.5)))
	target.freeze = true
	await steps()
	check(ray.get_collider() == target and not hints.visible, "An aimed item stays hidden until hints are enabled")
	Input.parse_input_event(key)
	await steps()
	check(hints.visible and hints._bindings == {"E": "Pick up"}, "An aimed loose item shows only its pickup key")
	check(Rect2(Vector2.ZERO, Vector2(root.size)).encloses(layout.get_global_rect()), "The hint guide %s fits the %s viewport" % [layout.get_global_rect(), root.size])
	check(layout.get_child(0).get_child(1).text == "E", "Pickup shows E in a right-aligned keycap")
	key.echo = true
	Input.parse_input_event(key)
	await steps()
	check(hints.visible, "Holding J does not repeatedly toggle hints")
	key.echo = false
	target.queue_free()
	await steps()
	check(not hints.visible, "Empty hands and no target hide the guide with hints enabled")
	var terminal := make_item("res://equipment/training_terminal.tscn", actor.camera.to_global(Vector3(0, 0, -1.5)))
	terminal.confirm_placement(terminal.global_transform, entities)
	await steps()
	check(ray.get_collider() == terminal and hints.visible and hints._bindings.get("E") == "Hold to use", "Aiming at a mounted terminal shows its hold interaction")
	var camera_pose: Transform3D = actor.camera.transform
	actor.camera.rotate_y(PI)
	await steps()
	check(not hints.visible, "Looking away hides the mounted device hints")
	actor.camera.transform = camera_pose
	terminal.queue_free()
	check(actor.add_item("Flashlight", false, "res://props/flashlight.tscn"), "Equip a flashlight for the item guide")
	await steps()
	check(hints.visible and hints._bindings == {"G": "Drop", "F": "Place", "RMB": "Turn on"}, "Held flashlight shows drop, placement and its current switch action")
	var guide: VBoxContainer = hints._layout
	check(guide.get_child_count() == hints._bindings.size() + 1 and guide.get_child(0).get_child(1).text == "RMB"
		and guide.get_child(-1).get_child(1).text == "J", "Compact hints lead with the tool and end with Hide without a title")
	var compact_width := guide.size.x
	for row in guide.get_children():
		var cap: Label = row.get_child(1)
		check(is_equal_approx(cap.position.x + cap.size.x, guide.size.x), "Keycaps share a right edge")
	check(actor.enter_equipment_placement(), "Open a real placement preview")
	await steps()
	check(hints.visible and hints._bindings.get("LMB") == "Place" and not hints._bindings.has("E"), "Placement replaces walking and interaction hints")
	check(guide.size.x > compact_width and guide.get_child(0).get_child(1).text == "LMB", "Long placement gestures expand the guide to fit")
	Input.parse_input_event(right_mouse_event(true))
	Input.parse_input_event(right_mouse_event(false))
	await steps()
	check(is_equal_approx(guide.size.x, compact_width), "Guide shrinks after placement")
	check(not actor.is_placing_equipment() and not actor.inventory.active_item().state.flashlight.on, "Right-click cancels placement without switching on the flashlight")
	var menu := actor.get_node("SettingsMenu")
	check(menu.open_menu(), "Settings can open while hints are enabled")
	await steps()
	check(not hints.visible, "Settings temporarily hide hints")
	menu.close_menu()
	await steps()
	check(hints.visible and hints._bindings.get("RMB") == "Turn on", "Closing Settings restores the selected hint state")
	key.pressed = false
	Input.parse_input_event(key)
	await steps()
	key.pressed = true
	Input.parse_input_event(key)
	await steps()
	check(not hints.visible and not HUDVisibility.hud_hidden, "Second J hides only control hints")
	key.pressed = false
	Input.parse_input_event(key)
	clear_bag()
	ray.set_physics_process(false)

func check_bed_rest() -> void:
	var rv := (load("res://rv/starter_rv.tscn") as PackedScene).instantiate()
	rv.position = Vector3(20.0, 0.0, 30.0)
	world.add_child(rv)
	var chassis := rv.get_node("Chassis") as Chassis
	chassis.freeze = true
	var bed := chassis.get_node("Bunk") as Bed
	var clock := WorldClock.new()
	clock.name = "WorldClock"
	world.add_child(clock)
	clock.set_time(1, 23.5)
	clock.running = false
	clear_bag()
	actor.global_position = bed.to_global(Vector3(1.0, 0.10, 0.06))
	actor.set_physics_process(true)
	ray.set_physics_process(true)
	await steps(30)
	check(bed.is_fixed and bed.get_connected_rv() == chassis, "Starter bed uses the normal mounted Item contract")
	check(ItemState.valid(bed.scene_file_path, bed.capture_item_state()), "Bed is accepted by the Item save catalog")
	check(RecipeCatalog.find("rv_bunk").scene_path == bed.scene_file_path, "Older vehicles can obtain the same bed from crafting")
	actor.look_at(actor.global_position + Vector3.LEFT)
	actor.camera.look_at(bed.to_global(Vector3(0.0, 0.49, 0.0)))
	actor.survival.san = 34.0
	var key := InputEventAction.new()
	key.action = &"interact"
	key.pressed = true
	Input.parse_input_event(key)
	await steps(4)
	key.pressed = false
	Input.parse_input_event(key)
	check(actor.get_player_mode() == actor.PlayerMode.RESTING and bed.occupant == actor, "Looking at the mounted bed and pressing E enters rest")
	if actor.sleep.active():
		check(actor.global_basis.y.dot(bed.global_basis.z) > 0.99, "The player lies with their head toward the pillow")
		check(not actor.enter_ui_mode() and not bed.can_pickup(actor), "Rest owns player controls and prevents equipment pickup")
		var san_before: float = actor.survival.san
		var time_before := clock.elapsed_seconds
		actor.sleep.request_skip(6)
		await steps(12)
		check(clock.elapsed_seconds == time_before and actor.survival.san > san_before, "Rest gradually restores SAN without advancing a frozen clock")
		clock.running = true
		san_before = actor.survival.san
		var weather_before := clock.weather.capture()
		actor.sleep.request_skip(1)
		await steps(120)
		check(actor.survival.san > san_before and actor.survival.san < san_before + 10.0, "A sleep skip restores SAN gradually over the interval")
		await steps(132)
		check(clock.day_number() == 2 and absf(clock.elapsed_seconds - time_before - 3600.0) < 45.0, "Sleep advances one hour across midnight")
		check(absf(actor.survival.san - san_before - 10.0) < 0.2 and clock.weather.capture() != weather_before, "The skip advances weather and restores ten SAN per in-game hour")
		await check_shared_sleep(clock)
		var interrupt_time := clock.elapsed_seconds
		actor.sleep.request_skip(6)
		await steps(12)
		actor.take_damage(1.0)
		await steps(6)
		check(actor.get_player_mode() == actor.PlayerMode.NORMAL and not is_instance_valid(bed.occupant) and actor.is_on_floor(), "Damage wakes the player on the deck and releases the bed")
		check(clock.elapsed_seconds - interrupt_time < 3600.0, "Waking early cancels the remaining time skip")
		await check_forced_bed_exit(chassis, bed)
	actor.exit_ui_mode()
	actor.current_player_health = actor.max_player_health
	actor.damage_cooldown = 0.0
	actor.survival.reset()
	actor.set_physics_process(false)
	ray.set_physics_process(false)
	actor.global_position = Vector3(20, 1, 20)
	actor.global_rotation = Vector3.ZERO
	actor.camera.rotation = Vector3.ZERO
	rv.queue_free()
	clock.queue_free()
	await steps()

## Hours pass only while everyone rests, and they pass for everyone.
func check_shared_sleep(clock: WorldClock) -> void:
	var sleep: PlayerSleep = actor.sleep
	var mate := preload("res://player/player.tscn").instantiate() as CharacterBody3D
	mate.controls = RemoteControls.new()
	mate.position = Vector3(30, 0.1, 20)
	world.add_child(mate)
	var ground := StaticBody3D.new()
	var slab := CollisionShape3D.new()
	slab.shape = BoxShape3D.new()
	slab.shape.size = Vector3(4, 0.2, 4)
	ground.add_child(slab)
	ground.position = Vector3(30, -0.1, 20)
	world.add_child(ground)
	var chair := preload("res://equipment/rest_chair.tscn").instantiate() as RestChair
	chair.is_fixed = true
	chair.freeze = true
	chair.position = Vector3(30, 0, 21)
	world.add_child(chair)
	await steps(30)
	sleep.request_skip(1)
	await steps(2)
	check(not sleep.skipping() and sleep._status.text == PlayerSleep.WAITING, "Nobody sleeps through hours a teammate is awake for")
	var refused: String = mate.sitting.begin(mate, chair)
	check(refused.is_empty(), "The teammate sits down: " + refused)
	await steps(2)
	check(sleep._status.text == "Resting", "The notice clears once everyone rests")
	var hunger := Vector2(actor.survival.hunger, mate.survival.hunger)
	var start := clock.elapsed_seconds
	sleep.request_skip(1)
	await steps(252)
	check(clock.elapsed_seconds - start > 3500.0 and absf(clock.elapsed_seconds - start - 3600.0) < 45.0, "A teammate in a chair lets the hours pass once")
	check(hunger.y - mate.survival.hunger > 1.0 and absf((hunger.x - actor.survival.hunger) - (hunger.y - mate.survival.hunger)) < 0.2, "Those hours make both hungry")
	sleep.request_skip(6)
	await steps(12)
	mate.sitting.request_stand()
	await steps(4)
	check(not sleep.skipping() and sleep._status.text == PlayerSleep.WAITING, "Getting up stops the skip")
	for node: Node in [mate, chair, ground]: node.queue_free()
	await steps(2)

func check_forced_bed_exit(chassis: Chassis, bed: Bed) -> void:
	check(actor.begin_rest(bed).is_empty(), "Player can rest again after waking")
	if not actor.sleep.active(): return
	chassis.global_position += Vector3.RIGHT * 8.0
	await steps(2)
	bed.enabled = false
	await steps(4)
	check(not actor.sleep.active() and not is_instance_valid(bed.occupant) and actor.is_on_floor()
		and actor.global_position.distance_to(bed.global_position) < 2.0,
		"An inoperable bed releases the player onto the moved RV deck")
	bed.enabled = true
	check(actor.begin_rest(bed).is_empty(), "Player can use the restored bed")
	if not actor.sleep.active(): return
	chassis.global_position += Vector3.RIGHT * 8.0
	await steps(2)
	var resting_at: Vector3 = actor.global_position
	bed.free()
	await steps(4)
	check(not actor.sleep.active() and not actor.in_ui_mode and actor.global_position.distance_to(resting_at) < 2.0,
		"A freed bed releases rest at the current body location")

func check_display_placement(wall: StaticBody3D, path: String) -> void:
	var terminal := make_item(path, Vector3(22, 2, 20))
	var id := terminal.persistent_id
	check(actor.add_prop_item(terminal, path), "Display can be carried: " + path)
	terminal.queue_free()
	if not actor.enter_equipment_placement():
		check(false, "Display can enter placement: " + path)
		clear_bag()
		return

	var camera: Camera3D = actor.camera
	var saved_camera := camera.transform
	var floor := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4, 0.2, 4)
	collider.shape = shape
	floor.add_child(collider)
	world.add_child(floor)
	floor.position = Vector3(5, -0.1, 0)
	await steps()

	var placement: EquipmentPlacement = actor.placement
	var preview := placement.placing_equipment as Item
	camera.global_transform = Transform3D(Basis.looking_at(Vector3.DOWN, Vector3.FORWARD), Vector3(5, 2, 0))
	placement.update_ghost(actor)
	check(placement.can_place_equipment and placement.target_support == floor and preview.global_basis.z.is_equal_approx(Vector3.UP) and preview.global_basis.y.is_equal_approx(Vector3.FORWARD), "A straight-down floor preview shows the screen face up and readable")

	placement.placement_mode = EquipmentPlacement.PlacementMode.UPRIGHT
	camera.global_position = Vector3(5, 2, 1.5)
	camera.look_at(Vector3(5, 0, 0))
	placement.update_ghost(actor)
	check(placement.can_place_equipment and preview.global_basis.z.is_equal_approx(Vector3.BACK) and preview.global_basis.y.is_equal_approx(Vector3.UP), "Upright floor placement faces the player")

	placement.placement_mode = EquipmentPlacement.PlacementMode.SURFACE
	camera.global_transform = Transform3D(Basis.looking_at(Vector3.LEFT), Vector3(2.5, 1.45, 0))
	placement.update_ghost(actor)
	check(placement.can_place_equipment and placement.target_support == wall and preview.global_basis.z.is_equal_approx(Vector3.RIGHT) and preview.global_basis.y.is_equal_approx(Vector3.UP), "Default wall preview has an upright screen facing away from the wall")
	var back_center := preview.to_global(Vector3(0, 0, preview.get_placement_bounds().position.z))
	check(is_equal_approx(back_center.x, 0.112), "The back of the terminal is flush with the wall at the placement gap")

	placement.placement_mode = EquipmentPlacement.PlacementMode.UPRIGHT
	placement.update_ghost(actor)
	check(preview.global_basis.z.is_equal_approx(Vector3.RIGHT) and preview.global_basis.y.is_equal_approx(Vector3.UP), "Upright mode also keeps the wall-mounted screen readable")
	placement.placement_mode = EquipmentPlacement.PlacementMode.SURFACE
	var rotate := InputEventKey.new()
	rotate.pressed = true
	rotate.physical_keycode = KEY_E
	placement.handle_input(actor, rotate)
	placement.update_ghost(actor)
	var pose := preview.global_transform
	check(pose.basis.z.is_equal_approx(Vector3.RIGHT) and pose.basis.y.is_equal_approx(Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(15.0))), "Terminal rotation stays in the plane of the wall")
	check(placement.commit(actor), "Display can be fixed to the previewed wall: " + path)
	var mounted := find_item(id)
	check(mounted != null and mounted.mount_support == wall and mounted.global_transform.is_equal_approx(pose), "Committed terminal preserves the preview pose and identity")
	if mounted: mounted.queue_free()
	floor.queue_free()
	camera.transform = saved_camera
	clear_bag()
	await steps()

func check_held_manual() -> void:
	var path := "res://equipment/training_terminal.tscn"
	var terminal := make_item(path, Vector3(22, 2, 20))
	var state := terminal.capture_item_state()
	terminal.queue_free()
	actor.inventory.add_item(ItemNames.TRAINING_TERMINAL, false, path, state)
	actor.refresh_inventory()
	Input.parse_input_event(right_mouse_event(true))
	Input.parse_input_event(right_mouse_event(false))
	await steps()
	if not actor.in_ui_mode:
		check(false, "Right-click opens a valid field terminal in the inventory reader")
	else:
		var reader := actor.get_child(-1)
		check(reader.ui_instance.current_page == "manual" and reader.ui_instance._search.editable, "The portable field manual opens unlocked")
		reader._close_ui()
		var saved: Dictionary = actor.inventory.active_item().state
		check(ItemState.valid(path, saved), "A portable reader retains a valid charge record")
		var invalid := saved.duplicate(true)
		invalid.training_terminal.internal_charge = -1.0
		check(not ItemState.valid(path, invalid), "A terminal cannot save a negative charge")
	clear_bag()

func check_terminal_hud() -> void:
	var feed := preload("res://player/hud_feed.gd").new()
	feed.push("SYS", "Saved")
	feed.push("SYS", "Saved")
	check(feed.lines.size() == 1 and feed.lines[0].count == 2, "Repeated notices combine")
	feed.push("LNK", "Saved")
	feed.push("SYS", "Saved", "warn")
	check(feed.lines.size() == 3, "Severity and source distinguish notices")
	feed.push("SYS", "A", "normal", 1.0)
	feed.push("SYS", "B", "normal", 1.0)
	check(feed.lines.size() == 4 and feed.lines.front().source == "LNK", "Only the newest four lines remain")
	feed._process(1.0 + feed.FADE)
	check(feed.lines.size() == 2, "Expired entries leave after fading")
	feed.free()
	var reading := preload("res://core/item_readout.gd").new({"state": {"battery": {"charge": 25, "capacity": 200}}})
	check(reading.charge == 13 and reading.detail.ends_with("13%"), "Charge uses actual capacity and rounds up")
	var readout := preload("res://core/item_readout.gd")
	var gun = readout.new({"state": {"pistol": {"loaded_rounds": 2}}}, {"reserve": 9, "reload_remaining": .5})
	check(gun.detail.contains("RSV 9") and gun.detail.contains("RELOAD 0.5s"), "Weapon status follows reserve and reload state")
	check(readout.progress({"action": "Eating", "elapsed": 1, "seconds": 2}).ends_with("50%"), "Consumption follows elapsed time")

func run() -> void:
	check_terminal_hud()
	root.size = Vector2i(1280, 720)
	world = Node3D.new()
	world.set_meta("entity_domain", true)
	root.add_child(world)
	current_scene = world
	actor = load("res://player/player.tscn").instantiate()
	actor.position = Vector3(20, 1, 20)
	world.add_child(actor)
	actor.set_physics_process(false)
	ray = actor.camera.get_node("InteractRay")
	ray.set_physics_process(false)
	entities = WorldEntities.get_container(actor)
	var wall := StaticBody3D.new()
	var collider := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.2, 4, 4)
	collider.shape = shape
	wall.add_child(collider)
	world.add_child(wall)
	wall.position = Vector3(0, 2, 0)
	await steps()
	check_drop_keeps_slot()
	check_survival()
	await check_san_effects()
	await check_medium_san_vision()
	check_san_vision_chances()
	check_long_blink_distribution()
	check_eating()
	check_san_food()
	check_timed_consumables()
	await check_bed_rest()
	await check_corpse_preview_and_release()
	await check_compass()
	await check_field_terminal()
	await check_driving_carry()
	await check_hud_toggle()
	await check_control_hints()
	await check_new_grants()
	await check_scavenge_loot()
	await check_carry_postures()
	await check_first_person_carry()
	await check_flashlight_viewmodel()
	await check_disposable_lights(wall)
	await check_carry_motion()
	await check_held_manual()
	for path in ["res://equipment/training_terminal.tscn", SurveyTablet.SCENE]:
		await check_display_placement(wall, path)

	# Capacity rejection leaves real fixed ownership and service state intact.
	var scrapper := make_item("res://equipment/scrapper.tscn", Vector3(2, 2, 0))
	await steps()
	scrapper.confirm_placement(scrapper.global_transform, entities, wall)
	check(scrapper.is_fixed and scrapper.mount_support == wall, "Scrapper fixes to wall")
	scrapper.condition = 41.0
	var scrapper_id := scrapper.persistent_id
	for index in PlayerInventory.MAX_SLOTS:
		actor.inventory.add_item("Scrap", false, "res://props/scrap.tscn")
	check(not actor.add_prop_item(scrapper, scrapper.scene_file_path), "Full inventory refuses fixed equipment")
	check(scrapper.is_fixed and scrapper.mount_support == wall and is_equal_approx(scrapper.condition, 41), "Rejected pickup preserves support and durability")
	clear_bag()
	actor.body_state.sever(&"left_arm")
	check(not actor.add_prop_item(scrapper, scrapper.scene_file_path), "One arm cannot carry equipment")
	check(scrapper.is_fixed, "Missing-arm refusal does not detach equipment")
	actor.body_state.reset()
	actor.refresh_inventory()
	var service_before := scrapper.capture_service_state()
	check(not actor.add_prop_item(scrapper, "res://equipment/not_registered.tscn"), "Unregistered Item scene fails pickup before service cleanup")
	check(scrapper.is_fixed and scrapper.mount_support == wall and not scrapper._service_stopped and scrapper.capture_service_state() == service_before, "Invalid-scene pickup retains support and service state")

	# F hold picks up; releasing that same gesture must not start a ghost.
	ray._step_buttons(scrapper, false, true, 2.1)
	check(actor.inventory.items.size() == 1 and actor.inventory.active_item().is_large, "F hold transfers equipment to large-item inventory")
	check(actor.inventory.active_item().state.id == scrapper_id and is_equal_approx(float(actor.inventory.active_item().state.condition), 41), "F hold retains identity and condition")
	ray._step_buttons(null, false, false, 0.0)
	check(not actor.is_placing_equipment(), "Successful F hold suppresses placement tap")
	check(actor.held_item_node is Item and actor.held_item_node.presentation_only, "Held equipment is presentation only")
	check(not actor.can_drive() and not actor._can_use_ladder(), "Two-handed equipment blocks driving and climbing")
	await steps()
	var held: Node3D = actor.held_item_node
	ray._step_buttons(null, false, true, .1)
	ray._step_buttons(null, false, false, 0.0)
	check(actor.is_placing_equipment(), "F tap with inventory starts independent preview")
	check(actor.placement.placing_equipment != held and not held.visible, "Preview hides the separate held equipment model immediately")
	check(actor.placement.placing_equipment.presentation_only, "Preview cannot activate services")
	check(actor.inventory.items.size() == 1, "Preview retains inventory ownership")
	await steps()
	check(not held.is_visible_in_tree(), "Carry updates cannot reveal the held model during preview")
	var slot_icon: TextureRect = actor.inventory_ui.slots_container.get_child(0).get_node("ItemIcon")
	check(slot_icon.is_visible_in_tree() and slot_icon.texture == InventoryItemIcons.texture_for(actor.inventory.active_item().scene_path), "Preview keeps the Item icon visible in the inventory bar")
	check(actor.inventory_ui.selected_name.text == actor.inventory.active_item().name + "   2H", "Placement retains the selected name and the two-hand indicator without control hints")
	var cancel := InputEventMouseButton.new()
	cancel.button_index = MOUSE_BUTTON_RIGHT
	cancel.pressed = true
	actor.placement.handle_input(actor, cancel)
	check(actor.inventory.items.size() == 1 and actor.held_item_node == held and held.visible, "Right-click cancellation restores the same held model and inventory ownership")
	check(actor.enter_equipment_placement(), "Preview can reopen after right-click cancellation")
	var escape := InputEventKey.new()
	escape.physical_keycode = KEY_ESCAPE
	escape.pressed = true
	actor.placement.handle_input(actor, escape)
	check(not actor.is_placing_equipment() and held.visible and actor.inventory.active_item().state.id == scrapper_id, "Esc restores the held model without removing the inventory Item")
	check(actor.enter_equipment_placement(), "Preview can reopen")
	actor.drop_item()
	var dropped := find_item(scrapper_id)
	check(not actor.is_placing_equipment() and actor.inventory.items.is_empty(), "G cancels preview and consumes inventory once")
	check(dropped != null and not dropped.is_fixed and not dropped.freeze, "G creates a loose pickup with physical motion")
	if dropped:
		check(is_equal_approx(dropped.condition, 41), "Equipment throw retains condition")
		dropped.queue_free()
	await steps()

	# Small props also fix, and support loss restores physical pickup behavior.
	actor.position = Vector3(3, 1, 0)
	await steps()
	var scrap := make_item("res://props/scrap.tscn", Vector3(5, 3, 5))
	var scrap_id := scrap.persistent_id
	check(actor.add_prop_item(scrap, scrap.scene_file_path), "Small prop enters unified inventory")
	scrap.queue_free()
	check(actor.enter_equipment_placement(), "Small item supports placement mode")
	actor.placement.target_support = wall
	actor.placement.can_place_equipment = true
	actor.placement.placing_equipment.global_transform = Transform3D(Basis.IDENTITY, actor.global_position + Vector3.UP)
	check(not actor.placement.commit(actor) and actor.inventory.items.size() == 1, "Fresh actor-overlap rejection retains inventory and preview")
	actor.placement.placing_equipment.global_transform = Transform3D(Basis.IDENTITY, Vector3(1, 2, 0))
	check(actor.placement.commit(actor), "Placement commits inventory into fixed world Item")
	var fixed := find_item(scrap_id)
	check(actor.inventory.items.is_empty() and not actor.is_placing_equipment(), "Placement consumes once and exits preview")
	check(fixed != null and fixed.is_fixed and fixed.mount_support == wall, "Ordinary prop is fixed to named support")
	check(not actor.placement.commit(actor), "Repeated commit cannot duplicate item")
	var loose := make_item("res://props/scrap.tscn", Vector3(8, 3, 8))
	check(not PlacementRules.valid_target(loose, loose), "Item cannot support itself")
	if fixed:
		check(PlacementRules.valid_target(loose, fixed), "Fixed Item supports another Item")
		check(not PlacementRules.valid_target(fixed, loose), "Loose Item cannot support a fixed placement")
		var upper := make_item("res://props/scrap.tscn", Vector3(10, 3, 10))
		upper.confirm_placement(upper.global_transform, entities, fixed)
		check(PlacementRules.valid_target(loose, upper), "Intact fixed Item support chain accepts placement")
		for field in ["processing_owner", "_support_release_pending", "support_lost"]:
			fixed.set(field, world if field == "processing_owner" else true)
			check(not PlacementRules.valid_target(loose, fixed), "Placement rejects direct support with " + field)
			check(not PlacementRules.valid_target(loose, upper), "Placement rejects support chain with " + field)
			fixed.set(field, null if field == "processing_owner" else false)
		check(PlacementRules.valid_target(loose, upper), "Restored usable support chain accepts placement again")
		upper.queue_free()
		check(not PlacementRules.valid_target(loose, upper), "Queued support deletion immediately rejects placement")
	wall.queue_free()
	await steps()
	if fixed:
		check(not fixed.is_fixed and not fixed.freeze, "Wall removal drops attached Item")
		check(fixed.persistent_id == scrap_id, "Support drop preserves identity")
		clear_bag()
		check(actor.add_prop_item(fixed, fixed.scene_file_path), "Dropped attached Item can be picked up again")
		fixed.queue_free()
	loose.queue_free()
	world.queue_free()
	await steps()
	for failure in failures: push_error(failure)
	if failures.is_empty(): print("PASS: unified Item player preflight, F gestures, preview ownership, commit/drop, support pickup and bed rest")
	quit(0 if failures.is_empty() else 1)
