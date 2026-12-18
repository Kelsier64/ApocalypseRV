extends SceneTree
## Exports map layers in metres as (station = -z, world x). Pillow draws the atlas.
func _init() -> void:
	run.call_deferred()

func run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 3 or not args[0].is_valid_int() or not args[1].is_valid_int() or not args[2].is_valid_int():
		push_error("Usage: -- SEED START_METRES END_METRES")
		quit(1)
		return
	var field := WorldField.new(args[0].to_int())
	var first := args[1].to_int()
	var last := args[2].to_int()
	if last <= first:
		push_error("End station must exceed start station")
		quit(1)
		return
	var data := {"seed": field.world_seed, "version": field.profile.generation_version,
		"start": first, "end": last, "chunk_length": field.profile.chunk_length, "half_width": field.profile.terrain_half_width,
		"kinds": TerrainLandforms.KINDS, "tree_density": TerrainLandforms.TREE_DENSITY, "relief": [], "route": [], "rivers": [], "sites": [],
		"short_wave": field.route.short_wave, "long_wave": field.route.long_wave}
	# Five metres resolves the current 15 m structure cells. Use each segment's
	# midpoint for the deck/valley/recipe class, and its endpoints for the polyline.
	var stations: Array = [first]
	for s in range((floori(first / 5.0) + 1) * 5, last, 5): stations.append(s)
	stations.append(last)
	for i in stations.size():
		var s: float = stations[i]
		var mid := (s + float(stations[mini(i + 1, stations.size() - 1)])) * 0.5
		var a := field.landforms.appearance_at(mid)
		data.route.append({"s": s, "x": field.road_x(s), "y": field.road_height(s), "width": field.road_width(s),
			"form": int(a.x), "next": int(a.y), "blend": a.z, "deck": field.landforms.bridge_at(mid),
			"valley": field.landforms.dry_valley_weight(mid)})
	# Coarse surface survey for relief shading. Keep the road, water and site
	# overlays at their own higher resolutions.
	var step := maxi(30, ceili((last - first) / 600.0))
	for s in range(first - step, last + step * 2, step):
		var elevations := []
		for x in range(-int(field.profile.terrain_half_width) - 25, int(field.profile.terrain_half_width) + 26, 25):
			elevations.append(snappedf(field.height_at(x, -s), 0.1))
		data.relief.append({"s": s, "h": elevations})
	var middle := (first + last) * 0.5
	var radius := (last - first) * 0.5
	for river in field.landforms.rivers_near(-middle, radius):
		var banks := []
		for x in range(-int(field.profile.terrain_half_width), int(field.profile.terrain_half_width) + 1, 10):
			var s := -field.landforms.river_z(river, x)
			var half := field.landforms.river_half_width(river, x)
			banks.append([x, s - half, s + half])
		data.rivers.append({"s": river.s, "banks": banks})
	# Query a margin for sites whose entrance frame is offset from its road station.
	for site in field.sites_near_z(-middle, radius + 450):
		var p: Vector3 = site.frame.origin
		if -p.z < first or -p.z >= last: continue
		data.sites.append({"id": site.id, "definition": site.definition_id, "pool": str(site.id).get_slice(":", 2),
			"placement": site.placement, "s": -p.z, "x": p.x})
	var path := "res://.godot/worldgen-map-%d-%d-%d.json" % [field.world_seed, first, last]
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_error("Cannot write " + path)
		quit(1)
		return
	file.store_string(JSON.stringify(data))
	file.close()
	print("MAP_DATA ", path)
	quit()
