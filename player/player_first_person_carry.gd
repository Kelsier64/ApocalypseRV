extends Node
## Cosmetic projection only. The shared skeleton and held Item still own every
## world pose, shadow, inventory transition and release transform.
const VIEW_LAYER := 1 << 21
const LIGHT_COPY := &"first_person_light_copy"
const MESH_COPY := &"first_person_render_copy"
const CAMERA_OFFSET := Vector3(-.18, .14, .50)
const MAX_LIGHTS := 4
const BODY_VIEW_BLEND_START := .08
const BODY_VIEW_BLEND_END := .30
const SINGLE_HAND_BODY_VIEW_BLEND_END := .52
const BODY_VIEW_HYSTERESIS := .05
const CROUCH_VIEW_BLEND_START := .015
const CROUCH_VIEW_BLEND_END := .14
const CROUCH_VIEW_HIDE := .16
var active := false
var viewport: SubViewport
var camera: Camera3D
var actor: CharacterBody3D
var visual: Node3D
var carry: Node
var image_rect: TextureRect
var arm_meshes: Dictionary = {}
var parts: Dictionary = {}
var original_body: Mesh
var item: Node3D
var item_meshes: Array[Dictionary] = []
var hidden_arms: Dictionary = {}
var light_sources: Array[WeakRef] = []
var light_copies: Dictionary = {}
var held_light_copies: Dictionary = {}
var next_light_scan := 0

func _enter_tree() -> void:
	get_tree().node_added.connect(_node_added)
	RenderingServer.frame_pre_draw.connect(update_view)
	_scan_lights.call_deferred()

func _ready() -> void:
	visual = get_parent()
	actor = visual.get_parent()
	carry = visual.get_node("Carry")
	original_body = visual.local_body.mesh
	parts = visual.split_first_person_mesh(visual.local_body)
	for side: String in ["R", "L"]:
		var mesh: MeshInstance3D = visual._copy_instance(visual.local_body, "FirstPersonArm_" + side)
		mesh.mesh = parts[side]
		mesh.layers = VIEW_LAYER
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.hide()
		arm_meshes[side] = mesh
	viewport = SubViewport.new()
	viewport.name = "ViewmodelViewport"
	viewport.transparent_bg = true
	viewport.gui_disable_input = true
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(viewport)
	camera = Camera3D.new()
	camera.name = "ViewmodelCamera"
	camera.cull_mask = VIEW_LAYER
	camera.fov = 70.0
	camera.near = .025
	camera.far = 8.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	viewport.add_child(camera)
	camera.make_current()
	var canvas := CanvasLayer.new()
	canvas.name = "ViewmodelComposite"
	canvas.layer = -1 # Before the existing video grade (0) and HUD (1+).
	add_child(canvas)
	image_rect = TextureRect.new()
	image_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	image_rect.texture = viewport.get_texture()
	canvas.add_child(image_rect)
	image_rect.hide()

func tracer_origin(muzzle: Vector3) -> Vector3:
	update_view()
	if not active: return muzzle
	# Reproject only the cosmetic trail; hit queries keep the real muzzle.
	var screen := camera.unproject_position(muzzle) / Vector2(viewport.size)
	var world_camera: Camera3D = actor.camera
	var depth := -(world_camera.get_camera_transform().affine_inverse() * muzzle).z
	if depth <= world_camera.near: return muzzle
	return world_camera.project_position(screen * get_viewport().get_visible_rect().size, depth)

func _process(_delta: float) -> void:
	update_view()

func _exit_tree() -> void:
	if get_tree().node_added.is_connected(_node_added): get_tree().node_added.disconnect(_node_added)
	if RenderingServer.frame_pre_draw.is_connected(update_view): RenderingServer.frame_pre_draw.disconnect(update_view)
	_deactivate()
	for entry in light_copies.values():
		if is_instance_valid(entry.copy): entry.copy.queue_free()
	light_copies.clear()
	light_sources.clear()
	if is_instance_valid(viewport): viewport.world_3d = null

func _eligible() -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not actor.is_visible_in_tree(): return false
	if actor.is_player_dead or actor.seated_in != null or actor.is_grabbed() or actor.is_crawling(): return false
	if not actor.camera.is_current() or actor.is_placing_equipment(): return false
	var crouch_drop: float = visual.get_node("Locomotion").crouch_eye_drop
	if crouch_drop >= (CROUCH_VIEW_HIDE if active else CROUCH_VIEW_BLEND_END) - .000001: return false
	if actor.locomotion_state == actor.LocomotionState.CLIMBING or visual.get_node("Locomotion").climb_exit_remaining > 0.0: return false
	var held: Node3D = actor.held_item_node
	if not is_instance_valid(held) or held.is_queued_for_deletion() or not held.is_visible_in_tree() or carry.item != held: return false
	# Articulated supports keep their existing world-space view.
	if not held is Item or held.has_method("held_support_center"): return false
	if held.definition != null and held.definition.requires_rv_connection: return false
	var large: bool = actor.inventory.active_item().get("is_large", false)
	return actor.can_use_hands(2 if large else 1) and (large or carry.bounds.size.x <= .70)

func update_view() -> void:
	if not is_instance_valid(viewport) or not _eligible():
		_deactivate()
		return
	var held: Node3D = actor.held_item_node
	var large: bool = actor.inventory.active_item().get("is_large", false)
	var two_hands: bool = large or held is Pistol
	var blend_end := BODY_VIEW_BLEND_END if two_hands else SINGLE_HAND_BODY_VIEW_BLEND_END
	# Let a lowered single-hand grip settle over a wider angle before the
	# body and arms return to the same render pass.
	var hide_angle := blend_end + (BODY_VIEW_HYSTERESIS if active else 0.0)
	if -actor.camera.rotation.x >= hide_angle - .000001:
		_deactivate()
		return
	if item != held:
		_clear_item()
		item = held
		_bind_item()
	active = true
	var mode: String = "both" if two_hands else carry.active_hand
	visual.local_body.mesh = parts["body_" + mode]
	_restore_arm_layers()
	for piece in visual.dismemberment.pieces:
		if piece.role != "Part" or piece.part not in ["left_arm", "right_arm"]: continue
		var side: String = "R" if piece.part == "right_arm" else "L"
		if mode != "both" and side != mode: continue
		var mesh: MeshInstance3D = piece.local
		hidden_arms[mesh] = mesh.layers
		mesh.layers &= ~PlayerModelVisual.LOCAL_VIEW_LAYER
	for side: String in arm_meshes:
		arm_meshes[side].visible = actor.body_state.has_part(&"right_arm" if side == "R" else &"left_arm") and (two_hands or carry.active_hand == side)
	for entry in item_meshes:
		if not is_instance_valid(entry.source): continue
		entry.source.layers = PlayerModelVisual.FULL_BODY_LAYER
		for copy: MeshInstance3D in entry.copies:
			copy.transform = entry.source.transform
			copy.visible = entry.source.visible
			copy.material_override = entry.source.material_override
			copy.material_overlay = entry.source.material_overlay
			for surface in entry.source.mesh.get_surface_count():
				copy.set_surface_override_material(surface, entry.source.get_surface_override_material(surface))
	var parent_view := get_viewport()
	var size := Vector2i(parent_view.get_visible_rect().size).max(Vector2i.ONE)
	if viewport.size != size: viewport.size = size
	image_rect.size = Vector2(size)
	if viewport.world_3d != actor.get_world_3d():
		viewport.world_3d = actor.get_world_3d()
		next_light_scan = 0
	viewport.scaling_3d_scale = parent_view.scaling_3d_scale
	viewport.msaa_3d = parent_view.msaa_3d
	viewport.screen_space_aa = parent_view.screen_space_aa
	viewport.positional_shadow_atlas_size = parent_view.positional_shadow_atlas_size
	camera.environment = actor.camera.environment
	camera.attributes = actor.camera.attributes
	# Ordinary carry follows body yaw and limited arm pitch. The world camera
	# remains freely controllable, including looking straight up or down.
	var basis: Basis = actor.global_basis * Basis(Vector3.RIGHT, clampf(actor.camera.rotation.x, -.45, .45) * .65)
	var offset := CAMERA_OFFSET
	if large:
		# Center bulky props between two forearms entering from opposite corners.
		offset = Vector3(0, 0, .30 + maxf(0.0, carry.bounds.size.y - .50) * .30)
	if carry.active_hand == "L" and not large: offset.x = -offset.x
	camera.fov = 70.0
	if item is Pistol:
		# Weapon posing follows the full aim camera. At full ADS, use its exact
		# projection so iron sights and the authoritative shot ray stay aligned.
		var aim: float = actor.weapon.aim_weight
		basis = actor.camera.get_camera_transform().basis
		var pitch: float = actor.camera.rotation.x
		var hip_height := lerpf(-.10, 0.0, smoothstep(.25, .80, pitch))
		# Keep the virtual lens above the sleeves while the real arms retract.
		offset = _safe_pistol_offset(Vector3(-.12 if carry.active_hand == "R" else .12, hip_height, .25).lerp(Vector3.ZERO, aim), basis)
		camera.fov = lerpf(70.0, actor.camera.fov, aim)
	var world_lens: Transform3D = actor.camera.get_camera_transform()
	var body_view := smoothstep(BODY_VIEW_BLEND_START, blend_end, -actor.camera.rotation.x)
	body_view = maxf(body_view, smoothstep(CROUCH_VIEW_BLEND_START, CROUCH_VIEW_BLEND_END, visual.get_node("Locomotion").crouch_eye_drop))
	# Shoulder triangles meet the torso only when position, angle and FOV use
	# the same projection. Rejoin that projection before the body enters view.
	camera.global_transform = Transform3D(basis, world_lens.origin + basis * offset).interpolate_with(world_lens, body_view)
	camera.fov = lerpf(camera.fov, actor.camera.fov, body_view)
	camera.force_update_transform()
	_sync_lights()
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	image_rect.show()

func _bind_item() -> void:
	_set_display_parent(viewport)
	for mesh: MeshInstance3D in item.find_children("*", "MeshInstance3D", true, false):
		if mesh.mesh == null or mesh.is_queued_for_deletion() or mesh.has_meta(MESH_COPY) or mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: continue
		var copies: Array[MeshInstance3D] = []
		for shadow in [false, true]:
			if shadow and mesh.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF: continue
			var copy := MeshInstance3D.new()
			copy.name = "FirstPersonItemShadow" if shadow else "FirstPersonItem"
			copy.set_meta(MESH_COPY, true)
			copy.mesh = mesh.mesh
			copy.skin = mesh.skin
			copy.skeleton = mesh.skeleton
			copy.layers = PlayerModelVisual.LOCAL_VIEW_LAYER if shadow else VIEW_LAYER
			copy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			copy.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
			mesh.get_parent().add_child(copy)
			copies.append(copy)
		item_meshes.append({"source": mesh, "layers": mesh.layers, "copies": copies})
	# Reserve attached emitters even while off: a muzzle flash lasts less than
	# the nearby-light scan interval and must illuminate the arms on that frame.
	for source: Light3D in item.find_children("*", "Light3D", true, false):
		var id := source.get_instance_id()
		if light_copies.has(id):
			light_copies[id].copy.hide()
			light_copies[id].copy.queue_free()
			light_copies.erase(id)
		held_light_copies[id] = _copy_light(source)

# The item and viewmodel are siblings in the world viewport. Order an
# onboard display before the camera sampling it, including on the first draw.
func _set_display_parent(consumer: Viewport) -> void:
	var display := item.get_node_or_null("Display") as SubViewport
	if display != null:
		RenderingServer.viewport_set_parent_viewport(display.get_viewport_rid(), consumer.get_viewport_rid())

func _restore_arm_layers() -> void:
	for mesh: MeshInstance3D in hidden_arms:
		if is_instance_valid(mesh): mesh.layers = hidden_arms[mesh]
	hidden_arms.clear()

func _clear_item() -> void:
	if is_instance_valid(item) and item.is_inside_tree():
		_set_display_parent(item.get_viewport())
	for entry in held_light_copies.values():
		if is_instance_valid(entry.copy):
			entry.copy.hide()
			entry.copy.queue_free()
	held_light_copies.clear()
	for entry in item_meshes:
		if is_instance_valid(entry.source): entry.source.layers = entry.layers
		for copy in entry.copies:
			if is_instance_valid(copy):
				copy.hide()
				copy.queue_free()
	item_meshes.clear()
	item = null

func _deactivate() -> void:
	active = false
	if is_instance_valid(image_rect): image_rect.hide()
	if is_instance_valid(viewport): viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if is_instance_valid(visual) and is_instance_valid(visual.local_body) and original_body != null: visual.local_body.mesh = original_body
	_restore_arm_layers()
	for mesh in arm_meshes.values():
		if is_instance_valid(mesh): mesh.hide()
	for entry in light_copies.values():
		if is_instance_valid(entry.copy): entry.copy.hide()
	_clear_item()

func _node_added(node: Node) -> void:
	if node is Light3D and not node.has_meta(LIGHT_COPY):
		light_sources.append(weakref(node))
		next_light_scan = 0

func _scan_lights() -> void:
	if not is_inside_tree(): return
	light_sources.clear()
	for light in get_tree().root.find_children("*", "Light3D", true, false): _node_added(light)

func _sync_lights() -> void:
	# These cosmetic lights have the same settings/positions as nearby world
	# lights, so night-adaptation layer routing cannot extinguish the arms.
	if Time.get_ticks_msec() >= next_light_scan:
		next_light_scan = Time.get_ticks_msec() + 250
		var candidates: Array[Dictionary] = []
		var live_sources: Array[WeakRef] = []
		for reference in light_sources:
			var source := reference.get_ref() as Light3D
			if source != null: live_sources.append(reference)
			if source == null or held_light_copies.has(source.get_instance_id()) or not source.is_inside_tree() or source.get_world_3d() != actor.get_world_3d() or not source.is_visible_in_tree() or source.light_energy <= 0.0: continue
			var distance := source.global_position.distance_to(actor.camera.global_position)
			if source is DirectionalLight3D: distance = -1.0
			elif source is OmniLight3D and distance > source.omni_range + 1.0: continue
			elif source is SpotLight3D and distance > source.spot_range + 1.0: continue
			candidates.append({"source": source, "distance": distance})
		light_sources = live_sources
		candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.distance < b.distance)
		var selected: Dictionary = {}
		for entry in candidates.slice(0, MAX_LIGHTS):
			var source: Light3D = entry.source
			var id := source.get_instance_id()
			selected[id] = true
			if light_copies.has(id): continue
			light_copies[id] = _copy_light(source)
		for id in light_copies.keys():
			if selected.has(id): continue
			light_copies[id].copy.queue_free()
			light_copies.erase(id)
	for entry in light_copies.values() + held_light_copies.values():
		var source := entry.source.get_ref() as Light3D
		var copy: Light3D = entry.copy
		if source == null:
			copy.hide()
			continue
		for property in source.get_property_list():
			var key := String(property.name)
			if property.usage & PROPERTY_USAGE_STORAGE and (key.begins_with("light_") or key.begins_with("shadow_") or key.begins_with("omni_") or key.begins_with("spot_") or key.begins_with("directional_")):
				copy.set(key, source.get(key))
		copy.layers = VIEW_LAYER
		copy.light_cull_mask = source.light_cull_mask | VIEW_LAYER
		copy.visible = source.is_visible_in_tree()
		copy.global_transform = source.global_transform

func _copy_light(source: Light3D) -> Dictionary:
	var copy := source.duplicate(0) as Light3D
	for child in copy.get_children(): child.free()
	copy.set_meta(LIGHT_COPY, true)
	copy.layers = VIEW_LAYER
	add_child(copy)
	return {"source": weakref(source), "copy": copy}

func _safe_pistol_offset(offset: Vector3, basis: Basis) -> Vector3:
	# Shorten only the cosmetic camera travel when a raised/reloading sleeve
	# crosses it. ADS stays at the real eye, and no physical pose is changed.
	var travel := basis * offset
	if travel.length_squared() < .000001: return offset
	var origin: Vector3 = actor.camera.get_camera_transform().origin
	var rig: Skeleton3D = visual.skeleton
	var amount := 1.0
	for side: String in ["R", "L"]:
		if not actor.body_state.has_part(&"right_arm" if side == "R" else &"left_arm"): continue
		for segment in [["upper_arm_", "forearm_", .15], ["forearm_", "hand_", .13]]:
			var start := rig.to_global(rig.get_bone_global_pose(rig.find_bone(segment[0] + side)).origin)
			var end := rig.to_global(rig.get_bone_global_pose(rig.find_bone(segment[1] + side)).origin)
			var radius: float = segment[2]
			if origin.distance_to(Geometry3D.get_closest_point_to_segment(origin, start, end)) < radius: return Vector3.ZERO
			var nearest := Geometry3D.get_closest_points_between_segments(origin, origin + travel * amount, start, end)
			if nearest[0].distance_to(nearest[1]) >= radius: continue
			var low := 0.0
			var high := (nearest[0] - origin).dot(travel) / travel.length_squared()
			for iteration in 10:
				var middle := (low + high) * .5
				var point := origin + travel * middle
				if point.distance_to(Geometry3D.get_closest_point_to_segment(point, start, end)) < radius: high = middle
				else: low = middle
			amount = minf(amount, low)
	return offset * amount
