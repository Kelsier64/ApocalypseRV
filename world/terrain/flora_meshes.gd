extends RefCounted
class_name FloraMeshes
## Small native ground cover meshes.
const WOODY_SHRUB := 4
const DISTANT_SHRUB := -1
static var cache: Dictionary = {}

static func ground(kind: int, distant := false) -> ArrayMesh:
	if kind == WOODY_SHRUB:
		var key := DISTANT_SHRUB if distant else WOODY_SHRUB
		if not cache.has(key): cache[key] = _shrub(distant)
		return cache[key]
	if cache.has(kind): return cache[kind]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7014 + kind
	if kind == 2:
		for i in range(4):
			var center := Vector3(rng.randf_range(-0.4, 0.4), 0.02, rng.randf_range(-0.4, 0.4))
			var height := rng.randf_range(0.09, 0.24)
			var radius := rng.randf_range(0.10, 0.25)
			for j in range(5):
				var a := center + Vector3(cos(j * TAU / 5), 0, sin(j * TAU / 5)) * radius
				var b := center + Vector3(cos((j + 1) * TAU / 5), 0, sin((j + 1) * TAU / 5)) * radius
				ForestMeshes._triangle(st, a, center + Vector3.UP * height, b, Color("77786c").darkened(i * 0.04))
	else:
		var count := 8 if kind == 1 else (10 if kind == 0 else 6)
		for i in range(count):
			var angle := i * 2.399
			var axis := Vector3(cos(angle), 0, sin(angle))
			var root := axis * rng.randf_range(0.03, 0.28)
			var height := rng.randf_range(0.95, 1.75) if kind == 1 else rng.randf_range(0.22, 0.65)
			var tip := root + Vector3.UP * height + axis * (0.07 if kind == 1 else 0.23)
			var width := 0.022 if kind == 1 else 0.065
			var side := axis.cross(Vector3.UP) * width
			var color := Color("666b43") if kind == 1 else (Color("63714b") if kind == 0 else Color("495a3e"))
			ForestMeshes._triangle(st, root - side, tip, root + side, color.darkened(rng.randf_range(0, 0.15)))
			if kind == 1:
				ForestMeshes._tube(st, tip - Vector3.UP * 0.23, tip + Vector3.UP * 0.08, 0.025, 0.018, Color("5c4930"), 4)
			elif kind == 3:
				ForestMeshes._bough(st, root + Vector3.UP * 0.14, tip, 0.15, color)
	st.generate_normals()
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mesh.surface_set_material(0, mat)
	cache[kind] = mesh
	return mesh

static func _shrub(distant: bool) -> ArrayMesh:
	var wood := SurfaceTool.new()
	var leaf := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7018
	var bark := Color("352d24")
	for i in 9:
		var axis := ForestMeshes._direction(i * ForestMeshes.SPIRAL)
		var height := rng.randf_range(0.49, 0.86) if i < 7 else rng.randf_range(0.86, 0.98)
		var bend := axis * (0.28 - height * 0.13) + Vector3.UP * height * 0.46
		ForestMeshes._tube(wood, axis * 0.04, bend, 0.019, 0.012, bark, 3)
		var tip := axis * (0.69 - height * 0.47) + Vector3.UP * height
		ForestMeshes._tube(wood, bend, tip, 0.014, 0.004, bark, 3)
		var tint := Color("566443").lerp(Color("796c42"), rng.randf())
		for j in 4:
			var start := bend.lerp(tip, 0.10 + 0.29 * j)
			var spread := axis.rotated(Vector3.UP, (1 if j % 2 else -1) * rng.randf_range(0.4, 1.85))
			spread *= rng.randf_range(0.22, 0.36)
			spread.y = rng.randf_range(-0.035, 0.17)
			ForestMeshes._shoot_stem(leaf, start, start + spread, 0.006, bark)
			ForestMeshes._fan(leaf, start, spread, tint.darkened(0.25 - 0.08 * j), rng, distant, true)
	# Keep the entire shrub on one surface so TreeFall scatters it as one plant.
	var stems := wood.commit_to_arrays()
	for p: Vector3 in stems[Mesh.ARRAY_VERTEX]:
		leaf.set_color(bark)
		leaf.set_uv(Vector2(0.5, 0.975))
		leaf.add_vertex(p)
	leaf.generate_normals()
	var mesh := leaf.commit()
	mesh.surface_set_material(0, ForestMeshes._material(ForestMeshes.Finish.LEAF))
	return mesh
