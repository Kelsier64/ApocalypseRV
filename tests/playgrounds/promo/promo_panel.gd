extends PanelContainer
## Director panel: pick a shot, stage items, set the environment, choose cameras and edit the rail.
## Shown on a top layer while the game is paused; never part of the footage.

signal load_requested(id: String, variant: int)

var director: Node
var _shots: ItemList
var _variant: SpinBox
var _title: Label
var _steps: Label
var _error: Label
var _location_controls: VBoxContainer
var _location: OptionButton
var _teleport_button: Button
var _trigger_button: Button
var _invulnerable: CheckButton
var _clean: CheckButton
var _slow: OptionButton
var _items: OptionButton
var _spawn_button: Button
var _spawn_status: Label
var _time: HSlider
var _time_readout: Label
var _weather: OptionButton
var _wind: OptionButton
var _fill_row: HBoxContainer
var _fill_energy: SpinBox
var _fov: HSlider
var _rail_info: Label
var _duration: SpinBox
var _ease: CheckBox
var _syncing := false

func build(shot_rows: Array) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_preset(Control.PRESET_FULL_RECT)
	offset_left = 40
	offset_top = 40
	offset_right = -40
	offset_bottom = -40
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.07, 0.08, 0.94)
	style.set_content_margin_all(16)
	add_theme_stylebox_override("panel", style)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 18)
	add_child(columns)

	var left := VBoxContainer.new()
	left.custom_minimum_size.x = 380
	columns.add_child(left)
	left.add_child(_heading("Shots"))
	_shots = ItemList.new()
	_shots.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for row: Dictionary in shot_rows:
		_shots.add_item("%s   %s" % [row.id, row.title])
		_shots.set_item_metadata(_shots.item_count - 1, row)
	_shots.item_selected.connect(_on_shot_selected)
	_shots.item_activated.connect(func(_index): _load_selected())
	left.add_child(_shots)
	var load_row := HBoxContainer.new()
	left.add_child(load_row)
	load_row.add_child(_text("Variant"))
	_variant = SpinBox.new()
	_variant.min_value = 0
	load_row.add_child(_variant)
	load_row.add_child(_button("Load shot", _load_selected))

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	columns.add_child(scroll)
	var right := VBoxContainer.new()
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right.add_theme_constant_override("separation", 10)
	scroll.add_child(right)
	_title = Label.new()
	_title.add_theme_font_size_override("font_size", 22)
	right.add_child(_title)
	_steps = Label.new()
	_steps.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(_steps)
	_error = Label.new()
	_error.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error.add_theme_color_override("font_color", Color(1.0, 0.45, 0.4))
	right.add_child(_error)

	_location_controls = VBoxContainer.new()
	right.add_child(_location_controls)
	_location_controls.add_child(_heading("Location"))
	var locations := HFlowContainer.new()
	_location_controls.add_child(locations)
	_location = OptionButton.new()
	locations.add_child(_location)
	_teleport_button = _button("Teleport to approach", func(): director.teleport_to_location(_location.selected))
	locations.add_child(_teleport_button)
	_location_controls.hide()

	right.add_child(_heading("Take"))
	var take := HFlowContainer.new()
	right.add_child(take)
	_trigger_button = _button("Trigger  [F3]", func(): director.close_panel_and(director.trigger))
	take.add_child(_trigger_button)
	take.add_child(_button("Restart shot", func(): director.restart()))
	_clean = CheckButton.new()
	_clean.text = "Clean view  [F12]"
	_clean.toggled.connect(_relay.bind("set_clean"))
	take.add_child(_clean)
	_invulnerable = CheckButton.new()
	_invulnerable.text = "Invulnerable"
	_invulnerable.toggled.connect(_relay.bind("set_invulnerable"))
	take.add_child(_invulnerable)
	take.add_child(_text("Speed  [F8]"))
	_slow = OptionButton.new()
	for scale in director.SLOW_SCALES: _slow.add_item("%sx" % str(scale))
	_slow.item_selected.connect(_relay.bind("set_slow_index"))
	take.add_child(_slow)

	_build_items(right)
	_build_environment(right)

	right.add_child(_heading("Camera  [F4 cycles Player / Free / Follow]"))
	var camera := HFlowContainer.new()
	right.add_child(camera)
	camera.add_child(_button("Player view", func(): director.close_panel_and(director.use_player_camera)))
	camera.add_child(_button("Free camera", func(): director.close_panel_and(director.use_free_camera)))
	camera.add_child(_button("Follow: keep framing", func(): director.close_panel_and(director.follow_subject)))
	for preset in director.FOLLOW_PRESETS:
		camera.add_child(_button("Follow: " + preset, func(): director.close_panel_and(director.follow_preset.bind(preset))))
	var lens := HBoxContainer.new()
	right.add_child(lens)
	lens.add_child(_text("Field of view"))
	_fov = HSlider.new()
	_fov.min_value = 20
	_fov.max_value = 100
	_fov.step = 1
	_fov.custom_minimum_size.x = 260
	_fov.value_changed.connect(_relay.bind("set_fov"))
	lens.add_child(_fov)

	right.add_child(_heading("Rail  [free camera: Enter adds a key, Backspace removes the last]"))
	var rail := HFlowContainer.new()
	right.add_child(rail)
	rail.add_child(_button("Add key here", func(): director.add_keyframe()))
	rail.add_child(_button("Remove last", func(): director.remove_keyframe()))
	rail.add_child(_button("Clear", func(): director.clear_rail()))
	rail.add_child(_button("Play rail", func(): director.close_panel_and(director.play_rail)))
	rail.add_child(_button("Save rail", func(): director.save_rail()))
	var timing := HBoxContainer.new()
	right.add_child(timing)
	timing.add_child(_text("Duration (s)"))
	_duration = SpinBox.new()
	_duration.min_value = 1
	_duration.max_value = 120
	_duration.step = 0.5
	_duration.value_changed.connect(_relay.bind("set_rail_duration"))
	timing.add_child(_duration)
	_ease = CheckBox.new()
	_ease.text = "Ease in and out"
	_ease.toggled.connect(_relay.bind("set_rail_ease"))
	timing.add_child(_ease)
	_rail_info = Label.new()
	right.add_child(_rail_info)

	var keys := Label.new()
	keys.text = "F2 panel   F3 cue (when available)   F4 camera   F8 speed   F12 clean view\nFree camera: mouse look, WASD move, Space/Shift up/down, wheel speed, Z/X zoom"
	keys.add_theme_color_override("font_color", Color(0.7, 0.74, 0.78))
	keys.size_flags_vertical = Control.SIZE_SHRINK_END
	right.add_child(keys)

func _build_items(parent: VBoxContainer) -> void:
	parent.add_child(_heading("Items"))
	var controls := HFlowContainer.new()
	parent.add_child(controls)
	_items = OptionButton.new()
	_items.add_item("Select an item")
	_items.set_item_disabled(0, true)
	_items.item_selected.connect(func(_index: int): _update_spawn_button())
	controls.add_child(_items)
	_spawn_button = _button("Spawn item", _spawn_selected_item)
	controls.add_child(_spawn_button)
	_spawn_status = _text("")
	_spawn_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_spawn_status.hide()
	parent.add_child(_spawn_status)

func _populate_items() -> void:
	var choices: Array[Dictionary] = []
	for path: String in SaveSceneCatalog.item_scene_paths():
		var scene := load(path) as PackedScene
		if scene == null: continue
		var node := scene.instantiate()
		if node is Item:
			var item := node as Item
			var display_name := item.definition.display_name if item.definition != null else item.item_name
			choices.append({"name": display_name, "path": path})
		node.free()
	choices.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	for choice in choices:
		_items.add_item(choice.name)
		_items.set_item_metadata(_items.item_count - 1, choice.path)

func _update_spawn_button() -> void:
	_spawn_button.disabled = not director.world.take_ready or _items.selected <= 0
	_spawn_status.hide()

func _spawn_selected_item() -> void:
	if _spawn_button.disabled: return
	_spawn_status.text = director.spawn_item(_items.get_selected_metadata())
	_spawn_status.visible = not _spawn_status.text.is_empty()

func _build_environment(parent: VBoxContainer) -> void:
	parent.add_child(_heading("Environment"))
	var controls := HFlowContainer.new()
	controls.add_theme_constant_override("h_separation", 16)
	parent.add_child(controls)
	var time := HBoxContainer.new()
	controls.add_child(time)
	time.add_child(_text("Time"))
	_time = HSlider.new()
	_time.max_value = WorldClock.DAY_SECONDS / 60.0 - 1.0
	_time.step = 1.0
	_time.custom_minimum_size.x = 160
	_time.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_time.value_changed.connect(_on_time_changed)
	time.add_child(_time)
	_time_readout = _text("00:00")
	time.add_child(_time_readout)
	var weather := HBoxContainer.new()
	controls.add_child(weather)
	weather.add_child(_text("Weather"))
	_weather = OptionButton.new()
	_weather.add_item("Custom")
	_weather.set_item_disabled(0, true)
	for preset: String in director.WEATHER_PRESETS:
		_weather.add_item(preset.replace("_", " ").capitalize())
		_weather.set_item_metadata(_weather.item_count - 1, preset)
	_weather.item_selected.connect(func(index: int): _relay(_weather.get_item_metadata(index), "set_weather_preset"))
	weather.add_child(_weather)
	var wind := HBoxContainer.new()
	controls.add_child(wind)
	wind.add_child(_text("Wind"))
	_wind = OptionButton.new()
	_wind.add_item("Natural")
	for description: String in WorldWind.DESCRIPTIONS: _wind.add_item(description)
	_wind.item_selected.connect(func(index: int): _relay(index - 1, "set_wind_tier"))
	wind.add_child(_wind)
	_fill_row = HBoxContainer.new()
	controls.add_child(_fill_row)
	_fill_row.add_child(_text("Fill light"))
	_fill_energy = SpinBox.new()
	_fill_energy.max_value = 1.0
	_fill_energy.step = 0.01
	_fill_energy.value_changed.connect(_relay.bind("set_fill_light_energy"))
	_fill_row.add_child(_fill_energy)

func _on_time_changed(minutes: float) -> void:
	_update_time_readout(roundi(minutes))
	_relay(minutes, "set_time_of_day")

func _update_time_readout(minutes: int) -> void:
	_time_readout.text = "%02d:%02d" % [floori(minutes / 60.0), minutes % 60]

func refresh() -> void:
	_syncing = true
	var world: Node = director.world
	var current := -1
	for index in _shots.item_count:
		if _shots.get_item_metadata(index).id == world.shot_id: current = index
	if current >= 0 and not _shots.is_selected(current):
		_shots.select(current)
		_shots.ensure_current_is_visible()
	_show_shot(world.shot_id, world.variant)
	_error.text = director.error
	_trigger_button.visible = not world.shot.get("live_only", false)
	_location_controls.visible = world.shot.has("compass_locations")
	if _location_controls.visible:
		_location.clear()
		for location: Dictionary in world.stage.locations: _location.add_item(location.label)
		_location.select(world.stage.current_location)
		_teleport_button.disabled = not world.stage.can_teleport(world)
	if world.take_ready and _items.item_count == 1: _populate_items()
	_update_spawn_button()
	_clean.button_pressed = director.clean
	_invulnerable.button_pressed = is_instance_valid(world.actor) and world.actor.invulnerable
	_slow.selected = director.slow_index
	var clock: WorldClock = director.clock
	var minutes := floori(fposmod(clock.elapsed_seconds, WorldClock.DAY_SECONDS) / 60.0)
	_time.set_value_no_signal(minutes)
	_update_time_readout(minutes)
	_time.editable = world.take_ready
	_weather.disabled = not world.take_ready
	_weather.select(director.WEATHER_PRESETS.values().find(clock.weather.sample()) + 1)
	_wind.disabled = not world.take_ready
	_wind.select(clock.wind.override_tier + 1)
	var fill: DirectionalLight3D = world.fill_light
	_fill_row.visible = is_instance_valid(fill)
	_fill_energy.editable = world.take_ready
	if _fill_row.visible: _fill_energy.set_value_no_signal(fill.light_energy)
	_fov.value = director.current_fov()
	var rail: RefCounted = director.rail
	_duration.value = rail.duration
	_ease.button_pressed = rail.ease_ends
	_rail_info.text = "%d keys   %s" % [rail.size(), ["no rail", "generated for this shot", "saved", "edited, not saved"][rail.source]]
	_syncing = false

## Forwards a control change to the director unless refresh() is writing it.
func _relay(value: Variant, method: String) -> void:
	if not _syncing: director.call(method, value)

func _on_shot_selected(index: int) -> void:
	var row: Dictionary = _shots.get_item_metadata(index)
	_show_shot(row.id, 0 if row.id != director.world.shot_id else director.world.variant)

func _show_shot(id: String, variant: int) -> void:
	var row := _row(id)
	if row.is_empty(): return
	_variant.max_value = row.variants
	_variant.value = variant
	_variant.editable = row.variants > 0
	var loaded: bool = id == director.world.shot_id
	_title.text = "%s  %s%s" % [id, row.title, "" if loaded else "   (not loaded)"]
	_steps.text = row.steps if row.live_only else "F3: %s\n\n%s" % [row.action, row.steps]

func _load_selected() -> void:
	var selected := _shots.get_selected_items()
	if selected.is_empty(): return
	var row: Dictionary = _shots.get_item_metadata(selected[0])
	load_requested.emit(row.id, int(_variant.value))

func _row(id: String) -> Dictionary:
	for index in _shots.item_count:
		var row: Dictionary = _shots.get_item_metadata(index)
		if row.id == id: return row
	return {}

func _heading(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_color_override("font_color", Color(0.95, 0.78, 0.35))
	return label

func _text(text: String) -> Label:
	var label := Label.new()
	label.text = text
	return label

func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	return button
