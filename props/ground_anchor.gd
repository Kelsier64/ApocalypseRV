class_name GroundAnchor
extends Item
## A steel stake the winch can pull on where nothing else holds. The player
## drives it into soil with its own slide hammer and detaches it like any
## fixed item. The origin is the ground line; everything below it gets buried.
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
const SOIL: Array[FootstepSurface.Kind] = [FootstepSurface.Kind.GRASS, FootstepSurface.Kind.DIRT, FootstepSurface.Kind.SAND, FootstepSurface.Kind.GRAVEL]

var _site := Transform3D.IDENTITY
var _elapsed := 0.0
var _driven := false

## Cheap enough for every frame. begin() makes the full check of the ground.
static func offered(player: Node3D, ground: Node, normal: Vector3) -> bool:
	if not ground is StaticBody3D or ground.has_method("interact") or normal.y < STEEPEST: return false
	return player.inventory.active_item().get("scene_path") == SCENE and player.can_use_hands() and ClimbMath.find_rv_ancestor(ground) == null

## Takes the selected anchor out of the inventory and stands it on the spot.
## Returns the anchor, or a message when the ground will not take it.
static func begin(player: Node3D, ground: StaticBody3D, point: Vector3, normal: Vector3) -> Dictionary:
	if not FootstepSurface.classify(ground, point, normal) in SOIL: return {"message": "Drive the anchor into open ground"}
	var site := _pose(player, point, normal)
	var room := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.3, 0.4, 0.3)
	room.shape = box
	room.transform = site.translated_local(Vector3.UP * 0.35)
	room.exclude = [player.get_rid(), ground.get_rid()]
	if not player.get_world_3d().direct_space_state.intersect_shape(room, 1).is_empty(): return {"message": "Not enough room for the anchor"}
	var anchor := (load(SCENE) as PackedScene).instantiate() as GroundAnchor
	anchor.restore_item_state(player.inventory.active_item().state)
	anchor.is_being_placed = true
	anchor.freeze = true
	anchor._site = site
	WorldEntities.get_container(player).add_child(anchor)
	anchor.get_node("Collision").disabled = true
	anchor._show_blow()
	player.consume_active_item()
	return {"anchor": anchor}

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

## Hammering stopped early: back into the hands it came from, or onto the ground.
func abandon(player: Node3D) -> void:
	is_being_placed = false
	$Collision.disabled = false
	$Model/Hammer.position = Vector3.ZERO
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
