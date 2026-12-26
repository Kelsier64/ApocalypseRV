extends SceneTree
## Contract checks for the open preview. The production highway has its own digest.
const Wait := preload("res://tests/support/test_wait.gd")
const GridPreview := preload("res://tests/playgrounds/grid_streaming_playground.gd")
const Preview := preload("res://tests/playgrounds/grid_streaming_playground.tscn")
const Programmes := preload("res://tests/support/signal_programme_contracts.gd")
var failures: Array[String] = []

func _init() -> void:
	run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and not message in failures: failures.append(message)

func run() -> void:
	for seed_value in [42, 913, 1701]: _regions(seed_value)
	_bounds()
	_trail_edits()
	_survey_bearings()
	_survey_visibility()
	Programmes.verify(check)
	_continuity()
	_rebuild()
	_seams()
	_check_cutout_sightline()
	await _understory()
	await _drive(GridPreview.OPEN_START)
	if "--motion" in OS.get_cmdline_user_args():
		await _drive(Vector2(-60075, 60075))
		await _drive(Vector2(-180075, -180075))
	await _pursuit()
	await _precision()
	for failure in failures: push_error("FAIL: " + failure)
	if failures.is_empty(): print("PASS: open terrain, relay reservations, water, cache, seams, driving and distant physics")
	quit(0 if failures.is_empty() else 1)

func _regions(seed_value: int) -> void:
	var profile := WorldProfile.new()
	if seed_value == 913:
		profile.relay_group_side += 1
		profile.region_size += 300
	var world := WorldField.new(seed_value, profile)
	var planner := world.regions
	var side := profile.relay_group_side
	var kinds := {}
	var access := {}
	var mega := POIConfig.definition(&"modular_megashelter").site_bounds
	var extent := Vector2(maxf(absf(mega.position.x), absf(mega.end.x)), maxf(absf(mega.position.z), absf(mega.end.z)))
	check(extent.length() < RegionPlanner.RELAY_RADIUS, "Station and its apron fit at every heading")
	for group_x in range(-3, 3):
		for group_y in range(-3, 3):
			var first := Vector2i(group_x, group_y) * side
			var slots := 0
			for x in side:
				for y in side:
					var key := first + Vector2i(x, y)
					var plan := planner.plan(key)
					kinds[planner.blend(planner.center(key)).dominant()] = true
					access[plan.access] = true
					check(planner.at(planner.center(key)) == key, "Signed region round trip")
					if not plan.relay: continue
					slots += 1
					check(key != Vector2i.ZERO and plan.access != RegionPlanner.Access.WILDERNESS, "Only accessible regions have relays")
					for t in 11:
						var center := plan.station.lerp(plan.outpost, t / 10.0)
						var radius := RegionPlanner.CORRIDOR_RADIUS
						if t == 0: radius = RegionPlanner.RELAY_RADIUS
						if t == 10: radius = RegionPlanner.OUTPOST_RADIUS
						for angle in 8:
							var point := center + Vector2.from_angle(TAU * angle / 8.0) * (radius - 0.1)
							var sample := world.surface(point.x, point.y)
							check(planner.at(point) == key and sample.reserved and not is_finite(sample.water_height), "Dry reserved corridor stays local")
							# Sand may bank against a relay's walls and dust the ground around its court.
							var relay := world.grounds_near(point)
							var dust := 0.0 if relay == null else 0.3 if relay.wall(relay.local(point)) > 12.0 else 4.5
							check(sample.height > plan.grade - 0.001 and sample.height < plan.grade + 0.001 + dust, "Fallback connection has zero grade across its full width")
			check(slots == 1, "Exactly one station reservation per group")
	check(kinds.size() == TerrainLandforms.KINDS.size() and access.size() == RegionPlanner.Access.size(), "Varied terrain and access")
	check(planner.peak_count == RegionPlanner.CACHE_LIMIT, "Planner evicts old regions")

func _bounds() -> void:
	var profile := WorldProfile.new()
	profile.wilderness_share = NAN
	check(not profile.validation_error().is_empty(), "Reject non-finite road probabilities")
	profile.wilderness_share = 1.0
	var planner := RegionPlanner.new(42, profile)
	for x in range(-5, 5):
		for y in range(-5, 5):
			var key := Vector2i(x, y)
			var region := planner.plan(key)
			check((region.access == RegionPlanner.Access.WILDERNESS) == (not region.relay and key != Vector2i.ZERO),
				"Even total wilderness keeps the opening and required local connections")
	check(PlaygroundControls.valid_coordinate("-25.75") and not PlaygroundControls.valid_coordinate("42m")
		and not PlaygroundControls.valid_coordinate("1e99"), "Preview accepts only finite, bounded coordinates")

func _continuity() -> void:
	# Colour changes over equal distances should not cluster at planning edges.
	for value in [42, 137]:
		var field := WorldField.new(value)
		var size := field.regions.profile.region_size
		var changes := Vector2.ZERO
		var counts := Vector2.ZERO
		for axis: Vector2 in [Vector2.RIGHT, Vector2.DOWN]:
			var across := axis * 100.0
			for k in range(-6, 7):
				var group := absi(k) % 2
				for i in range(-40, 41):
					var p := axis * (k * size * 0.5) + axis.orthogonal() * i * 97.0
					var a := field.terrain(p - across)
					var b := field.terrain(p + across)
					if is_finite(a.water_height) or is_finite(b.water_height): continue
					var delta := field.ground_tint(p - across, a, 0.0) - field.ground_tint(p + across, b, 0.0)
					changes[group] += Vector3(delta.r, delta.g, delta.b).length()
					counts[group] += 1
		var mean := changes / counts
		print("OPEN_TINT seed=", value, " interior=", mean.x, " boundary=", mean.y)
		check(mean.x > 0 and mean.y < mean.x * 1.4, "No concentration of soil changes at regional boundaries")
		var profile := WorldProfile.new()
		profile.region_size += 300
		var other := RegionPlanner.new(value, profile)
		for i in range(-80, 81):
			var p := Vector2(i * 131, i * -79)
			var mix := field.regions.blend(p)
			var shifted := other.blend(p)
			check(mix.kinds == shifted.kinds and mix.weights == shifted.weights, "Access grid cannot move mountain ranges")
			check(mix.weights[mix.weights.min_axis_index()] >= 0 and is_equal_approx(mix.weights.dot(Vector4.ONE), 1.0),
				"Landform weights form a convex blend")
	var planner := RegionPlanner.new(42, WorldProfile.new())
	var marks := GridPreview.BOOKMARKS
	for name in ["Basin", "Ridge", "Cliffs", "Wetland", "Canyon"]:
		var kind := planner.blend(marks[name]).dominant()
		check(TerrainLandforms.KINDS[kind] == name.to_lower().trim_suffix("s"), "Preview bookmark matches " + name)

func _rebuild() -> void:
	var world := WorldField.new(42)
	var points: Array[Vector2] = []
	var expected: Array[Array] = []
	for i in range(-80, 81):
		var p := Vector2(i * 2411.0, i * -2047.0)
		points.append(p)
		expected.append(_fingerprint(world, p))
	var direct := WorldField.new(42)
	direct.terrain(points.back())
	check(direct.regions.misses <= 9, "Raw relief stays within one ring")
	check(_fingerprint(direct, points.back()) == expected.back(), "Direct lookup matches traversal")
	# A tile can touch a neighbour's foundation. Its contenders read one
	# adjacent ring of raw candidates. Relief itself is coordinate based.
	var origin := direct.regions.at(points.back())
	var ring := 0
	for key: Vector2i in direct.regions.cache:
		var delta := (key - origin).abs()
		ring = maxi(ring, maxi(delta.x, delta.y))
	print("SITE_COLD regions=", direct.regions.misses, " ring=", ring, " contenders=", direct.locations.peak_reads)
	check(ring <= 3 and direct.regions.misses <= 49 and direct.locations.peak_ring <= 1
		and direct.locations.peak_reads <= 9, "Site planning and relief use bounded independent rings")
	for i in range(points.size() - 1, -1, -1):
		check(_fingerprint(world, points[i]) == expected[i], "Reverse traversal after eviction")
	check(_fingerprint(WorldField.new(913), points[1]) != expected[1], "Seed changes the landscape")
	var ponds := 0
	var pads := 0
	for row in range(-10, 11):
		for x in range(-10, 11):
			var key := Vector2i(x, row)
			var plan := world.details(key)
			if plan.is_empty(): continue
			check(world.tiles.rect(key, world.profile).encloses(plan.rect), "Feature grading has one owner")
			for pond: Dictionary in plan.ponds:
				ponds += 1
				check(is_finite(world.surface(pond.x, pond.z).water_height), "Pond has visible water")
			for pad: Dictionary in plan.pads:
				pads += 1
				check(world.surface(pad.x, pad.z).occupied, "Trace excludes vegetation")
	check(ponds > 0 and pads > 0, "Ground features populate signed tiles")

func _fingerprint(world: WorldField, point: Vector2) -> Array:
	var sample := world.surface(point.x, point.y)
	var plan := world.regions.plan(world.regions.at(point))
	return [world.ground_tint(point, sample, 0.0), plan.access, plan.relay, plan.station, plan.outpost, plan.grade, sample.height,
		sample.reserved, sample.water_height, sample.mix.weights, sample.mix.kinds, world.surface_weights(sample)]

func _seams() -> void:
	var world := WorldField.new(42)
	var tiles := world.tiles
	var key := tiles.at(Vector3(-185, 0, -320), world.profile)
	var plan := ChunkGenerator.plan(world, key)
	check(not plan.water.is_empty() and not plan.deep.is_empty(), "Deep river creates water and navigation exclusions")
	var grid: TerrainGrid = plan.grid
	var current: Array = plan.arrays
	var n := grid.columns - 2
	var compared := 0
	for index in range(0, current[Mesh.ARRAY_VERTEX].size(), 31):
		var vertex: Vector3 = current[Mesh.ARRAY_VERTEX][index]
		var normal: Vector3 = current[Mesh.ARRAY_NORMAL][index]
		var sample := world.surface(vertex.x, vertex.z)
		if is_finite(sample.water_height): continue
		var slope := Vector2(normal.x, normal.z).length() / normal.y
		var tint := world.ground_tint(Vector2(vertex.x, vertex.z), sample, slope)
		var actual: Color = current[Mesh.ARRAY_COLOR][index]
		check(actual.is_equal_approx(tint), "Mesh uses the same terrain tint as the map")
		compared += 1
	check(compared > 0, "Dry bank has comparable terrain colours")
	for step in tiles.neighbours(Vector2i.ZERO):
		var next := key + step
		var neighbour := WorldField.new(world.world_seed)
		var other := ChunkGenerator.plan(neighbour, next)
		check(world.trees(next) == neighbour.trees(next), "Halo and resident tree plans agree at %s" % next)
		for axis in n:
			var ix := n-1 if step.x > 0 else (0 if step.x < 0 else axis)
			var iz := n-1 if step.y > 0 else (0 if step.y < 0 else axis)
			var a := iz*n + ix
			var b := a - (step.x + step.y*n) * (n-1)
			for channel in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
				check(current[channel][a] == other.arrays[channel][b], "Matching surface at %s channel %d" % [step, channel])
			if step.x and step.y: break
	var rebuild := ChunkGenerator.plan(WorldField.new(42), key)
	check(plan.scatter == rebuild.scatter and plan.deep == rebuild.deep, "Rebuild reproduces scatter and water")
	var props := 0
	for placements: Array in plan.scatter.values():
		for item: Dictionary in placements:
			var p: Vector3 = item.pose.origin
			props += 1
			check(tiles.at(p, world.profile) == key, "Scatter remains on its own tile")
	check(props > 0, "Scenery is present")

func _check_cutout_sightline() -> void:
	const Sight := preload("res://tests/support/terrain_sightlines.gd")
	var mask := Image.create(2, 1, false, Image.FORMAT_RGBA8)
	mask.set_pixel(0, 0, Color.TRANSPARENT)
	mask.set_pixel(1, 0, Color.WHITE)
	var faces := TriangleMesh.new()
	var vertices := PackedVector3Array()
	var uv := PackedVector2Array()
	for depth in [-1.0, -2.0]:
		vertices.append_array([Vector3(-1, -1, depth), Vector3(1, -1, depth), Vector3(0, 1, depth)])
		for corner in 3: uv.append(Vector2(0.25 if depth == -1.0 else 0.75, 0.5))
	faces.create_from_faces(vertices)
	var ends := PackedVector3Array()
	var distances: Array[float] = []
	for ray in Sight.RAYS:
		ends.append(Vector3.FORWARD * 3.0)
		distances.append(3.0)
	var surface := {"vertices": vertices, "uv": uv, "image": mask, "cutout": 0.5}
	Sight._trace(faces, Transform3D.IDENTITY, AABB(Vector3(-1, -1, -2), Vector3(2, 2, 1)),
		Vector3.ZERO, ends, distances, surface)
	check(is_equal_approx(distances[0], 2.0), "A ray passes through a transparent leaf gap to the next opaque surface")

func _understory() -> void:
	var world := WorldField.new(42)
	var basin: Vector2 = GridPreview.BOOKMARKS.Basin
	var key := world.tiles.at(Vector3(basin.x, 0, basin.y), world.profile)
	var plan := ChunkGenerator.plan(world, key)
	var rebuilt := ChunkGenerator.plan(WorldField.new(42), key)
	var brush: Array[Transform3D] = plan.brush
	check(brush == rebuilt.brush and brush.size() > 1, "Repeatable forest understory")
	if brush.size() < 2: return
	var grid: TerrainGrid = plan.grid
	for pose in brush:
		var p := pose.origin
		check(world.tiles.at(p, world.profile) == key and grid.probe(p.x, p.z)
			and not grid.reserved and not grid.wet and is_equal_approx(grid.height, p.y), "Brush roots on dry, unclaimed ground")
	var id := TreeImpact.shrub_id(key, 0)
	world.destroyed_trees[id] = true
	var chunk := ChunkGenerator.new()
	chunk.key = key
	chunk.field = world
	root.add_child(chunk)
	await ForestScenery.build_brush(chunk, brush, false)
	var body := chunk.get_node("ForestShrubs") as ForestTrunks
	check(body.is_shrub and body.collision_layer == TreeImpact.SHRUB_LAYER and body.get_child_count() == brush.size() - 1,
		"Rebuilt brush uses the breakable layer and drops a destroyed stem")
	check(not body.visuals.has(brush[0].origin) and body.visuals.has(brush[1].origin), "Only destroyed foliage disappears")
	for shape in body.get_children():
		var point: Vector3 = shape.get_meta("tree_point")
		var same_id := TreeImpact.shrub_id(key, shape.get_index() + 1)
		check(shape.get_meta("tree_id") == same_id and body.visuals.has(point), "Brush collisions retain their matching visual and ID")
	check(TreeImpact.valid_ledger({TreeImpact.shrub_id(key, brush.size() - 1): true}), "Brush IDs fit the ledger")
	chunk.queue_free()
	await process_frame

func _survey_bearings() -> void:
	var survey := SignalSurvey.new()
	survey.azimuth = 355
	var site := {"id": "anonymous", "point": Vector2(15, -300), "frequency": 10435}
	var other := {"id": "outside", "point": Vector2(0, 300), "frequency": 10472}
	var frame := survey.sample([site, other], Vector2.ZERO, PI, "first")
	check(frame.rays.is_empty() and frame.regions.is_empty() and frame.entries.is_empty() and not frame.can_log,
		"A peak reveals no bearings before lock")
	survey.frequency = site.frequency + SignalSurvey.LOCK_TOLERANCE + 1
	var near := survey.sample([site], Vector2.ZERO, 0, "near")
	check(near.spectrum == frame.spectrum and near.quality > frame.quality and not near.locked and not survey.log_bearing(),
		"Fine tuning clarifies the waveform without moving peaks or leaking a bearing")
	survey.frequency = site.frequency + SignalSurvey.LOCK_TOLERANCE
	frame = survey.sample([site], Vector2.ZERO, 0.0, "second")
	check(frame.rays.size() == 1 and frame.fixes.is_empty(), "Turning in place leaves the sector and range uncertainty intact")
	survey.frequency = other.frequency
	check(survey.sample([site], Vector2.RIGHT * 100, 0, "wrong").rays.is_empty(), "Tuning excludes the other frequency")
	survey.frequency = site.frequency
	frame = survey.sample([site], Vector2.ZERO, 0, "select")
	check(frame.locked and frame.quality == 1 and frame.fixes.is_empty() and frame.regions.is_empty(), "Lock alone never logs a bearing")
	survey.frequency += 1
	check(not survey.log_bearing(), "Even a one-digit retune invalidates the candidate")
	survey.frequency = site.frequency
	frame = survey.sample([site], Vector2.ZERO, 0, "fresh")
	var wide: float = frame.rays[0].spread
	survey.width *= 0.5
	check(not survey.log_bearing(), "Tuning invalidates the previous sample")
	frame = survey.sample([site], Vector2.ZERO, 0, "narrow")
	check(frame.rays[0].spread < wide and survey.log_bearing(), "An isolated narrow bearing can be logged")
	frame = survey.sample([site], Vector2.ZERO, PI, "turn")
	check(not survey.log_bearing() and frame.regions.size() == 1 and frame.fixes.is_empty(), "Repeated readings at the same station give no fix")
	check(frame.entries.size() == 1 and frame.entries[0].frequency == site.frequency and frame.entries[0].count == 1, "Bearing log stores the carrier")
	var first := frame
	var inline: Vector2 = site.point.normalized() * SignalSurvey.MIN_BASELINE * 2
	frame = survey.sample([site], inline, 0, "inline")
	check(not survey.log_bearing(), "Driving directly toward the source gives no cross bearing")
	var cross := Vector2.RIGHT * 180
	survey.azimuth = 330
	frame = survey.sample([site], cross, 0, "third")
	check(frame.fixes.is_empty() and frame.can_log and survey.log_bearing(), "The cross bearing requires the operator to log it")
	frame = survey.sample([site], cross, 0, "live")
	check(frame.fixes.size() == 1 and frame.fixes[0].point.distance_to(site.point) <= frame.fixes[0].radius and frame.fixes[0].radius <= SignalSurvey.FIX_RADIUS, "Overlapping angular bins resolve an approximate fix")
	check(first.regions[0].count == 1 and frame.regions.is_empty() and not frame.can_log, "A resolved search retires only the live area")
	check(frame.log_count == 2 and frame.entries.size() == 1 and frame.entries[0].point.is_finite() and first.entries[0].count == 1,
		"Cross bearings update a single recall row and preserve earlier snapshots")
	var old := frame
	survey.chart.mark(Vector2.RIGHT)
	survey.azimuth = 180
	frame = survey.sample([site], cross, 0, "fourth")
	check(frame.rays.is_empty() and not frame.fixes.is_empty() and frame.fixes[0].stamp == "third" and old.marks.is_empty(), "Turning away preserves the last measurement and immutable frames")
	var far := {"id": "weak", "point": Vector2.DOWN * SignalSurvey.RANGE * 0.8, "frequency": site.frequency}
	survey.gain = 0
	check(survey.sample([far], Vector2.ZERO, 0, "low").rays.is_empty(), "Low gain hides weak sources")
	survey.gain = 100
	check(survey.sample([far], Vector2.ZERO, 0, "high").rays.size() == 1, "Increasing gain reveals weak sources")
	frame = survey.sample([far, {"id": "same", "point": far.point, "frequency": far.frequency}], Vector2.ZERO, 0, "mixed")
	check(not frame.can_log and frame.rays.is_empty() and not frame.locked, "Overlapping carriers require angular separation")
	var strong := {"id": "near", "point": Vector2.DOWN * 200, "frequency": far.frequency}
	frame = survey.sample([strong], Vector2.ZERO, 0, "hot")
	check(frame.rays.is_empty() and not frame.locked and not survey.log_bearing(), "High gain overloads strong signals")
	var beacon := {"id": "relay", "point": Vector2.DOWN * SignalSurvey.RANGE * 1.5, "frequency": far.frequency}
	check(survey.sample([beacon], Vector2.ZERO, 0, "beacon").heard.is_empty(), "A beacon ends at the ordinary range")
	beacon.range = SignalSurvey.BROADCAST_RANGE
	frame = survey.sample([beacon], Vector2.ZERO, 0, "broadcast")
	check(frame.locked and frame.heard == beacon.id, "A station on the air is heard past the ordinary range")
	check(survey.log_bearing() and Geometry2D.is_point_in_polygon(beacon.point, survey._regions[beacon.id].area), "Its logged bearing reaches out to the station")
	survey.azimuth += 180
	var away := survey.sample([beacon], Vector2.ZERO, 0, "away")
	check(away.heard.is_empty() and away.followed == beacon.id and not away.can_log and not survey.log_bearing(),
		"An antenna turned away keeps listening to the locked signal without logging it")
	var rival := beacon.duplicate()
	rival.id = "rival"
	rival.point = -beacon.point
	frame = survey.sample([rival, beacon], Vector2.ZERO, 0, "rival")
	check(frame.heard == rival.id and frame.followed == beacon.id, "Another signal on the frequency does not take over")
	var beyond: Vector2 = beacon.point * (1.0 + 2.0 * SignalSurvey.BROADCAST_RANGE / beacon.point.length())
	check(survey.sample([beacon], beyond, 0, "gone").followed.is_empty(), "Leaving its range drops the signal")
	check(survey.sample([beacon], Vector2.ZERO, 0, "back").followed.is_empty(), "A dropped signal needs another lock")
	var close: Vector2 = beacon.point - Vector2(0, SignalSurvey.NEAR_STATION * 0.5).rotated(PI * 0.5)
	beacon.relay = true
	survey.gain = 100.0
	frame = survey.sample([beacon], close, 0, "near")
	check(frame.followed == beacon.id and not frame.can_log, "A nearby relay is heard without a lock or an aimed sector, even at full gain")
	survey.frequency += SignalSurvey.COARSE
	check(survey.sample([beacon], close, 0, "retuned").followed.is_empty(), "Retuning drops the signal")
	survey.frequency -= SignalSurvey.COARSE
	beacon.erase("relay")
	survey.azimuth -= 180
	survey.gain = SignalSurvey.new().gain
	frame = survey.sample([strong], Vector2.ZERO, 0, "clear")
	check(frame.locked and frame.can_log, "Lower gain restores a usable bearing")
	_survey_overlap()
	_survey_refine()

func _survey_refine() -> void:
	var survey := SignalSurvey.new()
	survey.frequency = 10663
	survey.azimuth = 0
	survey.width = 30
	var site := {"id": "refine", "point": Vector2.UP * 500, "frequency": survey.frequency}
	survey.sample([site], Vector2.ZERO, 0, "first")
	check(survey.log_bearing(), "First reading starts a search")
	survey.azimuth = 345
	survey.sample([site], Vector2.RIGHT * 150, 0, "second")
	check(survey.log_bearing(), "The second view estimates a position")
	var old := survey.sample([site], Vector2.RIGHT * 150, 0, "pause")
	if old.fixes.is_empty():
		check(false, "Two narrow views should give an approximate fix")
		return
	survey.azimuth = 90
	var side: Vector2 = site.point + Vector2.LEFT * 250
	survey.sample([site], side, 0, "third")
	check(survey.log_bearing(), "A better angle can refine an estimated fix")
	var frame := survey.sample([site], side, 0, "after")
	check(frame.fixes[0].radius < old.fixes[0].radius and frame.fixes[0].point.distance_to(site.point) <= frame.fixes[0].radius, "The smaller circle still covers the unknown site")
	check(frame.fixes[0].stamp == "third" and old.fixes[0].stamp == "second", "Further surveying leaves frozen records untouched")

func _survey_overlap() -> void:
	var survey := SignalSurvey.new()
	survey.frequency = 10663
	survey.azimuth = 0
	survey.width = 120
	var site := {"id": "far", "point": Vector2.UP * 1000, "frequency": survey.frequency}
	survey.sample([site], Vector2.ZERO, 0, "first")
	check(survey.log_bearing(), "The first coarse reading leaves a search area")
	var cross := Vector2.RIGHT * 300
	survey.sample([site], cross, 0, "second")
	check(survey.log_bearing(), "Change of angle accepts a second coarse reading")
	var frame := survey.sample([site], cross, 0, "check")
	check(frame.fixes.is_empty() and frame.regions.size() == 1 and frame.regions[0].count == 2 and Geometry2D.is_point_in_polygon(site.point, frame.regions[0].area), "A broad overlap retains the actual target without giving it away")
	survey.azimuth = 90
	survey.width = 30
	for origin in [Vector2(-400, -1000), Vector2(0, -600)]:
		survey.sample([site], origin, 0, "refine")
		check(survey.log_bearing(), "A precise view refines the area")
		if not survey.fixes.is_empty(): break
		survey.azimuth = 0
	check(survey.fixes.size() == 1, "Additional narrow bearings resolve the search")

func _survey_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

func _trail_edits() -> void:
	var chart := SignalSurvey.Chart.new()
	for i in chart.TRAIL_LIMIT: chart.record_position(Vector2.RIGHT * i * 8, i % 2 == 0)
	var old := {}
	chart.publish(old)
	var point := Vector2.RIGHT * 84
	check(chart.erase_trail(point, point, 2.0, true), "A stationary brush hits the interior of an edge")
	check(chart.surface[11] == chart.Surface.GAP and old.surface[11] == chart.Surface.DIRT, "Older maps retain erased edges")
	chart.erase_trail(Vector2(98, -30), Vector2(98, 30), 2.0, false)
	check(chart.surface[13] == chart.Surface.GAP, "Fast brush movement cannot skip a narrow crossing")
	chart.record_position(chart.trail[-1] + Vector2.RIGHT * 8, true)
	check(chart.surface[10] == chart.Surface.GAP and chart.surface[12] == chart.Surface.GAP, "Recording another edge preserves gaps")
	check(chart.undo() and not chart.undo() and chart.surface[10] == chart.Surface.DIRT
		and chart.surface[12] == chart.Surface.DIRT and chart.surface[-1] == chart.Surface.ROAD,
		"One undo restores a stroke after history rolls over without removing new travel")
	var route := PackedVector2Array([Vector2.ZERO, Vector2(30, 0), Vector2(30, 0), Vector2(30, 40), Vector2(90, 0), Vector2(90, 10)])
	check(is_equal_approx(chart.route_length(route, Vector2(30, 40)), 70.0) and is_equal_approx(chart.route_length(route, Vector2(90, 0)), 10.0)
		and chart.route_length(route, Vector2(5, 5)) == 0.0, "Line length follows connected segments only")
	check(chart.distance_text(84.4) == "84 m" and chart.distance_text(1420.0) == "1.42 km", "Line lengths switch to kilometres")

func _survey_notes(panel: Node, antenna: SurveyAntenna) -> void:
	var map: Control = panel.display
	var chart := antenna.survey.chart
	var a: Vector2 = map.center + Vector2(55, -70)
	var b := a + Vector2(90, 0)
	var c := b + Vector2(0, 90)
	var before: Dictionary = map.frame
	_survey_click(map, a)
	_survey_click(map, a + Vector2(3, 1))
	check(map.drawing and chart.marks.size() == 1 and map.anchor == chart.marks[0], "Clicking a pin starts a line there without adding a pin")
	_survey_click(map, b)
	_survey_click(map, c)
	_survey_click(map, c + Vector2(1, 2))
	check(not map.anchor.is_finite() and not map.drawing and chart.lines.size() == 4 and chart.marks.size() == 1
		and chart.lines[0] == chart.marks[0] and chart.lines[1] == chart.lines[2]
		and chart.lines[3].is_equal_approx(map.to_world(c)), "Clicks chain segments and clicking the last point finishes the line")
	check(before.lines.is_empty() and map.frame.lines == chart.lines and panel.tablet.screen.frame.lines == chart.lines
		and before.azimuth == map.frame.azimuth, "Edits update both views immediately without turning the sector or changing old snapshots")
	_survey_click(map, a, MOUSE_BUTTON_RIGHT)
	check(chart.marks.is_empty() and chart.lines.size() == 4, "Right click prioritizes the pin over its line")
	_survey_click(map, b.lerp(c, 0.5), MOUSE_BUTTON_RIGHT)
	check(chart.lines.size() == 2 and not panel._closing, "Right click removes just one segment and keeps the panel open")
	var undo := InputEventKey.new()
	undo.keycode = KEY_Z
	undo.ctrl_pressed = true
	undo.pressed = true
	root.push_input(undo, true)
	check(chart.lines.size() == 4, "Ctrl+Z restores a deleted segment")
	for i in 14: chart.record_position(map.to_world(a.lerp(b, i / 13.0)), true)
	panel._publish_chart()
	var roads := chart.surface.count(chart.Surface.ROAD)
	var transform := map.get_global_transform_with_canvas()
	var brush := InputEventMouseButton.new()
	brush.button_index = MOUSE_BUTTON_RIGHT
	brush.pressed = true
	brush.position = transform * a
	root.push_input(brush, true)
	var move := InputEventMouseMotion.new()
	move.button_mask = MOUSE_BUTTON_MASK_RIGHT
	move.position = transform * b
	root.push_input(move, true)
	brush.pressed = false
	brush.position = move.position
	root.push_input(brush, true)
	check(chart.surface.count(chart.Surface.ROAD) < roads and chart.lines.size() == 4,
		"A right drag erases the trail under a planned line without deleting that line")
	root.push_input(undo, true)
	check(chart.surface.count(chart.Surface.ROAD) == roads, "Undo restores the complete brush stroke")
	_survey_click(map, b.lerp(c, 0.5), MOUSE_BUTTON_RIGHT)
	_survey_click(map, a.lerp(b, 0.5), MOUSE_BUTTON_RIGHT)
	check(chart.lines.is_empty(), "Both segments are individually removable")
	_survey_drawing(panel, chart)

func _survey_drawing(panel: Node, chart: SignalSurvey.Chart) -> void:
	var map: Control = panel.display
	var d: Vector2 = map.center + Vector2(-80, 40)
	var e := d + Vector2(0, 60)
	_survey_click(map, map.center + Vector2(2, 1))
	check(map.drawing and map.anchor == map.frame.origin and chart.marks.is_empty(), "Clicking the RV starts a line at its position")
	_survey_click(map, d)
	var hover := InputEventMouseMotion.new()
	hover.position = map.get_global_transform_with_canvas() * e
	root.push_input(hover, true)
	var first: float = map.frame.origin.distance_to(map.to_world(d))
	var step: float = map.to_world(d).distance_to(map.to_world(e))
	var draft: Vector2 = map.draft_lengths()
	check(is_equal_approx(draft.x, step) and is_equal_approx(draft.y, first + step), "The preview measures its segment and the whole line")
	_survey_click(map, e)
	var undo := InputEventKey.new()
	undo.keycode = KEY_Z
	undo.ctrl_pressed = true
	undo.pressed = true
	root.push_input(undo, true)
	check(map.drawing and chart.lines.size() == 2 and map.anchor.is_equal_approx(map.to_world(d)),
		"Ctrl+Z while drawing removes the last segment and keeps drawing")
	_survey_click(map, e)
	_survey_click(map, d, MOUSE_BUTTON_RIGHT)
	check(not map.drawing and chart.lines.size() == 4 and not panel._closing, "Right click finishes a line without deleting or closing")
	check(is_equal_approx(map.line_length_at(d.lerp(e, 0.5)), first + step) and map.line_length_at(d + Vector2(60, 0)) < 0,
		"Hovering a finished line measures all of its connected segments")
	_survey_click(map, d)
	_survey_key(KEY_ESCAPE)
	check(not map.drawing and not panel._closing and chart.lines.size() == 4, "Esc finishes a line from a line end without closing the panel")
	root.push_input(undo, true)
	root.push_input(undo, true)
	check(chart.lines.is_empty() and chart.marks.is_empty(), "Undo after finishing removes the drawn segments")

func _survey_click(control: Control, point: Vector2, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = control.get_global_transform_with_canvas() * point
	event.button_index = button
	event.pressed = true
	root.push_input(event, true)
	event.pressed = false
	root.push_input(event, true)

func _survey_center_snap(panel: Node) -> void:
	var map: Control = panel.display
	var scale: float = map.scale_m
	var transform := map.get_global_transform_with_canvas()
	var middle := InputEventMouseButton.new()
	middle.button_index = MOUSE_BUTTON_MIDDLE
	middle.position = transform * (map.size * 0.5)
	var press := func(held: bool):
		middle.pressed = held
		root.push_input(middle, true)
	var move := func(dx: float):
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_MIDDLE
		motion.relative = transform.basis_xform(Vector2.RIGHT * dx)
		middle.position += motion.relative
		motion.position = middle.position
		root.push_input(motion, true)
	var step: float = panel.CENTER_SNAP_PX * 0.75
	press.call(true)
	move.call(step)
	press.call(false)
	check(not map.offset.is_zero_approx(), "A small pan away from the RV stays free")
	press.call(true)
	move.call(step * 3)
	move.call(-step * 3)
	check(panel._snap_ready and not map.offset.is_zero_approx(), "Entering the center previews without snapping")
	move.call(-step * 4)
	press.call(false)
	check(not panel._snap_ready and map.offset.x > 0, "Dragging through the center cancels the preview")
	press.call(true)
	move.call(step * 2)
	_survey_key(KEY_MINUS)
	press.call(false)
	check(not panel._snap_ready and not map.offset.is_zero_approx(), "Zoom cancels a pending center snap")
	_survey_key(KEY_EQUAL)
	press.call(true)
	move.call(-step * 3)
	move.call(step * 3)
	move.call(step * 0.5)
	press.call(false)
	check(not panel._snap_ready and map.offset.is_zero_approx() and map._rim_alpha() == 1
		and map._fan_radius() == map.radius and is_equal_approx(map.scale_m, scale),
		"Releasing inside the center restores the dial at the current zoom")

func _survey_map(panel: Node, antenna: SurveyAntenna, rv: Chassis) -> void:
	var map: Control = panel.display
	var old: Dictionary = antenna.frame
	var frequency := antenna.survey.frequency
	await process_frame
	await process_frame
	check(map.is_visible_in_tree() and old.terrain.is_empty(), "Opening a map with live bearings does not reveal ground")
	var span: float = map.scale_m
	var ring: float = map._interval()
	var pixels: float = ring * map.radius / span
	_survey_key(KEY_EQUAL)
	check(map._interval() == ring and is_equal_approx(ring * map.radius / map.scale_m, pixels * panel.ZOOM_STEP),
		"Zoom moves the same metre ring with the terrain")
	var drag := InputEventMouseMotion.new()
	drag.button_mask = MOUSE_BUTTON_MASK_MIDDLE
	drag.position = map.get_global_transform_with_canvas() * map.center
	# Input deltas use viewport pixels, even when the headless viewport scales down the terminal.
	drag.relative = map.get_global_transform_with_canvas().basis_xform(Vector2.LEFT)
	root.push_input(drag, true)
	check(map._fan_radius() > map.center.distance_to(map.size), "The first pixel of pan extends aim past the far corner")
	drag.relative = map.get_global_transform_with_canvas().basis_xform(Vector2.RIGHT)
	root.push_input(drag, true)
	check(map.offset.is_zero_approx() and map._fan_radius() > map.center.length(),
		"Dragging back across the RV keeps the sector extended")
	drag.relative = map.get_global_transform_with_canvas().basis_xform(Vector2.LEFT * 30)
	root.push_input(drag, true)
	check(map.scale_m < span and is_equal_approx(map.offset.x * map.radius / map.scale_m, 30.0),
		"Middle drag moves the zoomed terrain by the requested number of dial pixels")
	check(map._rim_alpha() > 0 and map._rim_alpha() < 1, "The compass fades as the RV moves off centre")
	var partial: float = map._rim_alpha()
	_survey_key(KEY_MINUS)
	check(map._rim_alpha() == partial, "Zoom leaves a partially faded compass unchanged")
	_survey_key(KEY_EQUAL)
	var pan: Vector2 = map.offset * 3
	var zoom: float = map.scale_m
	map.set_view(Vector2(-1, 1) * SignalSurvey.RANGE * 3, SignalSurvey.RANGE * 2)
	check(map._fan_radius() > map.center.distance_to(Vector2(0, map.size.y)),
		"Aim still reaches the far corner with the RV offscreen beyond reception range")
	map.set_view(pan, zoom)
	check(map._rim_alpha() == 0 and map._fan_radius() > map.radius, "Panning hides the rim and extends the sector")
	for i in 4: _survey_key(KEY_MINUS)
	check(map.scale_m > zoom and map.offset == pan and map._rim_alpha() == 0,
		"Zooming out after panning keeps the compass hidden")
	map.set_view(Vector2.ZERO, zoom)
	check(map._rim_alpha() == 0, "Passing back through the RV does not restore the compass")
	map.set_view(pan, zoom)
	var point := map.size * Vector2(0.25, 0.7)
	var world: Vector2 = map.to_world(point)
	_survey_click(map, point)
	check(antenna.survey.chart.marks.size() == 1 and antenna.survey.chart.marks[0].is_equal_approx(world)
		and map._project(world).is_equal_approx(point) and map.ground.project(world).is_equal_approx(point),
		"Panning and zooming preserve the alignment of terrain and geographic pins")
	_survey_key(KEY_HOME)
	check(not map.offset.is_zero_approx(), "Home no longer recenters the map")
	var before_center: float = map.scale_m
	_survey_key(KEY_H)
	check(map.scale_m == before_center, "H preserves chart zoom")
	check(map.offset.is_zero_approx() and map._rim_alpha() == 1 and map._fan_radius() == map.radius,
		"H restores the centered dial and its full rim")
	_survey_center_snap(panel)
	var charge := rv.current_power
	rv.handbrake = false
	rv.linear_velocity = Vector3.FORWARD * 2.0
	check(not antenna.start_scan() and not rv.handbrake, "A moving RV cannot scan and keeps its brake off")
	rv.linear_velocity = Vector3.ZERO
	rv.current_power = antenna.SCAN_COST - 1.0
	check(not antenna.start_scan(), "Insufficient power blocks scanning")
	rv.current_power = charge
	_survey_key(KEY_ENTER)
	check(not antenna.scanning, "Logging a stationary bearing cannot start a paid terrain scan")
	_survey_key(KEY_S)
	check(rv.handbrake, "Starting a scan sets the parking brake itself")
	check(antenna.scanning and is_equal_approx(rv.current_power, charge - antenna.SCAN_COST),
		"S bills the vehicle immediately on a successful start")
	antenna.set_enabled(false)
	check(not antenna.scanning and is_equal_approx(rv.current_power, charge - antenna.SCAN_COST),
		"Standby aborts without refunding the scan")
	rv.current_power = charge
	antenna.set_enabled(true)
	check(await Wait.until(self, func(): return panel.tablet.live and antenna.scan_blocker().is_empty(), 10000, true), "Resume after interrupting a scan")
	check(antenna.frame.terrain.is_empty(), "Cancelling before the first ring leaves no terrain")
	charge = rv.current_power
	_survey_key(KEY_S)
	check(antenna.scanning and not antenna.start_scan() and is_equal_approx(rv.current_power, charge - antenna.SCAN_COST),
		"A second start cannot charge an active scan")
	var reached := await Wait.until(self, func(): return map.frame.get("scan_radius", -1) >= antenna.Terrain.RANGE / 4.0, 10000, true)
	var mid_scan: Dictionary = map.frame
	check(reached and antenna.scanning and not mid_scan.terrain.is_empty() and old.terrain.is_empty(),
		"The live map fills before completion without modifying an older frame")
	if reached:
		var origin: Vector2 = mid_scan.scan_origin
		check(not map.ground.elevation(origin).is_empty() and is_same(map.ground.tiles, mid_scan.terrain),
			"The first observations include the RV and update the elevation readout")
		check(_survey_extent(mid_scan.terrain, origin) <= mid_scan.scan_radius, "No terrain ahead of the outward wave")
	rv.handbrake = false
	await Wait.until(self, func(): return not antenna.scanning, 1500, true)
	rv.handbrake = true
	var retained: Dictionary = antenna.frame.terrain
	check(not antenna.scanning and rv.current_power < charge - antenna.SCAN_COST * 0.9 and not retained.is_empty(),
		"Driving off stops the wave and keeps the charge and completed rings")
	rv.current_power = antenna.SCAN_COST * 1.25
	check(await Wait.until(self, func(): return antenna.scan_blocker().is_empty(), 10000, true), "Cancelled work drains")
	check(is_same(antenna.frame.terrain, retained), "Cancelled work cannot publish more rings")
	charge = rv.current_power
	var meter := {"last": rv.current_power, "paid": 0}
	var monitor := func(value: float, _capacity: float):
		if is_equal_approx(meter.last - value, antenna.SCAN_COST): meter.paid += 1
		meter.last = value
	rv.power_changed.connect(monitor)
	# A receiver refresh can land between mouse-down and mouse-up.
	panel._refresh()
	var scan: Button = panel._scan
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = scan.get_global_transform_with_canvas() * (scan.size * 0.5)
	click.pressed = true
	root.push_input(click, true)
	panel._refresh()
	click.pressed = false
	root.push_input(click, true)
	check(antenna.scanning, "A mouse click spanning a receiver refresh starts the scan")
	check(meter.paid == 1 and rv.current_power < antenna.SCAN_COST and is_same(antenna.frame.terrain, retained),
		"Mouse start charges once, preserves prior observations and needs no second fee")
	var done := await Wait.until(self, func(): return not antenna.scanning and is_same(map.frame.terrain, antenna.frame.terrain), 15000, true)
	if reached:
		check(_survey_extent(map.frame.terrain, mid_scan.scan_origin) > mid_scan.scan_radius
			and _survey_extent(mid_scan.terrain, mid_scan.scan_origin) <= mid_scan.scan_radius,
			"Later rings extend the survey while the interrupted snapshot stays frozen")
	rv.power_changed.disconnect(monitor)
	check(done and not antenna.scanning and old.terrain.is_empty(), "Completed scan only updates connected snapshots")
	check(meter.paid == 1 and rv.current_power > charge - antenna.SCAN_COST * 1.25, "The receiver pays exactly one scan fee")
	check(map.frame.frequency == frequency and map.frame.marks.size() == 1 and not map.frame.regions.is_empty(), "Mapping preserves the selected frequency, marks and search area")
	check(is_same(map.ground.tiles, map.frame.terrain), "The terrain under the dial uses the current receiver snapshot")
	_survey_click(map, map._project(world), MOUSE_BUTTON_RIGHT)
	await process_frame
	await process_frame
	check(map.is_visible_in_tree() and antenna.survey.frequency == frequency and antenna.survey.chart.marks.is_empty(), "The shared pin clears without changing the tuned frequency")

func _survey_extent(tiles: Dictionary, origin: Vector2) -> float:
	var extent := 0.0
	for block: Dictionary in tiles.values():
		for cell: Vector2i in block:
			extent = maxf(extent, origin.distance_to(Vector2(cell * SurveyAntenna.Terrain.STEP)))
	return extent

func _survey_visibility() -> void:
	var terrain := SurveyAntenna.Terrain
	var ridge := {Vector2i(-1, 0): Vector2(6, 0), Vector2i(-2, 0): Vector2(0, 0)}
	check(not terrain.visible(ridge, Vector2i.ZERO, Vector2i(-2, 0), 3.0)
		and terrain.visible(ridge, Vector2i.ZERO, Vector2i(-2, 0), 15.0), "A higher viewpoint reveals terrain behind a ridge")
	var field := WorldField.new(42)
	var roof := Vector3(0, 4, -60)
	var near: Dictionary = terrain.observe(field, roof, false)
	var cells := 0
	var roads := 0
	for tile in near:
		for cell: Vector2i in near[tile]:
			cells += 1
			if near[tile][cell].y == terrain.Cover.ROAD: roads += 1
			check(Vector2(cell * terrain.STEP).distance_to(Vector2(roof.x, roof.z)) <= terrain.NEAR,
				"Passive observations are local")
	check(roads > 0 and cells > roads, "Seed 42 records the apron approach and surrounding terrain")
	var river: Vector2 = GridPreview.BOOKMARKS.River
	var bank := Vector3(river.x, field.surface(river.x, river.y).height + 3, river.y)
	var sweep: Dictionary = terrain.observe(field, bank, true)
	var water := false
	for tile in sweep:
		for cell: Vector2i in sweep[tile]:
			if sweep[tile][cell].y == terrain.Cover.WATER: water = true
			check(river.distance_to(Vector2(cell * terrain.STEP)) <= terrain.RANGE, "No samples outside the sweep")
	check(water, "A sweep at the river charts visible water")
	var previous := {Vector2i.ZERO: {Vector2i.ZERO: Vector2(2, 0)}}
	var added := {Vector2i.ZERO: {Vector2i.ONE: Vector2(3, 0)}}
	var next: Dictionary = terrain.combine(previous, added)
	check(previous[Vector2i.ZERO].size() == 1 and next[Vector2i.ZERO].size() == 2, "New observations preserve old ground and frozen maps")
	check(is_same(terrain.combine(next, added), next), "An unchanged ring reuses the published map")
	_survey_tile_edges()

func _survey_tile_edges() -> void:
	const Ground := preload("res://props/survey_map.gd")
	var patch := Ground.Patch.new()
	var corner := Vector2i(-1, -1)
	var atlas := {corner: {corner: Vector2.ZERO}}
	patch.refresh(atlas, corner)
	check(patch.lines.is_empty(), "Unknown neighbors produce no contour")
	var high := Vector2(Ground.TIER_M, Ground.Terrain.Cover.GROUND)
	var east := corner + Vector2i.RIGHT
	var south := corner + Vector2i.DOWN
	var extended := Ground.Terrain.combine(atlas, {east: {east: high}, south: {south: high}})
	patch.refresh(extended, corner)
	check(is_same(extended[corner], atlas[corner]) and patch.lines.size() == 4,
		"New neighboring tiles complete both contours without replacing the center block")
	var revised := Ground.Terrain.combine(extended, {east: {east: Vector2.ZERO}})
	patch.refresh(revised, corner)
	check(patch.lines.size() == 2 and extended[east][east] == high,
		"Updated elevations invalidate just the affected boundary and preserve earlier observations")
	patch.refresh(atlas, corner)
	check(patch.lines.is_empty(), "Returning to a frozen map removes later contours")
	# One metre inside a tier brightens the ground, and the next tier changes its colour.
	var ground := Ground.Terrain.Cover.GROUND
	var woods := Ground.Terrain.Cover.WOODS
	var step := {Vector2i(-8, -8): Vector2(1.5, ground), Vector2i(-7, -8): Vector2(2.5, ground),
		Vector2i(-6, -8): Vector2(Ground.TIER_M + 1.5, ground),
		Vector2i(-8, -6): Vector2(0.5, woods), Vector2i(-7, -6): Vector2(Ground.TIER_M - 0.5, woods),
		Vector2i(-6, -6): Vector2(0.5, ground), Vector2i(-5, -6): Vector2(Ground.TIER_M - 0.5, ground)}
	patch.refresh({corner: step}, corner)
	var one: Color = patch.color_at(Vector2i(-8, -8))
	var two: Color = patch.color_at(Vector2i(-7, -8))
	var tier: Color = patch.color_at(Vector2i(-6, -8))
	check(two.get_luminance() > one.get_luminance(), "Each metre inside a tier brightens open ground")
	check(not is_equal_approx(tier.h, one.h), "The next 10 m tier changes the ground colour")
	var woods_span: float = patch.color_at(Vector2i(-7, -6)).get_luminance() - patch.color_at(Vector2i(-8, -6)).get_luminance()
	var ground_span: float = patch.color_at(Vector2i(-5, -6)).get_luminance() - patch.color_at(Vector2i(-6, -6)).get_luminance()
	check(woods_span > 0.0 and woods_span < ground_span, "Woods brighten with height over a narrower range than open ground")

func _survey_signal_list(panel: Node) -> void:
	var list: Button = panel._readings[0]
	var frame: PanelContainer = panel._signal_frame
	var zoom: float = panel.display.scale_m
	var original: Dictionary = panel.display.frame
	var temp := original.duplicate()
	temp.entries = []
	for i in 7:
		temp.entries.append({"frequency": SignalSurvey.MIN_FREQ + i, "angle": 0.0, "spread": 0.1, "count": 1, "point": Vector2.INF})
	panel.display.frame = temp
	panel._scroll_signals(0)
	check(frame.trailing == "01–02/07" and panel._previous.disabled and not panel._next.disabled, "The log header counts complete rows")
	var wheel := InputEventMouseButton.new()
	wheel.position = list.get_global_transform_with_canvas() * (list.size * 0.5)
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	root.push_input(wheel, true)
	wheel.pressed = false
	root.push_input(wheel, true)
	check(panel._first == 1 and frame.trailing == "02–03/07" and not panel._previous.disabled and not panel._next.disabled and panel.display.scale_m == zoom,
		"The wheel scrolls one reading without zooming the plot")
	_survey_key(KEY_PAGEDOWN)
	_survey_key(KEY_PAGEDOWN)
	check(panel._first == 5 and frame.trailing == "06–07/07" and panel._next.disabled, "Page Down stops at the last full page")
	_survey_key(KEY_PAGEUP)
	check(panel._first == 3, "Page Up moves a full log page")
	panel.display.frame = original
	panel._refresh()
	check(panel._first == 0 and frame.trailing.is_empty(), "A shorter list clears the scroll hint and offset")

func _survey_terminal(panel: Node, antenna: SurveyAntenna, rv: Chassis) -> void:
	_survey_signal_list(panel)
	var survey := antenna.survey
	var initial := survey.azimuth
	_survey_key(KEY_RIGHT)
	check(survey.azimuth == initial + panel.BEARING_STEP and panel.display.frame.azimuth == survey.azimuth,
		"The dial updates on the same keyboard step as the receiver")
	_survey_key(KEY_LEFT)
	_survey_key(KEY_DOWN)
	_survey_key(KEY_DOWN)
	var old_gain := survey.gain
	_survey_key(KEY_RIGHT)
	check(survey.azimuth == initial and survey.gain > old_gain, "Up and down select a setting independently from tuning")
	_survey_key(KEY_LEFT)
	var probe := SignalSurvey.new()
	var source := {"id": "weak", "point": Vector2.UP.rotated(deg_to_rad(probe.azimuth)) * SignalSurvey.RANGE * 0.8, "frequency": probe.frequency}
	probe.gain = 0
	var weak := probe.sample([source], Vector2.ZERO, 0, "weak")
	check(weak.spectrum.count(0.0) < weak.spectrum.size() and weak.level > 0 and not weak.locked and weak.hint.contains("gain"),
		"Weak peaks suggest gain without revealing a direction")
	var carrier := 0
	for site in antenna._sources:
		probe.frequency = site.frequency
		probe.gain = survey.gain
		if probe.sample(antenna._sources, antenna.frame.origin, 0, "test").can_log:
			carrier = site.frequency
			break
	check(carrier > 0, "The opening sector offers an isolated carrier")
	if not carrier: return
	var chart: Control = panel.spectrum
	var point := Vector2(chart._x(carrier), chart.PLOT * 0.5)
	var transform_chart := chart.get_global_transform_with_canvas()
	var press_chart := InputEventMouseButton.new()
	press_chart.button_index = MOUSE_BUTTON_LEFT
	press_chart.pressed = true
	press_chart.position = transform_chart * Vector2(chart._x(SignalSurvey.MIN_FREQ), point.y)
	root.push_input(press_chart, true)
	check(survey.frequency == SignalSurvey.MIN_FREQ, "Clicking the left edge tunes to the lower limit")
	_survey_key(KEY_DOWN)
	check(survey.frequency == SignalSurvey.MIN_FREQ, "Fine tuning stops at the lower limit")
	var drag := InputEventMouseMotion.new()
	drag.position = transform_chart * point
	drag.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(drag, true)
	press_chart.position = drag.position
	press_chart.pressed = false
	root.push_input(press_chart, true)
	check(survey.frequency == snappedi(carrier, SignalSurvey.COARSE) and not panel.display.frame.locked
		and panel.display.frame.rays.is_empty(), "Dragging to a peak coarse-tunes without giving away a bearing")
	_survey_key(KEY_ENTER)
	check(antenna.frame.entries.is_empty(), "No logging before lock")
	_survey_key(KEY_B)
	_survey_key(KEY_T)
	_survey_key(KEY_LEFT)
	_survey_key(KEY_0 + floori(carrier / 10.0) % 10)
	_survey_key(KEY_0 + carrier % 10)
	check(survey.frequency == carrier and panel.display.frame.can_log and panel.display.frame.rays.size() == 1,
		"Typing both decimal digits locks and shows the bearing immediately")
	var wheel := InputEventMouseButton.new()
	wheel.position = transform_chart * Vector2(chart._digit_x(3) + 10, chart.PLOT + 10)
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	root.push_input(wheel, true)
	wheel.pressed = false
	root.push_input(wheel, true)
	check(survey.frequency == carrier + 1, "Wheel edits the digit beneath the cursor")
	_survey_key(KEY_DOWN)
	check(survey.frequency == carrier and panel.display.frame.locked, "Arrows fine-tune one digit")
	wheel.position = transform_chart * point
	for i: int in [3, 2]:
		chart.select_digit(i)
		for pressed: bool in [true, false]:
			wheel.pressed = pressed
			root.push_input(wheel, true)
		check(chart.digit == i and survey.frequency == carrier + chart.PLACES[i], "Wheel over the plot steps the selected digit")
		_survey_key(KEY_DOWN)
	chart.select_digit(3)
	check(survey.frequency == carrier, "Arrows undo the wheel steps")
	var monitor: SurveyMonitor = panel.tablet.monitor
	check(panel.tablet.listening() and chart._audio.text == "[ Audio on ]", "The dash starts with its Audio on")
	_survey_click(chart._audio, chart._audio.size * 0.5)
	check(not panel.tablet.listening() and not monitor.playing() and not monitor.tone.playing, "Audio off mutes the whole tablet")
	_survey_click(chart._audio, chart._audio.size * 0.5)
	check(panel.tablet.listening() and monitor.tone.playing and monitor.hiss.playing, "An operated tablet plays the tuned tone and hiss")
	_survey_key(KEY_ENTER)
	check(await Wait.until(self, func(): return not panel.display.frame.regions.is_empty(), 3000, true), "Enter records an area on the tablet")
	check(not antenna.frame.can_log and antenna.frame.fixes.is_empty(), "Stationary input cannot log twice")
	await _survey_map(panel, antenna, rv)
	_survey_click(chart, point)
	check(not antenna.frame.locked and antenna.frame.entries.size() == 1 and antenna.frame.regions.is_empty(), "Coarse retuning retains the log")
	_survey_click(panel._readings[0], panel._readings[0].size * 0.5)
	check(survey.frequency == carrier and not antenna.frame.regions.is_empty(), "Log recall restores exact tuning and search area")
	var old_scale: float = panel.display.scale_m
	_survey_key(KEY_EQUAL)
	check(panel.display.scale_m < old_scale, "Zoom changes the plot scale")
	var pixel: Vector2 = panel.display.center + Vector2.RIGHT * panel.display.radius * 0.5
	_survey_click(panel.display, pixel)
	var target: Vector2 = panel.display.frame.origin + Vector2.RIGHT * panel.display.scale_m * 0.5
	check(survey.chart.marks.size() == 1 and survey.chart.marks[0].is_equal_approx(target), "The zoomed plot pins the selected position")
	_survey_click(panel.display, pixel, MOUSE_BUTTON_RIGHT)
	check(survey.chart.marks.is_empty(), "Right-clicking the pin clears it")
	_survey_notes(panel, antenna)
	_survey_key(KEY_MINUS)
	var plot: Control = panel.display
	var transform := plot.get_global_transform_with_canvas()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = transform * plot.center
	root.push_input(press, true)
	var turn := InputEventMouseMotion.new()
	turn.position = transform * (plot.center + Vector2.RIGHT * plot.radius * 0.75)
	turn.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(turn, true)
	var east: Dictionary = panel.display.frame
	check(east.azimuth == 90 and is_same(east, antenna.frame) and is_same(east, panel.spectrum._frame),
		"Drag updates the sector and reception together before releasing the button")
	turn.position = transform * (plot.center + Vector2.UP.rotated(deg_to_rad(91)) * plot.radius * 0.75)
	root.push_input(turn, true)
	check(is_same(east, panel.display.frame), "Moving within a detent reuses the sample")
	turn.position = transform * (plot.center + Vector2.UP.rotated(deg_to_rad(94)) * plot.radius * 0.75)
	root.push_input(turn, true)
	check(panel.display.frame.azimuth == 90 + panel.BEARING_STEP and east.azimuth == 90,
		"The next mouse detent matches a button step without changing the previous sample")
	turn.position = transform * (plot.center + Vector2.RIGHT * plot.radius * 0.75)
	root.push_input(turn, true)
	press.position = turn.position
	press.pressed = false
	root.push_input(press, true)
	check(survey.azimuth == 90 and survey.chart.marks.is_empty(), "Dragging east aims the dial without dropping a pin")
	var old_gear := rv.gear
	var last: Dictionary = antenna.frame
	_survey_key(KEY_R)
	_survey_key(KEY_RIGHT)
	_survey_click(chart, point)
	check(not antenna.enabled and rv.gear == old_gear, "Receiver standby cannot shift the RV")
	check(survey.frequency == carrier and not panel.display.live and is_same(last, panel.display.frame), "Standby freezes the plot and prevents tuning")
	check(not monitor.playing() and not monitor.tone.playing, "Standby stops monitoring")
	_survey_key(KEY_R)
	check(antenna.enabled, "Keyboard can restart the paired receiver")

## A programme needs exact tuning, stops for the supervisor and waits for nobody.
func _station_radio(tablet: SurveyTablet) -> void:
	var network := DispatchNetwork.new()
	network._field = WorldField.new(42)
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, DispatchNetwork.rules(), RelayDirectory.known_recipes(), "")
	var online := ""
	var dead := ""
	for i in 40:
		var id := "region:%d,0:slot:relay" % i
		network._stations.append({"id": id, "point": Vector2.ZERO, "frequency": 10437})
		if network.broadcasting(id): online = id
		else: dead = id
	var programmes := SignalProgrammes.new(42)
	var report := _tune_to(programmes, online, network, SignalSchedule.Kind.REPORT)
	programmes.clock = report.start + SurveyMonitor.FADE * 2.0
	var monitor := tablet.monitor
	var frame := {"heard": online, "quality": 1.0, "locked": true, "tone": 0}
	monitor.tune(frame, programmes, network, false, true)
	var clear := monitor.voice.volume_db
	check(monitor.voice.playing and monitor.voice.bus == SurveyMonitor.BUS and AudioServer.get_bus_index(SurveyMonitor.BUS) > 0, "A tuned station speaks through its own filter")
	check(is_equal_approx(monitor.voice.get_playback_position(), SurveyMonitor.FADE * 2.0 * SurveyMonitor.PITCH), "Tuning in halfway joins a report where it is")
	check(monitor.tone.volume_db < monitor.hiss.volume_db, "The voice replaces the tuning tone")
	var ident := SupervisorVoice.ident(SurveyMonitor.PITCH)
	check(absf(ident.size() / SurveyMonitor.PITCH - SupervisorVoice.IDENT.data.size()) < 8.0 and monitor.voice.stream.data.slice(0, ident.size()) == ident, "A report opens with the ident at its own speed")
	frame.quality = SurveyMonitor.AUDIBLE.x
	monitor.tune(frame, programmes, network, false, true)
	check(monitor.voice.volume_db < clear - 40.0, "Poor tuning buries the voice")
	frame.quality = 1.0
	monitor.tune(frame, programmes, network, true, true)
	check(not monitor.voice.playing and not monitor.playing() and not monitor.tone.playing, "The station stops while the supervisor speaks")
	programmes.clock += 3.0
	monitor.tune(frame, programmes, network, false, true)
	check(monitor.voice.playing and is_equal_approx(monitor.voice.get_playback_position(), (programmes.clock - report.start) * SurveyMonitor.PITCH), "The report went on under the supervisor")
	frame.followed = online
	frame.heard = ""
	frame.quality = 0.0
	monitor.tune(frame, programmes, network, false, true)
	check(monitor.voice.playing and is_equal_approx(monitor.voice.volume_db, clear), "A followed station stays clear with the sector turned away")
	frame.followed = ""
	frame.quality = 1.0
	frame.heard = dead
	monitor.tune(frame, programmes, network, false, true)
	check(not monitor.voice.playing and monitor.tone.playing, "A dead station has only its beacon tone")
	var steady := monitor.tone.volume_db
	monitor._process(SurveyMonitor.TONE_HOLD * 0.5)
	check(is_equal_approx(monitor.tone.volume_db, steady), "A fresh lock holds its tone")
	monitor._process(SurveyMonitor.TONE_HOLD + SurveyMonitor.TONE_FADE)
	monitor.tune(frame, programmes, network, false, true)
	check(monitor.tone.volume_db < steady - 40.0, "The lock tone fades out and stays quiet")
	frame.gain = 60.0
	monitor.tune(frame, programmes, network, false, true)
	check(is_equal_approx(monitor.tone.volume_db, steady), "Turning a dial brings the tone back")
	monitor.tune(frame, programmes, network, false, false)
	check(not monitor.playing() and not monitor.tone.playing, "A tablet put away is silent without a programme")
	frame.heard = online
	programmes.clock += 2.0
	monitor.tune(frame, programmes, network, false, false)
	check(monitor.voice.playing and not monitor.hiss.playing and not monitor.tone.playing, "A tablet put away plays only the programme")
	check(is_equal_approx(monitor.voice.get_playback_position(), (programmes.clock - report.start) * SurveyMonitor.PITCH), "Coming back to a signal finds it further on")
	_programme_turns(programmes, monitor, frame, network, dead)
	network.free()

## Moves the clock to the next segment of a kind on one signal.
func _tune_to(programmes: SignalProgrammes, id: String, network: DispatchNetwork, kind: SignalSchedule.Kind) -> SignalSchedule.Segment:
	var segment := programmes.now(id, network)
	for step in 10:
		if segment.kind == kind: break
		programmes.clock = segment.ends
		segment = programmes.now(id, network)
	check(segment.kind == kind, "%s comes round" % SignalSchedule.Kind.keys()[kind])
	return segment

func _programme_turns(programmes: SignalProgrammes, monitor: SurveyMonitor, frame: Dictionary, network: DispatchNetwork, dead: String) -> void:
	var id := "region:0,0:slot:wild0"
	programmes.publish([{"id": id, "bulletin": {"programme": SignalSchedule.Kind.MESSAGE, "topic": SignalBulletins.Topic.RULE, "lines": SignalBulletins.rule(42, id, SignalProgrammes.rules())}}])
	frame.heard = ""
	frame.followed = id
	frame.quality = 0.0
	var gap := _tune_to(programmes, id, network, SignalSchedule.Kind.GAP)
	programmes.clock = gap.start + SurveyMonitor.TAIL * 2.0
	monitor.tune(frame, programmes, network, false, false)
	check(not monitor.playing(), "Between two turns a followed signal is silent")
	programmes.clock = gap.ends
	monitor.tune(frame, programmes, network, false, false)
	check(monitor.voice.playing and monitor.voice.bus == SurveyMonitor.BAND and AudioServer.get_bus_index(SurveyMonitor.BAND) > 0, "The next turn starts by itself, through the narrow filter")
	check(monitor.voice.get_playback_position() < 0.1 and monitor.voice.volume_db < SurveyMonitor.VOICE_DB - 40.0, "It comes up from its beginning")
	var ident := SupervisorVoice.IDENT.data
	check(monitor.voice.stream.data.slice(0, ident.size()) != ident, "An ordinary signal has no ident")
	for kind: SignalSchedule.Kind in [SignalSchedule.Kind.MORSE, SignalSchedule.Kind.FAULT]:
		programmes.play(id, kind).begin(programmes.clock - SurveyMonitor.FADE * 2.0)
		monitor.tune(frame, programmes, network, false, false)
		check(monitor.voice.playing and monitor.voice.bus == SurveyMonitor.BAND, "%s sounds on the band" % SignalSchedule.Kind.keys()[kind])
	programmes.play(id, SignalSchedule.Kind.SHOW)
	monitor.tune(frame, programmes, network, false, false)
	check(not monitor.playing(), "A show without content only has its carrier")
	network.dispatch.quota.repaired[dead] = true
	check(network.broadcasting(dead) and programmes.now(dead, network) == null, "A repaired station waits for the player to step out")
	programmes.sign_on(network)
	var first := programmes.now(dead, network)
	check(first != null and first.kind == SignalSchedule.Kind.REPORT and first.start == programmes.clock, "Outside, it starts with its report")
	programmes.clock += 5.0
	programmes.sign_on(network)
	check(programmes.now(dead, network).start == first.start, "It signs on only once")

func _navigation_glass(tablet: SurveyTablet) -> void:
	var glass := tablet.screen
	var surface: QuadMesh = tablet.get_node("Visuals/Screen").mesh
	check(glass.size.aspect() > 1 and is_equal_approx(surface.size.aspect(), glass.size.aspect()),
		"The dashboard and portable use a landscape map without stretching the terrain")
	check(not glass.expanded and not glass.ground.grid_visible and is_same(glass.ground.tiles, tablet.record.frame.terrain),
		"The physical map shows the shared terrain without the terminal grid")
	var at: Vector2 = glass.frame.origin + Vector2(3, 1)
	var heading := deg_to_rad(65)
	var mark := at + Vector2.UP.rotated(heading) * 30
	glass.follow_rv(at, heading)
	var pin: Vector2 = glass._project(mark)
	var terrain: Vector2 = glass.ground.get_transform() * glass.ground.project(mark)
	check(is_equal_approx(pin.x, glass.center.x) and pin.y < glass.center.y and pin.is_equal_approx(terrain),
		"The road ahead stays above the arrow and marks follow terrain through a turn")
	check(glass.to_world(pin).distance_to(mark) < 0.001, "A heading-up pin projects back to its world position")
	for corner in [Vector2.ZERO, glass.size, Vector2(glass.size.x, 0), Vector2(0, glass.size.y)]:
		check(Rect2(Vector2.ZERO, glass.ground.size).has_point(glass.ground.get_transform().affine_inverse() * corner),
			"Rotating the terrain still covers every corner of the glass")
	glass.follow_rv(glass.frame.origin, glass.frame.heading)

func _survey_kit(stage: Node) -> void:
	var tablet := stage.rv.get_node_or_null("DashTablet") as SurveyTablet
	var antenna := stage.rv.get_node("SurveyAntenna") as SurveyAntenna
	check(tablet != null and antenna.roof_mounted() and not stage.driver.held_item_node, "Open starts hands-free with a dash display and roof receiver")
	if not tablet: return
	# The supervisor's random broadcasts would silence the tablet mid-check.
	stage.rv.get_node("DispatchSpeaker").set_enabled(false)
	var cockpit: Node3D = stage.driver.seated_in
	var eye: Vector3 = cockpit.seat_camera.global_position
	check(tablet.is_fixed and tablet.mount_support == cockpit and cockpit.to_local(tablet.global_position).x > 0 and tablet.global_basis.z.dot(tablet.global_position.direction_to(eye)) > 0.8, "The tablet faces the driver on the right of the cluster")
	check(PlacementRules.can_place(tablet, cockpit, tablet.global_transform), "The dashboard mount clears the cab colliders")
	var connected := await Wait.until(self, func(): return tablet.live, 5000, true)
	check(connected and antenna.frame.rays.is_empty() and antenna.frame.spectrum.count(0.0) < antenna.frame.spectrum.size(), "Seed 42 has anonymous peaks before tuning")
	if not connected: return
	_navigation_glass(tablet)
	check(not PlacementRules.can_place(antenna, stage.rv, antenna.global_transform), "A bare chassis cannot support the antenna")
	check(not SurveyAntenna.on_roof(antenna.mount_support, antenna.global_transform.translated_local(Vector3.DOWN)), "Underside of the roof is rejected")
	stage.rv.handbrake = false
	stage.rv.linear_velocity = Vector3.FORWARD * 2.0
	check(not tablet.open_panel(stage.driver) and not stage.rv.handbrake, "A moving driver keeps the unobstructed view")
	stage.rv.linear_velocity = Vector3.ZERO
	var event := InputEventAction.new()
	event.action = "use_held_item"
	event.pressed = true
	root.push_input(event, true)
	await physics_frame
	check(stage.driver.in_ui_mode and stage.rv.driver_controls_locked(), "Parked driver can inspect signals without leaving the seat")
	var panel: Node = stage.driver.get_node_or_null("SurveyPanel")
	check(panel != null and panel.tablet == tablet, "Empty-handed driver opens the seat display")
	if panel:
		await process_frame
		await _survey_terminal(panel, antenna, stage.rv)
		check(panel.display.expanded and panel.display.ground.grid_visible and is_zero_approx(panel.display.ground.rotation),
			"The expanded receiver keeps its north-up grid")
		check(await Wait.until(self, func(): return tablet.live and panel.display.live, 3000, true), "Restarting the receiver restores the open terminal")
		var old_gain := antenna.survey.gain
		panel.controls[5].pressed.emit()
		check(antenna.survey.gain > old_gain, "Gain buttons operate the paired receiver")
		panel.controls[4].pressed.emit()
	root.push_input(event, true)
	await physics_frame
	check(not stage.driver.in_ui_mode and stage.rv.is_player_driving, "Closing the display restores driving")
	_survey_key(KEY_1)
	await physics_frame
	var portable := stage.driver.held_item_node as SurveyTablet
	check(portable != null and portable.persistent_id != tablet.persistent_id and not is_same(portable.record, tablet.record), "Slot one contains a distinct portable display")
	if not portable: return
	stage.rv.handbrake = false
	stage.rv.linear_velocity = Vector3.FORWARD * 2.0
	check(not portable.open_panel(stage.driver) and not stage.rv.handbrake, "The portable stays closed while the RV moves")
	stage.rv.linear_velocity = Vector3.ZERO
	check(await Wait.until(self, func(): return portable.live and portable.receiver == antenna, 3000, true), "Both displays pair to the same receiver")
	tablet.refresh()
	check(tablet.listening() and not tablet.monitor.hiss.playing and not tablet.monitor.tone.playing, "A closed terminal keeps Audio on without static")
	check(not portable.listening(), "A portable starts with its Audio off")
	portable.toggle_audio()
	tablet.refresh()
	check(portable.listening() and not tablet.listening() and not tablet.monitor.playing(), "Only one tablet plays a receiver")
	_station_radio(portable)
	portable.toggle_audio()
	check(not portable.monitor.playing(), "Audio off silences the tablet")
	check(is_same(portable.record.frame.terrain, tablet.record.frame.terrain) and not portable.record.frame.terrain.is_empty(),
		"Handheld and dash share the completed map")
	_navigation_glass(portable)
	root.push_input(event, true)
	await physics_frame
	panel = stage.driver.get_node_or_null("SurveyPanel")
	check(panel != null and panel.tablet == portable, "A held tablet takes priority over the dash")
	if panel:
		var before := antenna.survey.azimuth
		_survey_key(KEY_RIGHT)
		check(await Wait.until(self, func(): return tablet.record.frame.azimuth != before and tablet.record.frame.azimuth == portable.record.frame.azimuth, 3000, true), "The dash follows tuning from the handheld")
		_survey_key(KEY_LEFT)
		_survey_key(KEY_ESCAPE)
		await physics_frame
	_survey_key(KEY_2)
	await physics_frame
	check(not stage.driver.held_item_node and tablet.live, "Stowing the portable leaves the dash live")
	var remote: SurveyTablet = load(SurveyTablet.SCENE).instantiate()
	remote.freeze = true
	stage.add_child(remote)
	remote.global_position = antenna.global_position + Vector3.UP * 2
	check(remote.pair(antenna) and remote.live, "Placed display can be paired near the roof receiver")
	var old: Dictionary = remote.record.frame
	remote.global_position += Vector3.RIGHT * (SurveyTablet.LINK + 1)
	remote.refresh()
	check(not remote.live and is_same(remote.record.frame, old) and not old.stamp.is_empty(), "Out of range freezes the last dated display")
	var frozen: Vector2 = remote.screen._project(old.origin)
	remote.screen.follow_rv(old.origin + Vector2.ONE * 10, 1.0)
	check(remote.screen._project(old.origin) == frozen and not remote.get_node("Visuals/Link").visible,
		"Disconnected glass freezes the last position and turns off the link light")
	remote.global_position = antenna.global_position + Vector3.UP * 2
	remote.refresh()
	check(remote.live, "Returning to this vehicle restores live data")
	antenna.set_enabled(false)
	remote.refresh()
	check(not remote.live and remote.record.frame == old, "Disabled antenna keeps the last frame")
	antenna.set_enabled(true)
	check(await Wait.until(self, func(): return remote.live, 3000, true), "Power restored with a new sample")
	var seat: Node3D = stage.driver.seated_in
	seat.exit_seat()
	await physics_frame
	remote.confirm_placement(stage.driver.global_transform.translated_local(Vector3(0.5, 1, 0)), stage.rv, stage.rv)
	remote.interact(stage.driver)
	check(remote.is_fixed and stage.driver.in_ui_mode, "A fixed tablet opens on foot")
	_survey_key(KEY_ESCAPE)
	await physics_frame
	check(not stage.driver.in_ui_mode, "Esc closes the fixed tablet")
	remote.queue_free()
	await physics_frame
	seat.interact_hold(stage.driver)
	check(stage.driver.seated_in == seat, "Return to the driving seat after operating the fixed display")

func _drive(destination: Vector2) -> void:
	var stage := Preview.instantiate()
	stage.destination = destination
	root.add_child(stage)
	current_scene = stage
	if not await Wait.until(self, func(): return stage.driving, 60000, true):
		check(false, "Driver is seated and ready")
		stage.queue_free()
		return
	var stream := stage.stream as WorldGenerator
	var world := stream.field as WorldField
	var rv := stage.rv as Chassis
	if destination.length() < RegionPlanner.OPENING_RADIUS:
		check(world.opening.building.origin == Vector3.ZERO and stream.outdoor_sites.has(world.opening.id), "Real shelter is active at the origin")
	else:
		check(not stream.outdoor_sites.has(world.opening.id), "A remote start skips the opening")
	check(world.surface(0, 0).height < 0, "Foundation is recessed")
	if destination == GridPreview.OPEN_START:
		await _survey_kit(stage)
		var point := rv.global_position
		point.y = world.height_at(point.x, point.z)
		check(FootstepSurface.ground(world, point) == FootstepSurface.Kind.ASPHALT
			and RVTireModel.surface(world, point) == RVTireModel.Surface.ASPHALT, "Seated driver starts on the open trunk")
	check(stream.active_chunks.all(func(entry): return not entry.node.has_node("Road")), "No highway geometry in preview")
	if destination.length() < RegionPlanner.OPENING_RADIUS:
		var eye := root.get_camera_3d().get_camera_transform()
		var view := preload("res://tests/support/terrain_sightlines.gd").measure(stream, eye)
		check(view.median_m > 0 and view.median_m < stream.visibility and view.p90_m >= view.median_m,
			"Terrain and foliage limit the view from the cab before the mist cutoff")
	for flag in ["show_tiles", "show_biomes", "show_stands"]:
		stage._show(true, flag)
		check(stream.active_chunks.all(func(entry): return entry.node.get_node("Ground").material_overlay != null), "Boundary view %s covers all active squares" % flag)
		stage._show(false, flag)
	check(stream.active_chunks.all(func(entry): return entry.node.get_node("Ground").material_overlay == null), "Boundary views turn off")
	var receiver := rv.get_node("SurveyAntenna") as SurveyAntenna
	if destination == GridPreview.OPEN_START:
		# The parked sweep already covers the drive. Start with unknown terrain
		# so this checks passive discovery, not allocation of a new dictionary.
		receiver._atlas = {}
		check(await Wait.until(self, func(): return not receiver.frame.is_empty() and receiver.frame.terrain.is_empty(), 5000, true),
			"The closed displays start the passive drive with no charted terrain")
	var start := rv.global_position
	rv.allow_test_controls = true
	rv.handbrake = false
	rv.set_gear(1)
	rv.control_override = {"throttle": 1.0}
	var previous := start
	var errors: Array[float] = []
	var stalled := 0
	for i in Engine.physics_ticks_per_second * 6:
		await physics_frame
		var step := rv.global_position.z - previous.z
		var speed := rv.linear_velocity.z
		if step == 0.0 and absf(speed) > 0.1: stalled += 1
		errors.append(absf(step - speed / Engine.physics_ticks_per_second))
		previous = rv.global_position
	errors.sort()
	print("OPEN_DRIVE start=", start, " end=", rv.global_position, " stalled_ticks=", stalled,
		" p95_step_error_mm=", errors[ceili(errors.size() * 0.95) - 1] * 1000.0)
	check(rv.global_position.z < start.z - 5 and rv.global_basis.y.y > 0.9, "Production RV leaves the apron under power")
	rv.handbrake = true
	rv.control_override.clear()
	if destination == GridPreview.OPEN_START:
		check(await Wait.until(self, func(): return not receiver.frame.get("terrain", {}).is_empty(), 5000, true),
			"Driving records nearby terrain with both terminals closed")
	check(await Wait.generator_idle(self, stream), "Navigation after driving")
	stage.queue_free()
	await process_frame

# The candidate is scripted. Its ground, both maps and the pursuit path
# come from the real seeded basin, including trees and boulders.
class BasinFog extends WorldGenerator:
	const SPAWN := Vector3(-1055, 0, 32)
	var fog := false

	func _giant_weather_allows_spawn() -> bool:
		return fog

	func _giant_plan_for_key(key: Vector2i) -> Dictionary:
		if key != layout.at(SPAWN, profile) or Vector2i(99, 99) in generated_giant_segments: return {}
		# Test several points beside the same seam. Terrain and tree cover can
		# obstruct an individual candidate. All must pass the live spawn checks.
		var points: Array[Vector3] = []
		for offset in [0, 6, -6, 12, -12, 18, -18]:
			var point: Vector3 = SPAWN + Vector3.BACK * offset
			point.y = field.height_at(point.x, point.z)
			points.append(point)
		return {"segment": Vector2i(99, 99), "tile": key, "candidates": points}

	func _valid_giant_point(point: Vector3) -> bool:
		return not is_finite(field.surface(point.x, point.z).water_height) and field.normal_at(point.x, point.z).y > 0.90

func _pursuit() -> void:
	var stage := Node3D.new()
	stage.set_meta("entity_domain", true)
	root.add_child(stage)
	current_scene = stage
	var anchor := Node3D.new()
	anchor.position = Vector3(-525, 0, 32)
	stage.add_child(anchor)
	var stream := BasinFog.new()
	stream.world_seed = 42
	stream.player = anchor
	stage.add_child(stream)
	anchor.position.y = stream.field.height_at(anchor.position.x, anchor.position.z)
	check(await Wait.generator_idle(self, stream), "Basin terrain loaded")
	stream.fog = true
	var spawned := await Wait.until(self, func(): return get_first_node_in_group("slender_speaker") != null, 30000, true)
	check(spawned, "Fog can summon a distant giant on the basin floor")
	if spawned:
		var giant := get_first_node_in_group("slender_speaker") as SlenderSpeaker
		giant.set_physics_process(false)
		var from := stream.layout.at(giant.global_position, stream.profile)
		check(not from in stream.generated_keys and giant.position.distance_to(anchor.position) > stream.visibility, "Distant ground is preview only")
		check(await Wait.generator_idle(self, stream), "Both maps cover the approach")
		for map: RID in [stage.get_world_3d().navigation_map, stream.giant_navigation_map]:
			var path := NavigationServer3D.map_get_path(map, giant.global_position, anchor.position, true)
			check(not path.is_empty() and path[-1].distance_to(anchor.position) < 2.0, "Basin route across multiple loaded columns")
		var dt := 1.0 / Engine.physics_ticks_per_second
		for i in Engine.physics_ticks_per_second * 8:
			await physics_frame
			giant._move_swept(giant._navigate(anchor.position, giant.settings.chase_speed, dt), dt)
			if stream.layout.at(giant.position, stream.profile) != from: break
		check(stream.layout.at(giant.position, stream.profile) == from + Vector2i.RIGHT, "Giant pursues over a live forest seam")
		var far := giant.position + Vector3.RIGHT * (SlenderSpeakerSpawns.ACTIVE_DISTANCE + 1)
		stream._despawn_entities_behind(far)
		check(giant.is_queued_for_deletion() and from not in stream.protected_keys(far), "Pursuit releases its distant terrain")
		check(await Wait.until(self, func(): return not stream.building and stream.queued.is_empty() and stream.active_chunks.size() == stream.layout.window(Vector2i.ZERO, stream.profile).size(), 30000, true), "Basin preview retires cleanly")
	stage.queue_free()
	await process_frame

func _precision() -> void:
	var stage := Node3D.new()
	stage.set_meta("entity_domain", true)
	root.add_child(stage)
	current_scene = stage
	var anchor := Node3D.new()
	anchor.position = Vector3(180075, 0, -180075)
	stage.add_child(anchor)
	var stream := WorldGenerator.new()
	stream.world_seed = 42
	stream.profile = WorldProfile.new()
	stream.profile.stream_radius = 1
	stream.player = anchor
	stage.add_child(stream)
	check(await Wait.generator_idle(self, stream), "Distant tile navigation publishes")
	var space := stage.get_world_3d().direct_space_state
	var count := 0
	var worst := 0.0
	var random := RandomNumberGenerator.new()
	random.seed = 42
	for entry in stream.active_chunks:
		var grid: TerrainGrid = entry.node.grid
		var bounds: Rect2 = entry.bounds
		for i in 80:
			var p := bounds.position + bounds.size * Vector2(random.randf(), random.randf())
			if i == 0: p = bounds.position
			if not grid.probe(p.x, p.y): continue
			var point := Vector3(p.x, grid.height, p.y)
			var ray := PhysicsRayQueryParameters3D.create(point + Vector3.UP, point - Vector3.UP, 1)
			var hit := space.intersect_ray(ray)
			if hit.is_empty():
				check(false, "Distant ground ray missed at %s" % point)
				continue
			if hit.collider.get_parent().name != "Ground": continue
			count += 1
			worst = maxf(worst, absf(hit.position.y - grid.height))
	print("OPEN_PRECISION xz=", anchor.position, " probes=", count, " worst_m=", worst)
	check(count > 600 and worst < 0.01, "Distant heightmap and visible triangles agree within 1 cm")
	stage.queue_free()
	await process_frame
