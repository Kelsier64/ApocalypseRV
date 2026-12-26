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

## Tube stock. Rooms mostly keep the tubes their purpose was fitted with.
const COOL := Color(0.74, 0.83, 0.92)
const WARM := Color(0.98, 0.83, 0.62)
const GREEN := Color(0.79, 0.90, 0.71)
const PLAIN := Color(0.82, 0.86, 0.72)
const TONES: Array[Color] = [COOL, WARM, GREEN, PLAIN]
const ROOM_TONES := {
	&"small_01": WARM, &"small_02": WARM, &"small_03": COOL,
	&"medium_01": WARM, &"medium_02": COOL,
	&"large_01": GREEN, &"large_02": PLAIN,
	&"hall_01": COOL, &"hall_02": GREEN, &"hall_03": WARM,
}
const ODD_TUBE_CHANCE := 0.3
## Share of a tube's light that shows in the haze right below it.
const TUBE_HAZE := 0.6
## Haze-free radius around each lamp. Light there is so steep that single coarse
## fog cells would flash as the camera moves.
const CLEAR_AIR_RADIUS := 0.4
const CLEAR_AIR := preload("res://world/instances/lamp_clear_air.tres")
## Lit ordinary rooms left on their battery emergency lamps.
const EMERGENCY_CHANCE := 0.18
const EMERGENCY_COLOR := Color(1.0, 0.19, 0.11)
const EMERGENCY_HEIGHT := 2.25
const PLACEMENT_RULES := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const EMERGENCY_CASE := preload("res://assets/models/bunker_room_furniture/emergency_case.res")
const EMERGENCY_LENS := preload("res://assets/models/bunker_room_furniture/emergency_lens.res")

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

## Seeded tube colour and output. Which rooms are lit does not change.
static func vary(room: PoiRoom, bunker_seed: int, room_id: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("bunker-tone-v1:%d:%s" % [bunker_seed, room_id]).sha256_text().substr(0, 15).hex_to_int()
	var tone: Color = ROOM_TONES.get(room.room_id, PLAIN)
	if rng.randf() < ODD_TUBE_CHANCE: tone = TONES[rng.randi() % TONES.size()]
	var visuals := room.get_node("Visuals")
	var tubes := visuals.find_children("LampTube*", "MeshInstance3D", true, false)
	var lights := visuals.find_children("*", "Light3D", true, false)
	var fixed: bool = room.room_id in [&"entry", &"stairs"]
	var emergency := rng.randf() < EMERGENCY_CHANCE and not fixed and not is_dark(room)
	for light: Light3D in lights:
		# Old tubes in one room no longer match each other.
		var output := rng.randf_range(0.65, 1.3)
		_clear_air(light)
		var tube := _nearest_tube(light, tubes)
		if emergency and _fit_emergency(room, light, rng):
			if tube != null: tube.material_override = OFF_MATERIAL
			continue
		light.light_color = tone
		light.light_volumetric_fog_energy = TUBE_HAZE
		light.light_energy *= output
		if tube == null: continue
		tubes.erase(tube)
		var dark := tube.has_meta(&"powered_material")
		var lens := (tube.get_meta(&"powered_material") if dark else tube.get_active_material(0)).duplicate() as StandardMaterial3D
		lens.emission = tone.darkened(0.15)
		lens.emission_energy_multiplier *= output
		if dark: tube.set_meta(&"powered_material", lens)
		else: tube.material_override = lens


## The pocket follows its lamp when moved, switched or faulty.
## Only Forward+ has volumetric fog; OpenGL rejects the fog shader.
static func _clear_air(light: Light3D) -> void:
	if not ForestFog.supported(): return
	var pocket := FogVolume.new()
	pocket.name = "ClearAir"
	pocket.shape = RenderingServer.FOG_VOLUME_SHAPE_ELLIPSOID
	pocket.size = Vector3.ONE * CLEAR_AIR_RADIUS * 2.0
	pocket.material = CLEAR_AIR
	light.add_child(pocket)


## Move a ceiling light into a red bulkhead lamp on a clear stretch of wall.
static func _fit_emergency(room: PoiRoom, light: Light3D, rng: RandomNumberGenerator) -> bool:
	var geometry := PLACEMENT_RULES.room_geometry(room)
	var half := room.footprint * 0.5
	var poses: Array[Transform3D] = []
	for wall in geometry.walls:
		if wall.position.y > EMERGENCY_HEIGHT - 0.2 or wall.end.y < EMERGENCY_HEIGHT + 0.4: continue
		var center := wall.get_center()
		var along_z := wall.size.z > wall.size.x
		if (wall.size.z if along_z else wall.size.x) < 0.5: continue
		var inward := Vector3(-signf(center.x), 0, 0) if along_z else Vector3(0, 0, -signf(center.z))
		var face := center + inward * (wall.size.x if along_z else wall.size.z) * 0.5
		if along_z: face.z = clampf(light.position.z + rng.randf_range(-0.8, 0.8), wall.position.z + 0.2, wall.end.z - 0.2)
		else: face.x = clampf(light.position.x + rng.randf_range(-0.8, 0.8), wall.position.x + 0.2, wall.end.x - 0.2)
		face.y = EMERGENCY_HEIGHT
		if absf(face.x) > half.x or absf(face.z) > half.y: continue
		var pose := Transform3D(Basis.looking_at(-inward), face + inward * 0.062)
		var body := (pose * EMERGENCY_CASE.get_aabb()).grow(0.04)
		if geometry.obstacles.any(func(box: AABB): return box != wall and box.intersects(body)): continue
		if geometry.doorways.any(func(door): return (door.pose * door.volume(0.0)).intersects(body)): continue
		poses.append(pose)
	if poses.is_empty(): return false
	var pose := poses[rng.randi() % poses.size()]
	var visuals := room.get_node("Visuals")
	for mesh: Mesh in [EMERGENCY_CASE, EMERGENCY_LENS]:
		var part := MeshInstance3D.new()
		part.name = "EmergencyCase" if mesh == EMERGENCY_CASE else "LampTubeEmergency"
		part.mesh = mesh
		part.transform = pose
		# The lamp sits behind its own lens and would shadow the whole room.
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		visuals.add_child(part, true)
	light.position = pose * Vector3(0, 0.12, 0.16)
	light.light_color = EMERGENCY_COLOR
	return true


## Persistent room lighting, independent of a faulty lamp's flicker frame.
static func is_dark(room: PoiRoom) -> bool:
	return room.get_meta(&"bunker_dark", false)


## Puts out a finished room's lamps for good. Power brings them back like those of any dark room.
static func darken(room: PoiRoom) -> void:
	room.set_meta(&"bunker_dark", true)
	var visuals := room.get_node("Visuals")
	for light: Light3D in visuals.find_children("*", "Light3D", true, false):
		if light.has_meta(&"fault_tween"): (light.get_meta(&"fault_tween") as Tween).kill()
		light.visible = false
	for tube: MeshInstance3D in visuals.find_children("LampTube*", "MeshInstance3D", true, false):
		tube.set_meta(&"powered_material", tube.material_override)
		tube.material_override = OFF_MATERIAL
	for fixture in room.get_node("Furnishings").get_children():
		var screen := fixture.get_node_or_null("Display") as MeshInstance3D
		if screen != null and screen.material_override is StandardMaterial3D: screen.material_override.emission_enabled = false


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
	light.set_meta(&"fault_tween", tween)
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
