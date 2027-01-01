class_name GroundAnchor
extends Item
## A steel stake the winch can pull on where nothing else holds. The player
## drives it into soil with its own slide hammer, from the hand or where it was
## set down, and detaches it like any fixed item. The origin is the ground
## line; everything below it gets buried.
const SCENE := "res://props/ground_anchor.tscn"
const STRIKE: SoundEvent = preload("res://assets/audio/events/rv/anchor_strike.tres")
## Centre of the ring that takes the winch hook.
const EYE := Vector3(0, 0.47, 0)
const BLOWS := 5
const BLOW_SECONDS := 0.6
## How far the stake stands proud before the first blow, and the hammer's stroke.
const DEPTH := 0.35
const STROKE := 0.14
## Share of each blow spent lifting the hammer; it has landed by LANDED.
const LIFTED := 0.65
const LANDED := 0.8
## Leans away from the vehicle it will hold, as a real picket does.
const LEAN := 0.2
const STEEPEST := 0.6
const NO_SOIL := "Drive the anchor into open ground"
const SOIL: Array[FootstepSurface.Kind] = [FootstepSurface.Kind.GRASS, FootstepSurface.Kind.DIRT, FootstepSurface.Kind.SAND, FootstepSurface.Kind.GRAVEL]

var _site := Transform3D.IDENTITY
var _elapsed := 0.0
var _driven := false
## Hammered where it was set down, so stopping early leaves it standing there.
var _set_down := false
var _stand := Transform3D.IDENTITY

## Cheap enough for every frame. begin() makes the full check of the ground.
static func offered(player: Node3D, ground: Node, normal: Vector3) -> bool:
	if not ground is StaticBody3D or ground.has_method("interact") or normal.y < STEEPEST: return false
	return player.inventory.active_item().get("scene_path") == SCENE and player.can_use_hands() and ClimbMath.find_rv_ancestor(ground) == null

## Takes the selected anchor out of the inventory and stands it on the spot.
## Returns the anchor, or a message when the ground will not take it.
static func begin(player: Node3D, ground: StaticBody3D, point: Vector3, normal: Vector3) -> Dictionary:
	var refusal := _refusal(player, ground, point, normal)
	if not refusal.is_empty(): return {"message": refusal}
	var anchor := (load(SCENE) as PackedScene).instantiate() as GroundAnchor
	anchor.restore_item_state(player.inventory.active_item().state)
	anchor.freeze = true
	WorldEntities.get_container(player).add_child(anchor)
	anchor._start(_pose(player, point, normal))
	player.consume_active_item()
	return {"anchor": anchor}

## Set down on the ground with F but not hammered in yet.
func waiting(player: Node3D) -> bool:
	return is_fixed and not _driven and not is_being_placed and player.can_use_hands() and get_connected_rv() == null

## Starts hammering a waiting anchor where it stands. Same result as begin().
func begin_standing(player: Node3D) -> Dictionary:
	var down := -global_basis.y.normalized()
	var ray := PhysicsRayQueryParameters3D.create(global_position - down * 0.1, global_position + down * 0.7, 1, [get_rid(), player.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	var ground := hit.get("collider") as StaticBody3D
	if ground == null: return {"message": NO_SOIL}
	var refusal := _refusal(player, ground, hit.position, hit.normal, self)
	if not refusal.is_empty(): return {"message": refusal}
	_set_down = true
	_stand = global_transform
	_start(_pose(player, hit.position, hit.normal))
	return {"anchor": self}

func _start(site: Transform3D) -> void:
	_site = site
	_elapsed = 0.0
	is_being_placed = true
	$Collision.disabled = true
	_show_blow()

## Why the ground will not take the anchor, or nothing when it will.
static func _refusal(player: Node3D, ground: StaticBody3D, point: Vector3, normal: Vector3, standing: GroundAnchor = null) -> String:
	if normal.y < STEEPEST or not FootstepSurface.classify(ground, point, normal) in SOIL: return NO_SOIL
	var room := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 0.4, 0.3)
	room.shape = box
	room.transform = _pose(player, point, normal).translated_local(Vector3.UP * 0.35)
	room.exclude = [player.get_rid(), ground.get_rid()]
	if standing != null: room.exclude += [standing.get_rid()]
	return "" if player.get_world_3d().direct_space_state.intersect_shape(room, 1).is_empty() else "Not enough room for the anchor"

static func _pose(player: Node3D, point: Vector3, normal: Vector3) -> Transform3D:
	var toward := player.global_position - point
	var nearest := RecoveryWinch.REACH * 1.5
	for rv: Node3D in player.get_tree().get_nodes_in_group(Groups.CHASSIS):
		if not WorldEntities.same_world(player, rv) or rv.global_position.distance_to(point) > nearest: continue
		nearest = rv.global_position.distance_to(point)
		toward = rv.global_position - point
	toward = toward.slide(Vector3.UP).normalized()
	if toward.is_zero_approx(): toward = Vector3.FORWARD
	var up := ((Vector3.UP + normal).normalized() - toward * LEAN).normalized()
	return Transform3D(Basis.looking_at(toward.slide(up), up), point)

## Advances the hammering. True once the last blow has seated the ground plate.
func drive(delta: float) -> bool:
	var before := _landed()
	_elapsed += delta
	if _landed() > before: get_node("/root/Sfx").play(STRIKE, self)
	if progress() < 1.0:
		_show_blow()
		return false
	$Model/Hammer.position = Vector3.ZERO
	$Collision.disabled = false
	_driven = true
	# The container is the support: streamed ground may unload, the stake stays put.
	var container := get_parent() as Node3D
	confirm_placement(_site, container, container)
	# A vehicle hauled past its own anchor rides over it.
	for rv: Node in get_tree().get_nodes_in_group(Groups.CHASSIS): _add_collision_exceptions_with_ancestors(rv)
	return true

## Hammering stopped early: standing where it was set down, back into the hands
## it came from, or onto the ground.
func abandon(player: Node3D) -> void:
	is_being_placed = false
	$Collision.disabled = false
	$Model/Hammer.position = Vector3.ZERO
	if _set_down:
		global_transform = _stand
		return
	if is_instance_valid(player) and player.add_prop_item(self, SCENE):
		queue_free()
		return
	global_transform = _site.translated_local(Vector3.UP * (DEPTH + 0.1))
	freeze = false
	listen_for_contacts()

func progress() -> float:
	return minf(_elapsed / (BLOWS * BLOW_SECONDS), 1.0)

## Driven into the ground and able to hold a vehicle.
func holds() -> bool:
	return _driven and is_fixed

func can_pickup(player: Node3D) -> bool:
	for rv in get_tree().get_nodes_in_group(Groups.CHASSIS):
		if rv is Chassis and is_instance_valid(rv.winch) and rv.winch.linked() and rv.winch.anchor.get_parent() == self: return false
	return super.can_pickup(player)

func _landed() -> int:
	return floori(_elapsed / BLOW_SECONDS + 1.0 - LANDED)

func _show_blow() -> void:
	var blow := _elapsed / BLOW_SECONDS
	var part := fposmod(blow, 1.0)
	var sunk := (floorf(blow) + smoothstep(LANDED, 1.0, part)) / BLOWS
	global_transform = _site.translated_local(Vector3.UP * DEPTH * (1.0 - sunk))
	$Model/Hammer.position.y = STROKE * (smoothstep(0.0, LIFTED, part) - smoothstep(LIFTED, LANDED, part))
