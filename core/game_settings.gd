extends Node
## Local preferences, independent from checkpoint/world simulation state.
signal setting_changed(key: StringName, value: Variant)
signal save_completed(error: Error)
signal window_preview_changed(active: bool)

const DEFAULTS := {
	"window_mode": 1, "vsync": true, "max_fps": 0,
	"render_mode": 0, "render_scale": 1.0, "aa": 0,
	"shadow_quality": 0, "fog_quality": 2, "retro": true,
	"shadow_trim": 0.0, "saturation": 1.0,
	"scene_filter": SceneFilter.Style.INK_BANKS, "filter_strength": 1.0, "filter_interiors": true,
	"sensitivity": 1.0, "invert_y": false, "walk_fov": 75.0,
	"drive_fov": 80.0, "master_volume": 1.0,
	"music_volume": 1.0, "effects_volume": 1.0, "ambience_volume": 1.0,
	"captions": false,
}
const RANGES := {
	"render_scale": Vector2(0.5, 1.0), "shadow_trim": Vector2(-0.5, 1.5),
	"saturation": Vector2(0.0, 1.5), "filter_strength": Vector2(0.0, 1.0),
	"sensitivity": Vector2(0.25, 2.0), "walk_fov": Vector2(60.0, 100.0),
	"drive_fov": Vector2(60.0, 100.0), "master_volume": Vector2(0.0, 1.0),
	"music_volume": Vector2(0.0, 1.0), "effects_volume": Vector2(0.0, 1.0),
	"ambience_volume": Vector2(0.0, 1.0),
}
const AUDIO_BUSES := {
	"music_volume": [&"Music"],
	"effects_volume": [&"Effects", &"UI", &"Self"],
	"ambience_volume": [&"Ambience"],
}
const INPUT_KEYS := ["sensitivity", "invert_y", "walk_fov", "drive_fov"]
const QUALITY_KEYS := ["render_mode", "render_scale", "aa", "shadow_quality", "fog_quality"]
const PRESETS := [
	{"render_mode": 0, "render_scale": 1.0, "aa": 0, "shadow_quality": 0, "fog_quality": 2},
	{"render_mode": 1, "render_scale": 0.5, "aa": 0, "shadow_quality": 1, "fog_quality": 0},
	{"render_mode": 1, "render_scale": 0.75, "aa": 1, "shadow_quality": 2, "fog_quality": 2},
	{"render_mode": 1, "render_scale": 1.0, "aa": 3, "shadow_quality": 3, "fog_quality": 3},
]
var storage_path := "user://display_preferences.cfg"
var last_save_error: Error = OK
var window_preview_seconds := 15.0
var values: Dictionary = DEFAULTS.duplicate()
var _config := ConfigFile.new()
var _dirty := false
var _save_delay := -1.0
var _viewports: Dictionary = {}
var _outdoor_active := true
var _ground_ink := 0.0
var _preview: Dictionary = {}
var _shadow_trim_preview: Variant = null
var _preset := 0
var _applying_preset := false
var _master_mute_sources: Dictionary[int, bool] = {}
var _self_only_sources: Dictionary[int, bool] = {}
var _original_directional_size := 4096
var _original_directional_filter := 2
var _original_positional_filter := 2

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_fit_startup_window()
	_original_directional_size = ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size", 4096)
	_original_directional_filter = ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/soft_shadow_filter_quality", 2)
	_original_positional_filter = ProjectSettings.get_setting("rendering/lights_and_shadows/positional_shadow/soft_shadow_filter_quality", 2)
	load_preferences()
	RenderingServer.frame_pre_draw.connect(_apply_scene_filters)
	register_viewport.call_deferred(get_tree().root)

func _fit_startup_window() -> void:
	if DisplayServer.get_name() == "headless" or get_tree().root.is_embedded(): return
	if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED: return
	var available := DisplayServer.screen_get_usable_rect()
	if available.size.x <= 0 or available.size.y <= 0: return
	var requested := DisplayServer.window_get_size()
	var fitted := UILayout.fitted_window_size(requested, available.size)
	if fitted == requested: return
	DisplayServer.window_set_size(fitted)
	DisplayServer.window_set_position(available.position + (available.size - fitted) / 2)

func get_setting(key: StringName) -> Variant:
	if key == &"quality_preset": return _preset
	return values.get(String(key), DEFAULTS.get(String(key)))

func _section(key: String) -> String:
	if key in INPUT_KEYS: return "input"
	if key in ["master_volume", "captions"] or AUDIO_BUSES.has(key): return "audio"
	return "display"

func _valid(key: String, value: Variant) -> bool:
	if not DEFAULTS.has(key): return false
	if RANGES.has(key):
		if not (value is float or value is int) or not is_finite(float(value)): return false
		var bounds: Vector2 = RANGES[key]
		return float(value) >= bounds.x and float(value) <= bounds.y
	if DEFAULTS[key] is bool: return value is bool
	if not value is int: return false
	match key:
		"window_mode", "render_mode": return value in [0, 1]
		"max_fps": return value in [0, 30, 60, 120, 144]
		"scene_filter": return value in SceneFilter.Style.values()
		"aa", "shadow_quality", "fog_quality": return value >= 0 and value <= 3
	return false

func load_preferences(path: String = "") -> Error:
	if not _preview.is_empty(): cancel_window_preview()
	_shadow_trim_preview = null
	if not path.is_empty(): storage_path = path
	_config = ConfigFile.new()
	var result := _config.load(storage_path)
	values = DEFAULTS.duplicate()
	if result == OK:
		for key: String in DEFAULTS:
			var candidate: Variant = _config.get_value(_section(key), key, DEFAULTS[key])
			if _valid(key, candidate): values[key] = candidate
	_preset = _matching_preset_index()
	var saved_preset: Variant = _config.get_value("display", "quality_preset", _preset)
	if saved_preset is int and saved_preset in [0, 1, 2, 3, 4]:
		_preset = saved_preset if saved_preset == 4 or saved_preset == _preset else 4
	_dirty = false
	_save_delay = -1.0
	last_save_error = OK
	_apply_global()
	_apply_all_viewports()
	for key: String in values: setting_changed.emit(StringName(key), values[key])
	return result

func set_setting(key: StringName, value: Variant, persist: bool = true) -> bool:
	var name := String(key)
	if not _valid(name, value): return false
	if values[name] == value: return true
	values[name] = float(value) if RANGES.has(name) else value
	if name in QUALITY_KEYS and not _applying_preset: _preset = 4
	if persist:
		_dirty = true
		_save_delay = 0.3
	_apply_global(name)
	if name in QUALITY_KEYS:
		_apply_all_viewports()
	elif name in ["retro", "shadow_trim", "saturation"]:
		_apply_scene_colors()
	setting_changed.emit(key, values[name])
	return true

func preview_shadow_trim(value: float) -> void:
	if not _valid("shadow_trim", value) or _shadow_trim_preview == value: return
	_shadow_trim_preview = value
	_apply_scene_colors()

func clear_shadow_trim_preview() -> void:
	if _shadow_trim_preview == null: return
	_shadow_trim_preview = null
	_apply_scene_colors()

func preset_index() -> int:
	return _preset

func _matching_preset_index() -> int:
	for index in PRESETS.size():
		var matches := true
		for key: String in QUALITY_KEYS:
			if values[key] != PRESETS[index][key]: matches = false
		if matches: return index
	return 4

func apply_preset(index: int) -> void:
	if index < 0 or index >= PRESETS.size(): return
	_applying_preset = true
	for key: String in QUALITY_KEYS: set_setting(StringName(key), PRESETS[index][key])
	_applying_preset = false
	_preset = index
	_dirty = true
	_save_delay = 0.3
	setting_changed.emit(&"quality_preset", index)

func reset_category(category: StringName) -> void:
	if String(category) not in ["display", "input", "audio"]: return
	if category == &"display": apply_preset(0)
	for key: String in DEFAULTS:
		if _section(key) != String(category): continue
		if key == "window_mode":
			if values.window_mode != DEFAULTS.window_mode: begin_window_preview(DEFAULTS.window_mode)
		else: set_setting(StringName(key), DEFAULTS[key])

func flush() -> Error:
	if not _dirty: return last_save_error
	_config.set_value("display", "quality_preset", _preset)
	for key: String in values:
		var value: Variant = values[key]
		if key == "window_mode" and not _preview.is_empty(): value = _preview.preference
		_config.set_value(_section(key), key, value)
	last_save_error = _config.save(storage_path)
	_save_delay = -1.0
	if last_save_error == OK: _dirty = false
	save_completed.emit(last_save_error)
	return last_save_error

func supports_volumetric_fog() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

func supports_scene_filter() -> bool:
	return RenderingServer.get_current_rendering_method() == "forward_plus"

## How strongly the scene filter draws outdoors; 0 while it is off.
func scene_filter_strength() -> float:
	return float(values.filter_strength) if int(values.scene_filter) != SceneFilter.Style.ORIGINAL and supports_scene_filter() else 0.0

func supports_vsync_toggle() -> bool:
	return RenderingServer.get_current_rendering_method() != "gl_compatibility" and DisplayServer.get_name() != "headless"

func volumetric_fog_enabled() -> bool:
	return supports_volumetric_fog() and int(values.fog_quality) > 0

func set_temporary_master_mute(source: Node, muted: bool) -> void:
	var id := source.get_instance_id()
	if _master_mute_sources.has(id) == muted: return
	if muted:
		_master_mute_sources[id] = true
	else:
		_master_mute_sources.erase(id)
	_apply_master_audio()

func set_self_only(source: Node, enabled: bool) -> void:
	var id := source.get_instance_id()
	if _self_only_sources.has(id) == enabled: return
	if enabled:
		_self_only_sources[id] = true
	else:
		_self_only_sources.erase(id)
	AudioServer.set_bus_mute(AudioServer.get_bus_index(&"World"), not _self_only_sources.is_empty())
	_apply_bus_volumes()

func _apply_master_audio() -> void:
	var master := AudioServer.get_bus_index("Master")
	if master < 0: return
	var volume := float(values.master_volume)
	AudioServer.set_bus_mute(master, volume <= 0.0 or not _master_mute_sources.is_empty())
	AudioServer.set_bus_volume_db(master, linear_to_db(maxf(0.0001, volume)))

func _apply_bus_volumes(changed: String = "") -> void:
	for key: String in AUDIO_BUSES:
		if not changed.is_empty() and changed != key: continue
		var volume := float(values[key])
		for bus_name: StringName in AUDIO_BUSES[key]:
			var bus := AudioServer.get_bus_index(bus_name)
			var suppressed := not _self_only_sources.is_empty() and bus_name != &"Self"
			AudioServer.set_bus_mute(bus, suppressed or volume <= 0.0)
			AudioServer.set_bus_volume_db(bus, linear_to_db(maxf(0.0001, volume)))

func _apply_global(changed: String = "") -> void:
	if changed.is_empty() or changed == "max_fps": Engine.max_fps = int(values.max_fps)
	if changed.is_empty() or changed == "master_volume": _apply_master_audio()
	_apply_bus_volumes(changed)
	if DisplayServer.get_name() != "headless":
		if _preview.is_empty() and (changed.is_empty() or changed == "window_mode"):
			var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if int(values.window_mode) == 1 else DisplayServer.WINDOW_MODE_WINDOWED
			if DisplayServer.window_get_mode() != mode: DisplayServer.window_set_mode(mode)
		if changed.is_empty() or changed == "vsync":
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if values.vsync or not supports_vsync_toggle() else DisplayServer.VSYNC_DISABLED)
	if DisplayServer.get_name() == "headless": return
	if changed.is_empty() or changed == "shadow_quality":
		var quality := int(values.shadow_quality)
		RenderingServer.directional_shadow_atlas_set_size(_original_directional_size if quality == 0 else (2048 if quality == 1 else 4096), ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/16_bits", true))
		RenderingServer.directional_soft_shadow_filter_set_quality(_original_directional_filter if quality == 0 else quality)
		RenderingServer.positional_soft_shadow_filter_set_quality(_original_positional_filter if quality == 0 else quality)
	if supports_volumetric_fog() and (changed.is_empty() or changed == "fog_quality"):
		var fog := int(values.fog_quality)
		RenderingServer.environment_set_volumetric_fog_volume_size(32 if fog == 1 else (96 if fog == 3 else 64), 96 if fog == 3 else 64)

func register_viewport(viewport: Viewport, indoor: bool = false) -> void:
	var id := viewport.get_instance_id()
	if _viewports.has(id): return
	var layer := CanvasLayer.new()
	layer.name = "VideoEffects"
	layer.layer = 0
	viewport.add_child(layer)
	var effect := ColorRect.new()
	effect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	effect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var material := ShaderMaterial.new()
	material.shader = preload("res://world/terrain/retro.gdshader")
	material.set_shader_parameter("san_amount", 0.0)
	effect.material = material
	layer.add_child(effect)
	_viewports[id] = {"viewport": weakref(viewport), "indoor": indoor, "effect": weakref(effect), "atlas": viewport.positional_shadow_atlas_size}
	viewport.size_changed.connect(_apply_viewport.bind(id))
	_apply_viewport(id)

func viewport_effect(viewport: Viewport) -> ColorRect:
	var entry: Dictionary = _viewports.get(viewport.get_instance_id(), {})
	return entry.effect.get_ref() as ColorRect if not entry.is_empty() else null

func set_san_vision(viewport: Viewport, profile: int, amount: float, elapsed: float) -> void:
	var effect := viewport_effect(viewport)
	if effect == null: return
	var material := effect.material as ShaderMaterial
	material.set_shader_parameter("san_profile", profile)
	material.set_shader_parameter("san_amount", amount)
	material.set_shader_parameter("san_elapsed", elapsed)
	_update_grade_visibility(effect, _viewports[viewport.get_instance_id()].indoor)

func set_outdoor_active(active: bool) -> void:
	if _outdoor_active == active: return
	_outdoor_active = active
	_apply_all_viewports()

func _apply_all_viewports() -> void:
	for id: int in _viewports.keys(): _apply_viewport(id)

func _apply_viewport(id: int) -> void:
	if not _viewports.has(id): return
	var entry: Dictionary = _viewports[id]
	var viewport := entry.viewport.get_ref() as Viewport
	if viewport == null:
		_viewports.erase(id)
		return
	var indoor: bool = entry.indoor
	var legacy_scale := minf(1.0, 540.0 / maxf(1.0, viewport.get_visible_rect().size.y)) if not indoor and _outdoor_active else 1.0
	viewport.scaling_3d_scale = legacy_scale if int(values.render_mode) == 0 else float(values.render_scale)
	viewport.msaa_3d = Viewport.MSAA_2X if int(values.aa) == 2 else (Viewport.MSAA_4X if int(values.aa) == 3 else Viewport.MSAA_DISABLED)
	viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA if int(values.aa) == 1 else Viewport.SCREEN_SPACE_AA_DISABLED
	viewport.positional_shadow_atlas_size = int(entry.atlas) if int(values.shadow_quality) == 0 else (2048 if int(values.shadow_quality) == 1 else 4096)
	_apply_scene_color(entry)

## Cameras change while driving, watching a cutscene or entering a building, so
## each viewport's filter looks up its current camera every frame.
func _apply_scene_filters() -> void:
	# The terrain draws the filter's pen marks itself, because only it knows the soil.
	var ground_ink := scene_filter_strength()
	if ground_ink != _ground_ink:
		_ground_ink = ground_ink
		RenderingServer.global_shader_parameter_set(&"ground_ink", ground_ink)
	for id: int in _viewports.keys():
		var entry: Dictionary = _viewports[id]
		var viewport := entry.viewport.get_ref() as Viewport
		var filter: SceneFilter = entry.get("filter")
		if viewport == null: continue
		var active: bool = int(values.scene_filter) != SceneFilter.Style.ORIGINAL and supports_scene_filter() and (bool(values.filter_interiors) or not entry.indoor)
		if not active:
			_drop_filter(entry)
			continue
		if filter == null:
			filter = SceneFilter.new()
			entry.filter = filter
		filter.follow(viewport.get_camera_3d(), int(values.scene_filter), float(values.filter_strength))

func _drop_filter(entry: Dictionary) -> void:
	if not entry.has("filter"): return
	entry.filter.release()
	entry.erase("filter")

func _apply_scene_colors() -> void:
	for entry: Dictionary in _viewports.values(): _apply_scene_color(entry)

func _apply_scene_color(entry: Dictionary) -> void:
	var effect := entry.effect.get_ref() as ColorRect
	if effect == null: return
	var indoor: bool = entry.indoor
	var retro_enabled := bool(values.retro) and not indoor
	var shadow_trim: float = float(values.shadow_trim) if _shadow_trim_preview == null else _shadow_trim_preview
	var material := effect.material as ShaderMaterial
	material.set_shader_parameter("retro_enabled", retro_enabled)
	material.set_shader_parameter("shadow_trim", shadow_trim)
	material.set_shader_parameter("saturation", float(values.saturation))
	_update_grade_visibility(effect, indoor)

func _update_grade_visibility(effect: ColorRect, indoor: bool) -> void:
	var material := effect.material as ShaderMaterial
	var base_grade: bool = material.get_shader_parameter("retro_enabled") or material.get_shader_parameter("shadow_trim") != 0.0 or values.saturation != 1.0
	var san_active: bool = material.get_shader_parameter("san_amount") > 0.0
	effect.visible = (indoor or _outdoor_active) and (base_grade or san_active)

func begin_window_preview(mode: int) -> bool:
	if mode not in [0, 1]: return false
	if not _preview.is_empty(): cancel_window_preview()
	if int(values.window_mode) == mode: return false
	_preview = {"preference": values.window_mode, "deadline": Time.get_ticks_msec() + int(window_preview_seconds * 1000.0)}
	if DisplayServer.get_name() != "headless":
		_preview.native_mode = DisplayServer.window_get_mode()
		_preview.size = DisplayServer.window_get_size()
		_preview.position = DisplayServer.window_get_position()
	values.window_mode = mode
	if DisplayServer.get_name() != "headless": DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if mode == 1 else DisplayServer.WINDOW_MODE_WINDOWED)
	setting_changed.emit(&"window_mode", mode)
	window_preview_changed.emit(true)
	return true

func preview_remaining() -> float:
	return maxf(0.0, (float(_preview.deadline) - Time.get_ticks_msec()) / 1000.0) if not _preview.is_empty() else 0.0

func confirm_window_preview() -> void:
	if _preview.is_empty(): return
	_preview.clear()
	_dirty = true
	flush()
	window_preview_changed.emit(false)

func cancel_window_preview() -> void:
	if _preview.is_empty(): return
	values.window_mode = _preview.preference
	if DisplayServer.get_name() != "headless":
		DisplayServer.window_set_mode(_preview.native_mode)
		if _preview.native_mode == DisplayServer.WINDOW_MODE_WINDOWED:
			var available := DisplayServer.screen_get_usable_rect()
			var size: Vector2i = _preview.size.min(available.size)
			DisplayServer.window_set_size(size)
			DisplayServer.window_set_position(Vector2i(Vector2(_preview.position).clamp(Vector2(available.position), Vector2(available.end - size))))
	_preview.clear()
	setting_changed.emit(&"window_mode", values.window_mode)
	window_preview_changed.emit(false)

func _process(delta: float) -> void:
	if not _preview.is_empty() and preview_remaining() <= 0.0: cancel_window_preview()
	if _save_delay >= 0.0:
		_save_delay -= delta
		if _save_delay <= 0.0: flush()
	for id: int in _viewports.keys():
		if _viewports[id].viewport.get_ref() != null: continue
		_drop_filter(_viewports[id])
		_viewports.erase(id)

func _exit_tree() -> void:
	cancel_window_preview()
	flush()
	for id: int in _viewports: _drop_filter(_viewports[id])
