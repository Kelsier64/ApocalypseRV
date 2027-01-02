extends SceneTree
## Renders the player and monsters the way a player meets them, under fixed
## conditions. It needs a renderer:
##   uv run scripts/agent/launch-godot.py -- -s res://scripts/agent/review_creatures.gd -- --only=Raker
## Arguments after the second --:
##   --only=Raker,Player      default everyone
##   --model=res://x.glb      show this model in place of the one named by --only
##   --clip=name              pose the --only creature with this clip
##   --out=<dir>              default .godot/creature-review
##   --video=idle,walk@1.1    play these clips instead of taking shots; @ is the ground speed in m/s.
##                            Run it through scripts/agent/creature-video.py, which records the window
##
## Shots: bunker (a dark concrete corridor in the game flashlight, native
## resolution), fog (medium weather fog at 540 lines) and close (the face at grab
## distance), all with the default scene filter. The stage is a stand-in: no dark
## adaptation, lit mist, trees or held items.

const SIZE := Vector2i(1920, 1080)
const LOW_LINES := 540.0
const EYE := 1.6
const FOV := 75.0
const CORRIDOR := Vector3(4.0, 3.4, 16.0)
const INDOOR_DISTANCE := 5.0
const GRAB_DISTANCE := 0.6
## The video shows the player's view on the left and a daylight side view on the right.
const PANE := Vector2i(640, 720)
const VIDEO_SECONDS := 3.0
const ATTACK_DISTANCE := 1.8
const HOLD_SECONDS := 0.5
const PLAYER_CLIPS := "res://assets/models/player_animations_v021/player_animations_v021.glb"
const BARREL := "res://assets/models/oil_barrel/oil_barrel.glb"
## scale is the one the game scene gives the model; fog is the viewing distance.
var creatures := {
	"Player": {"model": "res://assets/models/player_test_v020/player_export_test_v020.glb", "clip": "idle", "indoor": true, "fog": 15.0},
	"Raker": {"model": "res://assets/models/raker/raker_mask.glb", "scale": 1.2, "clip": "idle", "indoor": true},
	"BronzeStatue": {"model": "res://assets/models/bronze_statue/bronze_statue.glb", "indoor": true, "close": 1.08, "focus_height": 1.56},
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
	var video := ""
	for arg: String in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		if arg.begins_with("--only="): only = value.split(",")
		elif arg.begins_with("--model="): model = value
		elif arg.begins_with("--clip="): clip = value
		elif arg.begins_with("--out="): out = value
		elif arg.begins_with("--video="): video = value
		else: return fail("Unknown argument " + arg)
	for creature in only:
		if not creatures.has(creature): return fail("Unknown creature %s; use one of %s" % [creature, creatures.keys()])
	if (model or clip or video) and only.size() != 1: return fail("--model, --clip and --video need --only with one creature")
	if model:
		if not ResourceLoader.exists(model): return fail("No imported model at " + model)
		creatures[only[0]].model = model
	if clip: creatures[only[0]].clip = clip
	if only.is_empty(): only = PackedStringArray(creatures.keys())
	out = ProjectSettings.globalize_path(out)
	if DirAccess.make_dir_recursive_absolute(out) != OK: return fail("Cannot create " + out)
	_build_view()
	if video:
		if await _video(creatures[only[0]], video.split(",")): _finish()
		return
	var report := {}
	for creature in only:
		var shots: Dictionary = await _creature(creature, report)
		for shot: String in shots:
			shots[shot].save_png(out.path_join("%s_%s.png" % [creature.to_snake_case(), shot]))
	FileAccess.open(out.path_join("review.json"), FileAccess.WRITE).store_string(JSON.stringify(report, "\t") + "\n")
	for creature: String in report: print(creature, ": ", JSON.stringify(report[creature]))
	print("Images: ", out)
	_finish()


func _finish() -> void:
	if filter: filter.release()
	filter = null
	quit(0)


## Plays each clip in both panes. A clip with a speed walks up to the player; any
## other loop runs in place, and a single action plays once at full and once at half speed.
func _video(setup: Dictionary, clips: PackedStringArray) -> bool:
	var near: float = ATTACK_DISTANCE if setup.get("indoor", false) else setup.close
	var farthest := 0.0
	for entry in clips: farthest = maxf(farthest, entry.get_slice("@", 1).to_float() * VIDEO_SECONDS if entry.contains("@") else 0.0)
	view.size = PANE
	var actors: Array[Node3D] = [_corridor(setup, CORRIDOR.z + farthest) if setup.get("indoor", false) else _fog(setup)]
	var height := _bounds(actors[0]).size.y
	var side := SubViewport.new()
	side.size = PANE
	side.own_world_3d = true
	side.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(side)
	var side_camera := Camera3D.new()
	side_camera.fov = 50.0
	side_camera.far = 500.0
	side.add_child(side_camera)
	actors.append(_side_stage(side, setup, near))
	var label := _show_panes([view, side])
	var players: Array[AnimationPlayer] = []
	for actor in actors:
		var found := actor.find_children("*", "AnimationPlayer", true, false)
		if found.is_empty():
			fail("%s has no AnimationPlayer" % setup.model)
			return false
		players.append(found[0])
	var steps: Array[Dictionary] = []
	for entry in clips:
		var clip := _clip(players[0], entry.get_slice("@", 0))
		if clip.is_empty():
			fail("No clip %s; use some of %s" % [entry, players[0].get_animation_list()])
			return false
		var speed := entry.get_slice("@", 1).to_float() if entry.contains("@") else 0.0
		var animation := players[0].get_animation(clip)
		var step := {"clip": clip, "speed": speed, "rate": 1.0, "seconds": VIDEO_SECONDS, "loop": true}
		if speed > 0.0 or animation.loop_mode != Animation.LOOP_NONE or entry.contains("idle"):
			step.seconds = maxf(VIDEO_SECONDS, animation.length) if speed == 0.0 else VIDEO_SECONDS
			steps.append(step)
			continue
		for rate: float in [1.0, 0.5]:
			steps.append(step.merged({"rate": rate, "loop": false, "seconds": animation.length / rate + HOLD_SECONDS}, true))
	var defaults: Dictionary = root.get_node("GameSettings").DEFAULTS
	filter = load("res://world/scene_filter.gd").new()
	filter.follow(camera, defaults.scene_filter, defaults.filter_strength)
	for step in steps:
		label.text = String(step.clip).get_file() + (" %.1f m/s" % step.speed if step.speed > 0.0 else "") + (" half speed" if step.rate < 1.0 else "")
		var length := players[0].get_animation(step.clip).length
		var time := 0.0
		while time < step.seconds:
			var at: float = time * step.rate
			var place := Vector3(0.0, 0.0, minf(0.0, (time - step.seconds) * step.speed))
			for i in actors.size():
				actors[i].position = place
				players[i].play(step.clip)
				players[i].seek(fmod(at, length) if step.loop else minf(at, length), true)
			camera.position = Vector3(0.0, EYE, near)
			camera.look_at(place + Vector3.UP * height * 0.75)
			# Aim a little ahead of the creature so the player stays in frame during an attack.
			var middle := place + Vector3(0.0, height * 0.5, minf(near, height) * 0.35)
			side_camera.position = middle + Vector3(1.0, 0.25, 0.4).normalized() * height * 1.9
			side_camera.look_at(middle)
			await process_frame
			time += root.get_process_delta_time()
	return true


func _clip(player: AnimationPlayer, wanted: String) -> StringName:
	for candidate in player.get_animation_list():
		if String(candidate).get_file() == wanted: return candidate
	return &""


## Daylight, a floor of 1 m squares to judge foot sliding, and the player for scale.
func _side_stage(side: SubViewport, setup: Dictionary, near: float) -> Node3D:
	var place := Node3D.new()
	side.add_child(place)
	var world := WorldEnvironment.new()
	world.environment = _daylight(Color("8d9498"), 0.8)
	place.add_child(world)
	_sun(1.2, place)
	var squares := Image.create(2, 2, false, Image.FORMAT_RGB8)
	squares.fill(Color("6f726f"))
	squares.set_pixel(0, 0, Color("5c5f5d"))
	squares.set_pixel(1, 1, Color("5c5f5d"))
	var floor_plane := MeshInstance3D.new()
	floor_plane.mesh = PlaneMesh.new()
	floor_plane.mesh.size = Vector2(200.0, 200.0)
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(squares)
	material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	material.uv1_scale = Vector3(100.0, 100.0, 1.0)
	floor_plane.mesh.material = material
	place.add_child(floor_plane)
	var person := _spawn(creatures.Player, place)
	person.position.z = near
	person.rotation.y = PI
	return _spawn(setup, place)


func _show_panes(panes: Array[SubViewport]) -> Label:
	# The movie writer records at the project's size, whatever the window's is.
	root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	root.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_IGNORE
	root.content_scale_size = Vector2i(PANE.x * panes.size(), PANE.y)
	for i in panes.size():
		var picture := TextureRect.new()
		picture.texture = panes[i].get_texture()
		picture.position = Vector2(PANE.x * i, 0.0)
		root.add_child(picture)
	var label := Label.new()
	label.position = Vector2(PANE.x + 24.0, 20.0)
	label.add_theme_font_size_override("font_size", 28)
	root.add_child(label)
	return label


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


func _shoot() -> Image:
	var defaults: Dictionary = root.get_node("GameSettings").DEFAULTS
	if filter == null: filter = load("res://world/scene_filter.gd").new()
	filter.follow(camera, defaults.scene_filter, defaults.filter_strength)
	for i in 8: await process_frame
	await RenderingServer.frame_post_draw
	return view.get_texture().get_image()


func _creature(creature: String, report: Dictionary) -> Dictionary:
	var setup: Dictionary = creatures[creature]
	var shots := {}
	if setup.get("indoor", false):
		var actor := _corridor(setup)
		report[creature] = _stats(actor)
		camera.position = Vector3(0.0, EYE, INDOOR_DISTANCE)
		camera.look_at(Vector3(0.0, EYE - 0.2, 0.0))
		shots.bunker = await _shoot()
		_face(actor, setup.get("close", GRAB_DISTANCE), setup.get("focus_height", 0.0))
		shots.close = await _shoot()
	if setup.has("fog"):
		var actor := _fog(setup)
		report[creature] = _stats(actor)
		camera.position = Vector3(0.0, EYE, setup.fog)
		camera.look_at(Vector3(0.0, maxf(EYE, _bounds(actor).get_center().y), 0.0))
		shots.fog = await _shoot()
		if not shots.has("close"):
			camera.position = Vector3(0.0, EYE, setup.close)
			camera.look_at(Vector3(0.0, _bounds(actor).end.y * 0.75, 0.0))
			shots.close = await _shoot()
	return shots


func _face(actor: Node3D, distance: float, focus_height: float) -> void:
	var target := Vector3(0.0, focus_height if focus_height > 0.0 else _bounds(actor).end.y * 0.92, 0.0)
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


func _spawn(setup: Dictionary, parent: Node3D = stage) -> Node3D:
	var actor := (load(setup.model) as PackedScene).instantiate() as Node3D
	parent.add_child(actor)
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
	if not setup.has("clip"): return actor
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


func _corridor(setup: Dictionary, length := CORRIDOR.z) -> Node3D:
	_reset(load("res://world/instances/bunker_lighting.gd").create_environment())
	var kit: RefCounted = load("res://world/building_kit/building_kit.gd").new(1)
	var half := Vector3(CORRIDOR.x, CORRIDOR.y, length) * 0.5
	var middle := (INDOOR_DISTANCE + CORRIDOR.z - length) * 0.5
	kit.box(Vector3(0, -0.1, middle), Vector3(CORRIDOR.x, 0.2, length), &"slab")
	kit.box(Vector3(0, CORRIDOR.y + 0.1, middle), Vector3(CORRIDOR.x, 0.2, length), &"concrete")
	for side: float in [-1.0, 1.0]:
		kit.box(Vector3(side * (half.x + 0.1), half.y, middle), Vector3(0.2, CORRIDOR.y, length), &"concrete")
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
	view.scaling_3d_scale = LOW_LINES / view.size.y
	return _spawn(setup)


func _daylight(background: Color, ambient: float) -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = background
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("9ba9b0")
	environment.ambient_light_energy = ambient
	return environment


func _sun(energy: float, parent: Node3D = stage) -> void:
	var sun := DirectionalLight3D.new()
	sun.light_energy = energy
	sun.shadow_enabled = true
	sun.rotation_degrees = Vector3(-50.0, 35.0, 0.0)
	parent.add_child(sun)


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
