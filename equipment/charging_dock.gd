extends Item
class_name ChargingDock
## Charges one small item from the RV battery. It knows no item types: anything whose
## Item.recharge_cost() is above zero can lie in it. The charging item is an ordinary
## fixed Item supported by the dock, so moving or losing the dock drops it with its charge.

const READOUT := preload("res://core/item_readout.gd")
const LAMP_COLOR := Color(0.95, 0.5, 0.1)
const LAMP_ENERGY := 2.5
## From the seat to the inside of the tray's rims.
const TRAY_REACH := Vector3(0.134, 0.0, 0.066)

## RV charge per second. An item's recharge cost over this is its full charging time.
@export var output_per_second: float = 0.2

var charging := false
var _supplied := false
var _lamp: StandardMaterial3D

func _ready() -> void:
	super._ready()
	var lens := find_child("Lamp", true, false) as MeshInstance3D
	_lamp = lens.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_lamp.emission = LAMP_COLOR
	_lamp.emission_energy_multiplier = LAMP_ENERGY
	lens.material_override = _lamp
	_show_lamp()

## The dock an aimed collider belongs to, so the charging item and its dock act as one control.
static func control_for(target: Node) -> Node:
	if target is Item and target.is_fixed and is_instance_valid(target.mount_support) and target.mount_support is ChargingDock:
		return target.mount_support
	return target

func docked_item() -> Item:
	var rv := get_connected_rv()
	if rv == null: return null
	for child in rv.get_children():
		if child is Item and child.is_fixed and child.mount_support == self and not child.is_queued_for_deletion(): return child
	return null

func step_work(delta: float) -> void:
	var item := docked_item()
	if item == null: return
	var cost := item.recharge_cost()
	var missing := 1.0 - item.charge_share()
	if cost <= 0.0 or missing <= 0.0: return
	var amount := minf(output_per_second * delta, missing * cost)
	if not consume_rv_power(amount): return
	item.add_charge_share(amount / cost)
	_supplied = true

func _physics_process(_delta: float) -> void:
	# The vehicle steps its equipment; a tick without supplied power is a tick not charging.
	if charging != _supplied:
		charging = _supplied
		_show_lamp()
	_supplied = false

func _show_lamp() -> void:
	_lamp.emission_enabled = charging

func interact(player: Node3D) -> String:
	if not is_fixed: return super.interact(player)
	var item := docked_item()
	if item != null:
		item.pickup(player)
		return "" if item.is_queued_for_deletion() else "Free an inventory slot first"
	if not can_operate(): return "Mount the dock in the RV"
	if not _holds_rechargeable(player): return "Hold an item with a rechargeable battery"
	return "" if _dock_held(player) else "Cannot charge this item"

func _dock_held(player: Node3D) -> bool:
	# The inventory record owns the charge. Consuming it switches a light off first.
	var record: Dictionary = player.inventory.active_item()
	var scene := SaveSceneCatalog.resolve(record.scene_path, "item")
	if scene == null: return false
	var count: int = player.inventory.item_count()
	player.consume_active_item()
	if player.inventory.item_count() != count - 1: return false
	var item := scene.instantiate() as Item
	item.restore_item_state(record.state)
	var rv := get_connected_rv()
	rv.add_child(item)
	item.confirm_placement(seat_pose(item), rv, self)
	get_node("/root/Sfx").play(preload("res://assets/audio/events/actions/release.tres"), item)
	return true

## Lays the item on the mat: longest side along the tray, thinnest side up. It is centred on
## a level dock and rests against the lowest rim of one mounted on a wall.
func seat_pose(item: Item) -> Transform3D:
	var bounds := item.get_placement_bounds()
	var longest := bounds.size.max_axis_index()
	var thinnest := bounds.size.min_axis_index()
	if thinnest == longest: thinnest = (longest + 1) % 3
	var turn := Basis.IDENTITY
	turn[longest] = Vector3.RIGHT
	turn[thinnest] = Vector3.UP
	turn[3 - longest - thinnest] = Vector3.BACK
	if turn.determinant() < 0.0: turn[3 - longest - thinnest] = Vector3.FORWARD
	var origin := -(turn * bounds.get_center()) + Vector3.UP * bounds.size[thinnest] * 0.5
	var seat := ($Seat as Marker3D).global_transform
	var rv := get_connected_rv()
	var down := seat.basis.inverse() * -(rv.global_basis.y if rv != null else Vector3.UP)
	var half := (turn * bounds.size).abs() * 0.5
	for axis: int in [Vector3.AXIS_X, Vector3.AXIS_Z]:
		if absf(down[axis]) > 0.3: origin[axis] += signf(down[axis]) * maxf(0.0, TRAY_REACH[axis] - half[axis])
	return seat * Transform3D(turn, origin)

func _holds_rechargeable(player: Node3D) -> bool:
	var held := player.held_item_node as Item
	return held != null and not held.is_large and held.recharge_cost() > 0.0

func interaction_hint(player: Node3D) -> String:
	var item := docked_item()
	if item != null: return "Take " + item.item_name
	return "Charge " + player.held_item_node.item_name if can_operate() and _holds_rechargeable(player) else ""

## The HUD line while the player aims at the dock.
func readout() -> String:
	var item := docked_item()
	if item == null: return item_name
	var share := item.charge_share()
	var status := "CHARGING" if charging else ("FULL" if share >= 1.0 else "NO POWER")
	return "%s   BAT %s   %s" % [item.item_name, READOUT._meter(floori(share * 100.0)), status]

## The mat belongs to the charging item, which E places.
func allows_mount_at(_point: Vector3) -> bool:
	return false
