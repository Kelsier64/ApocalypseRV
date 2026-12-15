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
		"regions": [], "sites": [], "samples": []}
	for color: Color in COLORS: info.colors.append("#" + color.to_html(false))
	for y in range(3, -4, -1):
		for x in range(-3, 4):
			var region := regions.plan(center + Vector2i(x, y))
			var row := {"col": region.key.x, "row": region.key.y, "kind": region.kind, "access": region.access}
			if region.relay:
				row.station = [region.station.x, region.station.y]
				row.outpost = [region.outpost.x, region.outpost.y]
			info.regions.append(row)
			for site in field.locations.plan(region.key):
				info.sites.append({"id": site.id, "type": site.definition.definition_id,
					"role": PoiDefinition.Role.keys()[site.role], "access": PoiDefinition.Access.find_key(site.access),
					"root": [site.building.origin.x, site.building.origin.z],
					"parking": [site.parking.x, site.parking.y]})
	var step := float(span) / PIXELS
	for j in PIXELS:
		var line := PackedInt32Array()
		for i in PIXELS:
			var p := begin + Vector2(i + 0.5, j + 0.5) * step
			var surface := field.surface(p.x, p.y)
			var mix: RegionPlanner.Blend = surface.mix
			var tint := Color(0, 0, 0, 0)
			for index in 4: tint += COLORS[mix.kinds[index]] * mix.weights[index]
			line.append(roundi(surface.height * 10))
			line.append(tint.to_rgba32() >> 8)
			line.append(maxi(1, roundi((surface.water_height - surface.height) * 100)) if is_finite(surface.water_height) else 0)
		info.samples.append(line)
	var file := FileAccess.open(args[6], FileAccess.WRITE)
	if file == null:
		push_error("Cannot write atlas samples to " + args[6])
		quit(1)
		return
	file.store_string(JSON.stringify(info))
	file.close()
	print("OPEN_ATLAS regions=", info.regions.size(), " samples=", PIXELS * PIXELS)
	quit()
