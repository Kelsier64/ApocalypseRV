extends RefCounted

static func player_camera(actor: Node3D, player: Node3D) -> Camera3D:
	if player.get("in_ui_mode") == true or player.is_grabbed(): return null
	var expected := Players.view_of(player)
	# A teammate's eyes are never current on this machine. The local view counts only while it is on screen.
	var camera := actor.get_viewport().get_camera_3d() if PlayerControls.of(player).is_local() else expected
	if camera != expected and player.has_method("apparition_view_for"):
		camera = player.apparition_view_for(camera)
	elif player.is_gameplay_input_blocked():
		return null
	if camera != expected or not WorldEntities.same_world(actor, camera): return null
	return camera

## The eyes an encounter is staged around. Its creature is shared, so one player's open menu stops it only while they are alone.
static func subject_camera(actor: Node3D, player: Node3D) -> Camera3D:
	var camera := player_camera(actor, player)
	if camera != null or player.is_grabbed() or (player.get("in_ui_mode") != true and player.get("settings_open") != true): return camera
	var view := Players.view_of(player)
	return view if Players.here(actor).size() > 1 and WorldEntities.same_world(actor, view) else null

## Who an encounter follows: the current player while they qualify, else the one at this machine, else the first.
static func subject(caller: Node3D, current: Variant, qualifies := Callable()) -> Node3D:
	var found: Node3D = null
	for player in Players.here(caller):
		if qualifies.is_valid() and not qualifies.call(player): continue
		if is_instance_valid(current) and player == current: return player
		if found == null or PlayerControls.of(player).is_local() and not PlayerControls.of(found).is_local(): found = player
	return found

## The subject first, then every other living player in this world. An encounter can touch any of them.
static func company(actor: Node3D, player: Node3D) -> Array[Node3D]:
	var found := others(actor, player)
	if is_instance_valid(player): found.push_front(player)
	return found

static func others(actor: Node3D, player: Node3D) -> Array[Node3D]:
	return Players.here(actor).filter(func(other: Node3D) -> bool: return other != player)

static func near_others(actor: Node3D, player: Node3D, point: Vector3, distance: float) -> bool:
	return others(actor, player).any(func(other: Node3D) -> bool: return other.global_position.distance_to(point) < distance)

## A player besides the subject who could see a body there, or null. The first point is its middle, the radius covers all of it.
static func witness(actor: Node3D, player: Node3D, points: PackedVector3Array, radius: float) -> Node3D:
	for other in others(actor, player):
		if sees_body(other, points, radius): return other
	return null

static func sees_body(player: Node3D, points: PackedVector3Array, radius: float) -> bool:
	var view := Players.view_of(player)
	if view == null or not view.is_inside_tree() or view.global_position.distance_to(points[0]) > sight_limit(view) + radius: return false
	for plane in view.get_frustum():
		if plane.distance_to(points[0]) > radius: return false
	for point in points:
		if clear_sight(view, player, point): return true
	return false

## The far plane, or the end of a fog that hides everything behind it.
static func sight_limit(camera: Camera3D) -> float:
	var environment := camera.environment if camera.environment != null else camera.get_world_3d().environment
	if environment != null and environment.fog_enabled and environment.fog_mode == Environment.FOG_MODE_DEPTH and environment.fog_density >= 0.999:
		return minf(camera.far, environment.fog_depth_end)
	return camera.far

static func point_in_frame(camera: Camera3D, point: Vector3, frame: Rect2) -> bool:
	if not camera.is_position_in_frustum(point): return false
	var viewport_rect := camera.get_viewport().get_visible_rect()
	if viewport_rect.size.x <= 0.0 or viewport_rect.size.y <= 0.0: return false
	return frame.has_point((camera.unproject_position(point) - viewport_rect.position) / viewport_rect.size)

static func clear_sight(camera: Camera3D, player: Node3D, point: Vector3,
		origin_offset := Vector3.ZERO) -> bool:
	var space := camera.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(camera.get_camera_transform().origin + origin_offset, point)
	query.hit_from_inside = true
	if player is CollisionObject3D: query.exclude = [player.get_rid()]
	return space.intersect_ray(query).is_empty()

static func touching_seated_player(actor: CharacterBody3D, player: Node3D, capsule: CapsuleShape3D) -> bool:
	if not is_instance_valid(player.get("seated_in")): return false
	var torso: Vector3 = player.execution_contact_position()
	var base := actor.global_position
	var axis_point := Vector3(base.x, clampf(torso.y, base.y + capsule.radius,
		base.y + capsule.height - capsule.radius), base.z)
	if axis_point.distance_to(torso) > capsule.radius + 0.22: return false
	# The seated player's capsule is disabled. Solid vehicle parts still block contact.
	var query := PhysicsRayQueryParameters3D.create(axis_point, torso, actor.collision_mask)
	query.hit_from_inside = true
	return actor.get_world_3d().direct_space_state.intersect_ray(query).is_empty()
