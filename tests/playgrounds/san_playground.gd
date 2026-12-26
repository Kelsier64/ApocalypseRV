extends Node3D
## SAN on a flat course with the production player, RV and clock: driving by day or night, and the rest chair.
## Add --capture to save one picture of the chair scenarios under .godot/san-captures/.

const DAY_DRIVE := "Day drive"
const NIGHT_DRIVE := "Night drive"
const CHAIR_RV := "Chair in the RV"
const CHAIR_GROUND := "Chair on the ground"
const VISIONS := ["Negative", "Monochrome", "Oversaturated", "Space Warp", "Color Split", "Tunnel Vision"]
const HOURS := {DAY_DRIVE: 12.0, NIGHT_DRIVE: 20.5, CHAIR_RV: 21.0, CHAIR_GROUND: 10.0}

@onready var player: CharacterBody3D = $Player
@onready var rv: Chassis = $RV/Chassis
@onready var seat: Item = $RV/Chassis/DriverSeat
@onready var clock: WorldClock = $WorldClock

var _scenario := ""
var _chair: RestChair

func _ready() -> void:
	get_window().title = "ApocalypseRV - SAN Playground"
	RoadsideKit.part(self, Vector3(320, 0.3, 620), Vector3(0, -0.15, -235), Color("515957"), true)
	RoadsideKit.part(self, Vector3(10, 0.02, 594), Vector3(0, 0, -238), Color("353a3e"))
	for x in [-4.8, 4.8]:
		RoadsideKit.part(self, Vector3(0.12, 0.012, 594), Vector3(x, 0.015, -238), Color("b6bbb5"))
	for z in range(-525, 59, 8):
		RoadsideKit.part(self, Vector3(0.15, 0.012, 3.4), Vector3(0, 0.015, z), Color("b9ac70"))
	_scenario = PlaygroundControls.scenario(NIGHT_DRIVE)
	print("SAN_PLAYGROUND scenario: ", _scenario)
	clock.set_time(1, HOURS.get(_scenario, HOURS[NIGHT_DRIVE]))
	rv.unlimited_fuel = true
	rv.unlimited_power = true
	rv.set_handbrake(true)
	player.add_item("Flashlight", false, "res://props/flashlight.tscn")
	player.add_item("Canned Peaches", false, "res://props/food/canned_peaches.tscn")
	_build_controls()
	for i in 60: await get_tree().physics_frame
	if _scenario in [CHAIR_RV, CHAIR_GROUND]: _set_out_chair()
	else: _take_wheel()
	if "--capture" in OS.get_cmdline_user_args(): await _capture()

func _build_controls() -> void:
	var controls := PlaygroundControls.new()
	controls.name = "PlaygroundControls"
	add_child(controls)
	controls.scenarios(PackedStringArray(HOURS.keys()), _scenario)
	controls.note("Fuel and power never run out. E sits down in the chair and stands up again.")
	SanControls.add(controls, player)
	controls.buttons([-50, 0, 10, 20, 50, 100].map(func(value: int) -> Array: return [str(value), SanControls.put.bind(player, float(value))]))
	controls.section("Time")
	controls.slider("Hour", 0.0, 23.5, 0.5, clock.hour_of_day(), func(hour: float) -> void: clock.set_time(1, hour))
	controls.section("Effects below 20 SAN")
	controls.buttons([
		["Blink", _hurry.bind(&"_blink_wait")],
		["Input delay", _hurry.bind(&"_delay_wait")],
		["Drift", _hurry.bind(&"_misdirection_wait")],
	])
	controls.buttons(range(VISIONS.size()).map(func(index: int) -> Array: return [VISIONS[index], _show_vision.bind(index)]))
	controls.section("At zero SAN and below")
	controls.buttons([
		["Long blink", _hurry.bind(&"_long_blink_wait")],
		["Stuck throttle", _fault.bind(PlayerSanEffects.Fault.THROTTLE)],
		["Wheel pull", _fault.bind(PlayerSanEffects.Fault.WHEEL)],
	])

func _take_wheel() -> void:
	rv.set_engine_running(true)
	rv.headlights_requested = _scenario == NIGHT_DRIVE
	rv.set_gear(1)
	seat.interact_hold(player)

func _set_out_chair() -> void:
	SanControls.put(player, 15.0)
	_chair = load("res://equipment/rest_chair.tscn").instantiate()
	add_child(_chair)
	var pose := Transform3D(rv.global_basis.orthonormalized(), rv.to_global(Vector3(0.2, 1.6, -1.9)))
	if _scenario == CHAIR_GROUND: pose = Transform3D(Basis(Vector3.UP, -2.2), Vector3(9.5, 1.0, 6.0))
	var hit := get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(pose.origin, pose.origin + Vector3.DOWN * 3.0, 1, [_chair.get_rid()]))
	pose.origin = hit.position + Vector3.UP * 0.01
	var refusal := PlacementRules.rejection_reason(_chair, hit.collider, pose)
	if not refusal.is_empty(): push_error("SAN_PLAYGROUND: " + refusal)
	_chair.confirm_placement(pose, rv if _scenario == CHAIR_RV else self as Node3D, hit.collider)
	player.global_position = pose * Vector3(0, 0.05, -1.1)
	player.rotation.y = pose.basis.get_euler().y + PI
	player.camera.rotation.x = -0.6

func _hurry(wait: StringName) -> void:
	player.san_effects.set(wait, 0.0)

func _show_vision(profile: int) -> void:
	player.san_effects._start_vision(profile, 0.8)

func _fault(fault: PlayerSanEffects.Fault) -> void:
	player.san_effects._start_fault(fault, player.survival.san)

func _capture() -> void:
	if _chair == null:
		get_tree().quit()
		return
	for i in 20: await get_tree().physics_frame
	var said := _chair.interact(player)
	if not said.is_empty(): push_error("SAN_PLAYGROUND: " + said)
	SanControls.put(player, 60.0)
	var view := Camera3D.new()
	add_child(view)
	view.fov = 60.0
	view.cull_mask &= ~PlayerModelVisual.LOCAL_VIEW_LAYER
	var offset := Vector3(0.8, 1.35, -1.75) if _scenario == CHAIR_RV else Vector3(-1.7, 1.3, -2.1)
	view.look_at_from_position(_chair.global_transform * offset, _chair.global_transform * Vector3(0, 0.65, 0))
	view.make_current()
	for i in 40: await get_tree().physics_frame
	for i in 2: await RenderingServer.frame_post_draw
	DirAccess.make_dir_recursive_absolute("res://.godot/san-captures")
	var path := "res://.godot/san-captures/%s.png" % _scenario.to_snake_case().replace(" ", "_")
	print("SAN_PLAYGROUND saved ", path, " ", error_string(get_viewport().get_texture().get_image().save_png(path)))
	get_tree().quit()
