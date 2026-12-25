extends Node3D
## SAN on a flat course with the production player, RV and clock: driving by day or night.

const DAY_DRIVE := "Day drive"
const NIGHT_DRIVE := "Night drive"
const VISIONS := ["Negative", "Monochrome", "Oversaturated", "Space Warp", "Color Split", "Tunnel Vision"]
const HOURS := {DAY_DRIVE: 12.0, NIGHT_DRIVE: 20.5}

@onready var player: CharacterBody3D = $Player
@onready var rv: Chassis = $RV/Chassis
@onready var seat: Item = $RV/Chassis/DriverSeat
@onready var clock: WorldClock = $WorldClock

var _scenario := ""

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
	_take_wheel()

func _build_controls() -> void:
	var controls := PlaygroundControls.new()
	controls.name = "PlaygroundControls"
	add_child(controls)
	controls.scenarios(PackedStringArray(HOURS.keys()), _scenario)
	controls.note("Fuel and power never run out.")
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

func _hurry(wait: StringName) -> void:
	player.san_effects.set(wait, 0.0)

func _show_vision(profile: int) -> void:
	player.san_effects._start_vision(profile, 0.8)

func _fault(fault: PlayerSanEffects.Fault) -> void:
	player.san_effects._start_fault(fault, player.survival.san)
