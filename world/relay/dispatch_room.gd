class_name DispatchRoom
extends Node3D
## The supervisor's equipment in a relay station's dispatch room: the machine wall with its
## terminal, the delivery port with its hatch and tube, the sealed door, the beacon and what the others left.
## It only shows and moves things; the station's state comes from outside.
## Lives inside the room module: floor centred, the doorway on +Z, the machine on -Z.

signal woke ## The last relay is up and the terminal is back.
signal spoke(clip: AudioStream, caption: String) ## The terminal has started to speak.

const TERMINAL := preload("res://assets/models/dispatch_network/supervisor_terminal.glb")
const FITTINGS := preload("res://assets/models/dispatch_network/dispatch_fittings.glb")
const WEAR := preload("res://assets/models/dispatch_network/floor_wear.gdshader")
const MASK := preload("res://assets/models/gas_mask/gas_mask.glb")
const PORT := preload("res://assets/models/dispatch_network/delivery_port.glb")
const DOOR := preload("res://assets/models/dispatch_network/sealed_door.glb")

const REFUGE := &"dispatch_rooms"
const WALL := 0.264 ## Room edge to the lower wall's painted face.
const CONCRETE := 0.24 ## And to the bare face above it.
const LAMP_HEIGHT := 3.12 ## The bulb over the dais.
const HOOKS := 9
const HOOK_PITCH := 0.22
const RAIL_Z := 1.19 ## Between the port and the corner pier.
const PORT_Z := -0.42 ## Clear of the machine's wing, also with the hatch open.
const MASK_DROP := Vector3(0, -0.105, 0.115) ## From the hook to the mask's middle, in the rail's space.
const LAMPLIGHT := Color("ffcb8e") ## The bulb's own color.
const TASK_LIGHT := 9.0
const TASK_WAKES := 0.75 ## Share of the wake-up after which the lamp is back.
const LEVELS := 60 ## Loudness samples per second of speech.
const COLUMNS := 12 ## Characters across the glass at the size of the spoken words.
const HUSH := 1.0 ## Seconds every relay holds when someone walks in.
const BAY := preload("res://assets/models/rv_battery_bay/rv_battery_bay.glb")
const CELL := preload("res://assets/models/rv_service_battery/rv_service_battery.glb")
const LOCKING := 0.55
const SOUNDS := {
	&"hatch": preload("res://assets/audio/events/dispatch_room/hatch.tres"),
	&"suction": preload("res://assets/audio/events/dispatch_room/suction.tres"),
	&"thump": preload("res://assets/audio/events/dispatch_room/thump.tres"),
	&"lock": preload("res://assets/audio/events/dispatch_room/lock.tres"),
	&"tick": preload("res://assets/audio/events/dispatch_room/tick.tres"),
}
const RELAYS := preload("res://assets/audio/dispatch_room/relays.wav")

const BREECH := Vector3(0, 1.03, 0.46) ## Middle of the port's chamber, in its own space.
const PORT_TOP := Vector3(0, 1.82, 0.36) ## The port's flange, in its own space.
const MOUTH := Vector3(0, 1.03, 0.79) ## Middle of the port's opening, just in front of its face.
const REACH := 2 ## Physics layer that only the player's hand meets, not their body.
## The hatch, in seconds: the lever, then the lever and the hatch.
const LATCH := 0.25
const OPENED := 0.9
const PUT := 0.3 ## Pushing an item into the port.
## A delivery, in seconds: from the hand on the hatch to the suction, out of the port, into the wall, light behind the door.
const SUCTION := 1.1
const CLEARED := 0.3
const FLIGHT := 3.0
const SILENCE := 1.0
const LIGHT_HOLD := 0.9
const LIGHT_FADE := 0.35
const DELIVERY_END := FLIGHT + SILENCE + LIGHT_HOLD + LIGHT_FADE + 0.2


## Goods sent off, from the closing hatch until the light behind the door is out.
class Shipment:
	var goods: Node3D ## In the port until the suction, then in the tube.
	var time := -SUCTION ## Seconds since the suction.


var room: PoiRoom
var hand := 1.0 ## 1 with the port on the left of the entrance, -1 mirrored.
var tube := DispatchTube.new()
var device: Node3D
var wall: MachineWall
var beacon: BeaconBox
var port: Node3D
var door: Node3D
var run: TubeRun

var clock := 0.0
var awake := 1.0 ## 0 in a dead station; runs to 1 as the relays come up.
var abandoned := false
var lit := true ## Off only to look at the room by its screens.
var speaking := false
var hush := 0.0
var beats := 1.15 ## The player's heartbeats per second.
var fallen := 0 ## Flat lines added beside the player's since the start.
var opening := false ## Where the hatch is going, or stays.
var goods: Node3D ## What lies in the port and can still be taken out.
var shipments: Array[Shipment] = [] ## Oldest first.
## The status page: code, state, need (rows of name and count) and quota.
var status := {"code": "", "state": "", "need": [], "quota": ""}

var socket: Node3D
var socket_control: RelayControl
var port_control: RelayControl
var leaf_control: RelayControl ## The hatch itself, wherever it has swung.
var mouth_control: RelayControl ## The opening behind the hatch.
var terminal_control: RelayControl
var charged := false ## A battery sits locked in the socket.

var _half: Vector2
var _lines: Array[Dictionary] = [] ## Spoken lines as {text, until}.
var _levels := PackedFloat32Array()
var _voice := AudioStreamPlayer3D.new()
var _relays := SoundLoop.new()
var _relay_clock := 0.0
var _pulse := 0.0
var _ticks := 0
var _battery: Node3D
var _bar: Node3D
var _lock := 1.0
var _glow := OmniLight3D.new()
var _trace: Control
var _drawn := ""
var _task := SpotLight3D.new()
var _bulb: StandardMaterial3D
var _shade_glow := OmniLight3D.new()
var _bounce := OmniLight3D.new()
var _masks: Array[Node3D] = []
var _gap: StandardMaterial3D
var _gap_energy: float
var _gap_glow := OmniLight3D.new()
var _needle: StandardMaterial3D
var _needle_energy: float
var _port_lens: StandardMaterial3D
var _swing := 0.0 ## Seconds the hatch has opened, up to OPENED.
var _put := 0.0 ## Seconds since the goods were put in.


## Whether this station's equipment is laid out in mirror image.
static func mirrored(layout_seed: int) -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = ("dispatch-room:v1:%d" % layout_seed).hash()
	return rng.randf() < 0.5


## Furnishes a lit room module. Call it after the shelter's lighting has been applied.
static func furnish(module: PoiRoom, mirror := false) -> DispatchRoom:
	var result := DispatchRoom.new()
	result.name = "DispatchRoom"
	result.room = module
	result.hand = -1.0 if mirror else 1.0
	result._half = module.footprint * 0.5
	result.add_to_group(REFUGE)
	module.add_child(result)
	result._build()
	return result


func _process(delta: float) -> void:
	advance(delta)


func advance(delta: float) -> void:
	clock += delta
	hush = maxf(0.0, hush - delta)
	if hush == 0.0: _relay_clock += delta
	_pulse += delta * beats
	if not abandoned and awake < 1.0:
		awake = minf(awake + delta / MachineWall.WAKE, 1.0)
		_light()
		if awake == 1.0:
			tube.power(true)
			woke.emit()
	_advance_terminal()
	_advance_delivery(delta)
	# The beacon gives up its job when the station is back.
	beacon.advance(delta, awake < 1.0)
	var ticks := int(beacon.elapsed / BeaconBox.TICK)
	if ticks != _ticks and delta > 0.0: _sound(&"tick", beacon)
	_ticks = ticks
	_relays.set_level(0.0 if hush > 0.0 or not is_inside_tree() else awake)
	if _lock < 1.0:
		_lock = minf(_lock + delta / LOCKING, 1.0)
		_set_lock()


## Shows a running or a dead station at once.
func abandon(on: bool) -> void:
	abandoned = on
	for shipment in shipments: shipment.goods.free()
	shipments.clear()
	awake = 0.0 if on else 1.0
	hold_tongue()
	wall.restore(on)
	_hang_masks(not on)
	_lay_tube()
	tube.power(not on)
	_light()
	advance(0.0)


## Relays, lamps and tubes come up one after another; `woke` follows.
func come_online() -> void:
	abandon(false)
	awake = 0.0
	tube.power(false)
	_light()
	advance(0.0)


## Reads token lines from the word bank, one screenful each, after an optional tone.
func speak(lines: PackedStringArray, lead := PackedByteArray()) -> void:
	var speech := SupervisorVoice.record(lines, lead)
	if speech.is_empty(): return
	_lines.assign(speech.lines)
	for line in _lines: line.text = fold(line.text.to_upper())
	_levels = _measure(speech.clip.data, speech.clip.mix_rate)
	_voice.stream = speech.clip
	if _voice.is_inside_tree():
		_voice.play()
		BroadcastCaptions.show_for(_voice, speech.caption)
	speaking = true
	clock = 0.0
	_drawn = ""
	advance(0.0)
	if Coop.hosting():
		speech.clip.set_meta("relay_lines", lines)
		speech.clip.set_meta("relay_lead", lead)
	spoke.emit(speech.clip, speech.caption)


func hold_tongue() -> void:
	speaking = false
	_voice.stop()


## Breaks a line for the glass.
static func fold(line: String) -> String:
	var rows := PackedStringArray([""])
	for word in line.split(" ", false):
		if not rows[-1].is_empty() and rows[-1].length() + word.length() >= COLUMNS: rows.append("")
		rows[-1] += (" " if not rows[-1].is_empty() else "") + word
	return "\n".join(rows)


## Loudness of 16-bit mono speech, 0 to 1.
static func _measure(data: PackedByteArray, rate: int) -> PackedFloat32Array:
	var levels := PackedFloat32Array()
	var step := rate / LEVELS
	for from in range(0, data.size() / 2 - step, step):
		var peak := 0
		for i in range(from, from + step, 4): peak = maxi(peak, absi(data.decode_s16(i * 2)))
		levels.append(clampf(peak / 16000.0, 0.0, 1.0))
	return levels


## Someone walked in: every relay holds its breath.
func notice() -> void:
	hush = HUSH


## Puts a battery in the socket. The machine closes its bar over it for good.
func charge(at_once := false) -> void:
	charged = true
	_battery.show()
	_lock = 1.0 if at_once else 0.0
	_set_lock()
	if not at_once: _sound(&"lock", socket)


func _set_lock() -> void:
	_bar.position.y = lerpf(0.37, 0.02, ease(_lock, 2.2)) if charged else 0.37


func _sound(cue: StringName, source: Node3D) -> void:
	var sfx := get_node_or_null("/root/Sfx") if is_inside_tree() else null
	if sfx != null: sfx.play(SOUNDS[cue], source, Vector3.ZERO)


func light(on: bool) -> void:
	lit = on
	_light()


## Redraws the status page with the current values.
func refresh() -> void:
	_drawn = ""
	advance(0.0)


## Whether the hatch stands open and the hand can reach in.
func hatch_open() -> bool:
	return opening and _swing >= OPENED


## Whether the hatch is shut and nothing sent is still in the port.
func hatch_ready() -> bool:
	return not opening and _swing <= 0.0 and (shipments.is_empty() or shipments[-1].time >= CLEARED)


func open_hatch() -> void:
	opening = true


func put(scene: PackedScene) -> void:
	goods = TubeRun.fit(scene)
	port.add_child(goods)
	_put = 0.0
	advance(0.0)


## Whether the goods lie still, so that a second press does not pull them out again.
func settled() -> bool:
	return goods != null and _put >= PUT


func take() -> void:
	goods.free()
	goods = null


## Shutting the hatch sends whatever lies behind it.
func close_hatch() -> void:
	opening = false
	if goods == null: return
	var shipment := Shipment.new()
	shipment.goods = goods
	goods.position = BREECH
	shipments.append(shipment)
	goods = null


## Loudness of the voice at a time into the announcement, 0 to 1.
func voice(at: float) -> float:
	var index := int(at * LEVELS)
	return _levels[index] if at >= 0.0 and index < _levels.size() else 0.0


func contains(point: Vector3) -> bool:
	return room.occupancy().has_point(room.to_local(point))


## No apparition enters a working station's dispatch room.
func shelters(point: Vector3) -> bool:
	return not abandoned and contains(point)


func _side(at: Vector3) -> Vector3:
	return Vector3(at.x * hand, at.y, at.z)


func _build() -> void:
	wall = MachineWall.new()
	wall.position = Vector3(0, 0, CONCRETE - _half.y)
	add_child(wall)
	_furnish()
	device = TERMINAL.instantiate()
	device.position = wall.position + MachineWall.BAY
	add_child(device)
	tube.attach(device)
	# The glass itself casts nothing: this lights the machine's face and throws the chair, the port
	# and whoever stands here as shadows on the walls. The machine keeps it off the wall behind.
	_glow.light_color = DispatchTube.INK
	_glow.light_specular = 0.0
	_glow.omni_range = 6.0
	_glow.omni_attenuation = 1.5
	_glow.shadow_enabled = true
	_glow.shadow_bias = 0.05
	_glow.light_size = 0.12
	_glow.position = Vector3(0, 0.3, 0.82)
	device.add_child(_glow)
	_voice.bus = &"Voice"
	_voice.unit_size = 3.2
	_voice.max_distance = 45.0
	_voice.volume_db = -3.0
	_voice.position = Vector3(0, -0.45, 0.3)
	device.add_child(_voice)
	terminal_control = RelayControl.attach(device, Vector3(0, 0, 0.36), Vector3(1.24, 1.82, 0.2))
	_relays.stream = RELAYS
	_relays.base_db = -17.0
	_relays.unit_size = 1.8
	_relays.max_distance = 16.0
	_relays.position = wall.position + Vector3(0, 1.9, 0.9)
	add_child(_relays)
	_build_delivery()
	_build_socket()
	beacon = BeaconBox.new()
	beacon.position = _side(Vector3(_half.x - 0.47, 1.42, _half.y - 0.78)) # The corner pier beside the entrance, on its inner face.
	beacon.rotation.y = PI
	add_child(beacon)
	_solid(beacon, Vector3(0, -0.07, 0.085), Vector3(0.33, 0.75, 0.17))
	abandon(false)


## The lamp over the dais is the room's only one. It comes up after the relays.
func _light() -> void:
	var on := lit and awake > TASK_WAKES
	for source: Light3D in [_task, _shade_glow, _bounce]: source.visible = on
	_bulb.emission_energy_multiplier = 3.0 if on else 0.0


## The lamp over the dais, the paint walked off between the door, the port and the machine, the chair and the masks.
func _furnish() -> void:
	var kit := FITTINGS.instantiate()
	add_child(kit)
	var chair := _side(Vector3(_half.x - 1.65, 0, 0.45))
	(kit.get_node("Chair") as Node3D).transform = Transform3D(Basis(Vector3.UP, deg_to_rad(152.0) * hand), chair)
	_solid(self, chair + Vector3(0, 0.42, 0), Vector3(0.45, 0.84, 0.45))
	var over_dais := Vector3(0, LAMP_HEIGHT, 2.15 - _half.y)
	(kit.get_node("LampShade") as Node3D).position = over_dais
	(kit.get_node("LampBulb") as Node3D).position = over_dais
	_bulb = _own_material(kit.get_node("LampBulb"))
	(kit.get_node("MaskRail") as Node3D).transform = _rail()
	_task.light_color = LAMPLIGHT
	_task.light_energy = TASK_LIGHT
	_task.spot_range = 5.0
	_task.spot_angle = 36.0
	_task.spot_angle_attenuation = 2.4 # A bright middle that runs out before the walls, without an edge.
	_task.shadow_enabled = true
	_task.light_size = 0.05
	_task.rotation.x = -PI * 0.5
	_task.position = over_dais - Vector3(0, 0.05, 0)
	add_child(_task)
	# The bulb on the lining of its shade and the machine's head. The shade keeps it off the ceiling.
	(kit.get_node("LampBulb") as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shade_glow.light_color = LAMPLIGHT
	_shade_glow.light_energy = 0.4
	_shade_glow.light_specular = 0.0
	_shade_glow.omni_range = 1.8
	_shade_glow.omni_attenuation = 1.5
	_shade_glow.shadow_enabled = true
	_shade_glow.shadow_bias = 0.02
	_shade_glow.position = over_dais
	add_child(_shade_glow)
	# What the dais throws back up at the machine.
	_bounce.light_color = LAMPLIGHT
	_bounce.light_energy = 0.22
	_bounce.light_specular = 0.0
	_bounce.omni_range = 2.2
	_bounce.position = Vector3(0, 0.55, over_dais.z)
	add_child(_bounce)
	var stand := wall.position + MachineWall.STAND
	var port_side := 1.4 - _half.x
	_wear(room.footprint, 0.005, PackedVector2Array([Vector2(0, _half.y), Vector2(-0.35, 1.2), Vector2(port_side, PORT_Z + 0.1),
		Vector2(-0.6, 2.5 - _half.y), Vector2(0, 2.4 - _half.y), Vector2(0.1, 1.0), Vector2(0, _half.y)]))
	_wear(Vector2(1.9, 0.86), stand.y + 0.004, PackedVector2Array([Vector2(0, 0.6), Vector2.ZERO]), Vector2(0, stand.z))
	for i in HOOKS - 1: # The last hook is free.
		var mask: Node3D = MASK.instantiate()
		add_child(mask)
		_masks.append(mask)


func _rail() -> Transform3D:
	return Transform3D(Basis(Vector3.UP, PI * 0.5 * hand), _side(Vector3(WALL - _half.x, 1.79, RAIL_Z)))


## A dead station's masks have dropped off their hooks, all but a few.
func _hang_masks(hung: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var rail := _rail()
	for i in _masks.size():
		var x := ((HOOKS - 1) * 0.5 - i) * HOOK_PITCH * hand
		var spot := rail * Transform3D(Basis(Vector3.BACK, rng.randf_range(-0.06, 0.06)), Vector3(x, 0, 0) + MASK_DROP)
		if not hung and i % 3 != 1:
			var basis := Basis(Vector3.UP, rng.randf_range(-PI, PI)) * Basis(Vector3.RIGHT, -PI * rng.randf_range(0.36, 0.5))
			spot = Transform3D(basis, Vector3(rail.origin.x + hand * rng.randf_range(0.2, 0.75), 0.085, spot.origin.z + rng.randf_range(-0.12, 0.12)))
		_masks[i].transform = spot


func _wear(size: Vector2, height: float, path: PackedVector2Array, middle := Vector2.ZERO) -> void:
	var sheet := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = size
	sheet.mesh = plane
	var worn := ShaderMaterial.new()
	worn.shader = WEAR
	var points := PackedVector2Array()
	for point in path: points.append(Vector2(point.x * hand, point.y))
	points.resize(8)
	worn.set_shader_parameter("path", points)
	worn.set_shader_parameter("points", path.size())
	worn.set_shader_parameter("hollows", 0.0 if size == room.footprint else 1.0)
	sheet.material_override = worn
	sheet.position = Vector3(middle.x, height, middle.y)
	add_child(sheet)


## The port, the tube around three walls and the door it ends beside.
func _build_delivery() -> void:
	port = PORT.instantiate()
	port.position = _side(Vector3(WALL - _half.x, 0, PORT_Z))
	port.rotation.y = PI * 0.5 * hand
	add_child(port)
	_port_lens = _own_material(port.get_node("PilotLens"))
	_needle = _own_material(port.get_node("Needle"))
	_needle_energy = _needle.emission_energy_multiplier
	door = DOOR.instantiate()
	door.position = _side(Vector3(_half.x - WALL, 0, 2.25 - _half.y))
	door.rotation.y = -PI * 0.5 * hand
	add_child(door)
	_gap = _own_material(door.get_node("GapLight"))
	_gap_energy = _gap.emission_energy_multiplier
	_gap_glow.light_color = _gap.emission
	_gap_glow.light_specular = 0.0
	_gap_glow.omni_range = 3.0
	# Just behind the leaf's face, so the light reaches the floor and the tube but not the front of the door.
	_gap_glow.position = Vector3(0, 0.45, 0.06)
	door.add_child(_gap_glow)
	port_control = RelayControl.attach(port, Vector3(0, 0.95, 0.36), Vector3(0.86, 1.9, 0.72))
	leaf_control = RelayControl.attach(port.get_node("Hatch"), Vector3(0.33, 0, 0.03), Vector3(0.7, 0.68, 0.2))
	leaf_control.collision_layer = REACH
	mouth_control = RelayControl.attach(port, MOUTH, Vector3(0.66, 0.62, 0.06))
	mouth_control.collision_layer = 0
	_solid(door, Vector3(0, 1.28, 0.08), Vector3(1.4, 2.56, 0.16))
	_solid(self, _entry() + Vector3(-0.4 * hand, 0.45, 0), Vector3(0.8, 1.5, 0.6))


## The RV's own battery bay on a steel frame, fed from the ceiling, with a bar that shuts once.
func _build_socket() -> void:
	socket = Node3D.new()
	socket.position = _side(Vector3(_half.x - WALL - 0.2, 1.08, _half.y - 1.9))
	socket.rotation.y = 0.0 if hand < 0.0 else PI # The bay opens toward +X.
	add_child(socket)
	socket.add_child(BAY.instantiate())
	_battery = CELL.instantiate()
	_battery.position.x = 0.04
	_battery.rotation.y = PI * 0.5
	_battery.scale = Vector3(1.3, 0.94, 0.75)
	_battery.hide()
	socket.add_child(_battery)
	var steel: StandardMaterial3D = (door.get_node("Door") as MeshInstance3D).get_active_material(0).duplicate()
	steel.uv1_triplanar = true # The boxes below have no unwrapping of their own.
	steel.uv1_scale = Vector3.ONE * 2.0
	for side: float in [-0.4, 0.4]:
		_beam(socket, Vector3(-0.18, 0, side), Vector3(0.04, 0.78, 0.07), steel)
		_beam(socket, Vector3(-0.02, -0.33, side), Vector3(0.36, 0.05, 0.07), steel)
	_beam(socket, Vector3(-0.17, 1.4, 0.3), Vector3(0.045, 2.1, 0.045), steel) # Conduit to the ceiling.
	_bar = Node3D.new()
	socket.add_child(_bar)
	_beam(_bar, Vector3(0.21, 0, 0), Vector3(0.035, 0.09, 1.06), steel)
	for side: float in [-0.51, 0.51]: _beam(_bar, Vector3(0.02, 0, side), Vector3(0.4, 0.06, 0.035), steel)
	_set_lock()
	socket_control = RelayControl.attach(socket, Vector3.ZERO, Vector3(0.44, 0.7, 1.06))


func _beam(parent: Node3D, at: Vector3, size: Vector3, material: Material) -> void:
	var beam := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	beam.mesh = box
	beam.material_override = material
	beam.position = at
	parent.add_child(beam)


## Where the tube goes into the wall.
func _entry() -> Vector3:
	return _side(Vector3(_half.x - CONCRETE, 2.1, 3.35 - _half.y))


func _lay_tube() -> void:
	if run: run.free()
	run = TubeRun.new()
	add_child(run)
	var top := room.clear_height - TubeRun.CEILING
	var from := port.transform * PORT_TOP
	var entry := _entry()
	var drop := entry.x - (TubeRun.BEND + 0.1) * hand
	var south := _half.y - 1.2 # Clear of the beam over the doorway.
	run.lay(PackedVector3Array([from, Vector3(from.x, top, from.z), Vector3(from.x, top, south), Vector3(drop, top, south),
		Vector3(drop, top, entry.z), Vector3(drop, entry.y, entry.z), entry]),
		["glass", "glass", "broken" if abandoned else "glass", "steel", "steel", "steel"], room.clear_height)
	var kit := TubeRun.KIT.instantiate()
	var collar: MeshInstance3D = kit.get_node("Collar").duplicate()
	kit.free()
	collar.transform = Transform3D(Basis.looking_at(Vector3.RIGHT * hand), entry)
	run.add_child(collar)


func _solid(parent: Node3D, at: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	collision.shape = box
	collision.position = at
	body.add_child(collision)
	parent.add_child(body)
	return body


func _own_material(part: MeshInstance3D) -> StandardMaterial3D:
	var material: StandardMaterial3D = part.get_active_material(0).duplicate()
	part.set_surface_override_material(0, material)
	return material


func _advance_delivery(delta: float) -> void:
	_advance_hatch(delta)
	var suction := 0.0
	var shine := 0.0
	var blink := false
	for shipment: Shipment in shipments.duplicate():
		var before := shipment.time
		shipment.time += delta
		if before < 0.0 and shipment.time >= 0.0:
			_sound(&"suction", port)
			shipment.goods.reparent(run, false)
		var arrival := FLIGHT + SILENCE
		if before < arrival and shipment.time >= arrival: _sound(&"thump", door)
		if shipment.time > DELIVERY_END:
			shipments.erase(shipment)
			shipment.goods.free()
			continue
		var time := shipment.time
		if time >= 0.0: run.carry(shipment.goods, time / FLIGHT * run.length if time <= FLIGHT else -10.0)
		# Pressure drops while the goods travel and recovers behind the wall.
		suction = maxf(suction, smoothstep(-0.2, 0.0, time) - smoothstep(FLIGHT, FLIGHT + 0.6, time))
		blink = blink or time >= 0.0 and time <= FLIGHT
		var since := time - arrival
		shine = maxf(shine, smoothstep(0.0, 0.06, since) - smoothstep(LIGHT_HOLD, LIGHT_HOLD + LIGHT_FADE, since))
	port.get_node("Needle").rotation.z = deg_to_rad(125.0 if not tube.powered else lerpf(-55.0, 60.0 + 4.0 * sin(clock * 31.0), suction))
	_needle.emission_energy_multiplier = _needle_energy if tube.powered else 0.0
	_port_lens.emission_energy_multiplier = 1.0 if tube.powered and (not blink or int(shipments[0].time / 0.2) % 2 == 0) else 0.0
	_gap.emission_energy_multiplier = _gap_energy * 2.0 * shine
	_gap_glow.light_energy = 1.6 * shine


func _advance_hatch(delta: float) -> void:
	var before := _swing
	_swing = move_toward(_swing, OPENED if opening else 0.0, delta)
	if (before < LATCH and _swing >= LATCH) or (before > LATCH and _swing <= LATCH): _sound(&"hatch", port)
	var opened := smoothstep(LATCH, OPENED, _swing)
	port.get_node("Hatch").rotation.y = deg_to_rad(-105.0 if hand > 0.0 else -80.0) * opened # Mirrored, it swings toward the machine.
	port.get_node("Lever").rotation.z = PI * 0.5 * smoothstep(0.0, LATCH, _swing)
	mouth_control.collision_layer = REACH if hatch_open() else 0
	if goods == null: return
	_put = minf(_put + delta, PUT)
	goods.position = BREECH + Vector3(0, 0, 0.3 * (1.0 - smoothstep(0.0, PUT, _put)))


func _advance_terminal() -> void:
	if speaking and clock >= _lines[-1].until: speaking = false
	var phrase := 0
	if speaking:
		while _lines[phrase].until <= clock: phrase += 1
	var wanted := "speech_%d" % phrase if speaking else "status"
	if wanted != _drawn:
		_drawn = wanted
		if speaking: _draw_speech(phrase)
		else: _draw_status()
	tube.lamp(not speaking or int(clock / 0.4) % 2 == 0)
	_glow.light_energy = 0.0 if not tube.powered else (0.45 + 0.35 * voice(clock) if speaking else 0.6)
	if speaking: _trace.queue_redraw()
	wall.show_at(clock, awake, speaking, voice)
	wall.show_pulse(_relay_clock, _pulse, fallen)


func _draw_status() -> void:
	tube.clear()
	tube.bar(Rect2(0, 0, 640, 96), DispatchTube.INK)
	tube.text(status.code, Vector2(28, 4), 64, DispatchTube.BACK)
	tube.text(status.state, Vector2(28, 4), 64, DispatchTube.BACK, true)
	tube.text("DEMAND", Vector2(28, 106), 44, DispatchTube.DIM)
	for i in status.need.size():
		tube.text(status.need[i][0], Vector2(28, 160 + i * 78), 64, DispatchTube.INK)
		tube.text(status.need[i][1], Vector2(28, 160 + i * 78), 64, DispatchTube.INK, true)
	tube.bar(Rect2(28, 392, 584, 4), DispatchTube.DIM)
	tube.text("QUOTA", Vector2(28, 396), 56, DispatchTube.DIM)
	tube.text(status.quota, Vector2(28, 396), 56, DispatchTube.DIM, true)


## The words being spoken, over the level of the voice.
func _draw_speech(phrase: int) -> void:
	tube.clear()
	tube.text(_lines[phrase].text, Vector2(28, 34), 80, DispatchTube.INK)
	_trace = Control.new()
	_trace.draw.connect(_draw_trace)
	tube.page.add_child(_trace)


func _draw_trace() -> void:
	var points := PackedVector2Array()
	for x in range(28, 613, 6):
		var at := clock - (612 - x) / 584.0 * 1.1 # The newest sound enters on the right.
		points.append(Vector2(x, 372 + 74 * voice(at) * sin(at * 71.0) * (0.55 + 0.45 * sin(at * 23.7))))
	_trace.draw_polyline(points, DispatchTube.INK, 6.0)
