extends RefCounted
class_name ForestFog
## Local fog belongs to streamed terrain, with a separate appearance RNG.
const DEFAULT_PROFILE = preload("res://world/world_atmosphere_profile.tres")
static func supported() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

## A jittered grid per tile, independent of load order and neighbours.
static func plans(field: WorldField, key: Vector2i, profile: WorldAtmosphereProfile = DEFAULT_PROFILE) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rng := field.regions.rng(key, "white_ground_mist")
	var bounds := field.tiles.rect(key, field.profile)
	var count := profile.mist_grid
	var spacing := bounds.size / count
	for row in count:
		for column in count:
			var jitter := Vector2(rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * profile.mist_position_jitter
			var p := bounds.position + (Vector2(column, row) + Vector2.ONE * 0.5) * spacing + jitter
			var sample := field.surface(p.x, p.y)
			var point := Vector3(p.x, 0.0, p.y)
			if is_finite(float(sample.water_height)):
				point.y = float(sample.water_height) + profile.mist_river_offset
				if _clear_of_courts(field, point, profile.mist_river_size, profile.mist_court_clearance):
					result.append({"position": point, "size": profile.mist_river_size, "river": true})
				continue
			var road: Dictionary = sample.road
			if sample.reserved or road.distance < road.width * 0.5 + profile.mist_road_clearance: continue
			var size := profile.mist_near_size if road.distance < profile.mist_near_road else profile.mist_far_size
			if not _clear_of_courts(field, point, size, profile.mist_court_clearance): continue
			var low := float(sample.height)
			var probe := profile.mist_height_probe
			for offset: Vector2 in [Vector2(probe, 0), Vector2(-probe, 0), Vector2(0, probe), Vector2(0, -probe)]:
				low = minf(low, field.height_at(p.x + offset.x, p.y + offset.y))
			point.y = low + profile.mist_ground_offset
			result.append({"position": point, "size": size, "river": false})
	return result

static func _clear_of_courts(field: WorldField, point: Vector3, size: Vector3, clearance: float) -> bool:
	var radius := Vector2(size.x, size.z).length() * 0.5 + clearance
	for site in field.sites_near(point, radius):
		if field.court_distance(point.x, point.z, site) < radius: return false
	return true

static func make_material(profile: WorldAtmosphereProfile, wetness: float) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/terrain/white_mist.gdshader")
	material.set_shader_parameter("density", profile.local_density)
	material.set_shader_parameter("wetness", wetness)
	material.set_shader_parameter("border_start", profile.mist_border_start)
	material.set_shader_parameter("height_fade", profile.mist_height_fade)
	material.set_shader_parameter("noise_scale", profile.mist_noise_scale)
	material.set_shader_parameter("noise_speed", profile.mist_noise_speed)
	material.set_shader_parameter("wisp_threshold", profile.mist_wisp_threshold)
	material.set_shader_parameter("torn_threshold_shift", profile.mist_torn_threshold_shift)
	material.set_shader_parameter("wisp_density", profile.mist_wisp_density)
	material.set_shader_parameter("wetness_density", profile.mist_wetness_density)
	material.set_shader_parameter("mist_albedo", profile.mist_albedo)
	return material

static func build(chunk: ChunkGenerator) -> void:
	if not supported(): return
	var holder := Node3D.new()
	holder.name = "ForestFog"
	chunk.add_child(holder)
	var ancestor: Node = chunk
	while ancestor != null and not ancestor.has_node("WorldClock"):
		ancestor = ancestor.get_parent()
	var clock := ancestor.get_node("WorldClock") as WorldClock if ancestor != null else null
	var profile := clock.atmosphere if clock != null else DEFAULT_PROFILE
	for plan in plans(chunk.field, chunk.key, profile):
		var point: Vector3 = plan.position
		var p := Vector2(point.x, point.z)
		var biome := chunk.field.biome_at(p)
		var wetness := lerpf(biome.amount(&"moisture"), chunk.field.environment.humidity(p), 0.2)
		var material := make_material(profile, 1.0 if plan.river else wetness)
		if not plan.river:
			var tint := biome.dust_color()
			material.set_shader_parameter("mist_albedo", profile.mist_albedo.lerp(Vector3(tint.r, tint.g, tint.b), biome.amount(&"dry_haze")))
		if clock != null:
			clock.register_fog(material)
			holder.tree_exiting.connect(func() -> void:
				if is_instance_valid(clock): clock.unregister_fog(material))
		var volume := FogVolume.new()
		volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		volume.size = plan.size
		volume.position = plan.position
		volume.material = material
		holder.add_child(volume)
