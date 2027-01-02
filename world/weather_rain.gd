extends Node3D
class_name WeatherRain
## GPU-animated world-space rain fields; CPU work is bounded by shelter sampling.
# Must match the shared rain and dust shader uniform arrays.
const MAX_ROOF_SHAPES := 32
var profile: WorldAtmosphereProfile
var clock: WorldClock
var rng := RandomNumberGenerator.new()
var fields: Array[MultiMeshInstance3D] = []
var materials: Array[ShaderMaterial] = []
var near_cover: RainCover
var far_cover: RainCover
var roof_transforms: Array[Transform3D] = []
var roof_sizes := PackedVector3Array()
var cover_exclusions: Array[RID] = []
var simulation_time := 0.0
var rain_active := false
## Roof shelter (cover caches and roof shapes) runs while rain or dust is out.
var sheltering := false
## Other weather materials (dust) that receive the cover textures and roof shapes.
var shelter_materials: Array[ShaderMaterial] = []
var lean_wind := Vector3.ZERO
var last_center := Vector3.INF
var splash_instance: MultiMeshInstance3D
var splash_material: ShaderMaterial
var splashes: Array[Dictionary] = []
var rays_last_tick := 0
var visible_drops := 0 # Submitted instances; shader shelter/fades reduce actual visibility.
var shelter := 0.0
var low_pass: AudioEffectLowPassFilter
var voices: Array[AudioStreamPlayer] = []
var listener: Node3D

func _enter_tree() -> void:
	# A staged checkpoint world retains these players when its nodes move.
	for voice in voices: voice.play.call_deferred()

func _ready() -> void:
	profile = clock.atmosphere
	near_cover = RainCover.new(profile.cover_near_cell)
	far_cover = RainCover.new(profile.cover_far_cell)
	rng.seed = profile.splash_seed
	_build_field(profile.rain_near_count, profile.rain_near_radius, profile.rain_near_height, false)
	_build_field(profile.rain_far_count, profile.rain_far_radius, profile.rain_far_height, true)
	splash_instance = MultiMeshInstance3D.new()
	# Reference adaptation contains opaque surfaces, not a second rain image.
	splash_instance.layers = NightVisionEffect.LIGHT_LAYER
	splash_instance.multimesh = MultiMesh.new()
	splash_instance.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	splash_instance.multimesh.use_custom_data = true
	var splash_mesh := QuadMesh.new()
	splash_material = make_splash_material(profile)
	splash_mesh.material = splash_material
	splash_instance.multimesh.mesh = splash_mesh
	splash_instance.multimesh.instance_count = profile.splash_count
	splash_instance.multimesh.visible_instance_count = 0
	splash_instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(splash_instance)
	low_pass = AudioServer.get_bus_effect(AudioServer.get_bus_index(&"Rain"), 0) as AudioEffectLowPassFilter
	for loop in profile.rain_loops:
		var voice := AudioStreamPlayer.new()
		voice.stream = loop
		voice.bus = &"Rain"
		voice.volume_db = profile.rain_start_db
		add_child(voice)
		voice.play()
		voices.append(voice)

static func make_splash_material(profile: WorldAtmosphereProfile) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/rain_splash.gdshader")
	material.set_shader_parameter("ring_radius", profile.splash_ring_radius)
	material.set_shader_parameter("ring_width", profile.splash_ring_width)
	material.set_shader_parameter("spoke_count", profile.splash_spoke_count)
	material.set_shader_parameter("spoke_power", profile.splash_spoke_power)
	material.set_shader_parameter("spoke_range", profile.splash_spoke_range)
	material.set_shader_parameter("splash_albedo", profile.splash_albedo)
	material.set_shader_parameter("splash_roughness", profile.splash_roughness)
	material.set_shader_parameter("splash_backlight", profile.splash_backlight)
	material.set_shader_parameter("splash_opacity", profile.splash_opacity)
	return material

func _exit_tree() -> void:
	for voice in voices:
		voice.stop()

func _build_field(count: int, radius: float, height: float, distant: bool) -> void:
	var field := MultiMeshInstance3D.new()
	field.layers = NightVisionEffect.LIGHT_LAYER
	field.name = "DistantRain" if distant else "NearRain"
	field.multimesh = MultiMesh.new()
	field.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	field.multimesh.use_custom_data = true
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/rain_field.gdshader")
	material.set_shader_parameter("fall_speed", profile.rain_speed)
	material.set_shader_parameter("streak_width", profile.rain_width)
	material.set_shader_parameter("streak_size", profile.rain_streak_length)
	material.set_shader_parameter("distant_width", profile.rain_far_width_multiplier)
	material.set_shader_parameter("near_fade", profile.rain_near_fade)
	material.set_shader_parameter("far_fade", profile.rain_far_fade)
	material.set_shader_parameter("radius_fade_start", profile.rain_radius_fade_start)
	material.set_shader_parameter("height_fade", profile.rain_height_fade)
	material.set_shader_parameter("opacity_range", profile.rain_opacity)
	material.set_shader_parameter("taper_power", profile.rain_taper_power)
	material.set_shader_parameter("line_width", profile.rain_line_width)
	material.set_shader_parameter("line_min_aa", profile.rain_line_min_aa)
	material.set_shader_parameter("drop_albedo", profile.rain_albedo)
	material.set_shader_parameter("drop_roughness", profile.rain_roughness)
	material.set_shader_parameter("drop_backlight", profile.rain_backlight)
	material.set_shader_parameter("near_cell", profile.cover_near_cell)
	material.set_shader_parameter("far_cell", profile.cover_far_cell)
	material.set_shader_parameter("near_extent", profile.cover_near_extent)
	material.set_shader_parameter("radius", radius)
	material.set_shader_parameter("field_height", height)
	material.set_shader_parameter("distant", distant)
	material.set_shader_parameter("near_cover", near_cover.texture)
	material.set_shader_parameter("far_cover", far_cover.texture)
	mesh.material = material
	field.multimesh.mesh = mesh
	field.multimesh.instance_count = count
	# Seed data uploaded once. The vertex shader moves every drop without CPU loops.
	var seeds := RandomNumberGenerator.new()
	seeds.seed = profile.rain_far_seed if distant else profile.rain_near_seed
	for i in range(count):
		field.multimesh.set_instance_transform(i, Transform3D(Basis.IDENTITY, Vector3(seeds.randf_range(-radius, radius), seeds.randf_range(0, height), seeds.randf_range(-radius, radius))))
		field.multimesh.set_instance_custom_data(i, Color(seeds.randf(), seeds.randf(), seeds.randf(), seeds.randf()))
	field.multimesh.visible_instance_count = 0
	field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(field)
	fields.append(field)
	materials.append(material)

func ray_hit(from: Vector3, to: Vector3, static_only := false) -> Dictionary:
	rays_last_tick += 1
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.hit_from_inside = true
	if static_only: query.exclude = cover_exclusions
	return get_world_3d().direct_space_state.intersect_ray(query)

func _static_hit(from: Vector3, to: Vector3) -> Dictionary:
	return ray_hit(from, to, true)

func _update_roofs(center: Vector3) -> void:
	roof_transforms.clear()
	roof_sizes.clear()
	cover_exclusions.clear()
	var candidates: Array[Node] = []
	for group in [Groups.CHASSIS, Groups.ITEMS, Groups.MONSTER_DAMAGEABLE, Groups.PLAYER, Groups.MONSTERS]:
		for node in get_tree().get_nodes_in_group(group):
			if not node is CollisionObject3D or node.get_world_3d() != get_world_3d(): continue
			if not cover_exclusions.has(node.get_rid()): cover_exclusions.append(node.get_rid())
			if node is RVStructurePanel and node.structure_kind == "roof" and not node.is_destroyed:
				candidates.append(node)
	candidates.sort_custom(func(a: Node3D, b: Node3D) -> bool: return a.global_position.distance_squared_to(center) < b.global_position.distance_squared_to(center))
	for body in candidates:
		if body.is_queued_for_deletion() or (body.collision_layer & 1) == 0: continue
		if body.global_position.distance_to(center) > profile.rain_far_radius + profile.cover_roof_padding: continue
		for shape in body.get_children():
			if shape is CollisionShape3D and not shape.disabled and shape.shape is BoxShape3D:
				if roof_transforms.size() >= MAX_ROOF_SHAPES: break
				roof_transforms.append(shape.global_transform.affine_inverse())
				roof_sizes.append(shape.shape.size * 0.5)
	var origins := PackedVector3Array()
	var rows_x := PackedVector3Array()
	var rows_y := PackedVector3Array()
	var rows_z := PackedVector3Array()
	var sizes := roof_sizes.duplicate()
	for i in range(MAX_ROOF_SHAPES):
		var transform := roof_transforms[i] if i < roof_transforms.size() else Transform3D.IDENTITY
		origins.append(transform.origin)
		rows_x.append(Vector3(transform.basis.x.x, transform.basis.y.x, transform.basis.z.x))
		rows_y.append(Vector3(transform.basis.x.y, transform.basis.y.y, transform.basis.z.y))
		rows_z.append(Vector3(transform.basis.x.z, transform.basis.y.z, transform.basis.z.z))
		if sizes.size() < MAX_ROOF_SHAPES: sizes.append(Vector3.ZERO)
	for material in materials + shelter_materials:
		material.set_shader_parameter("roof_count", roof_transforms.size())
		material.set_shader_parameter("roof_origin", origins)
		material.set_shader_parameter("roof_row_x", rows_x)
		material.set_shader_parameter("roof_row_y", rows_y)
		material.set_shader_parameter("roof_row_z", rows_z)
		material.set_shader_parameter("roof_extents", sizes)

func roof_blocks(point: Vector3) -> bool:
	for i in range(roof_transforms.size()):
		var transform := roof_transforms[i]
		var origin := transform * point
		var direction := transform.basis * Vector3.UP
		var low := 0.0
		var high := INF
		for axis in range(3):
			if absf(direction[axis]) < 0.00001:
				if absf(origin[axis]) > roof_sizes[i][axis]: high = -1
			else:
				var a := (-roof_sizes[i][axis] - origin[axis]) / direction[axis]
				var b := (roof_sizes[i][axis] - origin[axis]) / direction[axis]
				low = maxf(low, minf(a, b))
				high = minf(high, maxf(a, b))
		if high >= low: return true
	return false

static func roof_cover(settings: WorldAtmosphereProfile, world: World3D, head: Vector3) -> float:
	var query := PhysicsRayQueryParameters3D.create(head, head + Vector3.UP * settings.rain_roof_probe, 1)
	query.hit_from_inside = true
	return 0.0 if world.direct_space_state.intersect_ray(query).is_empty() else settings.rain_roof_shelter

## The RV listening lot uses this same crossfade, roof attenuation and filter.
static func mix_audio(settings: WorldAtmosphereProfile, beds: Array[AudioStreamPlayer],
		filter: AudioEffectLowPassFilter, rain: float, cover: float) -> void:
	filter.cutoff_hz = exp(lerpf(log(settings.rain_open_cutoff_hz), log(settings.rain_sheltered_cutoff_hz), cover))
	var volume := rain * lerpf(1.0, settings.rain_sheltered_gain, cover)
	for i in range(beds.size()):
		var blend := (1.0 - rain) if i == 0 else rain
		beds[i].volume_db = linear_to_db(maxf(settings.rain_gain_floor, volume * blend * settings.rain_gain))

func _physics_process(delta: float) -> void:
	rays_last_tick = 0
	var manager := clock.get_parent().get_node_or_null("PoiInstances")
	var indoor: bool = manager != null and not manager.active_id.is_empty()
	var camera := get_viewport().get_camera_3d()
	if camera == null and not is_instance_valid(listener): listener = Players.local(self)
	var rain := clock.weather.sample().y / 2.0
	var cover := 1.0 if indoor else 0.0
	if not indoor and rain > 0 and (camera != null or is_instance_valid(listener)):
		# Seated and crouching ears can sit well below the standing head height.
		var ears := camera as Node3D if camera else listener
		var head := ears.global_position
		if not ears is Camera3D: head.y += profile.rain_listener_height
		rays_last_tick += 1
		cover = roof_cover(profile, get_world_3d(), head)
	shelter = move_toward(shelter, cover, delta * profile.rain_shelter_speed)
	mix_audio(profile, voices, low_pass, rain, shelter)
	rain_active = camera != null and not indoor and rain > profile.rain_active_threshold
	sheltering = camera != null and not indoor and (rain > profile.rain_active_threshold or clock.dust > 0.001)
	if not rain_active:
		splashes.clear()
		splash_instance.multimesh.visible_instance_count = 0
		visible_drops = 0
		for field in fields: field.multimesh.visible_instance_count = 0
	if not sheltering:
		last_center = Vector3.INF
		return
	var center := camera.global_position
	if not last_center.is_finite() or absf(center.y - last_center.y) > profile.cover_reset_height or center.distance_to(last_center) > profile.cover_reset_distance:
		near_cover.reset()
		far_cover.reset()
	last_center = center
	_update_roofs(center)
	near_cover.update(center, profile.cover_near_budget, _static_hit)
	far_cover.update(center, profile.cover_far_budget, _static_hit)
	if not rain_active: return
	_advance_splashes(delta)
	for i in range(profile.splash_queries):
		if rng.randf() > rain: continue
		var radius := profile.splash_query_radius
		var point := center + Vector3(rng.randf_range(-radius, radius), 0, rng.randf_range(-radius, radius))
		var hit := ray_hit(point + Vector3.UP * profile.splash_probe_above, point + Vector3.DOWN * profile.splash_probe_below)
		if not hit.is_empty(): _add_splash(hit, center)

func _process(delta: float) -> void:
	if not rain_active: return
	var camera := get_viewport().get_camera_3d()
	if camera == null: return
	simulation_time += delta
	var rain := clock.weather.sample().y / 2.0
	lean_wind = lean_wind.lerp(clock.wind_velocity, 1.0 - exp(-delta / profile.rain_wind_response))
	visible_drops = 0
	for i in range(fields.size()):
		var field := fields[i]
		var radius := profile.rain_near_radius if i == 0 else profile.rain_far_radius
		var height := profile.rain_near_height if i == 0 else profile.rain_far_height
		var count := ceili(field.multimesh.instance_count * pow(rain, profile.rain_count_curve))
		field.multimesh.visible_instance_count = count
		visible_drops += count
		# Shader positions wrap around the real camera; keep CPU culling in agreement.
		var padded_radius := radius + profile.rain_cull_padding
		var extent := Vector3(padded_radius, height, padded_radius)
		field.custom_aabb = AABB(to_local(camera.global_position) - extent, extent * 2.0)
		materials[i].set_shader_parameter("camera_center", camera.global_position)
		materials[i].set_shader_parameter("simulation_time", simulation_time)
		materials[i].set_shader_parameter("density", smoothstep(0.0, profile.rain_density_full, rain))
		materials[i].set_shader_parameter("wind", lean_wind)

func _add_splash(hit: Dictionary, center: Vector3) -> void:
	if splashes.size() >= profile.splash_count or hit.normal.y < profile.splash_min_normal_y or hit.position.distance_to(center) > profile.splash_max_distance: return
	var body := hit.collider as Node3D
	if body == null: return
	splashes.append({"body": weakref(body), "point": body.to_local(hit.position),
		"normal": body.global_basis.inverse() * hit.normal, "age": 0.0, "size": rng.randf_range(profile.splash_size.x, profile.splash_size.y)})

func _advance_splashes(delta: float) -> void:
	var alive: Array[Dictionary] = []
	for splash in splashes:
		splash.age += delta
		var body: Node3D = splash.body.get_ref()
		if splash.age >= profile.splash_lifetime or not is_instance_valid(body): continue
		var normal: Vector3 = (body.global_basis * splash.normal).normalized()
		var tangent := normal.cross(Vector3.FORWARD).normalized()
		if tangent.length_squared() < 0.01: tangent = normal.cross(Vector3.RIGHT).normalized()
		var basis := Basis(tangent, normal.cross(tangent), normal)
		var age: float = splash.age / profile.splash_lifetime
		var scale: float = splash.size * lerpf(profile.splash_initial_scale, 1.0, age)
		var point: Vector3 = body.to_global(splash.point) + normal * profile.splash_surface_offset
		var index := alive.size()
		splash_instance.multimesh.set_instance_transform(index, global_transform.affine_inverse() * Transform3D(basis.scaled(Vector3.ONE * scale), point))
		splash_instance.multimesh.set_instance_custom_data(index, Color(age, 0, 0, 1))
		alive.append(splash)
	splashes = alive
	splash_instance.multimesh.visible_instance_count = alive.size()
