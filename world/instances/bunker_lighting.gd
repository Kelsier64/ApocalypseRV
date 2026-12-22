extends RefCounted
class_name BunkerLighting
## Version-2 room presentation. Keep this ranking stable for saved layouts.
const DARK_FRACTION := 0.6
const FAULT_CHANCE := 0.25
const AMBIENT_ENERGY := 0.0
## Bright pools at each fixture with a steep falloff, leaving corners dark.
const FIXTURE_GAIN := 2.6
const FIXTURE_ATTENUATION := 2.0
const OFF_MATERIAL: Material = preload("res://world/poi_kit/materials/bunker/lamp_off.tres")

static func create_environment() -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color.WHITE
	environment.ambient_light_energy = AMBIENT_ENERGY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	# Contact shading grounds fixtures and furniture in the dark interior.
	environment.ssao_enabled = true
	environment.ssao_radius = 0.3
	environment.ssao_intensity = 0.8
	return environment

static func dark_room_ids(layout: Dictionary, profile: InteriorProfile = InteriorLayout.PROFILE) -> Array[String]:
	var candidates: Array[Dictionary] = []
	for room: Dictionary in layout.rooms:
		var definition := profile.room(room.definition, room.content_version)
		if definition == null or definition.role != &"ordinary": continue
		# Per-room ranking uses no layout/content/global RNG and survives tree order changes.
		var rank := ("bunker-lights-v1:%d:%s" % [int(layout.seed), room.id]).sha256_text()
		candidates.append({"id": str(room.id), "rank": rank})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.id < b.id if a.rank == b.rank else a.rank < b.rank)
	var result: Array[String] = []
	for i in roundi(candidates.size() * DARK_FRACTION): result.append(candidates[i].id)
	return result

static func apply(room: PoiRoom, _definition: InteriorRoomDefinition, dark: bool) -> void:
	room.set_meta("bunker_dark", dark)
	for child in room.find_children("*", "Light3D", true, false):
		var light := child as Light3D
		light.visible = not dark
		light.light_energy *= FIXTURE_GAIN
		light.shadow_enabled = true
		light.shadow_bias = 0.05
		light.light_size = maxf(light.light_size, 0.12)
		light.distance_fade_enabled = true
		light.distance_fade_begin = 32.0
		light.distance_fade_length = 8.0
		if light is OmniLight3D:
			light.omni_range = minf(light.omni_range, 7.5)
			# Concentrate the light around each fixture instead of filling the room.
			light.omni_attenuation = maxf(light.omni_attenuation, FIXTURE_ATTENUATION)
	for child in room.find_children("LampTube*", "MeshInstance3D", true, false):
		if dark:
			child.set_meta(&"powered_material", child.material_override)
			child.material_override = OFF_MATERIAL

## Persistent room lighting, independent of a faulty lamp's flicker frame.
static func is_dark(room: PoiRoom) -> bool:
	return room.get_meta(&"bunker_dark", false)


## Only previously unlit rooms need switching. Existing faults keep their timers.
static func restore_power(room: PoiRoom, bunker_seed: int, broken_chance: float) -> void:
	var visuals := room.get_node("Visuals")
	var tubes := visuals.find_children("LampTube*", "MeshInstance3D", true, false)
	var lit := false
	for light: Light3D in visuals.find_children("*", "Light3D", true, false):
		var rng := RandomNumberGenerator.new()
		rng.seed = ("bunker-broken:%d:%s:%s" % [bunker_seed, room.name, room.get_path_to(light)]).sha256_text().substr(0, 15).hex_to_int()
		if rng.randf() < broken_chance: continue
		light.visible = true
		lit = true
		var tube := _nearest_tube(light, tubes)
		if tube != null:
			tube.material_override = tube.get_meta(&"powered_material")
			tubes.erase(tube)
	room.set_meta(&"bunker_dark", not lit)
	if lit:
		for fixture in room.get_node("Furnishings").get_children():
			var screen := fixture.get_node_or_null("Display") as MeshInstance3D
			if screen != null:
				var material := screen.material_override as StandardMaterial3D
				material.emission_enabled = true
		add_faults(room, bunker_seed, str(room.name))


static func _nearest_tube(light: Light3D, tubes: Array[Node]) -> MeshInstance3D:
	var tube: MeshInstance3D
	var nearest := 0.85
	for candidate: MeshInstance3D in tubes:
		var distance := light.global_position.distance_to(candidate.global_position)
		if distance >= nearest: continue
		tube = candidate
		nearest = distance
	return tube

static func add_faults(room: PoiRoom, bunker_seed: int, room_id: String) -> void:
	if room.get_meta(&"bunker_dark", false): return
	var visuals := room.get_node("Visuals")
	var tubes := visuals.find_children("LampTube*", "MeshInstance3D", true, false)
	for light: Light3D in visuals.find_children("*", "Light3D", true, false):
		if not light.visible: continue
		var rng := RandomNumberGenerator.new()
		var key := "bunker-fault-v1:%d:%s:%s" % [bunker_seed, room_id, room.get_path_to(light)]
		rng.seed = key.sha256_text().substr(0, 15).hex_to_int()
		if rng.randf() >= FAULT_CHANCE: continue
		var tube := _nearest_tube(light, tubes)
		light.set_meta(&"bunker_fault", true)
		var lens: StandardMaterial3D
		var emission := 0.0
		if tube != null:
			tubes.erase(tube)
			lens = tube.get_active_material(0).duplicate()
			emission = lens.emission_energy_multiplier
		var energy := light.light_energy
		var set_level := func(level: float):
			light.light_energy = energy * level
			light.visible = level > 0.0
			if tube != null:
				lens.emission_energy_multiplier = emission * level
				tube.material_override = lens if level > 0.0 else OFF_MATERIAL
		_flicker(light, set_level, rng, true)


static func _flicker(light: Light3D, set_level: Callable, rng: RandomNumberGenerator, first: bool) -> void:
	var tween := light.create_tween()
	tween.tween_interval(rng.randf_range(1.5, 7.0) if first else rng.randf_range(9.0, 23.0))
	# Short dips followed by a longer outage, like the roadside lamp's burst fault.
	for i in rng.randi_range(2, 4):
		var dip := rng.randf_range(0.18, 0.4)
		tween.tween_method(set_level, 1.0, dip, 0.09)
		tween.tween_interval(rng.randf_range(0.08, 0.19))
		tween.tween_method(set_level, dip, 1.0, 0.1)
		tween.tween_interval(rng.randf_range(0.24, 0.5))
	tween.tween_method(set_level, 1.0, 0.0, 0.10)
	tween.tween_interval(rng.randf_range(0.55, 1.25))
	tween.tween_method(set_level, 0.0, 1.0, 0.38)
	tween.finished.connect(_flicker.bind(light, set_level, rng, false))
