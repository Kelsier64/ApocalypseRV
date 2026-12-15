extends RefCounted
class_name ForestMeshes
## Geometry lives in unit height and crown-width space. Keep the lower
## bole upright for ForestTrunks. Only mesh-local RNG advances here.
const SPIRAL := 2.399963
const NEEDLES := [Color("556555"), Color("62684f"), Color("516761"), Color("756950")]
enum Finish { BARK, NEEDLE, LEAF }

static var cache: Dictionary = {}
static var materials: Dictionary = {}

static func tree(kind: int) -> ArrayMesh:
	if cache.has(kind): return cache[kind]
	var wood := SurfaceTool.new()
	var leaf := SurfaceTool.new()
	wood.begin(Mesh.PRIMITIVE_TRIANGLES)
	leaf.begin(Mesh.PRIMITIVE_TRIANGLES)
	wood.set_smooth_group(-1)
	leaf.set_smooth_group(-1)
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + kind
	if kind < 4:
		_pine(wood, leaf, rng, NEEDLES[kind], kind)
	elif kind < 6:
		_snag(wood, rng, kind == 4)
	else:
		_hardwood(wood, leaf, rng, kind == 6)
	wood.generate_normals()
	var result := wood.commit()
	result.surface_set_material(0, _material(Finish.BARK))
	if kind != 4 and kind != 5:
		leaf.generate_normals()
		leaf.commit(result)
		result.surface_set_material(1, _material(Finish.NEEDLE if kind < 4 else Finish.LEAF))
	cache[kind] = result
	return result

static func _direction(angle: float) -> Vector3:
	return Vector3(cos(angle), 0, sin(angle))

static func _bole(wood: SurfaceTool, fork: Vector3, bark: Color) -> void:
	# Small buttresses flare into the ground without moving the root.
	_limb(wood, Vector3.ZERO, fork, 0.096, 0.057, bark, 7)
	for i in 5:
		var root := _direction(i * SPIRAL) * (0.15 + 0.035 * sin(i * 3.7))
		_limb(wood, root, Vector3.UP * (0.09 + 0.03 * cos(i * 4.1)), 0.035, 0.039, bark.darkened(0.18), 3)

static func _pine(wood: SurfaceTool, leaf: SurfaceTool, rng: RandomNumberGenerator, tint: Color, kind: int) -> void:
	var bark := Color("918676")
	var fork := Vector3.UP * 0.52
	var tip := Vector3.UP + _direction(kind * 1.8) * 0.14
	_bole(wood, fork, bark)
	_limb(wood, fork, tip, 0.058, 0.002, bark, 6)
	# Sparse, broken lower limbs give way to shorter, upturned leaders.
	for i in 23:
		var y := 0.21 + i * 0.034 + rng.randf_range(-0.015, 0.015)
		var base := fork.lerp(tip, inverse_lerp(fork.y, tip.y, y)) if y > fork.y else Vector3.UP * y
		var axis := _direction(i * SPIRAL + rng.randf_range(-0.47, 0.47))
		var reach := pow(1.0 - y, 0.78) * rng.randf_range(1.05, 1.64)
		var drop := rng.randf_range(-0.12, -0.035) * (1.0 - y) + 0.025 * y
		var end := base + axis * reach + Vector3.UP * drop
		if i < 2 or (i < 14 and rng.randf() < 0.14):
			_limb(wood, base, base.lerp(end, 0.42), 0.018, 0.005, bark, 3)
			continue
		_limb(wood, base, base.lerp(end, 0.84), 0.016, 0.003, bark, 3)
		var shade := tint.darkened(rng.randf_range(0.0, 0.36))
		for j in 3:
			var side := axis.cross(Vector3.UP) * (1 if j % 2 else -1)
			var fan := axis * 0.62 + side * (0.42 if j < 2 else 0.04)
			var start := base.lerp(end, 0.10 + j * 0.18)
			var lift := drop * 0.55 + (0.039 if j >= 2 else -0.02)
			_spray(leaf, start, fan * reach + Vector3.UP * lift, reach * 0.27, reach * 0.048, shade, rng, true)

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

static func _hardwood(wood: SurfaceTool, leaf: SurfaceTool, rng: RandomNumberGenerator, wide: bool) -> void:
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
			for j in 3:
				var spread := _direction(j * SPIRAL + i) * rng.randf_range(0.50, 0.80)
				spread.y = rng.randf_range(-0.076, 0.125)
				_spray(leaf, end, spread, 0.48, 0.066, shade, rng)

# A folded spray with a ridged centre and irregular lobes. Open notches
# remain real gaps for shadows and the driver's triangle-based sight check.
static func _spray(st: SurfaceTool, base: Vector3, delta: Vector3, width: float, rise: float, tint: Color, rng: RandomNumberGenerator, needles := false) -> void:
	var side := delta.cross(Vector3.UP).normalized() * width
	var ridge := base + delta * 0.42 + Vector3.UP * rise
	for sign_x: int in [-1, 1]:
		var edge := side * sign_x
		var a := base + delta * 0.41 + edge * rng.randf_range(0.72, 1.18)
		var b := base + delta * 0.47 + edge * 0.29 + Vector3.UP * rise * 0.42
		var c := base + delta * 0.85 + edge * rng.randf_range(0.44, 0.82)
		a.y -= rise * rng.randf_range(0.15, 0.92)
		c.y += rise * rng.randf_range(-0.45, 0.52)
		var color := tint.darkened(rng.randf_range(0.0, 0.16))
		var notch := base + delta * 0.70 + edge * 0.14
		if not needles:
			# Blunt, uneven fans on hardwoods instead of pointed needle tips.
			b += edge * 0.30
			c += edge * 0.14
			notch += edge * 0.22 + delta * 0.18
		var outline := [base, a, b, c, notch, base + delta]
		var u := 0.5 + sign_x * 0.5
		var uv := [Vector2(0.5, 0), Vector2(u, 0.41), Vector2(lerpf(0.5, u, 0.3), 0.47),
			Vector2(u, 0.85), Vector2(lerpf(0.5, u, 0.14), 0.7), Vector2(0.5, 1)]
		for k in 5:
			st.set_color(color.darkened(0.18 - 0.045 * k))
			st.set_uv(uv[k])
			st.add_vertex(outline[k])
			st.set_uv(Vector2(0.5, 0.42))
			st.add_vertex(ridge)
			st.set_uv(uv[k + 1])
			st.add_vertex(outline[k + 1])

static func _material(finish: Finish) -> StandardMaterial3D:
	if materials.has(finish): return materials[finish]
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.roughness = 1.0
	mat.metallic_specular = 0.0
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	if finish == Finish.BARK:
		mat.albedo_texture = preload("res://assets/materials/style_sample/bark.svg")
	else:
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.set_meta("forest_foliage", true)
		if finish == Finish.NEEDLE:
			mat.albedo_texture = preload("res://assets/materials/outdoor/bough.svg")
		else:
			mat.albedo_texture = preload("res://assets/materials/outdoor/leaf_spray.svg")
	materials[finish] = mat
	return mat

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
		var q := tangent * cos((i+1) * TAU / sides) + side * sin((i+1) * TAU / sides)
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
	var axis := b-a
	var side := axis.normalized().cross(Vector3.UP) * width
	# Serrated perimeter and a raised spine give real shaded facets.
	var outline: Array[Vector3] = []
	for i in range(8):
		var t := float(i) / 8.0
		outline.append(a + axis * t + side * (0.48 if i % 2 == 0 else 1.0) * (1.0-t*0.6))
	outline.append(b)
	for i in range(7, -1, -1):
		var t := float(i) / 8.0
		outline.append(a + axis * t - side * (0.55 if i % 2 == 0 else 0.9) * (1.0-t*0.6))
	var spine := a.lerp(b, 0.45) + Vector3.UP * width * 0.09
	for i in range(outline.size()):
		_triangle(st, outline[i], spine, outline[(i+1) % outline.size()], tint)
