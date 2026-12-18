extends RefCounted
class_name ForestMeshes

## Geometry lives in unit height and crown-width space. Keep the lower
## bole upright for ForestTrunks. Only mesh-local RNG advances here.
const TREE_SCALE := Vector3(1, 0.25, 1)
const SPIRAL := 2.399963
const NEEDLES := [Color("556555"), Color("62684f"), Color("516761"), Color("756950")]
enum Finish { BARK, NEEDLE, LEAF }

static var cache: Dictionary = {}
static var distant_cache: Dictionary = {}
static var materials: Dictionary = {}

static func tree(kind: int, distant := false) -> ArrayMesh:
	# Snags have no leaf detail to reduce.
	var meshes := distant_cache if distant and kind not in [4, 5] else cache
	if meshes.has(kind): return meshes[kind]
	var wood := SurfaceTool.new()
	var leaf := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	wood.set_smooth_group(-1)
	leaf.set_smooth_group(-1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + kind
	if kind < 4:
		_pine(wood, leaf, rng, NEEDLES[kind], kind, distant)
	elif kind < 6:
		_snag(wood, rng, kind == 4)
	else:
		_hardwood(wood, leaf, rng, kind == 6, distant)
	wood.generate_normals()
	var result := wood.commit()
	result.surface_set_material(0, _material(Finish.BARK))
	if kind != 4 and kind != 5:
		leaf.generate_normals()
		leaf.commit(result)
		result.surface_set_material(1, _material(Finish.NEEDLE if kind < 4 else Finish.LEAF))
	meshes[kind] = result
	return result

static func _direction(angle: float) -> Vector3:
	return Vector3(cos(angle), 0, sin(angle))

static func _bole(wood: SurfaceTool, fork: Vector3, bark: Color) -> void:
	# Small buttresses flare into the ground without moving the root.
	_limb(wood, Vector3.ZERO, fork, 0.096, 0.057, bark, 7)
	for i in 5:
		var root := _direction(i * SPIRAL) * (0.15 + 0.035 * sin(i * 3.7))
		_limb(wood, root, Vector3.UP * (0.09 + 0.03 * cos(i * 4.1)), 0.035, 0.039, bark.darkened(0.18), 3)

static func _pine(wood: SurfaceTool, leaf: SurfaceTool, rng: RandomNumberGenerator, tint: Color, kind: int, distant: bool) -> void:
	var bark := Color("918676")
	var fork := Vector3.UP * 0.52
	var tip := Vector3.UP + _direction(kind * 1.8) * 0.14
	_bole(wood, fork, bark)
	_limb(wood, fork, tip, 0.058, 0.002, bark, 6)
	for i in 28:
		var y := 0.21 + i * 0.028 + rng.randf_range(-0.011, 0.011)
		var base := fork.lerp(tip, inverse_lerp(fork.y, tip.y, y)) if y > fork.y else Vector3.UP * y
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.43, 0.43))
		var reach := pow(1.0 - y, 0.72) * rng.randf_range(1.05, 1.64)
		var drop := rng.randf_range(-0.11, -0.045) * (1.0 - y) + 0.03 * y
		var end := base + axis * reach + Vector3.UP * drop
		if i < 2 or (i < 13 and rng.randf() < 0.10):
			_limb(wood, base, base.lerp(end, 0.42), 0.018, 0.005, bark, 3)
			continue
		var bend := base.lerp(end, 0.55) - Vector3.UP * reach * rng.randf_range(0.020, 0.040)
		bend += axis.cross(Vector3.UP) * rng.randf_range(-0.065, 0.065) * reach
		_limb(wood, base, bend, 0.016, 0.009, bark, 3)
		_limb(wood, bend, end, 0.009, 0.002, bark, 3)
		var shade := tint.darkened(rng.randf_range(0.0, 0.28))
		_cluster(wood, leaf, base, bend, end, axis, reach, drop, shade, i + kind * 42, distant)

static func _snag(wood: SurfaceTool, rng: RandomNumberGenerator, split: bool) -> void:
	var bark := Color("bdb39f") if split else Color("877e70")
	var fork := Vector3.UP * (0.42 if split else 0.54)
	var elbow := Vector3(0.26 if split else -0.13, 0.70, -0.14)
	var top := elbow + Vector3(-0.22 if split else -0.30, 0.30, 0.08)
	_bole(wood, fork, bark)
	_limb(wood, fork, elbow, 0.060, 0.039, bark, 6)
	_limb(wood, elbow, top, 0.043, 0.002, bark, 4)
	if split:
		var split_knee := fork + Vector3(-0.47, 0.15, 0.27)
		var leader := split_knee + Vector3(0.12, 0.16, 0.19)
		_limb(wood, fork, split_knee, 0.050, 0.037, bark, 5)
		_limb(wood, split_knee, leader, 0.040, 0.026, bark, 5)
		_limb(wood, leader, leader + Vector3(-0.33, 0.13, -0.16), 0.028, 0.007, bark, 4)
		_limb(wood, leader, leader + Vector3(0.28, 0.045, 0.24), 0.021, 0.004, bark, 3)
	var limbs := 7 if split else 10
	for i in limbs:
		var t := (i + rng.randf_range(0.1, 0.9)) * 1.5 / limbs
		var start := fork.lerp(elbow, t) if t < 1.0 else elbow.lerp(top, (t - 1.0) * 1.5)
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.7, 0.7))
		var reach := rng.randf_range(0.44, 1.13) * (1.0 - t * 0.36) * (1.24 if split else 0.94)
		var bend := start + axis * reach * 0.58 + Vector3.UP * rng.randf_range(-0.04, 0.09)
		_limb(wood, start, bend, 0.036, 0.017, bark, 4)
		var end := bend + (axis + axis.cross(Vector3.UP) * 0.6) * reach * 0.45
		end.y += (0.22 if split else 0.13) * (1.0 - t / 1.5)
		_limb(wood, bend, end, 0.020, 0.004, bark, 3)
		if i % 3 != 1:
			var spur := bend + axis.cross(Vector3.UP) * reach * 0.42
			spur.y += rng.randf_range(-0.06, 0.12)
			_limb(wood, bend, spur, 0.014, 0.002, bark, 3)
		if i % 2 == 0:
			var twig := end + axis * 0.18 - axis.cross(Vector3.UP) * 0.22
			twig.y += 0.056
			_limb(wood, bend.lerp(end, 0.7), twig, 0.011, 0.002, bark, 3)

static func _hardwood(wood: SurfaceTool, leaf: SurfaceTool, rng: RandomNumberGenerator, wide: bool, distant: bool) -> void:
	var bark := Color("887969") if wide else Color("b3aea0")
	var tint := Color("728055") if wide else Color("83865d")
	var fork := Vector3.UP * (0.36 if wide else 0.44)
	var top := Vector3(0.31 if wide else -0.24, 0.89, 0.1)
	_bole(wood, fork, bark)
	_limb(wood, fork, top, 0.061, 0.008, bark, 6)
	for i in 7:
		var start := fork.lerp(top, i * 0.12)
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.42, 0.42))
		var reach := (1.0 - i * 0.094) * rng.randf_range(0.77, 1.14) * (1.0 if wide else 0.71)
		var bend := start + axis * reach * 0.64 + Vector3.UP * rng.randf_range(0.04, 0.12)
		_limb(wood, start, bend, 0.037 - 0.0025 * i, 0.014, bark, 4)
		for side: int in [-1, 1]:
			var direction := axis.rotated(Vector3.UP, side * rng.randf_range(0.52, 1.18))
			var end := bend + direction * reach * 0.45 + Vector3.UP * rng.randf_range(0.038, 0.1)
			_limb(wood, bend, end, 0.018, 0.005, bark, 3)
			var shade := tint.darkened(rng.randf_range(0.04, 0.39))
			_crown(leaf, end, shade, rng, wide, distant)

static func _material(finish: Finish) -> Material:
	if materials.has(finish): return materials[finish]
	if finish == Finish.BARK:
		var bark := StandardMaterial3D.new()
		bark.vertex_color_use_as_albedo = true
		bark.roughness = 1.0
		bark.metallic_specular = 0.0
		bark.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		bark.albedo_texture = preload("res://assets/materials/style_sample/bark.svg")
		materials[finish] = bark
		return bark
	var leaf := ShaderMaterial.new()
	leaf.shader = preload("res://world/terrain/forest_leaf.gdshader")
	leaf.set_meta("forest_foliage", true)
	var needles := finish == Finish.NEEDLE
	leaf.set_shader_parameter("surface_texture", preload("res://assets/materials/outdoor/needles.png") if needles else preload("res://assets/materials/outdoor/leaves.png"))
	leaf.set_shader_parameter("cutout", 0.37 if needles else 0.43)
	materials[finish] = leaf
	return leaf

static func _triangle(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, tint: Color) -> void:
	st.set_color(tint)
	for p in [a, b, c]:
		st.set_uv(Vector2((p.x + p.z) * 4.0, p.y * 2.0))
		st.add_vertex(p)

# Tree instances are roughly four times taller than their width scale.
# Build round limb sections at that aspect, then return to mesh space.
static func _limb(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int) -> void:
	_tube(st, a, b, ra, rb, tint, sides, 4.0)

static func _tube(st: SurfaceTool, a: Vector3, b: Vector3, ra: float, rb: float, tint: Color, sides: int, aspect := 1.0) -> void:
	var axis := ((b - a) * Vector3(1, aspect, 1)).normalized()
	var reference := Vector3.UP if absf(axis.z) > 0.99 else Vector3.FORWARD
	var tangent := axis.cross(reference).normalized()
	var side := axis.cross(tangent).normalized()
	tangent.y /= aspect
	side.y /= aspect
	var length := maxf(a.distance_to(b), 0.1) * 2.0
	for i in range(sides):
		var p := tangent * cos(i * TAU / sides) + side * sin(i * TAU / sides)
		var q := tangent * cos((i + 1) * TAU / sides) + side * sin((i + 1) * TAU / sides)
		# Wrap once around the stem so grain follows the branch, even on
		# limbs pointing across the trunk's texture projection.
		var start := float(i) / sides
		var end := float(i + 1) / sides
		var ring := [a + p * ra, b + p * rb, a + q * ra, b + q * rb]
		var uv := [Vector2(start, 0), Vector2(start, length), Vector2(end, 0), Vector2(end, length)]
		st.set_color(tint)
		for index in [0, 1, 2, 2, 1, 3]:
			st.set_uv(uv[index])
			st.add_vertex(ring[index])

static func _bough(st: SurfaceTool, a: Vector3, b: Vector3, width: float, tint: Color) -> void:
	var axis := b - a
	var side := axis.normalized().cross(Vector3.UP) * width
	# Serrated perimeter and a raised spine give real shaded facets.
	var outline: Array[Vector3] = []
	for i in range(8):
		var t := float(i) / 8.0
		outline.append(a + axis * t + side * (0.48 if i % 2 == 0 else 1.0) * (1.0 - t * 0.6))
	outline.append(b)
	for i in range(7, -1, -1):
		var t := float(i) / 8.0
		outline.append(a + axis * t - side * (0.55 if i % 2 == 0 else 0.9) * (1.0 - t * 0.6))
	var spine := a.lerp(b, 0.45) + Vector3.UP * width * 0.09
	for i in range(outline.size()):
		_triangle(st, outline[i], spine, outline[(i + 1) % outline.size()], tint)

static func _twig(st: SurfaceTool, at: Vector3, vec: Vector3, tint: Color, g: RandomNumberGenerator, distant: bool, index: int) -> void:
	var side := vec.cross(Vector3.UP).normalized().rotated(vec.normalized(), g.randf_range(-1.2, 1.2)) * vec.length() * g.randf_range(0.275, 0.355)
	var variant := g.randi_range(0, 3)
	# Both levels consume identical draws so the next branch starts in the same place.
	if distant:
		if index % 3 != 1: return
		vec *= 1.33
		side *= 2.1
	for i in [0, 1, -1]:
		var u: float = 0.5 + 0.5 * i
		var v: float = absf(i)
		st.set_uv(Vector2((variant + u) * 0.25, v))
		st.set_color(tint.darkened(0.23 * (1.0 - v)))
		st.add_vertex(at + (vec * v + side * (u * 2 - 1)) * TREE_SCALE)

# Needle clusters grow from the two segments of a drooping bough.
static func _cluster(wood: SurfaceTool, st: SurfaceTool, base: Vector3, bend: Vector3, end: Vector3, axis: Vector3, reach: float, drop: float, shade: Color, idx: int, distant: bool) -> void:
	var g := RandomNumberGenerator.new()
	g.seed = 42140 + idx
	var side := axis.cross(Vector3.UP)

	var count := clampi(ceili(7.0 * reach) + 3, 5, 12)
	for n in count:
		var s := -1.0 if n % 2 else 1.0
		var t := 0.09 + 0.74 * (n + g.randf_range(0.06, 0.92)) / count
		var start := base.lerp(bend, t / 0.55) if t < 0.55 else bend.lerp(end, (t - 0.55) / 0.45)
		var facing := (axis + side * s * g.randf_range(0.50, 1.65)).normalized()
		var length := minf(0.58, reach) * g.randf_range(0.54, 1.03) * (1.17 - t * 0.65)
		if n == count - 1:
			facing = axis
			length = reach * 0.24
		var dy := g.randf_range(-0.45, 0.015) + 0.16 * (base.y - 0.4) + drop * 2
		var v := (facing + Vector3.UP * dy) * length
		var twigside := facing.cross(Vector3.UP)
		var col := shade.lightened(g.randf_range(0.0, 0.016))
		var sz := minf(length * 0.026, 0.007)
		var top := start + v * TREE_SCALE
		if not distant:
			var radius := (twigside + Vector3.UP * 0.75).normalized() * sz * TREE_SCALE
			_triangle(wood, start - radius, top, start + radius, Color("80735c"))
			_triangle(wood, start + radius, top, start - radius, Color("80735c"))
		var total := clampi(ceili(length * 11) + 2, 4, 8)
		for j in total:
			var r := (j + g.randf_range(0.15, 0.85)) / total
			var pos := start + v * r * TREE_SCALE
			var offset := (1 if j % 2 else -1) * g.randf_range(0.41, 1.24)
			var d := facing + twigside * offset + Vector3.UP * (g.randf_range(-1.3, 0.2) + dy)
			if j == total - 1:
				pos = start + v * 0.9 * TREE_SCALE
				d = facing + Vector3.UP * g.randf_range(-0.36, 0.05)
			var needle_length := minf(0.249, length * 0.85 + 0.036) * g.randf_range(0.82, 1.26)
			_twig(st, pos, d.normalized() * needle_length, col.lightened(g.randf_range(0.0, 0.019)), g, distant, j)

static func _shoot(st: SurfaceTool, start: Vector3, axis: Vector3, scale: Vector3, tint: Color, rng: RandomNumberGenerator, distant: bool, index: int) -> void:
	var side := axis.cross(Vector3.UP).normalized().rotated(axis.normalized(), rng.randf_range(-1.35, 1.35))
	var radius := side * axis.length() * rng.randf_range(0.35, 0.51)
	var variant := rng.randi_range(0, 3)
	if distant:
		if index % 3 != 0: return
		axis *= 1.18
		radius *= 1.55
	for ix in [0, 1, 2, 2, 1, 3]:
		var x: float = ix % 2
		var y: float = 1 if ix > 1 else 0
		st.set_uv(Vector2((x + variant) * 0.25, y * 0.94))
		st.set_color(tint.darkened(0.21 * (1 - y)))
		st.add_vertex(start + (axis * y + radius * (2 * x - 1)) * scale)

static func _fan(st: SurfaceTool, start: Vector3, vec: Vector3, tint: Color, rng: RandomNumberGenerator, distant: bool, bush := false) -> void:
	var scale := Vector3.ONE if bush else TREE_SCALE
	var heading := vec.normalized()
	var side := heading.cross(Vector3.UP).normalized()
	var count := 5 if bush else 7
	for k in count:
		var r := (k + rng.randf_range(0.1, 0.9)) / count
		var at := start + vec * scale * r
		var turn := (1 if k % 2 else -1) * rng.randf_range(0.68, 1.61)
		var dir := heading + side * turn + Vector3.UP * rng.randf_range(-1.11, 0.98)
		if k == count - 1: dir = heading + Vector3.UP * 0.19
		var size := rng.randf_range(0.187, 0.309) if bush else rng.randf_range(0.28, 0.426)
		_shoot(st, at, dir.normalized() * size, scale, tint.darkened(rng.randf_range(0.0, 0.23)), rng, distant, k)

static func _crown(leaf: SurfaceTool, base: Vector3, tint: Color, g: RandomNumberGenerator, wide: bool, distant: bool) -> void:
	for i in 5:
		var dir := _direction(i * SPIRAL + g.randf_range(-0.4, 0.4))
		dir.y = g.randf_range(-0.63, 1.02)
		if i == 4: dir.y = 1.8
		var v := dir.normalized() * g.randf_range(0.35, 0.60)
		if not wide: v *= Vector3(0.78, 1.26, 0.78)
		var end := base + v * TREE_SCALE
		_shoot_stem(leaf, base, end, 0.009, Color("403529"))
		_fan(leaf, base, v, tint, g, distant)

# The white strip below the four cutouts keeps these stems opaque in the same draw.
static func _shoot_stem(st: SurfaceTool, start: Vector3, end: Vector3, width: float, tint: Color) -> void:
	var v := (end - start).normalized()
	var dir := v.cross(Vector3.UP).normalized()
	var radius := (dir + v.cross(dir)).normalized() * width
	st.set_color(tint)
	for p in [start + radius, start - radius, end]:
		st.set_uv(Vector2(0.5, 0.98))
		st.add_vertex(p)
