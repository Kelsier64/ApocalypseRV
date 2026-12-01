extends Node3D
## Walk the prop catalog, compare scale, and inspect the production carry poses.

const PLAYER_VISUAL := preload("res://player/player_model_visual.tscn")
const SHELF := preload("res://world/poi_kit/furniture/shelf.tscn")
const TABLE_MATERIALS := {
	1: preload("res://world/poi_kit/materials/bunker/v2/paint.tres"),
	2: preload("res://world/poi_kit/materials/bunker/v2/steel.tres"),
	4: preload("res://world/poi_kit/materials/bunker/v2/rubber.tres"),
}
const CATEGORIES := ["medical", "food", "lighting", "repair", "scavenge_loot", ""]
const TABLE_SIZE := Vector2(2.8, 1.0) # Megashelter mess table.
const FIRST_ROW := Vector3(6, 0, 0)
const AISLE := 1.6
const PROP_GAP := 0.2
const CAMERAS := ["First person", "Third-person follow", "Hand close-up"]
const LIGHTING := ["Day", "Night", "Neutral studio"]

var actor: CharacterBody3D
var controls := PlaygroundControls.new()
var observer := Camera3D.new()
var lot_environment: Environment
var day_environment: Environment
var sun: DirectionalLight3D
var day_sun_energy: float
var prop_choices: Array[Dictionary] = [{"name": "Empty hands"}]
var camera_choice := 0
var hand_angle := -45.0


func _ready() -> void:
	get_window().title = "ApocalypseRV - Prop Inspection"
	process_physics_priority = 3 # Follow the hands after the carry solve.
	PlaygroundStage.flat_lot(self)
	lot_environment = (get_child(0) as WorldEnvironment).environment
	day_environment = lot_environment.duplicate()
	sun = get_child(1) as DirectionalLight3D
	day_sun_energy = sun.light_energy
	PlaygroundStage.parked_rv(self)
	_build_displays()
	add_child(observer)
	observer.near = 0.025
	add_child(controls)
	actor = PlaygroundStage.player(self, Vector3(8.8, 0.05, -4), PI)
	actor.camera.make_current()
	_add_scale_references()
	_build_controls()
	print("PLAYGROUND Prop inspection: %d props" % (prop_choices.size() - 1))


func _build_displays() -> void:
	var rows := {}
	for category: String in CATEGORIES: rows[category] = []
	var large_props: Array[Dictionary] = []
	for id: String in SaveSceneCatalog.PROPS:
		if id in ["corpse", "printed_player"]: continue
		var path := "res://props/%s.tscn" % id
		var node: Node = load(path).instantiate()
		if not node is Item:
			node.free()
			continue
		var item := node as Item
		var large := item.definition.is_large if item.definition != null else item.is_large
		var display_name := item.definition.display_name if item.definition != null else item.item_name
		prop_choices.append({"name": display_name, "large": large, "path": path})
		item.basis = item.get_bottom_face_correction() * item.basis
		var pose := Transform3D(item.basis, Vector3.ZERO)
		var collision := pose * item.get_placement_bounds()
		var mesh := pose * _mesh_bounds(item)
		var footprint := collision.merge(mesh)
		var display := {"item": item, "footprint": footprint, "base": mesh.position.y if mesh.has_volume() else collision.position.y}
		if large:
			large_props.append(display)
		else:
			var category := id.get_base_dir()
			if not rows.has(category): rows[category] = []
			rows[category].append(display)
	prop_choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		if not a.has("path"): return b.has("path")
		if not b.has("path"): return false
		return a.name.naturalnocasecmp_to(b.name) < 0)

	var row_edge := FIRST_ROW.z
	for category: String in rows:
		if rows[category].is_empty(): continue
		row_edge += _display_row(rows[category], row_edge, true) + AISLE
	_display_row(large_props, row_edge, false)


func _display_row(props: Array, row_edge: float, on_tables: bool) -> float:
	var depth := TABLE_SIZE.y if on_tables else 0.0
	for display: Dictionary in props:
		depth = maxf(depth, display.footprint.size.z + PROP_GAP * 2.0)
	var center_z := row_edge + depth * 0.5
	var x := FIRST_ROW.x
	var table_end := x
	var surface_y := 0.0
	for display: Dictionary in props:
		var bounds: AABB = display.footprint
		var width := maxf(bounds.size.x, 0.1) + PROP_GAP
		if on_tables and x + width > table_end:
			if table_end > FIRST_ROW.x: x = table_end + AISLE
			var table_width := maxf(TABLE_SIZE.x, width + PROP_GAP)
			surface_y = _add_table(Vector3(x + table_width * 0.5, 0, center_z), Vector2(table_width, depth))
			table_end = x + table_width - PROP_GAP * 0.5
			x += PROP_GAP * 0.5
		var item: Item = display.item
		var center := bounds.get_center()
		item.position = Vector3(x + width * 0.5 - center.x, surface_y - display.base, center_z - center.z)
		# Keep the display pose until pickup. Dropping uses the usual loose Item.
		item.freeze = true
		add_child(item)
		x += width
	return depth


func _add_table(at: Vector3, size: Vector2) -> float:
	var pieces := MegashelterInteriorKit.table(size)
	MegashelterInteriorKit.add_model(self, "DisplayTable", Transform3D(Basis.IDENTITY, at), pieces,
		func(index: int) -> Material: return TABLE_MATERIALS[index])
	var top: Dictionary = pieces[0]
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = top.size
	collision.shape = box
	body.add_child(collision)
	body.position = at + top.center
	add_child(body)
	return body.position.y + box.size.y * 0.5


func _add_scale_references() -> void:
	_add_table(Vector3(6.5, 0, -4), TABLE_SIZE)
	var shelf := SHELF.instantiate() as Node3D
	shelf.position = Vector3(6.5, 0, -6.5)
	add_child(shelf)
	var kit := BuildingKit.new()
	kit.frame(Vector3(3.6, 0, -4))
	var frame_half_width := BuildingKit.DOOR.x * 0.5 + BuildingKit.FRAME
	kit.wall(Vector2(-frame_half_width, 0), Vector2(frame_half_width, 0),
		BuildingKit.DOOR.y + BuildingKit.FRAME, &"concrete", {"openings": [BuildingKit.door(frame_half_width)]})
	kit.build(self)

	# Detach the visual before it enters the tree, then sample the same idle as the Player.
	var visuals := PLAYER_VISUAL.instantiate() as Node3D
	var model := visuals.get_node("Model") as Node3D
	visuals.remove_child(model)
	visuals.free()
	model.name = "StandingPlayerReference"
	model.transform = actor.get_node("Visuals").transform * model.transform
	var collider := actor.get_node("CollisionShape3D") as CollisionShape3D
	var capsule := collider.shape as CapsuleShape3D
	model.position += Vector3(5.8, capsule.height * 0.5 - collider.position.y, -2.7)
	add_child(model)
	var animation := model.get_node("AnimationPlayer") as AnimationPlayer
	var source: AnimationPlayer = actor.get_node("Visuals/Model/AnimationPlayer")
	animation.add_animation_library("locomotion", source.get_animation_library("locomotion"))
	animation.play("locomotion/idle")
	animation.advance(0.0)
	animation.pause()


func _build_controls() -> void:
	controls.note("No monsters. The flat lot and lighting are fixtures. Display props stay in place until picked up with E. Menu selection replaces your inventory.")
	var names := PackedStringArray()
	for prop: Dictionary in prop_choices: names.append(prop.name)
	controls.choice("Equip prop", names, 0, _equip_prop, true)
	controls.choice("Camera", PackedStringArray(CAMERAS), 0, _set_camera)
	controls.slider("Hand angle (°)", -180.0, 180.0, 5.0, hand_angle, func(angle: float): hand_angle = angle)
	controls.choice("Lighting", PackedStringArray(LIGHTING), 0, _set_lighting)
	controls.section("Held prop")
	controls.readout("Name", func(): return actor.held_item_node.item_name if is_instance_valid(actor.held_item_node) else "Empty hands")
	controls.readout("Size (W × H × D)", _held_size)
	controls.readout("Weight", func(): return "%s kg" % actor.held_item_node.definition.weight if is_instance_valid(actor.held_item_node) else "—")
	controls.readout("Two-handed", func(): return ("Yes" if actor.held_item_node.definition.is_large else "No") if is_instance_valid(actor.held_item_node) else "—")


func _equip_prop(index: int) -> void:
	actor.inventory.items.clear()
	actor.inventory.active_slot = 0
	if index == 0:
		actor.refresh_inventory()
	else:
		var prop := prop_choices[index]
		actor.add_item(prop.name, prop.large, prop.path)


func _set_camera(index: int) -> void:
	camera_choice = index
	if actor.seated_in == null and index == 0: actor.camera.make_current()


func _physics_process(_delta: float) -> void:
	if not is_instance_valid(actor) or camera_choice == 0 or actor.seated_in != null or actor.is_player_dead: return
	var eye: Camera3D = actor.camera
	var anchor := eye.global_position
	var target := anchor - eye.global_basis.z * 2.0
	var offset := eye.global_basis * Vector3(0.75, 0.25, 3.2)
	var held := actor.held_item_node as Item
	if camera_choice == 2 and is_instance_valid(held) and held.visible:
		var carry := actor.get_node("Visuals/Carry")
		target = carry.grip_right if carry.right_weight > 0.5 else carry.grip_left
		if carry.left_weight > 0.5 and carry.right_weight > 0.5:
			target = (carry.grip_right + carry.grip_left) * 0.5
		anchor = target
		var angle := deg_to_rad(hand_angle) - actor.global_rotation.y
		var distance := maxf(0.6, carry.bounds.size.length() * 0.7)
		offset = Vector3(cos(angle) * distance, 0.25, sin(angle) * distance)
	var dest := anchor + offset
	var ray := PhysicsRayQueryParameters3D.create(anchor, dest, 1, [actor.get_rid()])
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty(): dest = hit.position - offset.normalized() * 0.08
	observer.global_position = dest
	observer.look_at(target)
	if not observer.is_current(): observer.make_current()


func _set_lighting(index: int) -> void:
	lot_environment.background_color = [day_environment.background_color, Color("080b12"), Color("4a4a4a")][index]
	lot_environment.ambient_light_color = [day_environment.ambient_light_color, Color("a5b9ed"), Color.WHITE][index]
	lot_environment.ambient_light_energy = [day_environment.ambient_light_energy, 0.025, 0.9][index]
	sun.light_energy = [day_sun_energy, 0.0, 0.55][index]
	sun.shadow_enabled = index == 0


func _held_size() -> String:
	var held := actor.held_item_node as Item
	if not is_instance_valid(held): return "—"
	var size := _mesh_bounds(held).size * held.scale.abs() * 100.0
	return "%.1f × %.1f × %.1f cm" % [size.x, size.y, size.z]


func _mesh_bounds(root: Node3D, pose := Transform3D.IDENTITY) -> AABB:
	var box := AABB()
	if root is MeshInstance3D and root.mesh != null and root.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		box = pose * root.get_aabb()
	for child in root.get_children():
		if not child is Node3D or not child.visible or child.has_meta(&"first_person_render_copy"): continue
		var part := _mesh_bounds(child, pose * child.transform)
		if part.size != Vector3.ZERO: box = box.merge(part) if box.size != Vector3.ZERO else part
	return box
