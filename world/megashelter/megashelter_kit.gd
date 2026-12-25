extends RefCounted
class_name MegashelterKit
const PANEL_RANGE := 16.0 ## Metres at a full colour channel; the surface shader's panel_range.
const PANEL_JOINT := 0.09 ## Open joint between the two cast panels of one tall bay.
class Batch extends RefCounted:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var appearance := PackedVector2Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var source: Array
	var _extent := Vector2.ZERO
	var _damage := 0.0
	var _appearance := Vector2.ZERO

	func set_appearance(stable_seed: int, ledge_height: float) -> void:
		_appearance = Vector2(float(posmod(stable_seed, 65521)) / 65521.0, ledge_height)

	func _init(box: Array = []) -> void:
		if not box.is_empty():
			source = box
			return
		var cube := BoxMesh.new()
		cube.size = Vector3.ONE
		source = cube.get_mesh_arrays()

	func add_box(pose: Transform3D, center: Vector3, size: Vector3, shade: float) -> void:
		var offset := vertices.size()
		var source_vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
		var source_normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
		var source_uvs: PackedVector2Array = source[Mesh.ARRAY_TEX_UV]
		var tint := _tint(shade)
		for index in range(source_vertices.size()):
			vertices.append(pose * (center + source_vertices[index] * size))
			normals.append(pose.basis * source_normals[index])
			uvs.append(source_uvs[index])
			appearance.append(_appearance)
			colors.append(tint)
		for index: int in source[Mesh.ARRAY_INDEX]: indices.append(offset + index)

	## Wall panels carry half their size in green and blue, so the surface shader
	## can keep wear near their edges. Everything else stays a neutral grey.
	func _tint(shade: float) -> Color:
		if _extent == Vector2.ZERO: return Color(shade, shade, shade, _damage)
		return Color(shade, _extent.x / PANEL_RANGE, _extent.y / PANEL_RANGE, _damage)

	func mesh() -> ArrayMesh:
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_TEX_UV2] = appearance
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var result := ArrayMesh.new()
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return result

	func add_piece(pose: Transform3D, piece: Dictionary) -> void:
		if piece.has("basis"):
			pose = pose * Transform3D(piece.basis,piece.center)
			piece = piece.duplicate()
			piece.center = Vector3.ZERO
		_damage = 1.0 if piece.get("shape", "box") == "spall" else 0.0
		_extent = Vector2(piece.size.x, piece.size.y) * 0.5 if piece.get("panel", false) else Vector2.ZERO
		if piece.material == 2: _damage = float(piece.get("steel_corrosion",0.0))
		match piece.get("shape", "box"):
			"bevel": _beveled(pose, piece.center, piece.size, piece.shade, piece.bevel)
			"cylinder": _cylinder(pose, piece.center, piece.size, piece.shade, piece.get("axis",-1))
			"spall": _spall(pose, piece.center, piece.size, piece.shade)
			"chip": _chip(pose,piece.center,piece.size,piece.shade,piece.get("chip_variant",0))
			"paver": _chip(pose,piece.center,piece.size,piece.shade,piece.get("chip_variant",0),true)
			"prism": _prism(pose,piece)
			"staves": _staves(pose,piece)
			"loft": _loft(pose,piece)
			_: add_box(pose, piece.center, piece.size, piece.shade)

	func _face(pose: Transform3D, center: Vector3, points: Array[Vector3], normal: Vector3, shade: float) -> void:
		var offset := vertices.size()
		for point in points:
			vertices.append(pose * (center + point))
			normals.append((pose.basis * normal).normalized())
			uvs.append(Vector2(point.x, point.y))
			appearance.append(_appearance)
			colors.append(_tint(shade))
		var reverse := (points[1] - points[0]).cross(points[2] - points[0]).dot(normal) > 0.0
		for index in range(1, points.size() - 1):
			indices.append(offset)
			indices.append(offset + (index + 1 if reverse else index))
			indices.append(offset + (index if reverse else index + 1))

	func _beveled(pose: Transform3D, center: Vector3, size: Vector3, shade: float, requested: float) -> void:
		var half := size * 0.5
		var cut := minf(requested, minf(half.x, minf(half.y, half.z)) * 0.7)
		var inner := half - Vector3.ONE * cut
		for axis in range(3):
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			for sign_value: float in [-1.0, 1.0]:
				var points: Array[Vector3] = []
				var normal := Vector3.ZERO
				normal[axis] = sign_value
				for corner: Vector2 in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
					var point := Vector3.ZERO
					point[axis] = half[axis] * sign_value
					point[u] = inner[u] * corner.x
					point[v] = inner[v] * corner.y
					points.append(point)
				_face(pose, center, points, normal, shade)
		# Twelve sloped edges and eight clipped corners catch light geometrically.
		for axis in range(3):
			var u := (axis + 1) % 3
			var v := (axis + 2) % 3
			for su: float in [-1.0, 1.0]:
				for sv: float in [-1.0, 1.0]:
					var points: Array[Vector3] = []
					for ends: Vector2 in [Vector2(-1,0), Vector2(1,0), Vector2(1,1), Vector2(-1,1)]:
						var point := Vector3.ZERO
						point[axis] = inner[axis] * ends.x
						point[u] = (half[u] if ends.y == 0 else inner[u]) * su
						point[v] = (inner[v] if ends.y == 0 else half[v]) * sv
						points.append(point)
					var normal := Vector3.ZERO
					normal[u] = su
					normal[v] = sv
					_face(pose, center, points, normal.normalized(), shade * 0.96)
		for sx: float in [-1.0, 1.0]:
			for sy: float in [-1.0, 1.0]:
				for sz: float in [-1.0, 1.0]:
					var signs := Vector3(sx, sy, sz)
					var points: Array[Vector3] = [Vector3(half.x, inner.y, inner.z) * signs,
						Vector3(inner.x, half.y, inner.z) * signs, Vector3(inner.x, inner.y, half.z) * signs]
					_face(pose, center, points, signs.normalized(), shade * 0.91)

	func _cylinder(pose: Transform3D, center: Vector3, size: Vector3, shade: float, requested_axis: int = -1) -> void:
		var axis := size.max_axis_index() if requested_axis < 0 else requested_axis
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		var ends: Array[Array] = [[], []]
		for index in range(8):
			var a := TAU * index / 8.0
			var b := TAU * (index + 1) / 8.0
			var points: Array[Vector3] = []
			for parameters: Vector2 in [Vector2(a,-1), Vector2(b,-1), Vector2(b,1), Vector2(a,1)]:
				var point := Vector3.ZERO
				point[axis] = size[axis] * 0.5 * parameters.y
				point[u] = cos(parameters.x) * size[u] * 0.5
				point[v] = sin(parameters.x) * size[v] * 0.5
				points.append(point)
			var normal := Vector3.ZERO
			normal[u] = cos((a+b)*0.5)
			normal[v] = sin((a+b)*0.5)
			_face(pose, center, points, normal, shade)
			ends[0].append(points[0])
			ends[1].append(points[3])
		for index in range(2):
			var normal := Vector3.ZERO
			normal[axis] = -1.0 if index == 0 else 1.0
			var points: Array[Vector3] = []
			points.assign(ends[index])
			_face(pose, center, points, normal, shade * 0.92)

	## Upright polygon with one facet towards +Z. `size` spans opposite facets;
	## `low` and `high` scale the radius at the foot and the top.
	func _prism(pose: Transform3D, piece: Dictionary) -> void:
		var sides: int = piece.sides
		var low: Array[Vector3] = []
		var high: Array[Vector3] = []
		for index in range(sides):
			var angle := TAU*(index+0.5)/sides
			var out := Vector3(cos(angle)*piece.size.x,0,sin(angle)*piece.size.z)*0.5/cos(PI/sides)
			low.append(out*float(piece.get("low",1.0))+Vector3(0,-piece.size.y*0.5,0))
			high.append(out*float(piece.get("high",1.0))+Vector3(0,piece.size.y*0.5,0))
		for index in range(sides):
			var next := (index+1)%sides
			var points: Array[Vector3] = [low[index],low[next],high[next],high[index]]
			var normal := (high[index]-low[index]).cross(low[next]-low[index]).normalized()
			if normal.dot(low[index]+low[next]-Vector3(0,low[index].y*2.0,0)) < 0.0: normal = -normal
			_face(pose,piece.center,points,normal,piece.shade)
		_face(pose,piece.center,low,Vector3.DOWN,piece.shade*0.8)
		_face(pose,piece.center,high,Vector3.UP,piece.shade)

	## One course of cast staves: open joints between them, a rounded face across.
	func _staves(pose: Transform3D, piece: Dictionary) -> void:
		var sides: int = piece.sides
		var radius: float = piece.size.x*0.5/cos(PI/sides)
		var half := Vector2(radius*sin(PI/sides)-0.04,piece.size.y*0.5)
		_extent = half
		for index in range(sides):
			var turn := pose*Transform3D(Basis(Vector3.UP,TAU*index/sides),piece.center)
			var offset := vertices.size()
			for corner: Vector2 in [Vector2(-1,-1),Vector2(1,-1),Vector2(1,1),Vector2(-1,1)]:
				vertices.append(turn*Vector3(corner.x*half.x,corner.y*half.y,piece.size.x*0.5))
				normals.append((turn.basis*Vector3(sin(corner.x*PI/sides),0,cos(corner.x*PI/sides))).normalized())
				uvs.append(corner*half)
				appearance.append(_appearance)
				colors.append(_tint(piece.shade))
			for corner: int in [0,2,1,0,3,2]: indices.append(offset+corner)
		_extent = Vector2.ZERO

	## A solid between two rectangles, `low` at the foot and `high` at the top, in
	## the piece's own X and Z around its centre.
	func _loft(pose: Transform3D, piece: Dictionary) -> void:
		var rings: Array[Array] = []
		for end in range(2):
			var rect: Rect2 = piece.low if end == 0 else piece.high
			var y: float = piece.size.y*(end-0.5)
			rings.append([Vector3(rect.position.x,y,rect.position.y),Vector3(rect.end.x,y,rect.position.y),Vector3(rect.end.x,y,rect.end.y),Vector3(rect.position.x,y,rect.end.y)])
		var middle: Vector3 = (rings[0][0]+rings[0][2]+rings[1][0]+rings[1][2])*0.25
		for index in range(4):
			var next := (index+1)%4
			var points: Array[Vector3] = [rings[0][index],rings[0][next],rings[1][next],rings[1][index]]
			var normal := (points[2]-points[0]).cross(points[3]-points[1]).normalized()
			if normal.dot((points[0]+points[1]+points[2]+points[3])*0.25-middle) < 0.0: normal = -normal
			_face(pose,piece.center,points,normal,piece.shade)
		for end in range(2):
			var cap: Array[Vector3] = []
			cap.assign(rings[end])
			_face(pose,piece.center,cap,Vector3.DOWN if end == 0 else Vector3.UP,piece.shade*(0.8 if end == 0 else 1.0))

	func _chip(pose: Transform3D, center: Vector3, size: Vector3, shade: float, variant: int, paving: bool = false) -> void:
		# Clipped, asymmetric fracture outline; every vertex stays in the piece AABB.
		var cut := 0.12+float(posmod(variant,4))*0.065
		var outline: Array[Vector2] = [Vector2(-0.5+cut,-0.5),Vector2(0.32,-0.5),Vector2(0.5,-0.22),Vector2(0.5,0.34),Vector2(0.18,0.5),Vector2(-0.5,0.5-cut),Vector2(-0.5,-0.2)]
		if paving:
			outline = [Vector2(-0.5,-0.5),Vector2(0.5,-0.5),Vector2(0.5,0.5-cut*0.5),Vector2(0.5-cut*0.7,0.5),Vector2(-0.5,0.5)]
		var bottom: Array[Vector3] = []
		var top: Array[Vector3] = []
		for point: Vector2 in outline:
			bottom.append(Vector3(point.x*size.x,-size.y*0.5,point.y*size.z))
			var height := 0.5 if paving else 0.18+0.08*float(posmod(top.size()+variant,5))
			top.append(Vector3(point.x*size.x*(1.0 if paving else 0.83),size.y*height,point.y*size.z*(1.0 if paving else 0.87)))
		_face(pose,center,bottom,Vector3.DOWN,shade*0.7)
		for index in range(1,top.size()-1):
			var normal := (top[index+1]-top[0]).cross(top[index]-top[0]).normalized()
			_face(pose,center,[top[0],top[index],top[index+1]],normal,shade)
		for index in range(outline.size()):
			var next := (index+1)%outline.size()
			var normal := (top[index]-bottom[index]).cross(bottom[next]-bottom[index]).normalized()
			_face(pose,center,[bottom[index],bottom[next],top[next],top[index]],normal,shade*(0.72+float(index%3)*0.08))

	func _spall(pose: Transform3D, center: Vector3, size: Vector3, shade: float) -> void:
		var polygon := [Vector2(-0.5,-0.35), Vector2(-0.2,-0.5), Vector2(0.5,-0.24), Vector2(0.3,0.42), Vector2(-0.35,0.5)]
		var faces: Array[Array] = [[], []]
		for point: Vector2 in polygon:
			faces[0].append(Vector3(point.x * size.x, point.y * size.y, -size.z * 0.5))
			faces[1].append(Vector3(point.x * size.x, point.y * size.y, size.z * 0.5))
		for index in range(2):
			var points: Array[Vector3] = []
			points.assign(faces[index])
			_face(pose, center, points, Vector3(0,0,-1 if index == 0 else 1), shade)
		for index in range(polygon.size()):
			var next := (index + 1) % polygon.size()
			var points: Array[Vector3] = [faces[0][index], faces[0][next], faces[1][next], faces[1][index]]
			var edge: Vector3 = points[1] - points[0]
			_face(pose, center, points, Vector3(edge.y,-edge.x,0).normalized(), shade * 0.8)

## Eight structural families plus roof plant and drainage attachments.
## Root lies at floor centre of front face, front +Z; depth extends towards -Z.
static func pieces(kind: String, size: Vector3, variant: int = 0, repair_variant: int = -1) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	match kind:
		"service_cabinet", "pipe_manifold", "intake_hood", "wall_salvage", "portal_canopy", "service_fan":
			return MegashelterDetails.pieces(kind,size,variant)
		"buttress":
			# Stepped concrete feet and deep upper ribs form a readable load path.
			for level in range(3):
				var depth := size.z * (1.0 - level * 0.22)
				_piece(result,Vector3(0,(level+0.5)*size.y/3,-depth*0.5),Vector3(size.x-level*0.45,size.y/3,depth),0,level,0.16)
		"wall", "rib_wall":
			# Tall bays are two stacked cast panels with an open joint between them.
			var rows := 2 if size.y > 9.0 else 1
			var panel := (size.y - 0.045 - PANEL_JOINT * (rows - 1)) / rows
			for row in range(rows):
				_piece(result, Vector3(0, 0.0225 + panel * 0.5 + row * (panel + PANEL_JOINT), -size.z * 0.5), Vector3(size.x - 0.055, panel, size.z), 1, variant, 0.11)
				result.back()["panel"] = true
			# Raised vertical returns and a chipped exposed-concrete patch.
			if kind == "rib_wall":
				_piece(result, Vector3(-size.x * 0.5 + 0.12, size.y * 0.5, 0.035), Vector3(0.22, size.y - 0.02, 0.14), 0, 1, 0.03)
			if variant == 3 or variant == 7:
				_piece(result, Vector3(-size.x * 0.33, size.y * 0.24, 0.025), Vector3(0.6, minf(1.1,size.y*0.4), 0.045), 0, 3, 0, "spall")
			if repair_variant >= 8:
				result.append_array(MegashelterDetails.wall_panels(size,repair_variant,variant))
			elif variant >= 4:
				var patch_y := size.y * (0.32 if variant%2 == 0 else 0.68)
				if variant == 7:
					_piece(result,Vector3(0,patch_y,0.028),Vector3(1.65,2.25,0.06),0,1,0,"spall")
					for x: float in [-0.52,-0.17,0.18,0.53]:
						_piece(result,Vector3(x,patch_y,0.065),Vector3(0.035,1.5,0.04),2,3,0,"cylinder")
				else:
					# A framed maintenance cover replaces the oversized random repair plate.
					_piece(result,Vector3(0,patch_y,0.025),Vector3(1.55,1.85,0.05),2,2,0.025)
					_piece(result,Vector3(0,patch_y,0.07),Vector3(1.38,1.68,0.065),2,0,0.025)
					for x: float in [-0.61,0.61]:
						for y: float in [-0.75,0.75]:
							_piece(result,Vector3(x,patch_y+y,0.12),Vector3(0.07,0.07,0.055),2,1,0.015)
					if variant == 6:
						for y: float in [-0.42,0.0,0.42]:
							_piece(result,Vector3(0,patch_y+y,0.13),Vector3(1.22,0.065,0.08),2,1,0.015)
		"vent":
			_piece(result, Vector3(0,size.y*0.5,-size.z*0.5), size, 2, 2, 0.045)
			for x: float in [-1.0,1.0]:
				_piece(result, Vector3(x*(size.x*0.5-0.1),size.y*0.5,0.08), Vector3(0.18,size.y,0.3),0,2,0.025)
			for y: float in [0.08,size.y-0.08]:
				_piece(result, Vector3(0,y,0.08), Vector3(size.x,0.16,0.3),0,2,0.025)
			var slats := maxi(3, floori(size.y / 0.22))
			for index in range(slats):
				if variant >= 2 and index % 5 == 2: continue # Missing slats expose the dark sealed backing.
				_piece(result, Vector3(0,0.22+index*(size.y-0.4)/slats,0.13),Vector3(size.x-0.35,0.105,0.31),2,1,0.035)
			if variant >= 2:
				for x: float in [-size.x*0.25,0.0,size.x*0.25]:
					_piece(result,Vector3(x,size.y*0.5,0.32),Vector3(0.07,size.y-0.2,0.08),2,2,0.015)
		"corner":
			_piece(result, Vector3(-size.x * 0.5, size.y * 0.5, 0.08), Vector3(size.x, size.y, 0.18), 0,1,0.06)
			_piece(result, Vector3(0.08, size.y * 0.5, -size.z * 0.5), Vector3(0.18, size.y, size.z), 0,1,0.06)
		"pier":
			_piece(result,Vector3(0,size.y*0.5,-size.z*0.5),size,0,variant,0.16)
			for y in range(1,ceili(size.y/4.5)):
				_piece(result,Vector3(0,y*4.5,0.008),Vector3(size.x-0.28,0.035,0.025),2,3)
			for side: float in [-1.0,1.0]:
				_piece(result,Vector3(side*(size.x*0.5-0.16),size.y*0.5,0.035),Vector3(0.12,size.y-0.3,0.1),0,2,0.035)
			_piece(result,Vector3(0,0.7,-size.z*0.5),Vector3(size.x+0.22,1.4,size.z+0.12),0,2,0.12)
			_piece(result,Vector3(0,size.y-0.16,-size.z*0.5),Vector3(size.x+0.12,0.32,size.z+0.12),0,1,0.07)
			for level in range(1,ceili(size.y/9.0)):
				for x: float in [-size.x*0.3,size.x*0.3]:
					_piece(result,Vector3(x,level*9.0-0.35,0.035),Vector3(0.3,0.3,0.07),2,3,0.04)
			if variant == 1:
				_piece(result,Vector3(0,size.y*0.5,0.035),Vector3(0.44,size.y-1.6,0.08),2,2,0.025)
		"beam":
			_piece(result, Vector3(0, size.y * 0.5, -size.z * 0.5), size, 2 if variant == 2 else 0, variant,0.07)
		"roof":
			_piece(result,Vector3(0,0.13,-size.z*0.5),Vector3(size.x,0.26,size.z),0,2,0.06)
			for x: float in [-1.0,1.0]:
				_piece(result,Vector3(x*(size.x*0.5-0.18),0.43,-size.z*0.5),Vector3(0.36,0.6,size.z),0,1,0.07)
			for z: float in [-0.18,-size.z+0.18]:
				_piece(result,Vector3(0,0.43,z),Vector3(size.x-0.72,0.6,0.36),0,1,0.07)
		"roof_plant":
			_piece(result,Vector3(0,0.18,-size.z*0.5),Vector3(size.x,0.36,size.z),0,2,0.075)
			var body_size := Vector3(6,2,4) if variant == 0 else Vector3(9,1.5,5)
			_piece(result,Vector3(0,0.36+body_size.y*0.5,-size.z*0.5),body_size,2)
			result.back()["visible"] = false # Bounds proxy for the shared authored GLB.
		"drain":
			_piece(result,Vector3(0,size.y*0.5,-0.16),Vector3(0.22,size.y,0.22),2,2,0,"cylinder")
			for index in range(ceili(size.y/4.5)):
				_piece(result,Vector3(0,0.5+index*4.5,-0.22),Vector3(0.38,0.12,0.35),2,1,0.025)
		"entrance":
			_entrance(result,variant)
		"drum":
			_drum(result,size)
		"polygon":
			# A cast slab; `variant` is the number of facets.
			var skin := minf(1.1,size.y*0.3)
			_prism_piece(result,size.y*0.5,Vector3(size.x-0.7,size.y,size.z-0.7),0,2,variant,size.z)
			for y: float in [skin*0.5,size.y-skin*0.5]: _prism_piece(result,y,Vector3(size.x,skin,size.z),0,0,variant,size.z)
		"collar":
			# The splay between a polygonal wall and the deck above it.
			_prism_piece(result,size.y*0.5,size,0,1,variant,size.z)
			result.back()["low"] = 0.84
		"nest":
			_nest(result,size)
		"soffit":
			_piece(result,Vector3(0,size.y*0.75,-size.z*0.5),Vector3(size.x,size.y*0.5,size.z),0,2,0.1)
			for z in range(roundi(size.z/4.0)):
				_piece(result,Vector3(0,size.y*0.25,-(z+0.5)*size.z/roundi(size.z/4.0)),Vector3(size.x-0.5,size.y*0.5,0.7),0,1,0.05)
			for x: float in [-1.0,1.0]: _piece(result,Vector3(x*(size.x*0.5-0.45),size.y*0.27,-size.z*0.5),Vector3(0.9,size.y*0.54,size.z),0,0,0.05)
		"haunch", "fin":
			# A bracket is deep at the top, a battered fin deep at the foot.
			var narrow := 0.9 if kind == "haunch" else 1.0
			var deep := Rect2(-size.x*0.5,-size.z*0.5,size.x,size.z)
			var slim := Rect2(-size.x*0.5,-size.z*0.5,size.x,narrow)
			_piece(result,Vector3(0,size.y*0.5,-size.z*0.5),size,0,0,0,"loft")
			result.back().merge({"low":slim if kind == "haunch" else deep,"high":deep if kind == "haunch" else slim})
		"strut":
			# Leans from its foot at -X to its head at +X.
			var thick := size.z
			_piece(result,Vector3(0,size.y*0.5,-size.z*0.5),size,0,0,0,"loft")
			result.back().merge({"low":Rect2(-size.x*0.5,-thick*0.5,thick,thick),"high":Rect2(size.x*0.5-thick,-thick*0.5,thick,thick)})
			_piece(result,Vector3(-size.x*0.5+thick*0.5,0.5,-size.z*0.5),Vector3(thick+0.9,1.0,thick+0.9),0,2,0.12)
		"service_spine":
			_piece(result,Vector3(0,size.y*0.5,-0.5),Vector3(size.x,size.y,1.0),2,2,0.13)
			for x: float in [-1.05,1.05]:
				_piece(result,Vector3(x,size.y*0.5,0.08),Vector3(0.22,size.y,0.32),0,2,0.045)
			for level in range(ceili(size.y/3.0)):
				var y := minf(size.y-0.3,0.4+level*3.0)
				_piece(result,Vector3(0,y,0.16),Vector3(2.5,0.18,0.4),2,1,0.035)
				_piece(result,Vector3(0,minf(size.y-0.6,y+0.7),0.06),Vector3(1.5,0.5,0.14),2,3,0.035)
	return result

## A stave silo: painted courses on a dark core, steel hoops, a cast foot and a
## shallow cone. Its courses match the shell's 9 m panels.
static func _drum(parts: Array[Dictionary], size: Vector3) -> void:
	const SIDES := 24
	var wall := size.y-2.4
	_prism_piece(parts,wall*0.5,Vector3(size.x-0.9,wall,size.z-0.9),0,3,SIDES,size.z)
	var courses := maxi(1,roundi(wall/9.0))
	var course := wall/courses
	for index in range(courses):
		_piece(parts,Vector3(0,(index+0.5)*course,-size.z*0.5),Vector3(size.x-0.6,course-PANEL_JOINT,size.z-0.6),1,index%4,0,"staves")
		parts.back()["sides"] = SIDES
		for hoop: float in [0.28,0.72]: _prism_piece(parts,(index+hoop)*course,Vector3(size.x-0.28,0.3,size.z-0.28),2,1,SIDES,size.z)
	_prism_piece(parts,0.8,size*Vector3(1,0,1)+Vector3(0,1.6,0),0,2,SIDES,size.z)
	_prism_piece(parts,wall-0.5,size*Vector3(1,0,1)+Vector3(0,1.0,0),0,0,SIDES,size.z)
	_prism_piece(parts,wall+1.2,Vector3(size.x-0.4,2.4,size.z-0.4),0,2,SIDES,size.z)
	parts.back()["high"] = 0.3
	# A caged ladder climbs the front between two hoop clamps.
	for x: float in [-0.42,0.42]: _piece(parts,Vector3(x,wall*0.5+1.0,0.05),Vector3(0.1,wall-2.0,0.12),2,1)
	for rung in range(floori((wall-2.4)/1.5)): _piece(parts,Vector3(0,2.0+rung*1.5,0.05),Vector3(0.84,0.08,0.08),2,2)

## An eight-sided gun nest corbelled out of the wall, with dark embrasures.
static func _nest(parts: Array[Dictionary], size: Vector3) -> void:
	const SIDES := 8
	var corbel := size.y*0.4
	_prism_piece(parts,corbel*0.5,Vector3(size.x,corbel,size.z),0,1,SIDES,size.z)
	parts.back()["low"] = 0.42
	var room := size.y-corbel
	_prism_piece(parts,corbel+room*0.17,Vector3(size.x,room*0.34,size.z),0,0,SIDES,size.z)
	_prism_piece(parts,corbel+room*0.44,Vector3(size.x-1.8,room*0.2,size.z-1.8),2,16,SIDES,size.z)
	_prism_piece(parts,corbel+room*0.63,Vector3(size.x-0.3,room*0.18,size.z-0.3),0,0,SIDES,size.z)
	_prism_piece(parts,corbel+room*0.86,Vector3(size.x-3.4,room*0.28,size.z-3.4),0,2,SIDES,size.z)
	# Mullions carry the lid across the slit.
	for index in range(SIDES):
		var angle := TAU*(index+0.5)/SIDES
		var out := Vector3(cos(angle),0,sin(angle))*(size.x*0.5-0.75)/cos(PI/SIDES)
		_piece(parts,Vector3(out.x,corbel+room*0.44,out.z-size.z*0.5),Vector3(0.9,room*0.22,0.9),0,1,0.05)

static func _prism_piece(parts: Array[Dictionary], y: float, size: Vector3, material: int, shade: int, sides: int, depth: float) -> void:
	_piece(parts,Vector3(0,y,-depth*0.5),size,material,shade,0,"prism")
	parts.back()["sides"] = sides

## Recessed blast doors under a stepped concrete header, with a pedestrian door
## in its own bay on the left: growth over a dead station covers the right.
static func _entrance(parts: Array[Dictionary], variant: int) -> void:
	for x: float in [-5.5,5.5]:
		_piece(parts,Vector3(x,4.5,-1.5),Vector3(1,9,3),0,0,0.2)
		_piece(parts,Vector3(x,0.65,-1.5),Vector3(1.18,1.3,3.12),0,2,0.12)
	_piece(parts,Vector3(0,8.25,-1.5),Vector3(10,1.5,3),0,0,0.13)
	_piece(parts,Vector3(0,7.55,-1.36),Vector3(10,0.18,3.08),0,1,0.05)
	# Second step: header, jamb and mullion stop just behind the portal collider.
	_piece(parts,Vector3(1.55,6.83,-2.52),Vector3(6.9,1.26,0.96),0,1,0.09)
	_piece(parts,Vector3(4.83,3.1,-2.52),Vector3(0.36,6.2,0.96),0,1,0.07)
	_piece(parts,Vector3(-2.3,3.73,-2.52),Vector3(0.8,7.46,0.96),0,1,0.09)
	_blast_doors(parts,variant)
	_pedestrian_bay(parts)

static func _blast_doors(parts: Array[Dictionary], variant: int) -> void:
	var middle := 1.375
	for side: float in [-1.0,1.0]:
		_piece(parts,Vector3(middle+side*3.15,3.1,-2.62),Vector3(0.25,6.2,0.64),2,2,0.045)
	_piece(parts,Vector3(middle,6.075,-2.62),Vector3(6.55,0.25,0.64),2,2,0.045)
	for side: float in [-1.0,1.0]:
		var x := middle+side*1.5125
		_piece(parts,Vector3(x,2.96,-2.83),Vector3(2.975,5.86,0.26),2,3,0.06)
		# Three thick plates a leaf; the gaps between them carry the drawing.
		for y: float in [1.02,2.95,4.88]:
			_piece(parts,Vector3(x,y,-2.66),Vector3(2.55,1.72,0.1),2,0,0.045)
			if variant == 2:
				for rib: float in [-0.64,0.64]: _piece(parts,Vector3(x+rib,y,-2.58),Vector3(0.14,1.5,0.1),2,1,0.03)
			var hinge := middle+side*2.9
			_piece(parts,Vector3(hinge-side*0.42,y,-2.57),Vector3(0.9,0.22,0.1),2,2,0.025)
			_piece(parts,Vector3(hinge,y,-2.55),Vector3(0.26,0.66,0.26),2,3,0,"cylinder")
			parts.back()["axis"] = 1
			parts.back()["steel_corrosion"] = 0.6
	_piece(parts,Vector3(middle,2.96,-2.63),Vector3(0.24,5.8,0.12),2,2,0.03)
	# Locking beams lie across both leaves, in keepers either side of the seam.
	var beams: Array[float] = [1.985,3.915]
	if variant == 1: beams.append(0.32)
	for y in beams:
		_piece(parts,Vector3(middle,y,-2.52),Vector3(3.7,0.26,0.18),2,1,0.04)
		for x: float in [-1.35,0,1.35]:
			_piece(parts,Vector3(middle+x,y,-2.5),Vector3(0.3,0.46,0.27),2,3,0.04)

static func _pedestrian_bay(parts: Array[Dictionary]) -> void:
	# Cast infill with a real recess, so the door stands in the wall's depth.
	_piece(parts,Vector3(-4.8,3.73,-2.65),Vector3(0.4,7.46,0.7),0,1)
	_piece(parts,Vector3(-2.9,3.73,-2.65),Vector3(0.4,7.46,0.7),0,1)
	_piece(parts,Vector3(-3.85,5.08,-2.65),Vector3(1.5,4.76,0.7),0,1)
	_piece(parts,Vector3(-3.85,3.08,-2.36),Vector3(2.2,0.2,0.62),0,0,0.045)
	for side: float in [-1.0,1.0]:
		_piece(parts,Vector3(-3.85+side*0.75,1.38,-2.3),Vector3(0.12,2.76,0.32),2,2,0.025)
		# A raised pale surround marks the way in from across the court.
		_piece(parts,Vector3(-3.85+side*0.92,1.49,-2.24),Vector3(0.22,2.98,0.3),0,0,0.035)
	_piece(parts,Vector3(-3.85,2.76,-2.3),Vector3(1.62,0.12,0.32),2,2,0.025)
	_piece(parts,Vector3(-3.85,0.03,-2.4),Vector3(1.38,0.06,0.5),2,3)
	_piece(parts,Vector3(-3.85,1.36,-2.96),Vector3(1.5,2.72,0.04),2)
	parts.back()["shade"] = 0.0 # Dark joint around the leaf.
	# The leaf is shut, square in its frame.
	var hinge := Vector3(-4.52,0.06,-2.24)
	var leaf := parts.size()
	_piece(parts,Vector3(0.67,1.3,0),Vector3(1.34,2.6,0.08),1,0,0.02)
	for y: float in [0.8,1.98]:
		_piece(parts,Vector3(0.67,y,0.05),Vector3(1.08,1.02,0.03),1,0,0.012)
	_piece(parts,Vector3(0.67,0.12,0.055),Vector3(1.24,0.2,0.03),2,3)
	_piece(parts,Vector3(1.22,1.2,0.13),Vector3(0.05,0.42,0.05),2,3,0.012)
	for y: float in [1.02,1.38]: _piece(parts,Vector3(1.22,y,0.085),Vector3(0.05,0.05,0.1),2,3)
	for y: float in [0.35,1.3,2.25]:
		_piece(parts,Vector3(0.0,y,0.05),Vector3(0.09,0.26,0.09),2,3,0,"cylinder")
	for index in range(leaf,parts.size()):
		parts[index].center += hinge
	_piece(parts,Vector3(-2.93,1.4,-2.06),Vector3(0.15,0.3,0.06),2,3,0.015)

static func _piece(parts: Array[Dictionary], center: Vector3, size: Vector3, material: int, variant: int = 0, bevel: float = 0, shape: String = "box") -> void:
	parts.append({"center": center, "size": size, "material": material, "shade": 1.0 - variant * 0.055,
		"shape": "bevel" if bevel > 0 else shape, "bevel": bevel})
