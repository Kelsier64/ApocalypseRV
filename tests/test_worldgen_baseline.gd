extends SceneTree
## Frozen inputs. Compare each category independently so one changed tree does not hide a site regression.
const FIXTURE := "res://tests/support/worldgen_v20.json"
const BANDS := {
	42: [0, 3, 5, 8, 14, 17, 28, 37, 55, 66, 401, 406, 410, 414, 418, 421, 422, 430, 1203, 1204, 1212, 1222],
	913: [5, 14, 130, 412, 418],
	1701: [419]
}

func _init() -> void:
	run.call_deferred()

func run() -> void:
	var record := "--record" in OS.get_cmdline_user_args()
	var expected: Variant = {} if record else JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	if not expected is Dictionary:
		push_error("FAIL: Cannot read " + FIXTURE)
		quit(1)
		return
	var actual := {}
	var failed := not road_events("--record-events" in OS.get_cmdline_user_args())
	for seed_value: int in BANDS:
		var field := WorldField.new(seed_value)
		for band: int in BANDS[seed_value]:
			var key := "%d/%d" % [seed_value, band]
			var sample := await capture(field, band)
			actual[key] = sample
			if record: continue
			var previous: Dictionary = expected.get(key, {})
			# The JSON reader converts integers to floats, including in nested arrays.
			var comparable: Dictionary = JSON.parse_string(JSON.stringify(sample))
			for category: String in sample:
				if comparable[category] != previous.get(category):
					push_error("FAIL: seed/band %s %s expected %s got %s" % [key, category, previous.get(category), sample[category]])
					failed = true
			if previous.size() != sample.size(): failed = true
	if record:
		var file := FileAccess.open(FIXTURE, FileAccess.WRITE)
		if file == null:
			push_error("FAIL: Cannot write " + FIXTURE)
			quit(1)
			return
		var blocks := PackedStringArray()
		for key: String in actual:
			var lines := PackedStringArray()
			for category: String in actual[key]:
				lines.append("\t\t%s: %s" % [JSON.stringify(category), JSON.stringify(actual[key][category])])
			blocks.append("\t%s: {\n%s\n\t}" % [JSON.stringify(key), ",\n".join(lines)])
		file.store_string("{\n" + ",\n".join(blocks) + "\n}\n")
		file.close()
	elif actual.size() != expected.size():
		push_error("FAIL: Worldgen sample count changed")
		failed = true
	if not failed: print("PASS: %d fixed seed/band worldgen samples" % actual.size())
	quit(1 if failed else 0)

# Hundredths of a metre for positions/dimensions; all other float components also
# round to 0.01 in their native units. Integers, order and identity strings stay exact.
func vec(v: Vector3) -> Array:
	return [roundi(v.x * 100), roundi(v.y * 100), roundi(v.z * 100)]

func pose(t: Transform3D) -> Array:
	return [vec(t.origin), vec(t.basis.x), vec(t.basis.y), vec(t.basis.z)]

func summary(records: Array) -> Dictionary:
	return {"count": records.size(), "sha256": JSON.stringify(records).sha256_text()}

func capture(field: WorldField, band: int) -> Dictionary:
	var chunk := ChunkGenerator.new()
	chunk.field = field
	chunk.band = band
	var ground := ChunkGenerator._prepare_ground(field, band)
	chunk.grid = ground.grid
	await ForestScenery.prepare(chunk, band, false)
	var records := []
	var trees := ForestScenery.trees(field, band)
	for i in trees.size():
		var t := trees[i]
		records.append([TreeImpact.forest_id(chunk.key, i).replace("forest:0:", "forest:"), t.mesh_kind, vec(t.point), vec(t.normal),
			roundi(t.height * 100), roundi(t.width * 100), roundi(t.angle * 100)])
	var result := {"version": field.profile.generation_version, "trees": summary(records),
		"first_tree": records.front() if not records.is_empty() else [], "sites": []}
	var center := (band + 0.5) * field.profile.chunk_length
	result.landform = field.landforms.kind_at(center)
	for site: Dictionary in ground.sites:
		result.sites.append([site.id, site.definition_id, site.placement, site.kind, pose(site.frame)])
	var placements := await ScatterScenery.plan(chunk, false)
	for layer in ScatterCatalog.layers():
		records.clear()
		for p: Dictionary in placements[layer.id]:
			records.append([str(layer.variants[p.variant]), pose(p.pose)])
		result["scatter/" + str(layer.id)] = summary(records)
	records.clear()
	for fog: Dictionary in ForestFog.plans(field, band):
		records.append([vec(fog.position), vec(fog.size), fog.river])
	result.fog = summary(records)
	result.fog_wetness = roundi(field.landforms.material_weights(field.landforms.appearance_at(center)).y * 100)
	records.clear()
	for i in chunk.grid.heights.size():
		records.append([roundi(chunk.grid.heights[i] * 100), chunk.grid.flags[i],
			roundi(chunk.grid.edges[i] * 100), roundi(chunk.grid.banks[i] * 100)])
	result.grid = summary(records)
	records.clear()
	# Sample the rendered palette, track, material mix and normals as well as
	# the full collision/scatter grid. Read the actual mesh-builder outputs.
	var arrays: Array = ground.arrays
	for i in range(0, arrays[Mesh.ARRAY_VERTEX].size(), 17):
		var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
		var mix: Vector2 = arrays[Mesh.ARRAY_TEX_UV2][i]
		records.append([arrays[Mesh.ARRAY_COLOR][i].to_html(), vec(arrays[Mesh.ARRAY_NORMAL][i]),
			roundi(uv.x * 100), roundi(uv.y * 100), roundi(mix.x * 100), roundi(mix.y * 100)])
	result.ground_material = summary(records)
	records.clear()
	for offset: float in [-0.45, 0.0, 0.45]:
		var station := center + offset * field.profile.chunk_length
		var a := field.landforms.appearance_at(station)
		var dryness := WorldWind.dryness_for(a)
		var exposure := WorldWind.exposure_for(a)
		records.append([vec(a), WorldWind.dust_color_for(a).to_html(false), roundi(dryness * 100),
			roundi(exposure * 100), roundi(WorldWind.dust_amount(20 * exposure, dryness, 0) * 100)])
	result.dust = records.duplicate()
	chunk.free()
	return result

# Separate recorder so road tests can never refresh the original terrain fixture.
func road_events(record: bool) -> bool:
	const EVENTS := "res://tests/support/road_events_v20.json"
	var field := WorldField.new(42)
	var actual := {}
	# Opening exclusion, bridge approaches, empty rolls, mixed and multi-wreck rolls.
	for band in [0, 2, 3, 6, 7, 8, 13, 18, 22, 25, 58, 59, 62, 63]:
		var plan := RoadSpawns.plan(field, band)
		var sample := {"blocked": plan.blocked, "monsters": []}
		for kind in ["wrecks", "strips", "barrels"]:
			sample[kind] = []
			for entry: Dictionary in plan[kind]:
				sample[kind].append([entry.get("scene", kind), pose(entry.transform)])
		for i in plan.monsters.size():
			sample.monsters.append([plan.monster_scenes[i], vec(plan.monsters[i]), roundi(plan.monster_yaws[i] * 100)])
		actual[str(band)] = sample
	if record:
		var file := FileAccess.open(EVENTS, FileAccess.WRITE)
		if file == null: return false
		file.store_line(JSON.stringify(actual, "\t"))
		return true
	var expected: Variant = JSON.parse_string(FileAccess.get_file_as_string(EVENTS))
	if not expected is Dictionary or actual.size() != expected.size():
		push_error("FAIL: road event fixture missing or incomplete")
		return false
	for key in actual:
		if JSON.parse_string(JSON.stringify(actual[key])) != expected.get(key):
			push_error("FAIL: road events seed 42 band " + key)
			return false
	return true
