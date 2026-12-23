extends RefCounted
class_name GiantNavigationSeams
## Makes the border of one tile's giant navigation identical to its neighbour's.
## Navigation maps join tiles only where both sides own the very same edge, but
## Recast divides each side of a border between polygons at different places,
## which left walkable ground cut along tile borders.
##
## Each walkable stretch of border is divided again by world coordinates and
## terrain alone, so both tiles choose the same edges. They are wide where they
## can be: a route may only cross inside the one edge that its search picked.

## Voxels in the smallest shared edge, 1.1 m at the giant voxel size.
const STEP := 4
## Edges double in length up to this many steps, 17.6 m. Shorter ones bend
## routes along borders; longer ones part where only one side is obstructed.
const LARGEST := 16
## An edge is halved while the terrain below it leaves its line by more.
const TERRAIN_ERROR := 2.5
## A border vertex this close to the terrain stands on it, not on a deck or roof.
const GROUND_TOLERANCE := 1.0
## Border heights are shared at this step, so sampling noise cannot part them.
const HEIGHT_STEP := 0.5
## Vertices between two polygons step back this far, behind the shared edges.
const INSET := 0.1
## The map merges vertices by truncating to a tenth of a voxel. Keep the shared
## ones in the middle of that cell instead of on its rounding boundary.
const MERGE_CENTRE := 0.05

static func align(nav: NavigationMesh, grid: TerrainGrid) -> void:
	var cell := nav.cell_size
	var box := nav.filter_baking_aabb
	var border := nav.border_size
	# West, east, north and south; X borders run along Z and the reverse.
	var planes: Array[float] = [box.position.x + border, box.end.x - border, box.position.z + border, box.end.z - border]
	var vertices := nav.get_vertices()
	var sides := PackedInt32Array()
	var grounded := PackedByteArray()
	sides.resize(vertices.size())
	grounded.resize(vertices.size())
	for index in vertices.size():
		var at := vertices[index]
		var mask := 0
		for side in 4:
			if absf((at.x if side < 2 else at.z) - planes[side]) < cell * 0.5: mask |= 1 << side
		if mask == 0: continue
		# Only the coordinate across the border is shared by every vertex on it.
		var x := _shared(at.x, cell) if mask & 3 else at.x
		var z := _shared(at.z, cell) if mask & 12 else at.z
		var height := at.y
		if grid.probe(x, z) and absf(at.y - grid.height) <= GROUND_TOLERANCE:
			height = grid.height
			grounded[index] = 1
		sides[index] = mask
		vertices[index] = Vector3(x, _shared_height(height, nav.cell_height), z)
	var polygons: Array[PackedInt32Array] = []
	# Border edges by side: first vertex -> [second vertex, polygon].
	var edges: Array[Dictionary] = [{}, {}, {}, {}]
	for index in nav.get_polygon_count():
		var face := nav.get_polygon(index)
		var flat := 15
		for vertex in face: flat &= sides[vertex]
		# Detail slivers along a border have no area and would own its edges twice.
		if flat != 0: continue
		for corner in face.size():
			var from := face[corner]
			var to := face[(corner + 1) % face.size()]
			var common := sides[from] & sides[to]
			for side in 4:
				if common & (1 << side): edges[side][from] = [to, polygons.size()]
		polygons.append(face)
	var inserted := {}
	for side in 4:
		var links := edges[side]
		var ends := {}
		for from: int in links: ends[links[from][0]] = true
		for start: int in links:
			if ends.has(start): continue
			var chain := PackedInt32Array([start])
			while links.has(chain[-1]) and chain.size() <= links.size(): chain.append(links[chain[-1]][0])
			for vertex in [start, chain[-1]]:
				if side < 2: vertices[vertex].z = _shared(vertices[vertex].z, cell)
				else: vertices[vertex].x = _shared(vertices[vertex].x, cell)
			var shared := _shared_points(side, chain, vertices, grounded, nav, grid)
			var first := vertices.size()
			vertices.append_array(shared)
			var line := PackedInt32Array(range(first, vertices.size()))
			if chain.size() == 2:
				if line.is_empty(): continue
				var owner: int = links[start][1]
				if not inserted.has(owner): inserted[owner] = {}
				inserted[owner][start] = line
				continue
			# Step the dividing vertices back and close the gap with one polygon.
			var inward := INSET if side == 0 or side == 2 else -INSET
			for index in range(1, chain.size() - 1):
				if side < 2: vertices[chain[index]].x += inward
				else: vertices[chain[index]].z += inward
			# It runs along the border like the polygons did, then back behind it.
			var strip := PackedInt32Array([start])
			strip.append_array(line)
			strip.append(chain[-1])
			for index in range(chain.size() - 2, 0, -1): strip.append(chain[index])
			polygons.append(strip)
	for owner: int in inserted:
		var outline := _divide(polygons[owner], inserted[owner])
		if not outline.is_empty():
			polygons[owner] = outline
			continue
		# Every corner touches a divided edge: fan the polygon from its middle.
		outline = _outline(polygons[owner], inserted[owner])
		var centre := Vector3.ZERO
		for vertex in polygons[owner]: centre += vertices[vertex]
		vertices.append(centre / polygons[owner].size())
		for corner in outline.size():
			var triangle := PackedInt32Array([vertices.size() - 1, outline[corner], outline[(corner + 1) % outline.size()]])
			if corner == 0: polygons[owner] = triangle
			else: polygons.append(triangle)
	nav.set_vertices(vertices)
	nav.clear_polygons()
	for polygon in polygons: nav.add_polygon(polygon)

## Inserts vertices into a polygon's border edges. Queries fan each polygon from
## its first vertex, so start at one that no divided edge touches. Empty without.
static func _divide(face: PackedInt32Array, lines: Dictionary) -> PackedInt32Array:
	for corner in face.size():
		if lines.has(face[corner]) or lines.has(face[corner - 1]): continue
		return _outline(face.slice(corner) + face.slice(0, corner), lines)
	return PackedInt32Array()

static func _outline(face: PackedInt32Array, lines: Dictionary) -> PackedInt32Array:
	var outline := PackedInt32Array()
	for vertex in face:
		outline.append(vertex)
		if lines.has(vertex): outline.append_array(lines[vertex])
	return outline

## The shared vertices strictly between both ends of one stretch, in its order.
static func _shared_points(side: int, chain: PackedInt32Array, vertices: PackedVector3Array, grounded: PackedByteArray, nav: NavigationMesh, grid: TerrainGrid) -> PackedVector3Array:
	var spacing := nav.cell_size * STEP
	var from := _along(side, vertices[chain[0]])
	var to := _along(side, vertices[chain[-1]])
	var tolerance := nav.cell_size * 0.5
	var low := ceili((minf(from, to) - tolerance) / spacing)
	var high := floori((maxf(from, to) + tolerance) / spacing)
	var on_ground := true
	for vertex in chain: on_ground = on_ground and grounded[vertex] == 1
	var heights := {}
	var height := func(step: int) -> float:
		if not heights.has(step): heights[step] = _height(side, step * spacing, chain, vertices, grid if on_ground else null)
		return heights[step]
	var steps := PackedInt32Array()
	if low <= high: steps.append(low)
	while low < high:
		# The largest block that starts at a multiple of its own length.
		var size := LARGEST
		while size > 1 and (posmod(low, size) != 0 or low + size > high or _uneven(low, size, height)): size >>= 1
		low += size
		steps.append(low)
	var result := PackedVector3Array()
	for step in steps:
		var along := _shared(step * spacing, nav.cell_size)
		if minf(absf(along - from), absf(along - to)) < tolerance: continue
		var point := vertices[chain[0]]
		if side < 2: point.z = along
		else: point.x = along
		point.y = _shared_height(height.call(step), nav.cell_height)
		result.append(point)
	if from > to: result.reverse()
	return result

static func _uneven(low: int, size: int, height: Callable) -> bool:
	var first: float = height.call(low)
	var last: float = height.call(low + size)
	var stride := maxi(1, size >> 3)
	for offset in range(stride, size, stride):
		if absf(height.call(low + offset) - lerpf(first, last, float(offset) / size)) > TERRAIN_ERROR: return true
	return false

static func _height(side: int, along: float, chain: PackedInt32Array, vertices: PackedVector3Array, grid: TerrainGrid) -> float:
	var start := vertices[chain[0]]
	if grid != null and grid.probe(start.x if side < 2 else along, along if side < 2 else start.z): return grid.height
	for index in range(1, chain.size()):
		var a := _along(side, vertices[chain[index - 1]])
		var b := _along(side, vertices[chain[index]])
		if along >= minf(a, b) and along <= maxf(a, b) and not is_equal_approx(a, b):
			return lerpf(vertices[chain[index - 1]].y, vertices[chain[index]].y, (along - a) / (b - a))
	return start.y

static func _along(side: int, point: Vector3) -> float:
	return point.z if side < 2 else point.x

static func _shared(value: float, cell: float) -> float:
	return snappedf(value, cell) + cell * MERGE_CENTRE

static func _shared_height(height: float, cell_height: float) -> float:
	return snappedf(height, HEIGHT_STEP) + cell_height * MERGE_CENTRE
