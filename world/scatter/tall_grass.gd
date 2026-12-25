extends Node3D
class_name TallGrass
## One tile's standing grass: MultiMesh batches with distance bands, stems that
## stay down where an RV drove, and the one rule for hiding in it.
const SHADER := preload("res://world/scatter/tall_grass.gdshader")
## Batches nearer than this draw every blade; further ones a few wide blades.
const DETAIL_DISTANCE := 34.0
## Beyond this only every second tuft is drawn.
const THIN_DISTANCE := 100.0
const BAND_MARGIN := 3.0
## Half width and half length of the ground an RV presses, in its own frame.
const TRACK := Vector2(2.2, 6.4)
const TRACK_HEIGHT := 3.0
const PRESS_STEP := 0.3
## Cells of the 3 by 3 around a survivor that must stand to hide them.
const SURROUNDED := 7
static var _meshes: Array[ArrayMesh] = []
var chunk: ChunkGenerator
var plan: GrassStands.Plan
var _nodes: Array[MultiMeshInstance3D] = []
var _bands := PackedByteArray()
var _last_eye := Vector3.INF
var _touched: Dictionary[int, bool] = {}
var _pressed_from: Dictionary[int, Vector3] = {}

## Whether grass taller than a person conceals this survivor from anything that
## looks for them. Sight only: hearing, contact and memory do not ask. Standing
## and running show above the stems; crouching or crawling inside them does not.
static func conceals(survivor: Node3D) -> bool:
	if not is_instance_valid(survivor) or not survivor.is_inside_tree() or not survivor.has_method("is_crouching"): return false
	if not survivor.is_crouching() and not survivor.is_crawling(): return false
	var count := 0
	for row in range(-1, 2):
		for column in range(-1, 2):
			if stands_at(survivor, survivor.global_position + Vector3(column, 0, row) * GrassStands.STEP): count += 1
	return count >= SURROUNDED

## Whether standing grass grows at a point in the caller's world.
static func stands_at(caller: Node3D, point: Vector3) -> bool:
	for patch: TallGrass in caller.get_tree().get_nodes_in_group(Groups.TALL_GRASS):
		if patch.is_standing(point): return WorldEntities.same_world(patch, caller)
	return false

static func build(target: ChunkGenerator, planned: GrassStands.Plan, gradual: bool) -> void:
	if planned == null: return
	var grass := TallGrass.new()
	grass.name = "TallGrass"
	grass.chunk = target
	grass.plan = planned
	grass.add_to_group(Groups.TALL_GRASS)
	for batch in planned.batches:
		grass._nodes.append(grass._batch(batch) if batch.count > 0 else null)
		grass._bands.append(255)
		if gradual and target.slice_exhausted(): await target._pause()
	var laid: Dictionary = target.field.pressed_grass.get(target.key, {})
	for cell: int in laid: grass._lay(cell, laid[cell])
	grass._upload()
	target.add_child(grass)

func _batch(batch: GrassStands.Batch) -> MultiMeshInstance3D:
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.mesh = mesh(1)
	multi.instance_count = batch.count
	multi.buffer = batch.buffer
	multi.custom_aabb = batch.bounds
	var node := MultiMeshInstance3D.new()
	node.multimesh = multi
	node.position = batch.origin
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var atmosphere := ForestScenery._atmosphere(chunk)
	node.visibility_range_end_margin = 16
	node.visibility_range_end = atmosphere.landscape_end + batch.bounds.size.length() * 0.5 + node.visibility_range_end_margin + atmosphere.cull_buffer
	add_child(node)
	return node

func is_standing(point: Vector3) -> bool:
	var cell := plan.cell(point.x, point.z)
	if cell < 0 or plan.cover[cell] != GrassStands.Cover.STANDING: return false
	if chunk.field.pressed_grass.has(chunk.key) and chunk.field.pressed_grass[chunk.key].has(cell): return false
	return chunk.grid.probe(point.x, point.z) and absf(point.y - chunk.grid.height) < 1.2

func _process(_delta: float) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera != null: update_detail(to_local(camera.get_camera_transform().origin))

func update_detail(eye: Vector3) -> void:
	if eye.distance_squared_to(_last_eye) < 1.0: return
	_last_eye = eye
	for i in _nodes.size():
		if _nodes[i] == null: continue
		var center := _nodes[i].position + _nodes[i].multimesh.custom_aabb.get_center()
		var distance := eye.distance_to(center)
		var band := _bands[i]
		var near := DETAIL_DISTANCE + (BAND_MARGIN if band == 0 else 0.0)
		var thin := THIN_DISTANCE + (BAND_MARGIN if band != 2 else 0.0)
		var next := 0 if distance <= near else 1 if distance <= thin else 2
		if next == band: continue
		_bands[i] = next
		var multi := _nodes[i].multimesh
		multi.mesh = mesh(next)
		multi.visible_instance_count = ceili(multi.instance_count * 0.5) if next == 2 else -1

## Stems have no collider and cost no speed. Like a shrub the RV ran over, they
## stay down for as long as the world does.
func _physics_process(_delta: float) -> void:
	for vehicle: Node3D in get_tree().get_nodes_in_group(Groups.RV):
		var id := vehicle.get_instance_id()
		var at := vehicle.global_position
		if at.distance_squared_to(_pressed_from.get(id, Vector3.INF)) < PRESS_STEP * PRESS_STEP: continue
		var area := Rect2(plan.origin, Vector2.ONE * plan.side * plan.step).grow(TRACK.y)
		if not area.has_point(Vector2(at.x, at.z)) or not WorldEntities.same_world(self, vehicle): continue
		_pressed_from[id] = at
		press(vehicle.global_transform)

## Lays every stem under an RV-sized frame, away from its direction of travel.
func press(frame: Transform3D) -> void:
	var inverse := frame.affine_inverse()
	var forward := -frame.basis.z
	var yaw := atan2(forward.z, forward.x)
	var extent := Vector2(absf(frame.basis.x.x) * TRACK.x + absf(frame.basis.z.x) * TRACK.y, absf(frame.basis.x.z) * TRACK.x + absf(frame.basis.z.z) * TRACK.y)
	var first := Vector2i(((Vector2(frame.origin.x, frame.origin.z) - extent - plan.origin) / plan.step).floor()).maxi(0)
	var last := Vector2i(((Vector2(frame.origin.x, frame.origin.z) + extent - plan.origin) / plan.step).floor()).mini(plan.side - 1)
	for row in range(first.y, last.y + 1):
		for column in range(first.x, last.x + 1):
			var cell := row * plan.side + column
			if plan.cover[cell] != GrassStands.Cover.STANDING: continue
			var laid: Dictionary = chunk.field.pressed_grass.get_or_add(chunk.key, {})
			if laid.has(cell): continue
			var p := plan.origin + Vector2(column + 0.5, row + 0.5) * plan.step
			if not chunk.grid.probe(p.x, p.y): continue
			var local := inverse * Vector3(p.x, chunk.grid.height, p.y)
			if absf(local.x) > TRACK.x or absf(local.z) > TRACK.y or absf(local.y) > TRACK_HEIGHT: continue
			laid[cell] = yaw
			_lay(cell, yaw)
	_upload()

## Edits the tile's own copy; `_upload` sends each touched batch once. Reading
## or patching single instances would pull the buffer back from the GPU.
func _lay(cell: int, yaw: float) -> void:
	var slot := plan.slots[cell]
	if slot < 0: return
	var batch := plan.batches[slot / GrassStands.SLOT]
	var at := slot % GrassStands.SLOT * 12
	var height := Vector3(batch.buffer[at + 1], batch.buffer[at + 5], batch.buffer[at + 9]).length()
	chunk.grid.probe(batch.origin.x + batch.buffer[at + 3], batch.origin.z + batch.buffer[at + 11])
	# Neighbouring stems fall a little apart.
	var basis := GrassStands.flattened(yaw + sin(cell * 12.9898) * 0.5, height, chunk.grid.normal)
	for row in 3:
		batch.buffer[at + row * 4] = basis.x[row]
		batch.buffer[at + row * 4 + 1] = basis.y[row]
		batch.buffer[at + row * 4 + 2] = basis.z[row]
	_touched[slot / GrassStands.SLOT] = true

func _upload() -> void:
	for index: int in _touched: _nodes[index].multimesh.buffer = plan.batches[index].buffer
	_touched.clear()

## Unit-high tufts for the three bands. UV.y carries the height share.
static func mesh(band: int) -> ArrayMesh:
	if _meshes.is_empty():
		_meshes = [_tuft(26, 0.027, true), _tuft(8, 0.09, false), _tuft(5, 0.28, false)]
	return _meshes[band]

static func _tuft(blades: int, width: float, plumes: bool) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = 5520
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	for blade in blades:
		var angle := blade * 2.399963
		var out := Vector3(cos(angle), 0, sin(angle))
		var facing := out.rotated(Vector3.UP, rng.randf_range(-1.2, 1.2))
		var side := facing.cross(Vector3.UP) * width
		var root := out * 0.40 * sqrt((blade + 0.5) / blades)
		var top := rng.randf_range(0.84, 1.0)
		var lean := facing * rng.randf_range(0.05, 0.34)
		var tone := ScatterMeshes.STRAW.lerp(ScatterMeshes.SAGE, rng.randf() * 0.8)
		var normal := (Vector3.UP + facing * 0.45).normalized()
		var base := points.size()
		var middle := root + Vector3.UP * top * 0.62 + lean * 0.35
		var tip := root + Vector3.UP * top + lean
		for vertex: Array in [[root - side * 0.6, 0.0], [root + side * 0.6, 0.0], [middle - side, 0.62], [middle + side, 0.62], [tip, 1.0]]:
			points.append(vertex[0])
			normals.append(normal)
			colors.append(tone.darkened(0.6 * (1.0 - vertex[1])))
			uvs.append(Vector2(0, vertex[0].y))
		indices.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3, base + 2, base + 4, base + 3])
		if not plumes or blade % 4: continue
		# A drooping seed head thickens the stand at eye height.
		base = points.size()
		var head := side.normalized() * 0.013
		for vertex: Vector3 in [tip - Vector3.UP * 0.11 - lean * 0.2, tip + head, tip - head, tip + facing * 0.05 + Vector3.UP * 0.03]:
			points.append(vertex)
			normals.append(normal)
			colors.append(Color("7d6a48").lerp(ScatterMeshes.STRAW, rng.randf() * 0.5))
			uvs.append(Vector2(0, vertex.y))
		indices.append_array([base, base + 2, base + 1, base + 1, base + 2, base + 3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material := ShaderMaterial.new()
	material.shader = SHADER
	result.surface_set_material(0, material)
	return result
