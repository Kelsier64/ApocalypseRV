class_name AntennaTower
extends Node3D
## The relay station's roof tower: its warning lamps and the ring of horns that speaks to the yard.
## The origin is on the roof deck; +Z faces the building's front.

const KIT := preload("res://assets/models/dispatch_network/antenna_tower.glb")
const GLOW := preload("res://assets/models/dispatch_network/warning_glow.gdshader")
const HORNS := 7.75 ## Height of the ring of horns.
const HORN_DB := 4.0
const ECHO_DB := -9.0 ## The echo beside the direct sound.
const HORN_SIZE := 24.0 ## Distance at which the horns have their full level.
const HORN_REACH := 350.0
const BREATH := 4.0 ## Seconds from one full glow to the next.
const EMBER := 0.14 ## What is left at the darkest moment.
const DECK := 0.26 ## Roof slab above the top of its volume.
const FOOT := 2.3 ## Half width of the plinths.
const CABINET := 3.6 ## Reach on the cabinet's side.
const PARAPET := 0.4
const FACADE := 2.3 ## How far a taller wing's wall may stand out beside a lower roof.
const WALKWAY := 0.4 ## Least gap to the roof plant.
const MARGIN := 4.6 ## Preferred distance to the roof's edge, so the horns stay over it.

var online := true
var level := 0.0
var horns := AudioStreamPlayer3D.new()
var _echo := AudioStreamPlayer3D.new()
var _lens: StandardMaterial3D
var _halo := ShaderMaterial.new()
var _lights: Array[OmniLight3D] = []
var _session: Node


func _init() -> void:
	var model := KIT.instantiate()
	add_child(model)
	_halo.shader = GLOW
	for lamp: String in ["LampTop", "LampMiddle", "LampLower"]:
		var part: MeshInstance3D = model.get_node(lamp)
		if _lens == null: _lens = part.get_active_material(0).duplicate()
		part.set_surface_override_material(0, _lens)
		var halo := MeshInstance3D.new()
		var quad := QuadMesh.new()
		halo.mesh = quad
		halo.material_override = _halo
		halo.position = part.position
		halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		halo.custom_aabb = AABB(Vector3.ONE * -4.0, Vector3.ONE * 8.0)
		add_child(halo)
		var light := OmniLight3D.new()
		light.light_color = Color(1.0, 0.09, 0.04)
		light.light_specular = 0.4
		light.omni_range = 14.0
		light.light_volumetric_fog_energy = 0.0 # Its edge would show as a ring in the haze.
		light.position = part.position
		add_child(light)
		_lights.append(light)
	_mount(horns, &"Loudspeaker", HORN_DB)
	_mount(_echo, &"OutdoorEcho", HORN_DB + ECHO_DB)
	advance(0.0, online)


func _mount(player: AudioStreamPlayer3D, bus: StringName, db: float) -> void:
	player.bus = bus
	player.unit_size = HORN_SIZE
	player.max_distance = HORN_REACH
	player.position.y = HORNS
	SoundAttenuation.set_level_db(player, db, HORN_DB)
	add_child(player)

func _ready() -> void:
	if Coop.active(): _session = Coop.session

func say(clip: AudioStream, caption: String) -> void:
	for player: AudioStreamPlayer3D in [horns, _echo]:
		player.stream = clip
		player.play()
	BroadcastCaptions.show_for(horns, caption)


## Every station breathes with the same clock.
func _process(_delta: float) -> void:
	var clock := Time.get_ticks_msec() * 0.001
	if is_instance_valid(_session):
		var host_time: float = _session.bodies.clock if _session.is_host else _session.bodies.link_of(_session.HOST).play
		if is_finite(host_time): clock = host_time
	advance(clock, online)


func advance(clock: float, online: bool) -> void:
	level = 0.0
	if online: level = lerpf(EMBER, 1.0, pow(0.5 - 0.5 * cos(TAU * clock / BREATH), 1.5))
	_lens.emission_energy_multiplier = 3.0 * level
	_halo.set_shader_parameter("level", level)
	for light in _lights:
		light.light_energy = 2.4 * level
		light.visible = online


## Where the tower stands: on the tallest roof, clear of its plant and parapets, toward the front.
## The cabinet's side turns inward. Returns an empty transform at the origin when no roof has room.
static func spot(plan: Dictionary) -> Transform3D:
	var plants: Array[AABB] = []
	for module: Dictionary in plan.modules:
		if module.kind == "roof_plant": plants.append(MegashelterPlan.module_bounds(module))
	var roofs: Array = plan.volumes.duplicate()
	roofs.sort_custom(func(a: AABB, b: AABB): return a.end.y > b.end.y)
	var best := Transform3D.IDENTITY
	var top := -INF
	var height := INF
	for roof: AABB in roofs:
		if top > -INF and roof.end.y < height - 0.1: break # Lower roofs only when the tallest has no room.
		height = roof.end.y
		var blocks := plants.filter(func(plant: AABB): return absf(plant.position.y - height) < 2.0)
		for taller: AABB in roofs:
			if taller.end.y > height + 0.1: blocks.append(taller.grow(FACADE))
		for turned: bool in [false, true]:
			var reach := Vector2(CABINET, FOOT) if turned else Vector2(FOOT, CABINET) # Toward -X and +X.
			var x := roof.position.x + reach.x + PARAPET
			while x <= roof.end.x - reach.y - PARAPET + 0.01:
				var z := roof.end.z - FOOT - PARAPET
				while z >= roof.position.z + FOOT + PARAPET - 0.01:
					var clear := 1.5
					for block in blocks:
						clear = minf(clear, maxf(maxf(block.position.x - x - reach.y, x - reach.x - block.end.x),
							maxf(block.position.z - z - FOOT, z - FOOT - block.end.z)))
					if clear >= WALKWAY:
						var edge := minf(minf(x - roof.position.x, roof.end.x - x), roof.end.z - z)
						var score := clear * 2.0 + minf(edge, MARGIN) * 2.0 + (z - roof.position.z) * 0.2
						if score > top:
							top = score
							best = Transform3D(Basis(Vector3.UP, PI if turned else 0.0), Vector3(x, height + DECK, z))
					z -= 0.5
				x += 0.5
	return best
