extends RefCounted
class_name OpenCrossings
## One owner builds the whole span. Every intersecting tile, including the
## navigation halo, independently reconstructs the same walkable deck faces.
const Structure := OpenRoad.Crossing
const WATER = preload("res://world/terrain/river_water.gdshader")
const LIP := 0.035
const RAIL_TOP := 1.04

static func build(chunk: ChunkGenerator, road: OpenRoad, span: Dictionary) -> void:
	var bridge: bool = span.kind == Structure.BRIDGE
	var root := Node3D.new()
	root.name = "Bridge" if bridge else "BoxCulvert"
	chunk.add_child(root)
	var half: float = OpenRoad.WIDTH[road.kind] * 0.5 + 1.15
	var depth := 0.68 if bridge else 0.36
	_wearing_surface(chunk, root, road, span, half)
	var surface := _strip(road, span, -half, half, LIP, -depth)
	var slab := BridgeBuilder._mesh(root, "Deck", surface, "concrete", true)
	# Unlike Ground, this collider is nested inside the span assembly.
	slab.set_meta(FootstepSurface.META, ["asphalt", "gravel", "dirt"][road.kind])
	for side: float in [-1.0, 1.0]:
		var x := (half - 0.16) * side
		var curb := _strip(road, span, x - 0.16, x + 0.16, 0.28, LIP)
		BridgeBuilder._mesh(root, "Curb", curb, "concrete", true)
		if bridge:
			for y: float in [0.64, RAIL_TOP]:
				var rail := _strip(road, span, x - 0.09, x + 0.09, y, y-0.16)
				BridgeBuilder._mesh(root, "Rail", rail, "steel", true)
			for i in range(span.first, span.last+1):
				var at := road.frame(i)
				BridgeBuilder._box(root, "Stanchion", Vector3(0.15, 0.79, 0.15),
					Transform3D(at.basis, at * Vector3(x, 0.66, 0)), "steel")
	for i: int in [span.first + 1, span.last - 1]:
		var at := road.frame(i)
		var height := at.origin.y - WorldField.RIVER_LEVEL + 3.2
		BridgeBuilder._box(root, "Headwall", Vector3(half*2.0, height, 0.8),
			Transform3D(at.basis, at.origin - Vector3.UP * (height*0.5 + depth - 0.12)), "concrete", true)
	if not bridge:
		# Short box cells support the cap without blocking the waterline.
		var from: float = road.along[span.first + 1]
		var to: float = road.along[span.last - 1]
		var cells := ceili((to - from) / 4.5)
		for i in range(1, cells):
			var at := road.pose_at(lerpf(from, to, float(i) / cells))
			var height := at.origin.y - WorldField.RIVER_LEVEL + 3.2
			BridgeBuilder._box(root, "Web", Vector3(half*2.0, height, 0.48),
				Transform3D(at.basis, at.origin - Vector3.UP * (height*0.5 + depth - 0.1)), "concrete", true)
	for i in range(span.first + 4, span.last - 2, 4):
		var at := road.frame(i)
		for side: float in [-1.0, 1.0]:
			var p := at * Vector3(side * half * 0.56, 0, 0)
			BridgeBuilder._column(root, "Pier", Transform3D(at.basis, Vector3(p.x, 0, p.z)),
				WorldField.RIVER_LEVEL - 3.2, p.y - 0.54, 1.1, 1.55)

	# All tiles must parse identical geometry near a seam. Do not include
	# rail and curb colliders only in the tile that owns the structure.
	for body in root.find_children("*", "StaticBody3D", true, false):
		body.set_meta("bridge_deck", true)
		if body.get_parent() != slab: body.add_to_group(RecoveryWinch.ANCHORS)

## Carry the same signed edge, paint and wear channels as the ground.
static func _wearing_surface(chunk: ChunkGenerator, parent: Node3D, road: OpenRoad, span: Dictionary, width: float) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	st.set_custom_format(1, SurfaceTool.CUSTOM_RGBA_FLOAT)
	var count: int = span.last - span.first + 1
	var add := func(at: Vector3, x: float, along: float) -> void:
		var edges := Color(12, 12, 12, x)
		edges[road.kind] = absf(x) - OpenRoad.WIDTH[road.kind] * 0.5
		st.set_custom(0, edges)
		st.set_custom(1, Color(x, 0, 0.0 if road.kind == OpenRoad.Kind.DIRT else RoadWear.decay(chunk.field.world_seed, road, along), along))
		st.set_color(Color("827766"))
		st.set_normal(Vector3.UP)
		st.add_vertex(at)
	for i in range(span.first, span.last+1):
		for x: float in [-width, 0.0, width]: add.call(road.frame(i) * Vector3(x, LIP + 0.014, 0), x, road.along[i])
	# Fan each bay around the middle of the deck's own diagonal. On a banked bend any
	# other split of the same corners lets the concrete through.
	for i in range(span.first + 1, span.last+1):
		var middle := (road.frame(i-1) * Vector3(-width, LIP + 0.014, 0) + road.frame(i) * Vector3(width, LIP + 0.014, 0)) * 0.5
		add.call(middle, 0.0, (road.along[i-1] + road.along[i]) * 0.5)
		var bay: int = (i - span.first - 1) * 3
		var ring := [bay, bay+3, bay+4, bay+5, bay+2, bay+1]
		for k in 6:
			for index: int in [count * 3 + i - span.first - 1, ring[k], ring[(k+1) % 6]]: st.add_index(index)
	var node := MeshInstance3D.new()
	node.name = "WearingSurface"
	node.mesh = st.commit()
	node.material_override = chunk._terrain.material_override
	parent.add_child(node)

static func add_navigation(source: NavigationMeshSourceGeometryData3D, road: OpenRoad, span: Dictionary) -> void:
	var half: float = OpenRoad.WIDTH[road.kind] * 0.5 + 0.83
	var faces := PackedVector3Array()
	var a := road.frame(span.first)
	for i in range(span.first + 1, span.last+1):
		var b := road.frame(i)
		var left := Vector3(-half, LIP, 0)
		var right := Vector3(half, LIP, 0)
		BridgeBuilder._quad(faces, a * left, b * left, b * right, a * right)
		# Where the deck meets its bank the ground beside it is level with it,
		# so only the rails keep a route from cutting through the parapet.
		if span.kind == Structure.BRIDGE:
			var rail: float = OpenRoad.WIDTH[road.kind] * 0.5 + 0.99
			for x: float in [-rail, rail]:
				BridgeBuilder._quad(faces, a * Vector3(x, LIP, 0), b * Vector3(x, LIP, 0), b * Vector3(x, RAIL_TOP, 0), a * Vector3(x, RAIL_TOP, 0))
		a = b
	source.add_faces(faces, Transform3D.IDENTITY)

## Outward mathematical winding, converted to Godot winding by BridgeBuilder.
static func _strip(road: OpenRoad, span: Dictionary, left: float, right: float, top: float, bottom: float) -> PackedVector3Array:
	var profile := PackedVector3Array([Vector3(left,top,0), Vector3(right,top,0),
		Vector3(right,bottom,0), Vector3(left,bottom,0)])
	var faces := PackedVector3Array()
	var start := road.frame(span.first)
	var a := start * profile
	# Bevel the underside into the bank. A vertical wheel ray lying exactly
	# in a vertical end cap can otherwise report contact at the ray origin.
	for k in [2, 3]: a[k] -= start.basis.z * 0.12
	BridgeBuilder._quad(faces, a[3], a[2], a[1], a[0])
	for i in range(span.first + 1, span.last+1):
		var frame := road.frame(i)
		var b := frame * profile
		if i == span.last:
			for k in [2, 3]: b[k] += frame.basis.z * 0.12
		for j in 4:
			var k := (j+1) % 4
			BridgeBuilder._quad(faces, a[j], a[k], b[k], b[j])
		a = b
	BridgeBuilder._quad(faces, a[0], a[1], a[2], a[3])
	return faces
