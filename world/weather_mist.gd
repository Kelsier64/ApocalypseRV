extends Node3D
class_name WeatherMist
## The part of the fog that light falls into: patches fixed to the air, sun and lamp beams,
## and a bank standing around a relay station. Forward+ with volumetric fog only. WorldClock
## owns the environment and calls present() from apply_time; the distance fog keeps ending
## the view, so no gameplay rule reads this.
const HEIGHT := 90.0
## Below this nothing is drawn: Godot drops fog this thin.
const MIN_DENSITY := 0.001
## Cabin boxes the shader can keep clear; the RV's three roof panels make six.
const MAX_CABINS := 16

## How fast ink outlines pale per metre, for the scene filter: the mean extinction at the
## camera, more in heavy fog; 0 while nothing is drawn.
var density := 0.0
var volume: FogVolume
var material: ShaderMaterial

## `fog` is the weather's fog level. `weather` and `station` are how much of each air there is, 0 to 1, and `ends` where each
## hides everything. True while there is something to draw.
func present(clock: WorldClock, camera: Camera3D, fog: float, weather: float, station: float, ends: Vector2, tint: Color) -> bool:
	var profile := clock.atmosphere
	var site := clock.relay_haze.site
	var heavy := smoothstep(WorldWeather.FOG_MEDIUM, WorldWeather.FOG_HEAVY, fog) * weather
	# How far a station's mist has its own thickness: not in blowing sand, nor in heavy weather fog, which is thick enough.
	var own := clock.relay_haze.amount * (1.0 - clock.relay_sand) * (1.0 - heavy)
	var densities := Vector2(lerpf(profile.lit_mist_depth, profile.lit_mist_heavy_depth, heavy) / maxf(ends.x, 1.0) * weather, lerpf(profile.lit_mist_depth / maxf(ends.y, 1.0), profile.lit_mist_station_density, own) * station if site != null else 0.0)
	density = maxf(densities.x * lerpf(1.0, profile.lit_mist_heavy_ink, heavy), densities.y * clock.relay_haze.amount)
	var shown := camera != null and maxf(densities.x, densities.y) > MIN_DENSITY
	if not shown:
		density = 0.0
		if volume != null: volume.visible = false
		return false
	if volume == null: _build()
	var radius := clock.environment.volumetric_fog_length * 1.8
	volume.visible = true
	volume.size = Vector3(radius * 2.0, HEIGHT, radius * 2.0)
	volume.global_position = camera.global_position
	material.set_shader_parameter("camera_center", camera.global_position)
	material.set_shader_parameter("radius", radius)
	material.set_shader_parameter("drift", clock.mist_drift)
	material.set_shader_parameter("weather_density", densities.x)
	material.set_shader_parameter("station_density", densities.y)
	material.set_shader_parameter("patch_scale", profile.lit_mist_patches)
	var patches := profile.lit_mist_contrast.lerp(profile.lit_mist_heavy_contrast, heavy)
	material.set_shader_parameter("patch_density", patches)
	material.set_shader_parameter("station_patch", patches.lerp(profile.lit_mist_station_contrast, own))
	material.set_shader_parameter("wall_clear", Vector2(profile.lit_mist_wall_clear, lerpf(1.0, profile.lit_mist_wall_share, own)))
	material.set_shader_parameter("patch_shade", profile.lit_mist_shade)
	material.set_shader_parameter("albedo", Vector3(tint.r, tint.g, tint.b))
	var sky := clock.environment.fog_light_color.srgb_to_linear() * clock.environment.fog_light_energy * profile.lit_mist_skylight
	material.set_shader_parameter("glow", Vector3(sky.r, sky.g, sky.b))
	_keep_out_of_cabins()
	if site != null:
		var half := site.footprint.size * 0.5
		material.set_shader_parameter("walk", Vector4(site.door_court.x, site.door_court.y, site.connection.x, site.connection.y))
		material.set_shader_parameter("lot", Vector4(site.center.x, site.center.y, half.x, half.y))
		material.set_shader_parameter("lot_right", site.right)
		material.set_shader_parameter("bank_edge", Vector2(profile.relay_margin, profile.relay_margin + profile.lit_mist_bank_edge))
	return true

## Hands the shader the boxes under every working RV roof.
func _keep_out_of_cabins() -> void:
	var boxes: Array[Dictionary] = []
	for air: Node3D in get_tree().get_nodes_in_group(Groups.CABIN_AIR):
		if not air.get_parent().can_operate(): continue
		for region: Dictionary in air.regions: boxes.append({"transform": air.global_transform * region.transform, "size": region.size})
	keep_out([material], boxes)

## Fills cabin_boxes.gdshaderinc: each box is a world transform and a size.
static func keep_out(materials: Array[ShaderMaterial], boxes: Array[Dictionary]) -> void:
	var rows: Array[PackedVector4Array] = [PackedVector4Array(), PackedVector4Array(), PackedVector4Array()]
	var halves := PackedVector3Array()
	for box in boxes.slice(0, MAX_CABINS):
		var to_box: Transform3D = box.transform.affine_inverse()
		for axis in 3: rows[axis].append(Vector4(to_box.basis.x[axis], to_box.basis.y[axis], to_box.basis.z[axis], to_box.origin[axis]))
		halves.append(box.size * 0.5)
	var count := halves.size()
	for axis in 3: rows[axis].resize(MAX_CABINS)
	halves.resize(MAX_CABINS)
	for material in materials:
		material.set_shader_parameter("cabin_count", count)
		for axis in 3: material.set_shader_parameter(["cabin_x", "cabin_y", "cabin_z"][axis], rows[axis])
		material.set_shader_parameter("cabin_half", halves)

func _build() -> void:
	var noise := NoiseTexture3D.new()
	noise.seamless = true
	noise.width = 64
	noise.height = 64
	noise.depth = 64
	noise.noise = FastNoiseLite.new()
	noise.noise.seed = 7177
	noise.noise.frequency = 0.045
	noise.noise.fractal_octaves = 3
	material = ShaderMaterial.new()
	material.shader = load("res://world/weather_mist.gdshader")
	material.set_shader_parameter("noise3d", noise)
	volume = FogVolume.new()
	volume.name = "LitMist"
	volume.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	volume.material = material
	add_child(volume)
