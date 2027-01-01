extends SceneTree
## The charging dock on the production RV: what it takes, what charging costs, and where the item ends up.
const DOCK := "res://equipment/charging_dock.tscn"
const FLASHLIGHT := "res://props/flashlight.tscn"
const BANDAGE := "res://props/medical/bandage.tscn"
const AT := Vector3(1.5, 0.5, 1.6)
## A clear stretch of the cabin's right wall, in chassis space.
const WALL := Vector3(1.8, 1.45, 2.5)

## A future rechargeable item: the dock must need nothing but these overrides.
class Gadget extends Item:
	var share := 0.0
	func recharge_cost() -> float: return 2.0
	func charge_share() -> float: return share
	func add_charge_share(added: float) -> void: share = minf(1.0, share + added)

var failures: Array[String] = []
var world: Node3D
var rv: Chassis
var actor: CharacterBody3D
var dock: ChargingDock

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)

func clear_hands() -> void:
	actor.inventory.items.clear()
	actor.inventory.active_slot = 0
	actor._equip_active_slot()

func hold_flashlight(share: float, on := false) -> void:
	clear_hands()
	actor.add_item(ItemNames.FLASHLIGHT, false, FLASHLIGHT, {"flashlight": {"charge": Flashlight.FULL_CHARGE * share, "on": on}})

func ticks(count: int) -> void:
	for i in count: await physics_frame

func mount_dock() -> void:
	dock = (load(DOCK) as PackedScene).instantiate() as ChargingDock
	rv.add_child(dock)
	dock.confirm_placement(rv.global_transform * Transform3D(Basis.IDENTITY, AT), rv, rv)
	await physics_frame

func run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	PlaygroundStage.flat_lot(world, Vector2(60, 60))
	rv = PlaygroundStage.parked_rv(world)
	actor = PlaygroundStage.player(world, Vector3(6, 0.05, 0))
	await ticks(Engine.physics_ticks_per_second)
	rv.set_engine_running(false)
	await check_preset()
	await mount_dock()
	check(dock.can_operate() and dock.docked_item() == null, "A mounted dock works and starts empty")

	await check_docking()
	await check_cost()
	await check_no_power()
	check_taking()
	await check_any_item()
	await check_losing_the_dock()
	await check_wall()
	check(SaveSceneCatalog.resolve(DOCK, "item") != null, "Registered: " + DOCK)
	check(RecipeCatalog.find("charging_dock").scene_path == DOCK, "The dock is crafted")

	if failures.is_empty(): print("PASS: charging dock")
	quit(0 if failures.is_empty() else 1)

## Both preset RVs come with an empty dock on the wall. The other checks mount their own.
func check_preset() -> void:
	var starter := (load("res://rv/starter_rv.tscn") as PackedScene).instantiate() as Node3D
	world.add_child(starter)
	starter.global_position = Vector3(15, 1.6, 0)
	await ticks(Engine.physics_ticks_per_second)
	for vehicle: Chassis in [rv, starter.get_node("Chassis")]:
		var preset := vehicle.get_node_or_null("ChargingDock") as ChargingDock
		check(preset != null, "A preset RV has a charging dock")
		if preset == null: continue
		check(preset.is_fixed and preset.mount_support == vehicle.get_node("RightRear") and preset.can_operate(), "The preset dock hangs on the wall and works")
		check(preset.docked_item() == null, "The preset dock starts empty")
	starter.free()
	hold_flashlight(0.25)
	var dock_on_wall := rv.get_node("ChargingDock") as ChargingDock
	dock_on_wall.interact(actor)
	var item := dock_on_wall.docked_item() as Flashlight
	check(item != null, "The preset dock takes a flashlight")
	await ticks(3)
	check(item != null and item.charge_share() > 0.25, "The preset dock charges it")
	if item != null: item.free()
	dock_on_wall.free()
	await physics_frame

func check_docking() -> void:
	clear_hands()
	check(not dock.interact(actor).is_empty() and dock.docked_item() == null, "An empty hand docks nothing")
	actor.add_item("Bandage", false, BANDAGE)
	check(dock.interaction_hint(actor).is_empty(), "No charging is offered for an item without a battery")
	dock.interact(actor)
	check(dock.docked_item() == null and actor.inventory.item_count() == 1, "An item without a battery stays in hand")

	hold_flashlight(0.25, true)
	var id: String = actor.inventory.active_item().state.id
	var guide := {}
	actor.interaction._add_target_hints(dock, guide, true)
	check(guide.get("E") == "Charge Flashlight", "The J guide offers charging: " + str(guide))
	actor.interaction._invoke(dock, "interact")
	var item := dock.docked_item() as Flashlight
	check(item != null and actor.inventory.item_count() == 0, "E moves the flashlight from the hand to the dock")
	if item == null: return
	check(item.persistent_id == id and is_equal_approx(item.charge_share(), 0.25), "It is the same flashlight with the same charge")
	check(not item.switched_on, "A docked flashlight is off")
	check(ChargingDock.control_for(item) == dock, "Aiming at the docked item reaches the dock")
	check(WorldActorSnapshot.support_state(item) == {"kind": "item", "id": dock.persistent_id}, "The checkpoint sees an ordinary supported item")
	var seat := (dock.get_node("Seat") as Marker3D).global_transform
	var lying: AABB = seat.affine_inverse() * item.global_transform * item.get_placement_bounds()
	check(Vector2(lying.get_center().x, lying.get_center().z).length() < 0.002, "It lies in the middle of the tray: " + str(lying))
	check(absf(lying.position.y) < 0.002 and lying.size.x > lying.size.z and lying.size.x > lying.size.y, "It lies along the tray on the mat: " + str(lying))
	await ticks(3)
	check(dock.charging and dock._lamp.emission_enabled, "The lamp is lit while charging with the engine off")
	check(item.charge_share() > 0.25, "The vehicle step charges it")
	check(rv.energy.load_sources.has(dock.persistent_id), "The Energy page lists the dock's draw")

func check_cost() -> void:
	var item := dock.docked_item() as Flashlight
	item.charge = 0.0
	var cell := rv.energy.battery
	cell.charge = cell.capacity
	var before := cell.charge
	var expected := item.recharge_cost() / dock.output_per_second
	var seconds := 0
	while item.charge_share() < 1.0 and seconds < expected * 2.0:
		dock.step_work(1.0)
		seconds += 1
	check(absf(seconds - expected) <= 1.0, "A full charge takes its cost over the output: %d s" % seconds)
	check(absf(before - cell.charge - item.recharge_cost()) < 0.01, "It costs the RV what the item asks: %.3f" % (before - cell.charge))
	before = cell.charge
	dock.step_work(1.0)
	check(cell.charge == before, "A full item draws nothing")
	await ticks(3)
	check(not dock.charging and not dock._lamp.emission_enabled, "The lamp goes out when full")
	check("FULL" in dock.readout(), "The HUD says it is full: " + dock.readout())

func check_no_power() -> void:
	var item := dock.docked_item() as Flashlight
	var cell := rv.energy.battery
	var stored := cell.charge
	item.charge = Flashlight.FULL_CHARGE * 0.5
	cell.charge = 0.0
	await ticks(3)
	check(is_equal_approx(item.charge_share(), 0.5) and not dock.charging, "A flat RV battery pauses charging")
	check("NO POWER" in dock.readout(), "The HUD says why: " + dock.readout())
	cell.charge = stored
	await ticks(3)
	check(item.charge_share() > 0.5 and dock.charging, "Charging resumes with power")

func check_taking() -> void:
	var item := dock.docked_item() as Flashlight
	item.charge = Flashlight.FULL_CHARGE * 0.6
	clear_hands()
	for i in PlayerInventory.MAX_SLOTS: actor.add_item("Bandage", false, BANDAGE)
	check(not dock.interact(actor).is_empty() and dock.docked_item() == item, "A full inventory leaves it in the dock")
	clear_hands()
	check(dock.interaction_hint(actor) == "Take Flashlight", "The guide offers taking it back")
	dock.interact(actor)
	check(dock.docked_item() == null and actor.inventory.item_count() == 1, "E takes it back")
	check(is_equal_approx(actor.inventory.active_item().state.flashlight.charge, Flashlight.FULL_CHARGE * 0.6), "It keeps the charge it reached")

func check_any_item() -> void:
	var gadget := Gadget.new()
	var shape := CollisionShape3D.new()
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(0.1, 0.16, 0.03)
	gadget.add_child(shape)
	rv.add_child(gadget)
	gadget.confirm_placement(dock.seat_pose(gadget), rv, dock)
	var lying: AABB = (dock.get_node("Seat") as Marker3D).global_transform.affine_inverse() * gadget.global_transform * gadget.get_placement_bounds()
	check(lying.size.is_equal_approx(Vector3(0.16, 0.03, 0.1)) and absf(lying.position.y) < 0.002, "Any item lies on its broad side: " + str(lying))
	await ticks(2)
	check(gadget.share > 0.0, "Any item with a recharge cost charges")
	gadget.free()

func check_losing_the_dock() -> void:
	for destroyed in [false, true]:
		if destroyed: await mount_dock()
		hold_flashlight(0.4)
		dock.interact(actor)
		var item := dock.docked_item() as Flashlight
		var charge := item.charge
		if destroyed:
			dock.take_damage(dock.max_health)
		else:
			clear_hands()
			check(actor.add_prop_item(dock, DOCK), "An occupied dock can be detached")
			dock.queue_free()
		await ticks(3)
		check(is_instance_valid(item) and not item.is_fixed and item.charge >= charge, "The flashlight drops with its charge, destroyed=%s" % destroyed)
		item.free()

func check_wall() -> void:
	clear_hands()
	actor.add_item("Charging Dock", false, DOCK)
	actor.global_position = rv.to_global(Vector3(0.75, 0.55, WALL.z))
	actor.camera.look_at(rv.to_global(WALL))
	var placement: EquipmentPlacement = actor.placement
	check(placement.begin_from_inventory(actor), "The held dock starts placement")
	placement.update_ghost(actor)
	check(placement.can_place_equipment, "The dock fits a wall without changing mode: " + placement.rejection_reason)
	var ghost := placement.placing_equipment as Item
	var ceiling := Transform3D(rv.global_basis * Basis(Vector3.RIGHT, PI), ghost.global_position)
	check(not PlacementRules.can_place(ghost, placement.target_support, ceiling), "A dock cannot hang upside down")
	check(placement.commit(actor), "The dock mounts on the wall")
	await physics_frame
	dock = null
	for child in rv.get_children():
		if child is ChargingDock and child.is_fixed: dock = child
	check(dock != null and dock.can_operate(), "The wall dock works")
	if dock == null: return
	var local := rv.global_basis.inverse() * dock.global_basis
	check(local.y.dot(Vector3.LEFT) > 0.99 and local.x.dot(Vector3.UP) > 0.99, "It lies flat on the wall, supply down: " + str(local))

	hold_flashlight(0.25)
	dock.interact(actor)
	var item := dock.docked_item() as Flashlight
	check(item != null, "E docks a flashlight on the wall")
	if item == null: return
	var lying: AABB = (dock.get_node("Seat") as Marker3D).global_transform.affine_inverse() * item.global_transform * item.get_placement_bounds()
	check(absf(lying.position.x + ChargingDock.TRAY_REACH.x) < 0.002 and absf(lying.get_center().z) < 0.002, "It stands on the supply: " + str(lying))
	check(absf(lying.position.y) < 0.002, "It lies against the mat: " + str(lying))
	await ticks(3)
	check(dock.charging and item.charge_share() > 0.25, "It charges on the wall")
