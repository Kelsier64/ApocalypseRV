extends RefCounted
class_name FeatureBuilder
## Builds what the region planner placed in one tile: pond water and human-trace
## vignettes. The tile that contains a feature's anchor owns all of its nodes.
const WATER = preload("res://world/terrain/river_water.gdshader")
const WRECK = preload("res://world/starting_shelter/reused_wreck.tscn")
const TRACTOR_PATH := "res://assets/models/field_tractor/field_tractor.tscn"
static func build_tile(chunk: ChunkGenerator, plan: Dictionary) -> void:
	if plan.is_empty(): return
	var loose: Array[Dictionary] = []
	for pond: Dictionary in plan.ponds: _pond(chunk, pond, loose)
	for pad: Dictionary in plan.pads:
		_vignette(chunk, pad.type, pad.x, pad.z, pad.yaw, pad.seed, loose)
	BreakableProps.build(chunk, "FeatureProps", loose)

## A PropMesh whose ground lookup reads the real terrain under the given pose.
static func _shape(field: WorldField, pose: Transform3D) -> PropMesh:
	var shape := PropMesh.new()
	shape.ground = func(x: float, z: float) -> float:
		var point := pose * Vector3(x, 0, z)
		return field.height_at(point.x, point.z) - pose.origin.y
	return shape

static func _place(chunk: ChunkGenerator, shape: PropMesh, title: String, pose: Transform3D, loose: Array[Dictionary]) -> Node3D:
	for prop: Dictionary in shape.props: loose.append({"mesh": prop.mesh, "pose": pose * prop.pose})
	if shape.is_empty() and shape.solids.is_empty(): return null
	var node := shape.instance(chunk, "%s_%d_%d" % [title, roundi(pose.origin.x), roundi(pose.origin.z)], pose)
	node.set_meta("world_feature", title)
	return node

static func _vignette(chunk: ChunkGenerator, type: String, x: float, z: float, yaw: float, seed_value: int, loose: Array[Dictionary]) -> void:
	var field := chunk.field
	var pose := Transform3D(Basis(Vector3.UP, yaw), Vector3(x, field.height_at(x, z), z))
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	if type == "tractor" and ResourceLoader.exists(TRACTOR_PATH):
		_model(chunk, load(TRACTOR_PATH), pose, field, rng.randf_range(-0.1, 0.1), "FieldTractor")
		return
	var shape := _shape(field, pose)
	VignetteKit.compose(type, shape, rng)
	_place(chunk, shape, type.to_pascal_case(), pose, loose)
	if type == "ditched_car":
		# Nose down the bank, rolled onto one side: it left the road at speed.
		var car := WRECK.instantiate() as Node3D
		car.name = "DitchedCar_%d_%d" % [roundi(x), roundi(z)]
		chunk.add_child(car)
		var normal := field.normal_at(x, z)
		var forward := Basis(Vector3.UP, yaw + PI) * Vector3.FORWARD
		var right := forward.cross(normal).normalized()
		var basis := Basis(right, normal, right.cross(normal)).rotated(right, rng.randf_range(0.06, 0.2)).rotated(forward, rng.randf_range(-0.3, 0.3))
		car.global_transform = Transform3D(basis, pose.origin + Vector3.UP * 0.05)

## Authored or generated model resting on the terrain, tilted to the local slope.
static func _model(chunk: ChunkGenerator, scene: PackedScene, pose: Transform3D, field: WorldField, roll: float, title: String) -> void:
	var node := scene.instantiate() as Node3D
	node.name = "%s_%d_%d" % [title, roundi(pose.origin.x), roundi(pose.origin.z)]
	var normal := field.normal_at(pose.origin.x, pose.origin.z)
	var right := (pose.basis.x - normal * pose.basis.x.dot(normal)).normalized()
	node.transform = Transform3D(Basis(right, normal, right.cross(normal)).rotated(normal, roll), pose.origin)
	node.set_meta("world_feature", title)
	chunk.add_child(node)

static func _pond(chunk: ChunkGenerator, pond: Dictionary, loose: Array[Dictionary]) -> void:
	var outline := WorldFeatures.pond_outline(pond, 1.2)
	var centre := Vector3(pond.x, pond.level, pond.z)
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for index in range(outline.size()):
		# The water shader shallows towards UV.y 0 and 1; the fan centre is mid-depth.
		var ring := [outline[(index + 1) % outline.size()], outline[index]]
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(centre.x * 0.04, 0.5))
		st.add_vertex(centre)
		for point: Vector3 in ring:
			st.set_normal(Vector3.UP)
			st.set_uv(Vector2(point.x * 0.04, 0.0))
			st.add_vertex(point)
	var water := MeshInstance3D.new()
	water.name = "PondWater_%d_%d" % [roundi(pond.x), roundi(pond.z)]
	water.mesh = st.commit()
	var material := ShaderMaterial.new()
	material.shader = WATER
	water.material_override = material
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chunk.add_child(water)
	if not pond.jetty: return
	var angle: float = pond.jetty_angle
	var shore := WorldFeatures.pond_radius(pond, angle)
	var out := Vector3(cos(angle), 0, sin(angle))
	# Starts on the bank and reaches over the water, facing the pond centre.
	var pose := Transform3D(Basis(Vector3.UP, atan2(-out.x, -out.z)), Vector3(float(pond.x) + out.x * (shore + 1.5), 0.0, float(pond.z) + out.z * (shore + 1.5)))
	var shape := PropMesh.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = pond.seed
	VignetteKit.jetty(shape, rng, float(pond.level))
	_place(chunk, shape, "Jetty", pose, loose)
