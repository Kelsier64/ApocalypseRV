extends RefCounted
class_name BridgeBuilder
## Curved structural sections share the road lattice; supports have global owners.
const SHADER = preload("res://world/terrain/bridge_material.gdshader")
static var _materials: Dictionary = {}

static func material(kind: String) -> ShaderMaterial:
	if not _materials.has(kind):
		var mat := ShaderMaterial.new()
		mat.shader = SHADER
		mat.set_shader_parameter("base_color", Color("a4a79b") if kind == "concrete" else (Color("65716b") if kind == "steel" else Color("242b29")))
		mat.set_shader_parameter("steel", kind != "concrete")
		_materials[kind] = mat
	return _materials[kind]

static func _mesh(parent: Node3D, title: String, faces: PackedVector3Array, kind: String, solid: bool = false) -> MeshInstance3D:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Godot's front faces wind clockwise. Profiles are assembled with outward
	# mathematical cross products, so reverse them for both rendering and Jolt.
	for i in range(0, faces.size(), 3):
		for index in [i, i + 2, i + 1]: st.add_vertex(faces[index])
	st.generate_normals()
	var node := MeshInstance3D.new()
	node.name = title
	node.mesh = st.commit()
	node.material_override = material(kind)
	parent.add_child(node)
	if solid:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		shape.shape = node.mesh.create_trimesh_shape()
		body.add_child(shape)
		node.add_child(body)
	return node

static func _quad(faces: PackedVector3Array, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	faces.append_array(PackedVector3Array([a, b, c, a, c, d]))

static func _cap(faces: PackedVector3Array, ring: PackedVector3Array, reverse: bool) -> void:
	# Profiles are constant in topology; use their local XY projection even
	# when a road's world-space tangent turns nearly across the X axis.
	var u := (ring[1] - ring[0]).normalized()
	var normal := (ring[1] - ring[0]).cross(ring[2] - ring[0]).normalized()
	var v := normal.cross(u)
	var outline := PackedVector2Array()
	for point in ring: outline.append(Vector2((point - ring[0]).dot(u), (point - ring[0]).dot(v)))
	var indices := Geometry2D.triangulate_polygon(outline)
	for i in range(0, indices.size(), 3):
		faces.append_array(PackedVector3Array([ring[indices[i]], ring[indices[i + (2 if reverse else 1)]], ring[indices[i + (1 if reverse else 2)]]]))

static func _chamfer_ring(width: float, depth: float, y: float, center: Vector3) -> PackedVector3Array:
	var x := width * 0.5
	var z := depth * 0.5
	var bevel := minf(0.18, minf(x, z) * 0.25)
	var points := PackedVector3Array()
	for point: Vector2 in [Vector2(-x + bevel, -z), Vector2(x - bevel, -z), Vector2(x, -z + bevel), Vector2(x, z - bevel), Vector2(x - bevel, z), Vector2(-x + bevel, z), Vector2(-x, z - bevel), Vector2(-x, -z + bevel)]:
		points.append(center + Vector3(point.x, y, point.y))
	return points

static func _column(parent: Node3D, title: String, pose: Transform3D, bottom: float, top: float, width: float, depth: float, kind: String = "concrete") -> MeshInstance3D:
	var lower := _chamfer_ring(width * 1.12, depth * 1.12, bottom, Vector3.ZERO)
	var upper := _chamfer_ring(width, depth, top, Vector3.ZERO)
	var faces := PackedVector3Array()
	for i in range(lower.size()): _quad(faces, lower[i], upper[i], upper[(i + 1) % upper.size()], lower[(i + 1) % lower.size()])
	_cap(faces, lower, false)
	_cap(faces, upper, true)
	var node := _mesh(parent, title, faces, kind, true)
	node.transform = pose
	return node

static func _box(parent: Node3D, title: String, size: Vector3, pose: Transform3D, kind: String, solid: bool = false) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = title
	var mesh := BoxMesh.new()
	mesh.size = size
	node.mesh = mesh
	node.material_override = material(kind)
	parent.add_child(node)
	node.transform = pose
	if solid:
		var body := StaticBody3D.new()
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		body.add_child(shape)
		node.add_child(body)
	return node
