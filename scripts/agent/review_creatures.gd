extends SceneTree
## Renders the player and monsters under the same fixed conditions, so a new or
## changed character can be judged against the others. It needs a renderer:
##   uv run scripts/agent/launch-godot.py -- -s res://scripts/agent/review_creatures.gd -- --only=Raker
## Arguments after the second --:
##   --only=Raker,Player      limit the shots; the lineup always holds everyone
##   --model=res://x.glb      show this model in place of the one named by --only
##   --clip=name              pose the --only creature with this clip
##   --out=<dir>              default .godot/creature-review
##
## Shots: lineup and its black silhouettes (all scaled to one height), a dark
## concrete corridor lit by the game flashlight at native resolution and at 540
## lines, medium weather fog at 540 lines, a face at grab distance, and grey
## copies for judging brightness contrast. sheet.png has one row per creature,
## cropped towards the middle; the separate files keep the whole frame.
## Every shot but the lineup carries the default scene filter. The stage is a
## stand-in: no dark adaptation, lit mist, trees or held items.

const SIZE := Vector2i(1920, 1080)
const CELL := Vector2i(480, 270)
const COLUMNS: Array[String] = ["bunker", "bunker_grey", "bunker_540", "fog", "fog_grey", "close"]
const LOW_LINES := 540.0
const EYE := 1.6
const FOV := 75.0
const CORRIDOR := Vector3(4.0, 3.4, 16.0)
const INDOOR_DISTANCE := 5.0
const GRAB_DISTANCE := 0.6
const PLAYER_CLIPS := "res://assets/models/player_animations_v021/player_animations_v021.glb"
const BARREL := "res://assets/models/oil_barrel/oil_barrel.glb"
## scale is the one the game scene gives the model; fog is the viewing distance.
var creatures := {
	"Player": {"model": "res://assets/models/player_test_v020/player_export_test_v020.glb", "clip": "idle", "indoor": true, "fog": 15.0},
	"Raker": {"model": "res://assets/models/raker/raker_mask.glb", "scale": 1.2, "clip": "idle", "indoor": true},
	"BarrelMan": {"model": "res://assets/models/barrel_man/barrel_man.glb", "clip": "idle", "indoor": true, "fog": 15.0, "close": 1.6},
	"SlenderSpeaker": {"model": "res://assets/models/slender_speaker/slender_speaker_rigged.glb", "clip": "idle_play", "fog": 45.0, "close": 9.0},
	"LighthouseGiant": {"model": "res://assets/models/lighthouse_giant/lighthouse_giant.glb", "clip": "idle", "fog": 45.0, "close": 9.0},
}
var out := "res://.godot/creature-review"
var only: PackedStringArray = []
var view: SubViewport
var stage: Node3D
var camera: Camera3D
var grade: ColorRect
var filter: RefCounted


func _init() -> void:
	run.call_deferred()


func fail(message: String) -> void:
	push_error(message)
	quit(1)


func run() -> void:
	var model := ""
	var clip := ""
	for arg: String in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--only="): only = value.split(",")
		elif arg.begins_with("--model="): model = value
		elif arg.begins_with("--clip="): clip = value
		elif arg.begins_with("--out="): out = value
		else: return fail("Unknown argument " + arg)
	for creature in only:
		if not creatures.has(creature): return fail("Unknown creature %s; use one of %s" % [creature, creatures.keys()])
	if (model or clip) and only.size() != 1: return fail("--model and --clip need --only with one creature")
	if model:
		if not ResourceLoader.exists(model): return fail("No imported model at " + model)
		creatures[only[0]].model = model
	if clip: creatures[only[0]].clip = clip
	if only.is_empty(): only = PackedStringArray(creatures.keys())
	out = ProjectSettings.globalize_path(out)
	if DirAccess.make_dir_recursive_absolute(out) != OK: return fail("Cannot create " + out)
	_build_view()
	var report := {}
	var sheet := Image.create_empty(CELL.x * COLUMNS.size(), CELL.y * only.size(), false, Image.FORMAT_RGB8)
	await _lineup()
	for row in only.size():
		var creature := only[row]
		var shots: Dictionary = await _creature(creature, report)
		for column in COLUMNS.size():
			if not shots.has(COLUMNS[column]): continue
			var cell: Image = shots[COLUMNS[column]]
			cell.save_png(out.path_join("%s_%s.png" % [creature.to_snake_case(), COLUMNS[column]]))
			var zoom: float = {"close": 1.0, "fog": 2.5, "fog_grey": 2.5}.get(COLUMNS[column], 1.8)
			var crop := Vector2i(Vector2(SIZE) / zoom)
			cell = cell.get_region(Rect2i((SIZE - crop) / 2, crop))
			cell.resize(CELL.x, CELL.y, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(cell, Rect2i(Vector2i.ZERO, CELL), Vector2i(column, row) * CELL)
	sheet.save_png(out.path_join("sheet.png"))
	FileAccess.open(out.path_join("review.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t") + "\n")
	print("Rows: ", ", ".join(only), " | Columns: ", ", ".join(COLUMNS))
	for creature: String in report: print(creature, ": ", JSON.stringify(report[creature]))
	print("Images: ", out)
	if filter: filter.release()
	filter = null
	quit(0)


func _build_view() -> void:
	view = SubViewport.new()
	view.size = SIZE
	view.own_world_3d = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	camera = Camera3D.new()
	camera.far = 500.0
	view.add_child(camera)
	grade = ColorRect.new()
	grade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = load("res://world/terrain/retro.gdshader")
	material.set_shader_parameter("san_amount", 0.0)
	material.set_shader_parameter("retro_enabled", true)
	material.set_shader_parameter("shadow_trim", 0.0)
	material.set_shader_parameter("saturation", 1.0)
	grade.material = material
	view.add_child(grade)


func _reset(environment: Environment) -> void:
	if stage: stage.free()
	stage = Node3D.new()
	view.add_child(stage)
	var world := WorldEnvironment.new()
	world.environment = environment
	stage.add_child(world)
	for child in camera.get_children(): child.free()
	camera.projection = Camera3D.PROJECTION_PERSPECTIVE
	camera.fov = FOV
	grade.visible = false
	view.scaling_3d_scale = 1.0


func _shoot(filtered := true) -> Image:
	if filtered:
		var defaults: Dictionary = root.get_node("GameSettings").DEFAULTS
		if filter == null: filter = load("res://world/scene_filter.gd").new()
		filter.follow(camera, defaults.scene_filter, defaults.filter_strength)
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	var image := view.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


func _grey(source: Image) -> Image:
	var image := source.duplicate() as Image
	image.convert(Image.FORMAT_L8)
	image.convert(Image.FORMAT_RGB8)
	return image


func _creature(creature: String, report: Dictionary) -> Dictionary:
	var setup: Dictionary = creatures[creature]
	var shots := {}
	if setup.get("indoor", false):
		var actor := _corridor(setup)
		report[creature] = _stats(actor)
		camera.position = Vector3(0.0, EYE, INDOOR_DISTANCE)
		camera.look_at(Vector3(0.0, EYE - 0.2, 0.0))
		shots.bunker = await _shoot()
		shots.bunker_grey = _grey(shots.bunker)
		view.scaling_3d_scale = LOW_LINES / SIZE.y
		shots.bunker_540 = await _shoot()
		view.scaling_3d_scale = 1.0
		_face(actor, setup.get("close", GRAB_DISTANCE))
		shots.close = await _shoot()
	if setup.has("fog"):
		var actor := _fog(setup)
		report[creature] = _stats(actor)
		camera.position = Vector3(0.0, EYE, setup.fog)
		camera.look_at(Vector3(0.0, maxf(EYE, _bounds(actor).get_center().y), 0.0))
		shots.fog = await _shoot()
		shots.fog_grey = _grey(shots.fog)
		if not shots.has("close"):
			camera.position = Vector3(0.0, EYE, setup.close)
			camera.look_at(Vector3(0.0, _bounds(actor).end.y * 0.75, 0.0))
			shots.close = await _shoot()
	return shots


func _face(actor: Node3D, distance: float) -> void:
	var target := Vector3(0.0, _bounds(actor).end.y * 0.92, 0.0)
	for skeleton: Skeleton3D in actor.find_children("*", "Skeleton3D", true, false):
		var bone := skeleton.find_bone("head")
		if bone >= 0: target = skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
	camera.position = target + Vector3(0.0, 0.0, distance)
	camera.look_at(target)
	# The core beam whites out anything this near; its spill shows the surface.
	var beam := camera.get_child(0) as SpotLight3D
	beam.light_energy = 0.0
	beam.position = Vector3(0.12, 0.12, 0.0)
	beam.look_at(target)


func _spawn(setup: Dictionary) -> Node3D:
	var actor := (load(setup.model) as PackedScene).instantiate() as Node3D
	stage.add_child(actor)
	actor.scale = Vector3.ONE * float(setup.get("scale", 1.0))
	var skeletons := actor.find_children("*", "Skeleton3D", true, false)
	if setup.model.contains("/barrel_man/") and not skeletons.is_empty():
		var skeleton := skeletons[0] as Skeleton3D
		var attachment := BoneAttachment3D.new()
		attachment.bone_name = "barrel"
		skeleton.add_child(attachment)
		var barrel := (load(BARREL) as PackedScene).instantiate() as Node3D
		attachment.add_child(barrel)
		barrel.basis = skeleton.get_bone_global_rest(skeleton.find_bone("barrel")).basis.inverse()
	var players := actor.find_children("*", "AnimationPlayer", true, false)
	if players.is_empty():
		push_warning("%s has no AnimationPlayer; shown in its rest pose" % setup.model)
		return actor
	var player := players[0] as AnimationPlayer
	if setup.model.contains("/player_test_v020/"):
		var source := (load(PLAYER_CLIPS) as PackedScene).instantiate()
		var clips := source.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		player.add_animation_library("review", clips.get_animation_library(""))
		source.free()
	player.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for candidate in player.get_animation_list():
		if String(candidate).get_file() == setup.clip:
			player.play(candidate)
			player.advance(0.0)
			return actor
	push_warning("%s has no clip %s; shown in its rest pose" % [setup.model, setup.clip])
	return actor


func _corridor(setup: Dictionary) -> Node3D:
	_reset(load("res://world/instances/bunker_lighting.gd").create_environment())
	var kit: RefCounted = load("res://world/building_kit/building_kit.gd").new(1)
	var half := CORRIDOR * 0.5
	var middle := INDOOR_DISTANCE * 0.5
	kit.box(Vector3(0, -0.1, middle), Vector3(CORRIDOR.x, 0.2, CORRIDOR.z), &"slab")
	kit.box(Vector3(0, CORRIDOR.y + 0.1, middle), Vector3(CORRIDOR.x, 0.2, CORRIDOR.z), &"concrete")
	for side: float in [-1.0, 1.0]:
		kit.box(Vector3(side * (half.x + 0.1), half.y, middle), Vector3(0.2, CORRIDOR.y, CORRIDOR.z), &"concrete")
		kit.box(Vector3(0, half.y, middle + side * half.z), Vector3(CORRIDOR.x, CORRIDOR.y, 0.2), &"concrete")
	kit.build(stage, true, false)
	var flashlight := (load("res://props/flashlight.tscn") as PackedScene).instantiate()
	var beam := flashlight.get_node("Beam") as SpotLight3D
	flashlight.remove_child(beam)
	flashlight.free()
	beam.owner = null
	camera.add_child(beam)
	beam.transform = Transform3D(Basis.IDENTITY, Vector3(0.22, -0.22, -0.3))
	beam.visible = true
	return _spawn(setup)


func _fog(setup: Dictionary) -> Node3D:
	var profile: Resource = load("res://world/world_atmosphere_profile.tres")
	var conditions := Vector3(0.0, 0.0, load("res://world/world_weather.gd").FOG_MEDIUM)
	var mist: Dictionary = profile.mist(conditions)
	var air: Color = profile.day_color(conditions)
	var environment := _daylight(air, profile.overcast_ambient_energy)
	environment.fog_enabled = true
	environment.fog_mode = Environment.FOG_MODE_DEPTH
	environment.fog_light_color = air
	environment.fog_density = 1.0
	environment.fog_depth_begin = mist.depth_begin
	environment.fog_depth_end = mist.depth_end
	environment.fog_depth_curve = profile.lit_mist_distance_curve
	_reset(environment)
	_sun(profile.overcast_sun_energy * (1.0 - profile.fog_sun_dimming))
	var ground := StandardMaterial3D.new()
	ground.albedo_color = Color("4a463d")
	ground.roughness = 1.0
	var plane := MeshInstance3D.new()
	plane.mesh = PlaneMesh.new()
	plane.mesh.size = Vector2(400.0, 400.0)
	plane.mesh.material = ground
	stage.add_child(plane)
	grade.visible = true
	view.scaling_3d_scale = LOW_LINES / SIZE.y
	return _spawn(setup)


func _daylight(background: Color, ambient: float) -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = background
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("9ba9b0")
	environment.ambient_light_energy = ambient
	return environment


func _sun(energy: float) -> void:
	var sun := DirectionalLight3D.new()
	sun.light_energy = energy
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	stage.add_child(sun)


func _lineup() -> void:
	_reset(_daylight(Color("85898a"), 0.6))
	_sun(1.2)
	var actors: Array[Node3D] = []
	for creature: String in creatures:
		var actor := _spawn(creatures[creature])
		var bounds := _bounds(actor)
		actor.scale *= 2.0 / bounds.size.y
		actor.position = Vector3((actors.size() - (creatures.size() - 1) * 0.5) * 1.5, -bounds.position.y * 2.0 / bounds.size.y, 0.0)
		actor.rotation.y = deg_to_rad(-25.0)
		actors.append(actor)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(2.4, creatures.size() * 1.6 * SIZE.y / SIZE.x)
	camera.position = Vector3(0.0, 1.0, 10.0)
	camera.rotation = Vector3.ZERO
	var band := Rect2i(0, SIZE.y / 4, SIZE.x, SIZE.y / 2)
	(await _shoot(false)).get_region(band).save_png(out.path_join("lineup.png"))
	var black := StandardMaterial3D.new()
	black.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	black.albedo_color = Color.BLACK
	for actor in actors:
		for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false): mesh.material_override = black
	(await _shoot(false)).get_region(band).save_png(out.path_join("lineup_black.png"))


func _bounds(actor: Node3D) -> AABB:
	var bounds := AABB()
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		var box := mesh.global_transform * mesh.get_aabb()
		bounds = box if bounds.size == Vector3.ZERO else bounds.merge(box)
	return bounds


func _stats(actor: Node3D) -> Dictionary:
	var triangles := 0
	var materials := {}
	for mesh: MeshInstance3D in actor.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh.mesh.get_surface_count():
			var arrays := mesh.mesh.surface_get_arrays(surface)
			var indices: Variant = arrays[Mesh.ARRAY_INDEX]
			triangles += (indices.size() if indices else arrays[Mesh.ARRAY_VERTEX].size()) / 3
			materials[mesh.get_active_material(surface)] = true
	var texture := 0
	for material: Material in materials:
		if material is BaseMaterial3D and material.albedo_texture:
			texture = maxi(texture, material.albedo_texture.get_width())
	return {"height_m": snappedf(_bounds(actor).size.y, 0.01), "triangles": triangles, "materials": materials.size(), "largest_albedo": texture}
