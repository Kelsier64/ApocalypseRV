@tool
extends MeshInstance3D
## One shared, vertex-coloured mesh for the cast case, overmoulds and side keys.
## Dimensions below are in millimetres, with the glass facing +Z.
const OLIVE := Color("596352")
const RUBBER := Color("202623")
const KEY := Color("394139")
const STEEL := Color("8a9083")
const INK := Color("111715")
static var _housing: ArrayMesh

func _init() -> void:
	if not _housing: _housing = _build()
	mesh = _housing

static func _build() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_smooth_group(-1)
	_block(st, 0, 0, -26, 18, 324, 236, 14, OLIVE, 4)
	_block(st, 0, 0, -27, -21, 326, 238, 14, RUBBER, 1)
	_block(st, -17, 0, 17, 24, 268, 204, 6, RUBBER, 2)
	_block(st, -17, 0, 23, 25, 260, 196, 3, INK, 1)
	for sx in [-1, 1]:
		for sy in [-1, 1]:
			_block(st, sx * 135, sy * 111, -28, 26, 60, 20, 8, RUBBER, 2)
			_block(st, sx * 158, sy * 87, -27, 25, 14, 56, 5, RUBBER, 2)
			for i in 4:
				_block(st, sx * (113 + i * 7), sy * 115, 25, 27, 3, 11, 1, KEY)
			var x: float = sx * 148
			var y: float = sy * 108
			_block(st, x, y, 25, 27, 11, 11, 3, INK)
			_block(st, x, y, 27, 28, 8, 8, 2, STEEL)
			_block(st, x, y, 28, 28.5, 5, 1.5, 0.5, RUBBER)
		for i in 8:
			_block(st, sx * 162, 40 - i * 11, -16, 12, 5, 5, 1, RUBBER)
	_block(st, 135, 0, 17, 21, 30, 192, 6, RUBBER, 1)
	_block(st, 135, 83, 21, 23, 12, 12, 4, INK)
	for y in [55, 24, -16, -56]:
		_block(st, 135, y, 20, 24, 24, 28, 4, INK)
		_block(st, 135, y, 24, 29, 20, 24, 3, Color("ba763d") if y == -56 else KEY, 2)
	for y in [55, 24]:
		_block(st, 135, y, 29, 29.5, 11, 2, 0.5, STEEL)
	_block(st, 135, 55, 29.5, 30, 2, 11, 0.5, STEEL)
	_block(st, 135, -16, 29, 29.5, 8, 8, 2, STEEL)
	_block(st, 135, -16, 29.5, 30, 5, 5, 1, KEY)
	for i in 3:
		_block(st, 135, -77 - i * 5, 21, 22, 16, 3, 1, INK)
	st.generate_normals()
	st.index()
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://props/survey_case.gdshader")
	st.set_material(finish)
	return st.commit()

# Chamfered corners and a narrow lip that catches the cabin light.
static func _block(st: SurfaceTool, x: float, y: float, back: float, front: float,
		width: float, height: float, cut: float, color: Color, bevel := 0.0) -> void:
	var half := Vector2(width, height) * 0.5
	var a := half.x
	var b := half.y
	var rim := PackedVector2Array([Vector2(-a, b-cut), Vector2(-a+cut, b), Vector2(a-cut, b), Vector2(a, b-cut),
		Vector2(a, -b+cut), Vector2(a-cut, -b), Vector2(-a+cut, -b), Vector2(-a, -b+cut)])
	var base := PackedVector3Array()
	var edge := PackedVector3Array()
	var face := PackedVector3Array()
	for p in rim:
		base.append(Vector3(x + p.x, y + p.y, back) * 0.001)
		edge.append(Vector3(x + p.x, y + p.y, front - bevel) * 0.001)
		var q := p - p.sign() * bevel
		face.append(Vector3(x + q.x, y + q.y, front) * 0.001)
	var tint := color.srgb_to_linear()
	for i in rim.size():
		var j := (i + 1) % rim.size()
		st.set_color(tint * 0.62)
		_quad(st, base[i], base[j], edge[j], edge[i])
		if bevel > 0:
			st.set_color(tint * (1.55 if rim[i].y > 0 else 0.85))
			_quad(st, edge[i], edge[j], face[j], face[i])
	st.set_color(tint)
	for i in range(1, rim.size() - 1):
		for vertex in [face[0], face[i], face[i+1], base[0], base[i+1], base[i]]:
			st.add_vertex(vertex)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for vertex in [a, b, c, a, c, d]: st.add_vertex(vertex)
