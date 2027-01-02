extends Item
class_name OilBarrel
## Explosive cargo shares the same ignition and safe handling rules.
const OIL_BARREL_SCENE := "res://props/oil_barrel.tscn"
const PROPANE_TANK_SCENE := "res://props/scavenge_loot/propane_tank.tscn"
const STRIKE_DUD_SCENE := "res://props/strike_dud.tscn"
## Where a load may be let go: degrees between tries around the player,
## metres from the held height, and metres of air left between it and the player.
const RELEASE_TURN := 15.0
const RELEASE_LIFTS: Array[float] = [-0.3, 0.0, -0.6, 0.3]
const RELEASE_GAP := 0.05

@export var vehicle_explosion_speed: float = 6.0
@export var fall_explosion_height: float = 2.0
@export var blast_settings: BarrelManSettings
@export var blast_fragment_color := Color.TRANSPARENT
var _explosion_queued := false
var _incoming_velocity := Vector3.ZERO
var _sample_position := Vector3.INF
var _fall_peak_y := 0.0
var _fall_sampled := false
var _restored_fall_height := 0.0

func _ready() -> void:
	super._ready()
	if presentation_only:
		set_physics_process(false)
		return
	max_contacts_reported = 16
	contact_monitor = true
	continuous_cd = true

func _integrate_forces(state: PhysicsDirectBodyState3D) -> void:
	super._integrate_forces(state)
	if not _can_ignite() or freeze or is_fixed:
		_reset_fall()
		return
	var position := state.transform.origin
	# Restores and world transfers can move a body without a physical fall.
	if _sample_position.is_finite() and position.distance_to(_sample_position) > maxf(1.0, _incoming_velocity.length() * state.step * 4.0):
		_reset_fall()
	if not _fall_sampled:
		_fall_peak_y = position.y + _restored_fall_height
		_restored_fall_height = 0.0
		_fall_sampled = true
		_incoming_velocity = state.linear_velocity
	_fall_peak_y = maxf(_fall_peak_y, position.y)
	var supported := false
	for contact in state.get_contact_count():
		var body := state.get_contact_collider_object(contact) as Node
		if not body is CollisionObject3D or body is Area3D: continue
		# Godot's direct-body contact positions/normals are in world space.
		var normal := state.get_contact_local_normal(contact).normalized()
		var point := state.get_contact_local_position(contact)
		if _receive_body_contact(body, normal, point): return
		if normal.y > 0.5: supported = true
	if supported:
		if _fall_peak_y - position.y >= fall_explosion_height:
			_queue_explosion()
			return
		_fall_peak_y = position.y
	_sample_position = position
	_incoming_velocity = state.linear_velocity

func _physics_process(_delta: float) -> void:
	if not _can_ignite() or freeze or is_fixed: _reset_fall()
	# Frozen placed cargo and frozen RV panels need a shape overlap query.
	if not freeze or not _can_ignite(): return
	for child in get_children():
		if not child is CollisionShape3D or child.disabled or child.shape == null: continue
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = child.shape
		query.transform = child.global_transform
		query.collision_mask = 1
		query.collide_with_areas = false
		query.exclude = [get_rid()]
		query.margin = .003
		var hits := get_world_3d().direct_space_state.intersect_shape(query, 32)
		for hit in hits:
			var body := hit.collider as CollisionObject3D
			if body == null: continue
			# Restrict the rest query to this overlapping body, including when
			# the ground is the nearest contact of a mounted world barrel.
			var exclusions: Array[RID] = [get_rid()]
			for other in hits:
				if other.collider != body: exclusions.append(other.rid)
			query.exclude = exclusions
			var rest := get_world_3d().direct_space_state.get_rest_info(query)
			query.exclude = [get_rid()]
			if not rest.is_empty() and _receive_body_contact(body, rest.normal, rest.point): return

func _receive_body_contact(body: Node, normal: Vector3, point: Vector3) -> bool:
	if not body is CollisionObject3D or body is Area3D or body is CharacterBody3D: return false
	var rv: Node3D
	var owner: Node = body
	while owner != null:
		if owner is Item:
			if not owner.is_fixed or owner.presentation_only or owner.is_being_placed: return false
			rv = owner.get_connected_rv()
			break
		owner = owner.get_parent()
	if owner == null: rv = RVConnection.resolve(body)
	if rv == null: return false
	return receive_vehicle_body_contact(rv, normal, point)

## A barrel leaves straight ahead from where it is held, or where there is room
## for it around the player. A long load rests against the chest and would overlap
## the body there, so it always looks for room: across, then end on, then upright.
func find_release_pose(player: CharacterBody3D, desired: Transform3D) -> Dictionary:
	if grip_style != GripStyle.CRADLE:
		var ahead := _clear_release(player, desired, [get_rid(), player.get_rid()])
		return ahead if not ahead.is_empty() else _find_free_release(player, desired.origin.y, [Basis.IDENTITY])
	# Level, so neither end swings down onto the floor hard enough to set it off.
	var held := Basis(Vector3.UP, -player.global_rotation.y) * desired.basis
	held = Basis(Quaternion(held.y.normalized(), (held.y * Vector3(1, 0, 1)).normalized())) * held
	return _find_free_release(player, desired.origin.y, [held, Basis(Vector3.UP, -PI / 2.0) * held, Basis.IDENTITY])

## Try each pose, relative to the way it leaves, ahead first, then to the sides and behind.
func _find_free_release(player: CharacterBody3D, height: float, poses: Array[Basis]) -> Dictionary:
	var size := get_placement_bounds().size
	var chest: Vector3 = player.body_collision_shape.global_position
	var body_radius: float = player.body_collision_shape.shape.radius
	for step in int(360.0 / RELEASE_TURN):
		# 0, 15, -15, 30, -30 and on to straight behind.
		var turn := ceilf(step * 0.5) * RELEASE_TURN * (1.0 if step % 2 else -1.0)
		var facing := Basis(Vector3.UP, player.global_rotation.y + deg_to_rad(turn))
		for pose in poses:
			var depth := size.y if absf(pose.y.normalized().z) > 0.7 else size.x
			var place := player.global_position - facing.z * (body_radius + depth * 0.5 + RELEASE_GAP)
			for lift: float in RELEASE_LIFTS:
				var release := Transform3D(facing * pose, Vector3(place.x, height + lift, place.z))
				if _release_pose_clear(player.get_world_3d().direct_space_state, release, [get_rid()]) and _release_reachable(player, chest, release, size.y * 0.5):
					return {"transform": release, "direction": -facing.z}
	return {}

## Nothing may stand between the chest and the load, or it would pass through a wall.
func _release_reachable(player: CharacterBody3D, chest: Vector3, pose: Transform3D, half_length: float) -> bool:
	var space := player.get_world_3d().direct_space_state
	for along: float in [0.0, -half_length, half_length]:
		var query := PhysicsRayQueryParameters3D.create(chest, pose * Vector3(0, along, 0), collision_mask, [get_rid(), player.get_rid()])
		if not space.intersect_ray(query).is_empty(): return false
	return true

## The held preview can clip through a wall. Sweep from the player's side
## so the released physical barrel never starts inside or across that wall.
func _clear_release(player: CharacterBody3D, desired: Transform3D, final_exclusions: Array[RID]) -> Dictionary:
	var anchor := desired
	anchor.origin.x = player.global_position.x
	anchor.origin.z = player.global_position.z
	var exclusions: Array[RID] = [get_rid(), player.get_rid()]
	var space := player.get_world_3d().direct_space_state
	if not _release_pose_clear(space, anchor, exclusions): return {}
	var motion := (desired.origin - anchor.origin).limit_length(1.5)
	var fraction := 1.0
	for child in get_children():
		if not child is CollisionShape3D or child.disabled or child.shape == null: continue
		var query := _release_query(child, anchor, exclusions)
		query.motion = motion
		fraction = minf(fraction, space.cast_motion(query)[0])
	if fraction < 1.0 and not motion.is_zero_approx():
		fraction = maxf(0.0, fraction - .01 / motion.length())
	var pose := desired
	pose.origin = anchor.origin + motion * fraction
	return {"transform": pose} if _release_pose_clear(space, pose, final_exclusions) else {}

func _release_query(child: CollisionShape3D, pose: Transform3D, exclusions: Array[RID]) -> PhysicsShapeQueryParameters3D:
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = child.shape
	query.transform = pose * child.transform
	query.collision_mask = collision_mask
	query.collide_with_areas = false
	query.exclude = exclusions
	query.margin = .01
	return query

func _release_pose_clear(space: PhysicsDirectSpaceState3D, pose: Transform3D, exclusions: Array[RID]) -> bool:
	for child in get_children():
		if not child is CollisionShape3D or child.disabled or child.shape == null: continue
		if not space.intersect_shape(_release_query(child, pose, exclusions), 1).is_empty(): return false
	return true

func _can_ignite() -> bool:
	return is_inside_tree() and not is_queued_for_deletion() and not is_destroyed \
		and not presentation_only and not is_being_placed and not _world_transfer \
		and not is_instance_valid(processing_owner)

func receive_vehicle_body_contact(rv: Node3D, normal: Vector3, point: Vector3) -> bool:
	if not rv is Chassis or not WorldEntities.same_world(self, rv): return false
	if get_connected_rv() == rv: return false
	if _explosion_queued: return true
	if not _can_ignite() or not normal.is_finite() or normal.is_zero_approx() or not point.is_finite(): return false
	var direction := normal.normalized()
	var mounted_rv := get_connected_rv() as Chassis
	# A loose load counts as a whole. The far end of a long one whips down far faster than it was dropped.
	var velocity := mounted_rv.vehicle_impact_point_velocity(point) if mounted_rv != null else linear_velocity
	if not freeze and _sample_position.is_finite():
		# Either callback can arrive after Jolt has already resolved the impact.
		if _incoming_velocity.dot(direction) < velocity.dot(direction): velocity = _incoming_velocity
	var approach := maxf(0.0, (rv.vehicle_impact_point_velocity(point) - velocity).dot(direction))
	if approach < vehicle_explosion_speed: return false
	_queue_explosion(rv)
	rv.queue_explosive_item_impact(self, direction, point, approach)
	return true

func _queue_explosion(rv: Node3D = null) -> void:
	if _explosion_queued or not _can_ignite(): return
	_explosion_queued = true
	is_destroyed = true
	current_health = 0.0
	set_physics_process(false)
	_resolve_explosion.call_deferred(global_position, weakref(rv) if rv != null else null)

func receive_projectile_hit() -> void:
	_queue_explosion()

func _reset_fall() -> void:
	_fall_sampled = false
	_restored_fall_height = 0.0
	_sample_position = Vector3.INF
	_incoming_velocity = Vector3.ZERO

func begin_world_transfer() -> void:
	var height := _fall_height()
	_reset_fall()
	_restored_fall_height = height
	super.begin_world_transfer()

func confirm_placement(pose: Transform3D, parent: Node3D, support: Node3D = null) -> void:
	_reset_fall()
	super.confirm_placement(pose, parent, support)

func prepare_pickup() -> void:
	_reset_fall()
	super.prepare_pickup()

func _fall_height() -> float:
	return maxf(0.0, _fall_peak_y - global_position.y) if _fall_sampled else _restored_fall_height

func capture_service_state() -> Dictionary:
	if freeze or is_fixed or not _can_ignite(): return {}
	var height := _fall_height()
	return {"fall_height": height} if height > 0.0 else {}

func restore_service_state(state: Dictionary) -> void:
	_reset_fall()
	_restored_fall_height = maxf(0.0, float(state.get("fall_height", 0.0)))

func can_pickup(player: Node3D) -> bool:
	return not is_destroyed and super.can_pickup(player)

func _resolve_explosion(origin: Vector3, vehicle_ref: WeakRef) -> void:
	collision_layer = 0
	collision_mask = 0
	for child in get_children():
		if child is CollisionShape3D: child.disabled = true
	_stop_service_once()
	set_mount_support(null)
	removing.emit()
	_unregister_rv()
	var rv := vehicle_ref.get_ref() as Node3D if vehicle_ref != null else null
	BarrelExplosion.explode(self, origin, rv, blast_settings, blast_fragment_color)
	queue_free()
