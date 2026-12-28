extends RefCounted
## Refine only tiles containing worn dirt or a relay's trench. Between tracks each midpoint
## stays on its original triangle, including the NW-SE cell diagonal.
## This keeps shared edges, stream beds and scenery at their old heights.

static func refine(field: WorldField, rows: Array, grid: TerrainGrid, mesh: SurfaceTool) -> void:
	var active := false
	for row: Array in rows:
		for sample: Dictionary in row:
			if sample.road.get("wear", 0.0) > 0 or sample.has("trench"):
				active = true
				break
		if active: break
	if not active: return
	var fine := TerrainGrid.new()
	fine.columns = grid.columns * 2 - 1
	fine.rows = grid.rows * 2 - 1
	fine.x0 = grid.x0
	fine.z0 = grid.z0
	fine.height_map = true
	fine.step_x = grid.step_x * 0.5
	fine.step_z = grid.step_z * 0.5
	fine.heights.resize(fine.columns * fine.rows)
	grid.refined = fine
	var splits := {}
	var cells := {}
	for j in fine.rows:
		var z := fine.z0 - j * fine.step_z
		for i in fine.columns:
			var a := (j >> 1) * grid.columns + (i >> 1)
			var b := a + (i & 1) + (j & 1) * grid.columns
			var index := j * fine.columns + i
			fine.heights[index] = (grid.heights[a] + grid.heights[b]) * 0.5
			if a == b: continue
			var one: Dictionary = rows[j >> 1][i >> 1].road
			var two: Dictionary = rows[(j+1) >> 1][(i+1) >> 1].road
			var cut_a: float = rows[j >> 1][i >> 1].get("trench", 0.0)
			var cut_b: float = rows[(j+1) >> 1][(i+1) >> 1].get("trench", 0.0)
			if one.get("wear", 0.0) <= 0 and two.get("wear", 0.0) <= 0 and cut_a == 0.0 and cut_b == 0.0: continue
			var p := Vector2(fine.x0 + i * fine.step_x, z)
			var offset := Vector2((i & 1) * fine.step_x, -(j & 1) * fine.step_z)
			var middle := field.surface(p.x, p.y)
			# Replace only the wear and trench components of the interpolated height.
			fine.heights[index] += middle.get("trench", 0.0) - 0.5 * (cut_a + cut_b)
			fine.heights[index] += field.rut_height(p, middle.road) - 0.5 * (
				field.rut_height(p - offset, one) + field.rut_height(p + offset, two))
			if i < 2 or j < 2 or i >= fine.columns-2 or j >= fine.rows-2: continue
			splits[index] = middle
			for row in range((j-1) >> 1, (j >> 1) + 1):
				for col in range((i-1) >> 1, (i >> 1) + 1):
					if row < 1 or col < 1 or row >= grid.rows-2 or col >= grid.columns-2: continue
					cells[2 * (row * fine.columns + col)] = true
	# Keep the same four sub-cells as the collision lattice, even if
	# only one midpoint moved. Untouched outer edges remain straight.
	for c: int in cells:
		for index: int in [c+1, c+fine.columns, c+fine.columns+1, c+fine.columns+2, c+2*fine.columns+1]:
			if splits.has(index): continue
			splits[index] = field.surface(fine.x0 + (index % fine.columns) * fine.step_x,
				fine.z0 - floorf(float(index) / fine.columns) * fine.step_z)
	_indices(field, grid, mesh, splits, cells)

static func _indices(field: WorldField, grid: TerrainGrid, mesh: SurfaceTool, splits: Dictionary, cells: Dictionary) -> void:
	var fine := grid.refined
	var nx := grid.columns - 2
	var next := nx * (grid.rows - 2)
	for index: int in splits:
		var sample: Dictionary = splits[index]
		var p := Vector2(fine.x0 + (index % fine.columns) * fine.step_x, fine.z0 - floorf(float(index) / fine.columns) * fine.step_z)
		var h := fine.heights
		var normal := Vector3((h[index-1] - h[index+1]) / fine.step_x, 2.0,
			(h[index+fine.columns] - h[index-fine.columns]) / fine.step_z).normalized()
		var ground := field.soil_at(p, sample.biome)
		var color := field.ground_tint(p, sample, Vector2(normal.x, normal.z).length() / normal.y, ground)
		color.a = sample.track
		mesh.set_normal(normal)
		mesh.set_color(color)
		mesh.set_custom(0, sample.road.get("edges", Color(12, 12, 12, 0)))
		mesh.set_custom(1, field.track_data(p, sample))
		mesh.set_custom(2, ground.channels() if not is_finite(float(sample.water_height)) else Color(0, 0, 0, 0))
		mesh.set_uv(Vector2(sample.gravel, sample.river_bank))
		mesh.set_uv2(field.surface_weights(sample))
		mesh.add_vertex(Vector3(p.x, h[index], p.y))
		splits[index] = next
		next += 1
	for j in grid.rows - 3:
		for i in nx - 1:
			var a := j * nx + i
			var b := a + nx
			var c := 2 * ((j+1) * fine.columns + i+1)
			if not cells.has(c):
				for v in [a, b, b+1, a, b+1, a+1]: mesh.add_index(v)
				continue
			var left: int = splits[c+fine.columns]
			var right: int = splits[c+fine.columns+2]
			var mid: int = splits[c+fine.columns+1]
			var top: int = splits[c+1]
			var bottom: int = splits[c+fine.columns*2+1]
			for v in [a, left, mid, a, mid, top, top, mid, right, top, right, a+1,
					left, b, bottom, left, bottom, mid, mid, bottom, b+1, mid, b+1, right]:
				mesh.add_index(v)
