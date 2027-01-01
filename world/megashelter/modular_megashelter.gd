@tool
extends Node3D
class_name ModularMegashelter
const SURFACE = preload("res://world/megashelter/megashelter_surface.gdshader")
const RUINED_SURFACE = preload("res://world/megashelter/megashelter_ruined_surface.gdshader")
const BREAKS = preload("res://world/megashelter/megashelter_break.gdshader")
const VISUALS := ["Concrete", "SealedPanels", "OldSteel", "BrokenConcrete", "BrokenPanels", "BrokenSteel"]
const ROOF_PLANT = [preload("res://assets/models/shelter_roof_air_handler/shelter_roof_air_handler.glb"),
	preload("res://assets/models/shelter_roof_filter_bank/shelter_roof_filter_bank.glb")]
const DOOR_CORROSION := 0.2 ## Light enough for the doors' plates and beams to read.
@export var preview_seed: int = 42
var exterior_plan: Dictionary = {}
var _configured := false
var _tower: AntennaTower
var _online := true
var _reported := false
var _apron: RelayApron
var _code := ""
var floors: StationFloors ## Walkable storeys; null for the families that still use an instance.

func _ready() -> void:
	if not _configured: configure_exterior(MegashelterPlan.generate(preview_seed))

func configure_exterior(plan: Dictionary, include_visuals: bool = true) -> void:
	_configured = true
	exterior_plan = plan
	for path in ["Visuals", "Collision", "Furnishings"]:
		for child in get_node(path).get_children():
			get_node(path).remove_child(child)
			child.free()
	get_node("AccessPoints/Front").position = plan.access_point
	# Interactive skin sits in front of the existing closed leaves. It is not
	# included in the permanent navigation volume or the exterior RNG plan.
	get_node("Entrance").position = Vector3(plan.access_point.x, 0, float(plan.depth)*0.5 + 3.28)
	get_node("ReturnPoint").position = plan.access_point
	set_meta("navigation_solid_geometry", true)
	if floors != null: floors.free()
	floors = null
	var places := StationLayout.of(plan)
	if places == null:
		for bounds: AABB in plan.collision_boxes: _add_solid(Transform3D(Basis.IDENTITY, bounds.get_center()), bounds.size)
		for turned: Dictionary in plan.turned_boxes: _add_solid(turned.transform, turned.size)
	else:
		_add_shell(places)
		_place_steel_door(places)
	if not include_visuals: return
	_publish_visuals(plan, _prepare_visuals(plan, _box_arrays()))
	if places == null: return
	floors = StationFloors.prepare(plan)
	add_child(floors)

func _add_shell(places: StationLayout) -> void:
	for solid in places.solids:
		var shape: CollisionShape3D
		if solid.has("size"): shape = _add_solid(solid.pose, solid.size)
		else:
			shape = CollisionShape3D.new()
			shape.name = "Solid%02d" % $Collision.get_child_count()
			shape.shape = ConvexPolygonShape3D.new()
			shape.shape.points = solid.points
			shape.set_meta("navigation_solid", true)
			$Collision.add_child(shape)
		# Floors lie right over and under a piece that is left between the rooms.
		if solid.has("low"): shape.set_meta("navigation_margins", Vector2(0.5 if solid.low < 0.5 else 0.0, -0.1))

## People walk in through the shell. The entrance that changes worlds is the
## steel door on the lowest landing of the stairs.
func _place_steel_door(places: StationLayout) -> void:
	var middle := Rect2(places.shaft).get_center()
	var pose := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(middle.x, StationLayout.LIFT, middle.y) + StationFloors.STEEL_DOOR)
	$Entrance.transform = pose.translated_local(Vector3(0, 0, 0.3))
	var shape: CollisionShape3D = $Entrance/Shape
	shape.shape = BoxShape3D.new()
	shape.shape.size = Vector3(1.06, 2.32, 0.12)
	shape.position = Vector3(0, 1.16, 0)
	$ReturnPoint.transform = pose.translated_local(Vector3(0, 0.08, 1.6)).rotated_local(Vector3.UP, PI)

func _add_solid(pose: Transform3D, size: Vector3) -> CollisionShape3D:
	var shape := CollisionShape3D.new()
	shape.name = "Solid%02d" % $Collision.get_child_count()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	shape.transform = pose
	shape.set_meta("navigation_solid", true)
	$Collision.add_child(shape)
	return shape

## The relay station's state shows on the roof and at the door.
func set_online(on: bool) -> void:
	_online = on
	_reported = true
	if _tower: _tower.online = on
	if is_instance_valid(_apron): _apron.set_powered(on)

## The horns on the roof. A building shown without visuals has none.
func call_out(clip: AudioStream, caption: String) -> void:
	if _tower: _tower.say(clip, caption)

func calling_out() -> bool:
	return _tower != null and _tower.horns.playing

## The apron starts in its seeded state until the network reports a newer one.
func attach_apron(apron: RelayApron) -> void:
	_apron = apron
	if _reported: _apron.set_powered(_online)

## The network paints its own code on the wall.
func set_code(code: String) -> void:
	if code == _code: return
	_code = code
	if _tower: _paint_code()

func _paint_code() -> void:
	var old := $Visuals.get_node_or_null("StationCode")
	if old: old.free()
	if _code.is_empty(): return
	var paint := StationCode.new(_code)
	paint.transform = StationCode.spot(exterior_plan)
	$Visuals.add_child(paint)

static func floors_job(plan: Dictionary) -> Callable:
	return StationFloors.prepare.bind(plan)

static func visuals_job(plan: Dictionary) -> Callable:
	# Mesh resources are private until the worker returns. The dummy
	# renderer cannot allocate mesh RIDs concurrently with chunk builds.
	return _prepare_visuals.bind(plan, _box_arrays(), DisplayServer.get_name() != "headless")

func build_visuals_gradual(chunk: ChunkGenerator, job: Dictionary = {}) -> void:
	if job.is_empty():
		job = ChunkGenerator._start_worker(chunk.get_tree(), visuals_job(exterior_plan), "Megashelter facade")
	var build: Dictionary = await chunk._await_worker(job)
	if chunk.slice_exhausted(): await chunk._pause()
	await _publish_visuals(exterior_plan, build, chunk)
	if StationLayout.supports(exterior_plan): await _move_in(chunk)

## The rooms are built on a worker and enter the world a few at a time.
func _move_in(chunk: ChunkGenerator) -> void:
	var made: StationFloors
	if DisplayServer.get_name() == "headless": made = StationFloors.prepare(exterior_plan)
	else: made = await chunk._await_worker(ChunkGenerator._start_worker(chunk.get_tree(), floors_job(exterior_plan), "Relay floors"))
	var parts := made.get_children()
	for part in parts: made.remove_child(part)
	made.move_in()
	add_child(made)
	for part in parts:
		if chunk.slice_exhausted(): await chunk._pause()
		made.add_child(part)
	await made.open(chunk)
	floors = made

static func _box_arrays() -> Array:
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	return box.get_mesh_arrays()

static func _prepare_visuals(plan: Dictionary, box: Array, bake_meshes := false) -> Dictionary:
	var surfaces: Array[MegashelterKit.Batch] = []
	var roof_modules: Array[Dictionary] = []
	var bites: Array[Dictionary] = []
	bites.assign(plan.ruin.get("bites", []))
	var places := StationLayout.of(plan)
	var holes: Array[AABB] = places.cuts() if places != null else ([] as Array[AABB])
	# Modules that bites or rooms reach stay apart, for the shader that cuts them.
	for index in range(3 if bites.is_empty() and holes.is_empty() else 6):
		surfaces.append(MegashelterKit.Batch.new(box))
	var whole := surfaces.slice(0, 3)
	var broken := surfaces.slice(3)
	# Solid backing closes the narrow joints between wall cassettes.
	for volume_index in range(plan.volumes.size()):
		var bounds: AABB = plan.volumes[volume_index]
		var backing := whole if MegashelterRuin.reach(bites, bounds) > 1.0 + MegashelterRuin.ROUGH and not _reached(holes, bounds) else broken
		backing[0].set_appearance(("backing:%d" % volume_index).hash(), bounds.end.y)
		backing[0].add_box(Transform3D.IDENTITY, bounds.get_center(), bounds.size - Vector3(0.02, 0.02, 0.02), 0.62)
	for module: Dictionary in plan.modules:
		if module.kind == "roof_plant":
			if plan.ruin.get("lost", {}).has(module.id): continue
			roof_modules.append(module)
		var target := whole
		if surfaces.size() > 3:
			var extent := MegashelterPlan.module_bounds(module)
			if MegashelterRuin.swallows(bites, extent): continue
			if MegashelterRuin.reach(bites, extent) <= 1.0 + MegashelterRuin.ROUGH or _reached(holes, extent): target = broken
		_append_module(target, module, int(plan.seed))
	# Paving, drains and edge chips use the same three batches as the facade.
	var forecourt_pose := Transform3D(Basis.IDENTITY,Vector3(plan.access_point.x,0,float(plan.depth)*0.5+5.2))
	for batch: MegashelterKit.Batch in whole: batch.set_appearance(int(plan.seed),0.04)
	for piece: Dictionary in MegashelterDetails.forecourt(int(plan.seed)):
		whole[piece.material].add_piece(forecourt_pose,piece)
	var materials: Array = _surface_materials(plan) if bake_meshes else []
	var meshes: Array[ArrayMesh] = []
	if bake_meshes:
		for batch in surfaces: meshes.append(batch.mesh() if not batch.vertices.is_empty() else null)
	var breaks := MegashelterBreaks.arrays(plan)
	return {"surfaces": surfaces, "meshes": meshes, "materials": materials, "roof": roof_modules,
		"breaks": _breaks_mesh(breaks) if bake_meshes and not breaks.is_empty() else null, "break_arrays": breaks}

static func _reached(holes: Array[AABB], bounds: AABB) -> bool:
	return holes.any(func(hole: AABB) -> bool: return hole.intersects(bounds))

static func _breaks_mesh(arrays: Array) -> ArrayMesh:
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return result

static func _append_module(surfaces: Array[MegashelterKit.Batch], module: Dictionary, seed_value: int) -> void:
	var pieces := MegashelterKit.pieces(module.kind, module.size, module.variant,module.get("repair_variant",-1))
	var ledge_height := float(module.transform.origin.y) + float(module.size.y)
	if module.kind == "beam": ledge_height = module.transform.origin.y
	elif module.kind == "entrance":
		# Water falls from the portal lintel/trim, below the cap's front face.
		for piece: Dictionary in pieces:
			if piece.material == 0 and piece.center.y > module.size.y * 0.75 and piece.size.x > module.size.x * 0.5:
				ledge_height = minf(ledge_height, module.transform.origin.y + piece.center.y - piece.size.y * 0.5)
	for batch: MegashelterKit.Batch in surfaces:
		batch.set_appearance(str(module.id).hash(), ledge_height)
	# Wall repairs and ground fittings have independent light-to-heavy corrosion.
	# Roof equipment, structural steel and paving retain their existing finish.
	if module.kind in ["wall","rib_wall","service_cabinet","pipe_manifold","intake_hood","wall_salvage","soffit","haunch","fin","strut","nest","silo_chute","silo_hatch","silo_riser"]:
		var corrosion := MegashelterDetails.corrosion_amount(seed_value,str(module.id))
		for piece: Dictionary in pieces:
			if piece.material == 2 and not piece.has("steel_corrosion"): piece["steel_corrosion"] = corrosion
	elif module.kind == "entrance":
		for piece: Dictionary in pieces:
			if piece.material == 2 and not piece.has("steel_corrosion"): piece["steel_corrosion"] = DOOR_CORROSION
	for piece: Dictionary in pieces:
		if not piece.get("visible",true): continue
		# Tall cast members shed water from their own joints, not only from the top.
		surfaces[piece.material].set_appearance(str(module.id).hash(), float(module.transform.origin.y)+float(piece.ledge) if piece.has("ledge") else ledge_height)
		surfaces[piece.material].add_piece(module.transform,piece)

static func _surface_materials(plan: Dictionary) -> Array[ShaderMaterial]:
	# Actual drain endpoints, prioritising the entrance pair at the end of the plan.
	var drains := PackedVector4Array()
	for module_index in range(plan.modules.size() - 1, -1, -1):
		var module: Dictionary = plan.modules[module_index]
		if module.kind != "drain": continue
		var position: Vector3 = module.transform.origin
		drains.append(Vector4(position.x, position.y + float(module.size.y), position.z, position.y))
		if drains.size() == 4: break
	var drain_count := drains.size()
	drains.resize(4)
	var surface_colors := _surface_colors(plan)
	var materials: Array[ShaderMaterial] = []
	for index in surface_colors.size():
		var material := ShaderMaterial.new()
		material.shader = SURFACE
		material.set_shader_parameter("base_color", surface_colors[index])
		material.set_shader_parameter("surface_kind", float(index))
		material.set_shader_parameter("exterior_shell", true)
		material.set_shader_parameter("panel_range", MegashelterKit.PANEL_RANGE)
		material.set_shader_parameter("wear_seed", float(posmod(int(plan.seed), 10000)))
		material.set_shader_parameter("drain_count", drain_count)
		material.set_shader_parameter("drain_sources", drains)
		materials.append(material)
	var places := StationLayout.of(plan)
	if plan.ruin.is_empty() and places == null: return materials
	for index in surface_colors.size():
		var material: ShaderMaterial = materials[index].duplicate()
		material.shader = RUINED_SURFACE
		materials.append(material)
	var raw := ShaderMaterial.new()
	raw.shader = BREAKS
	raw.set_shader_parameter("base_color", surface_colors[0])
	materials.append(raw)
	var at := PackedVector3Array()
	var size := PackedVector3Array()
	var stop := PackedFloat32Array()
	for bite: Dictionary in plan.ruin.get("bites", []):
		at.append(bite.at)
		size.append(bite.size)
		stop.append(bite.get("floor", MegashelterRuin.WHOLE))
	var count := at.size()
	at.resize(3)
	size.resize(3)
	stop.resize(3)
	for material: ShaderMaterial in materials.slice(3):
		if places != null: StationShellCut.bind(material, places.cuts(), places.rooms.filter(func(room: Dictionary) -> bool: return room.torn).size())
		material.set_shader_parameter("bite_count", count)
		material.set_shader_parameter("bite_at", at)
		material.set_shader_parameter("bite_size", size)
		material.set_shader_parameter("bite_floor", stop)
	return materials

func _publish_visuals(plan: Dictionary, build: Dictionary, chunk: ChunkGenerator = null) -> void:
	var materials: Array = build.materials if not build.materials.is_empty() else _surface_materials(plan)
	var meshes: Array[ArrayMesh] = []
	for index in range(build.surfaces.size()):
		var mesh: ArrayMesh = null
		if not build.surfaces[index].vertices.is_empty():
			mesh = build.surfaces[index].mesh() if build.meshes.is_empty() else build.meshes[index]
			mesh.surface_set_material(0, materials[index])
		meshes.append(mesh)
		if chunk != null and index + 1 < build.surfaces.size() and chunk.slice_exhausted(): await chunk._pause()
	# Commit the complete facade in one frame after the sliced mesh uploads.
	for index in range(meshes.size()):
		if meshes[index] == null: continue
		var visual := MeshInstance3D.new()
		visual.name = VISUALS[index]
		visual.mesh = meshes[index]
		$Visuals.add_child(visual)
	if not build.break_arrays.is_empty():
		var breaks := MeshInstance3D.new()
		breaks.name = "Breaks"
		breaks.mesh = build.breaks if build.breaks != null else _breaks_mesh(build.break_arrays)
		breaks.mesh.surface_set_material(0, materials.back())
		$Visuals.add_child(breaks)
	for module: Dictionary in build.roof:
		var wrapper := Node3D.new()
		wrapper.name = module.id
		wrapper.transform = module.transform
		var equipment: Node3D = ROOF_PLANT[module.variant].instantiate()
		equipment.position = Vector3(0,1.36 if module.variant == 0 else 1.11,-module.size.z*0.5)
		wrapper.add_child(equipment)
		$Visuals.add_child(wrapper)
	if Engine.is_editor_hint(): return
	_tower = AntennaTower.new()
	_tower.name = "AntennaTower"
	_tower.transform = AntennaTower.spot(plan)
	_tower.online = _online
	$Visuals.add_child(_tower)
	_paint_code()

static func _surface_colors(plan: Dictionary) -> Array[Color]:
	# A separate domain keeps colour choices stable without consuming layout RNG.
	var rng := RandomNumberGenerator.new()
	rng.seed = ("megashelter:palette:v1:%d:%d" % [int(plan.seed), int(plan.get("style",0))]).hash()
	# Continuous full-hue sampling generates a new RGB colour, with no swatch list.
	# Any hue may come up, but only as a cast on grey: weathered mineral paint.
	var paint := Color.from_hsv(rng.randf(),rng.randf_range(0.035,0.075),rng.randf_range(0.44,0.49))
	var concrete_hue := rng.randf_range(0.53,0.62) if rng.randf() < 0.45 else rng.randf_range(0.09,0.17)
	var concrete := Color.from_hsv(concrete_hue,rng.randf_range(0.035,0.10),rng.randf_range(0.61,0.64))
	var steel := Color.from_hsv(fposmod(paint.h + rng.randf_range(-0.035,0.035),1.0),
		rng.randf_range(0.04,0.08),rng.randf_range(0.34,0.36))
	# Only the original coats change hue. The shader still applies physical dirt,
	# exposed cement, mildew and rust colours after the coat, without recolouring them.
	return [concrete,paint,steel]
