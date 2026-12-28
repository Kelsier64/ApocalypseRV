extends CompositorEffect
class_name SceneFilter
## Ink look with drifting fog banks or torn fog layers for one viewport, on unless the player picks
## the original picture. It runs after transparent surfaces and before the canvas grade. GameSettings owns when it is on; it changes no
## gameplay state and no fog value.
enum Style { ORIGINAL, INK_BANKS, INK_LAYERED }
const SHADER := preload("res://world/scene_filter.glsl")
## Internal height per pixel of outline width.
const OUTLINE_HEIGHT := 360.0
const FOG_LAYERS := 3.0
## The banks lie on the ground the camera travels over, not on each bump of it:
## the camera's usual height above it, and the seconds it takes to follow a slope.
const EYE_HEIGHT := 1.7
const GROUND_RESPONSE := 4.0
const GROUND_JUMP := 20.0

var _device: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID
var _compositor := Compositor.new()
var _camera: WeakRef
var _ground := INF
# Written on the main thread, replaced whole, read by the render thread.
var _look := PackedFloat32Array([0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0])

func _init() -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_build)

func _notification(what: int) -> void:
	if what != NOTIFICATION_PREDELETE or _device == null: return
	if _sampler.is_valid(): _device.free_rid(_sampler)
	if _shader.is_valid(): _device.free_rid(_shader) # Frees the pipeline too.

func _build() -> void:
	_device = RenderingServer.get_rendering_device()
	if _device == null: return
	_shader = _device.shader_create_from_spirv(SHADER.get_spirv())
	_pipeline = _device.compute_pipeline_create(_shader)
	_sampler = _device.sampler_create(RDSamplerState.new())

## Follow the viewport's current camera. ORIGINAL or a missing camera lets go.
func follow(camera: Camera3D, style: Style, strength: float) -> void:
	var held: Camera3D = _camera.get_ref() if _camera != null else null
	var wanted := camera if style != Style.ORIGINAL and strength > 0.0 else null
	if held != wanted:
		if is_instance_valid(held) and held.compositor == _compositor: held.compositor = null
		_camera = weakref(wanted) if wanted != null else null
	if wanted == null: return
	if _compositor.compositor_effects.is_empty(): _compositor.compositor_effects = [self]
	if wanted.compositor != _compositor: wanted.compositor = _compositor
	var environment := _environment(wanted)
	var look := PackedFloat32Array([0.0, 0.0, 1.0, 0.0, 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	if environment != null and environment.fog_enabled:
		var color := environment.fog_light_color.srgb_to_linear() * environment.fog_light_energy
		var depth_fog := environment.fog_mode == Environment.FOG_MODE_DEPTH
		look = PackedFloat32Array([environment.fog_depth_begin, environment.fog_depth_end if depth_fog else 0.0, environment.fog_depth_curve,
			environment.fog_density, 1.0, color.r, color.g, color.b, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0])
	look[4] = strength
	var clock := WorldClock.find(wanted)
	if clock != null and style == Style.INK_BANKS: # layers do not drift
		look[8] = clock.mist_drift.x
		look[9] = clock.mist_drift.z
	var ground := wanted.global_position.y - EYE_HEIGHT
	if absf(ground - _ground) > GROUND_JUMP or not is_finite(_ground): _ground = ground
	_ground = lerpf(_ground, ground, 1.0 - exp(-wanted.get_process_delta_time() / GROUND_RESPONSE))
	look[10] = _ground
	look[11] = FOG_LAYERS if style == Style.INK_LAYERED else 0.0 # 0: banks
	if clock != null and environment == clock.environment:
		look[12] = clock.lit_mist_density()
		look[13] = environment.volumetric_fog_length
		look[14] = clock.filter_banks
	_look = look

## Break the reference from the compositor back to this effect.
func release() -> void:
	follow(null, Style.ORIGINAL, 0.0)
	_compositor.compositor_effects = []

func _environment(camera: Camera3D) -> Environment:
	if camera.environment != null: return camera.environment
	var world := camera.get_world_3d()
	return world.environment if world.environment != null else world.fallback_environment

func _render_callback(_type: int, data: RenderData) -> void:
	if _device == null or not _pipeline.is_valid(): return
	var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene := data.get_render_scene_data()
	if buffers == null or scene == null: return
	var size := buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0: return
	var look := _look
	var projection := scene.get_cam_projection()
	var camera := scene.get_cam_transform()
	var push := PackedFloat32Array([
		projection.x.x, projection.y.y, projection.z.x, projection.z.y,
		projection.z.z, projection.w.z, look[0], look[1],
		look[5], look[6], look[7], look[3],
		camera.basis.x.x, camera.basis.y.x, camera.basis.z.x, camera.origin.x - look[8],
		camera.basis.x.y, camera.basis.y.y, camera.basis.z.y, camera.origin.y - look[10],
		camera.basis.x.z, camera.basis.y.z, camera.basis.z.z, camera.origin.z - look[9],
		look[4], maxf(1.0, roundf(size.y / OUTLINE_HEIGHT)), look[2], look[11],
		look[12], look[13], look[14], 0.0,
	]).to_byte_array()
	# Outlines read neighbouring colors, so write aside and copy the result back.
	var format := RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	var usage := RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT
	var scratch := buffers.create_texture(&"scene_filter", &"result", format, usage, RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	var color := buffers.get_color_layer(0)
	var depth := buffers.get_depth_layer(0)
	_dispatch(color, scratch, depth, push, size)
	push.encode_float(96, -1.0) # look.x: copy only
	_dispatch(scratch, color, depth, push, size)

func _dispatch(source: RID, target: RID, depth: RID, push: PackedByteArray, size: Vector2i) -> void:
	var image := RDUniform.new()
	image.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	image.binding = 0
	image.add_id(target)
	var uniforms := UniformSetCacheRD.get_cache(_shader, 0, [image, _sampled(1, depth), _sampled(2, source)])
	var list := _device.compute_list_begin()
	_device.compute_list_bind_compute_pipeline(list, _pipeline)
	_device.compute_list_bind_uniform_set(list, uniforms, 0)
	_device.compute_list_set_push_constant(list, push, push.size())
	_device.compute_list_dispatch(list, ceili(size.x / 8.0), ceili(size.y / 8.0), 1)
	_device.compute_list_end()

func _sampled(binding: int, texture: RID) -> RDUniform:
	var uniform := RDUniform.new()
	uniform.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	uniform.binding = binding
	uniform.add_id(_sampler)
	uniform.add_id(texture)
	return uniform
