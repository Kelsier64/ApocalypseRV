extends RefCounted
class_name PerimeterMeshes
## Remains of a station's wartime perimeter, built once and shared like the rest
## of ScatterMeshes: spans of chain-link on cranked concrete posts, what is left
## where a span came down, and steel hedgehogs. A span is one post and the
## netting towards the next post along local +Z.
const SPAN := 3.0
const NET := 2.1
const POST := 0.15
const CRANK := Vector3(0.34, 0.42, 0.0)
const BEAM := 1.7
const CONCRETE := Color("8d8f88")
const REBAR := Color("6b4532")
const TENSION := Color("5f4a3c")
const STEEL := Color("5d5049")
const IVY: Array[Color] = [Color("56603f"), Color("666a45"), Color("736345")]
const TILE := 0.48 ## Metres of netting on one texture tile.
const PIXELS := 128
const DIAMONDS := 4
static var _net: StandardMaterial3D

## A span that stops a person, and a lone post, as collision boxes in mesh space.
const PANEL := AABB(Vector3(-0.08, 0, -0.08), Vector3(0.16, 2.2, SPAN + 0.08))
const LONE := AABB(Vector3(-0.09, 0, -0.09), Vector3(0.18, 2.2, 0.18))

## 0: taut. 1: torn off its top wire and sagging. 2: held up by dead ivy. 3: a lone post.
static func fence(variant: int) -> ArrayMesh:
	var shape := PropMesh.new()
	_post(shape, Transform3D.IDENTITY)
	if variant == 3: return shape.commit()
	var top := func(t: float) -> float: return NET - (0.62 * sin(t * PI) if variant == 1 else 0.05 * sin(t * PI))
	for level: float in [0.1, 1.05]: shape.wire(Vector3(0, level, 0), Vector3(0, level, SPAN), 0.03, 0.03, TENSION, 3)
	# The top wire holds unless the netting has pulled off it.
	shape.wire(Vector3(0, NET, 0), Vector3(0, NET, SPAN), 0.04, 0.03, TENSION, 3)
	for strand in 3:
		var tip := Vector3(0, NET + 0.08, 0) + CRANK * (0.3 + strand * 0.33)
		if variant == 1 and strand == 1: shape.wire(tip, Vector3(0.7, 0.1, SPAN * 0.4), 0.12, 0.03, REBAR, 4)
		else: shape.wire(tip, tip + Vector3(0, 0, SPAN), 0.05 + strand * 0.03, 0.03, REBAR, 3)
	if variant == 2: _ivy(shape)
	var bulge := func(t: float, h: float) -> Vector3:
		return Vector3(0.06 * sin(t * TAU + h * 2.0) * h + (0.22 * sin(t * PI) * h if variant == 1 else 0.0), 0.06 + h * (top.call(t) - 0.06), t * SPAN)
	return _netted(shape, bulge)

## 0: a span lying flat beside its toppled post. 1: a snapped stump. 2: a post on the ground.
static func fallen(variant: int) -> ArrayMesh:
	var shape := PropMesh.new()
	if variant == 1:
		shape.jagged(Vector3(POST, 0.9, POST), Transform3D(Basis.IDENTITY, Vector3(0, -0.05, 0)), CONCRETE, _random(variant), 0.14)
		for corner: Vector2 in [Vector2(-0.04, -0.04), Vector2(0.04, 0.03)]:
			shape.beam(Vector3(corner.x, 0.3, corner.y), Vector3(corner.x + 0.12, 0.62, corner.y * 3.0), 0.03, 0.03, REBAR)
		return shape.commit()
	# On its side with the butt still in the hole, crank along the ground.
	_post(shape, Transform3D(Basis(Vector3.BACK, -PI * 0.5 + 0.03), Vector3(0.1, 0.05, 0.12)))
	if variant == 2: return shape.commit()
	shape.wire(Vector3(NET, 0.09, 0.1), Vector3(NET - 0.2, 0.06, SPAN), -0.03, 0.03, TENSION, 3)
	var crumple := func(t: float, h: float) -> Vector3:
		return Vector3(h * (NET - 0.12 * sin(t * PI)), 0.07 + 0.09 * absf(sin(t * 7.0 + h * 5.0)), t * SPAN)
	return _netted(shape, crumple)

## Three crossed beams, one end sunk where it has settled.
static func hedgehog() -> ArrayMesh:
	var shape := PropMesh.new()
	for pose in beams():
		# An H section: two flanges and the web between them.
		for side: float in [-1.0, 1.0]: shape.box(Vector3(0.17, 0.03, BEAM), pose.translated_local(Vector3(0, side * 0.075, 0)), STEEL)
		shape.box(Vector3(0.03, 0.13, BEAM), pose, STEEL.darkened(0.2))
	shape.box(Vector3.ONE * 0.26, Transform3D(Basis.IDENTITY, Vector3(0, 0.58, 0)), STEEL.darkened(0.1))
	return shape.commit()

## Beam axes run along local Z. The same poses carry the collision boxes.
static func beams() -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	for i in 3:
		var turn := Basis(Vector3.UP, TAU * i / 3.0) * Basis(Vector3.RIGHT, 0.72)
		result.append(Transform3D(turn, Vector3(0, 0.58, 0) + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 3.0) * 0.07))
	return result

static func _post(shape: PropMesh, pose: Transform3D) -> void:
	shape.box(Vector3(POST, NET + 0.5, POST), pose.translated_local(Vector3(0, (NET + 0.1) * 0.5 - 0.2, 0)), CONCRETE)
	var arm := pose * Transform3D(Basis(Vector3.BACK, -atan2(CRANK.x, CRANK.y)), Vector3(0, NET + 0.02, 0))
	shape.box(Vector3(0.11, CRANK.length() + 0.1, 0.13), arm.translated_local(Vector3(0, CRANK.length() * 0.5, 0)), CONCRETE.darkened(0.06))

static func _ivy(shape: PropMesh) -> void:
	var rng := _random(2)
	for stem in 5:
		var at := Vector3(0.03, 0.0, rng.randf_range(0.1, SPAN - 0.1))
		for joint in 4:
			var next := at + Vector3(0, rng.randf_range(0.35, 0.6), rng.randf_range(-0.3, 0.3))
			next.y = minf(next.y, NET)
			next.z = clampf(next.z, 0.05, SPAN - 0.05)
			shape.beam(at, next, 0.035, 0.035, ScatterMeshes.TWIG)
			for leaf in 9:
				var side := -1.0 if leaf % 2 else 1.0
				var centre := at.lerp(next, rng.randf()) + Vector3(side * rng.randf_range(0.03, 0.12), rng.randf_range(-0.12, 0.12), rng.randf_range(-0.2, 0.2))
				var turn := Basis(Vector3.RIGHT, rng.randf_range(-PI, PI)) * Basis(Vector3.BACK, rng.randf_range(-0.6, 0.6))
				var size := rng.randf_range(0.06, 0.12)
				# A leaf is a kite, wide near its stalk.
				var tip := centre + turn * Vector3(0, -size * 1.3, 0)
				var stalk := centre + turn * Vector3(0, size * 0.7, 0)
				var a := centre + turn * Vector3(size * 0.25, size * 0.2, size * 0.75)
				var b := centre + turn * Vector3(size * 0.25, size * 0.2, -size * 0.75)
				var color: Color = IVY[rng.randi_range(0, IVY.size() - 1)]
				for face: float in [-1.0, 1.0]:
					shape.tri(stalk, a, tip, turn * Vector3(face, 0, 0), color)
					shape.tri(stalk, tip, b, turn * Vector3(face, 0, 0), color.darkened(0.08))
			at = next

## Adds the netting as a second surface. `place` maps (along, up) in 0..1 to a point.
static func _netted(shape: PropMesh, place: Callable) -> ArrayMesh:
	const COLUMNS := 8
	const ROWS := 4
	var mesh := shape.commit()
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS + 1:
		for column in COLUMNS + 1:
			var at := Vector2(float(column) / COLUMNS, float(row) / ROWS)
			st.set_uv(Vector2(at.x * SPAN, at.y * NET) / TILE)
			st.add_vertex(place.call(at.x, at.y))
	for row in ROWS:
		for column in COLUMNS:
			var a := row * (COLUMNS + 1) + column
			var b := a + COLUMNS + 1
			for index: int in [a, a + 1, b, a + 1, b + 1, b]: st.add_index(index)
	st.generate_normals()
	st.commit(mesh)
	mesh.surface_set_material(1, net_material())
	return mesh

## Blended rather than cut out: mipmaps then thin the wires to a veil with
## distance instead of dropping them or shimmering.
static func net_material() -> StandardMaterial3D:
	if _net != null: return _net
	var image := Image.create(PIXELS, PIXELS, false, Image.FORMAT_RGBA8)
	for y in PIXELS:
		for x in PIXELS:
			# Two families of diagonals, four diamonds to a tile.
			var u := fposmod(float(x + y) / PIXELS * DIAMONDS, 1.0)
			var v := fposmod(float(x - y) / PIXELS * DIAMONDS, 1.0)
			var gap := minf(minf(u, 1.0 - u), minf(v, 1.0 - v))
			var rust := 0.5 + 0.5 * sin(TAU * x / PIXELS) * cos(TAU * y / PIXELS)
			var tone := Color("6f6a60").lerp(Color("6a4a38"), rust)
			tone.a = 1.0 - smoothstep(0.05, 0.1, gap)
			image.set_pixel(x, y, tone)
	image.generate_mipmaps()
	_net = StandardMaterial3D.new()
	_net.albedo_texture = ImageTexture.create_from_image(image)
	_net.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_net.cull_mode = BaseMaterial3D.CULL_DISABLED
	_net.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	_net.roughness = 0.9
	_net.metallic_specular = 0.2
	return _net

static func _random(variant: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("perimeter:%d" % variant).hash()
	return rng
