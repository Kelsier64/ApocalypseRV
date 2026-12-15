extends SceneTree
## Sample the same terrain and protected geometry as OpenWorldChunk. X east,
## Z south. Each survey point stores height in dm, blended RGB and wet depth.
const COLORS := [Color("bac88f"), Color("aaa9a2"), Color("78b6ac"), Color("b2a4c4"), Color("d69f73"), Color("6b906b")]
const PIXELS := 840

func _init() -> void:
	sample.call_deferred()

func sample() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 9:
		push_error("Use scripts/open_world_map.py to supply atlas settings")
		quit(1)
		return
	var profile := OpenWorldProfile.new()
	if args[1] != "default":
		profile.region_size = args[1].to_int()
	if args[2] != "default":
		profile.relay_group_side = args[2].to_int()
	if args[3] != "default":
		profile.wilderness_share = args[3].to_float()
	if args[7] != "default": profile.connected_density = args[7].to_float()
	if args[8] != "default": profile.wild_density = args[8].to_float()
	if not profile.validation_error().is_empty():
		push_error(profile.validation_error())
		quit(1)
		return
	var field := OpenWorldField.new(args[0].to_int(), profile)
	var regions := field.regions
	var center := Vector2i(args[4].to_int(), args[5].to_int())
	var span := profile.region_size * 7
	var begin := regions.center(center) - Vector2.ONE * span * 0.5
	var info := {"seed": field.world_seed, "span": span, "start": [begin.x, begin.y],
		"region": profile.region_size, "chunk": profile.chunk_length, "group": profile.relay_group_side,
		"names": TerrainLandforms.KINDS, "colors": [], "access": RegionPlanner.ACCESS_NAMES,
		"ford_cm": roundi(OpenWorldField.FORD_DEPTH * 100), "wilderness": profile.wilderness_share,
		"radii": [RegionPlanner.RELAY_RADIUS, RegionPlanner.OUTPOST_RADIUS, RegionPlanner.CORRIDOR_RADIUS],
		"connected": profile.connected_density, "wild": profile.wild_density,
		"regions": [], "sites": [], "roads": [], "samples": []}
	for color: Color in COLORS: info.colors.append("#" + color.to_html(false))
	for y in range(3, -4, -1):
		for x in range(-3, 4):
			var region := regions.plan(center + Vector2i(x, y))
			var kind := regions.blend(regions.center(region.key)).dominant()
			var row := {"col": region.key.x, "row": region.key.y, "kind": kind, "access": region.access}
			if region.relay:
				row.station = [region.station.x, region.station.y]
				row.outpost = [region.outpost.x, region.outpost.y]
			row.links = []
			for other in field.locations.links(region.key):
				row.links.append([other.x, other.y])
			info.regions.append(row)
			for road in field.locations.roads(region.key):
				var line := []
				for point in road.points: line.append([point.x, point.y])
				info.roads.append({"id": road.id, "region": [region.key.x, region.key.y],
					"kind": road.kind, "use": OpenRoad.Use.keys()[road.use], "length": road.along[-1], "points": line})
			for site in field.locations.plan(region.key):
				info.sites.append({"id": site.id, "type": site.definition.definition_id,
					"role": PoiDefinition.Role.keys()[site.role], "access": PoiDefinition.Access.find_key(site.access),
					"region": [region.key.x, region.key.y], "root": [site.building.origin.x, site.building.origin.z],
					"parking": [site.parking.x, site.parking.y]})
	var step := float(span) / PIXELS
	# A one-sample halo for the same centred slope estimate as the ground
	# mesh. Keep only three rows of full surface dictionaries in memory.
	var soil := Image.create(PIXELS, PIXELS, false, Image.FORMAT_RGB8)
	var rows: Array[Array] = []
	for j in range(-1, PIXELS + 1):
		var row := []
		for i in range(-1, PIXELS + 1):
			var point := begin + Vector2(i + 0.5, j + 0.5) * step
			row.append(field.surface(point.x, point.y))
		rows.append(row)
		if rows.size() < 3: continue
		var line := PackedInt32Array()
		for i in PIXELS:
			var p := begin + Vector2(i + 0.5, j - 0.5) * step
			var surface: Dictionary = rows[1][i + 1]
			var gradient := Vector2(rows[1][i + 2].height - rows[1][i].height,
				rows[2][i + 1].height - rows[0][i + 1].height) / (2.0 * step)
			var ground := field.ground_tint(p, surface, gradient.length())
			if is_finite(surface.water_height): ground = Color("2e4956")
			soil.set_pixel(i, j - 1, ground)
			var mix: RegionPlanner.Blend = surface.mix
			var tint := Color(0, 0, 0, 0)
			for index in 4: tint += COLORS[mix.kinds[index]] * mix.weights[index]
			line.append(roundi(surface.height * 10))
			line.append(tint.to_rgba32() >> 8)
			line.append(maxi(1, roundi((surface.water_height - surface.height) * 100)) if is_finite(surface.water_height) else 0)
		info.samples.append(line)
		rows.pop_front()
	if soil.save_png(args[6].get_basename() + "-soil.png") != OK:
		push_error("Cannot save terrain colours")
		quit(1)
		return
	var file := FileAccess.open(args[6], FileAccess.WRITE)
	if file == null:
		push_error("Cannot write atlas samples to " + args[6])
		quit(1)
		return
	file.store_string(JSON.stringify(info))
	file.close()
	print("OPEN_ATLAS regions=", info.regions.size(), " samples=", PIXELS * PIXELS)
	quit()
