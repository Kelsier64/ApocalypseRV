extends RefCounted
class_name ForestFog
## Local fog belongs to streamed terrain, with a separate appearance RNG.
const DEFAULT_PROFILE = preload("res://world/world_atmosphere_profile.tres")
static func supported() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

static func plans(field: WorldField, band: int, profile: WorldAtmosphereProfile = DEFAULT_PROFILE) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	var rng := field.rng_for(band, "white_ground_mist")
	for row in range(profile.mist_rows):
		var s := (band + (row + 0.5) / profile.mist_rows) * field.profile.chunk_length
		var frame := field.road_frame(s)
		for side: float in [-1.0, 1.0]:
			for column in range(profile.mist_columns):
				var jitter := profile.mist_position_jitter
				var offset := field.road_width(s) * 0.5 + profile.mist_road_offset + column * profile.mist_column_spacing
				var point := frame * Vector3(side * (offset + rng.randf_range(-jitter, jitter)), 0, rng.randf_range(-jitter, jitter))
				var sample := field.surface(point.x, point.z)
				if sample.reserved or sample.road.distance < sample.road.width * 0.5 + profile.mist_road_clearance: continue
				var size := profile.mist_near_size if column == 0 else profile.mist_far_size
				if not _clear_of_courts(field, point, size, profile.mist_court_clearance): continue
				var low := float(sample.height)
				var probe := profile.mist_height_probe
				for sample_offset: Vector2 in [Vector2(probe, 0), Vector2(-probe, 0), Vector2(0, probe), Vector2(0, -probe)]:
					low = minf(low, field.height_at(point.x + sample_offset.x, point.z + sample_offset.y))
				point.y = low + profile.mist_ground_offset
				result.append({"position": point, "size": size, "river": false})
	# River mist has one global owner and sits below the bridge's road surface.
	for plan in field.landforms.rivers_near(-(band + 0.5) * field.profile.chunk_length, profile.mist_river_search):
		if floori(float(plan.s) / field.profile.chunk_length) != band: continue
		for lateral: float in profile.mist_river_laterals:
			var x := float(plan.center_x) + lateral
			var point := Vector3(x, float(plan.water_height) + profile.mist_river_offset, field.landforms.river_z(plan, x))
			var size := profile.mist_river_size
			if _clear_of_courts(field, point, size, profile.mist_court_clearance): result.append({"position": point, "size": size, "river": true})
	return result

static func _clear_of_courts(field: WorldField, point: Vector3, size: Vector3, clearance: float) -> bool:
	var radius := Vector2(size.x, size.z).length() * 0.5 + clearance
	for site in field.sites_near_z(point.z):
		if field.court_distance(point.x, point.z, site) < radius: return false
		if site.has("bounds"):
			var bounds: AABB = site.bounds.grow(clearance)
			if point.x + size.x * 0.5 > bounds.position.x and point.x - size.x * 0.5 < bounds.end.x and point.z + size.z * 0.5 > bounds.position.z and point.z - size.z * 0.5 < bounds.end.z: return false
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
	var appearance := chunk.field.landforms.appearance_at((chunk.band + 0.5) * chunk.field.profile.chunk_length)
	var material := make_material(profile, chunk.field.landforms.material_weights(appearance).y)
	if clock != null:
		clock.register_fog(material)
		holder.tree_exiting.connect(func() -> void:
			if is_instance_valid(clock): clock.unregister_fog(material))
	for plan in plans(chunk.field, chunk.band, profile):
		var volume := FogVolume.new()
		volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
		volume.size = plan.size
		volume.position = plan.position
		volume.material = material
		holder.add_child(volume)
