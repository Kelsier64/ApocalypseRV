extends RefCounted
class_name VehicleEnergy
## Authoritative storage. Chassis compatibility properties delegate here.

var _vehicle: WeakRef
var battery: BatteryState:
	get:
		var rv: Node = _vehicle.get_ref() if _vehicle else null
		var socket: BatterySocket = rv.get_battery_socket() if rv else null
		return socket.installed_battery if socket else null
	set(value):
		var rv: Node = _vehicle.get_ref() if _vehicle else null
		var socket: BatterySocket = rv.get_battery_socket() if rv else null
		if socket: socket.installed_battery = value

func _init(vehicle: Node) -> void:
	_vehicle = weakref(vehicle)

var engine_running: bool = false
var charging_enabled: bool = true
var charging: bool = false
var fuel_reserve: float = 5.0
var recharge_below: float = 0.8
## Scaled with the engine burn so charge per fuel matches charge per distance driven.
var fuel_consumption_per_second: float = 0.15
var power_generation_per_second: float = 1.8
var generated_rate: float = 0.0
var load_rate: float = 0.0
## Charge per second by consumer during the last step: standby, exterior, cabin, service or a device's persistent_id.
var load_sources: Dictionary[String, float] = {}
var _consumed: float = 0.0

func has_usable_power(required: float = 0.01) -> bool:
	if required < 0.0 or not is_finite(required): return false
	if required == 0.0: return true
	var cell := battery
	if cell == null or cell.condition <= 0.0: return false
	var rv: Node = _vehicle.get_ref()
	return rv.unlimited_power or cell.charge >= required

func consume_power(amount: float) -> bool:
	if amount < 0.0 or not is_finite(amount):
		return false
	if amount == 0.0:
		return true
	var cell := battery
	if cell == null or cell.condition <= 0.0:
		return false
	var rv: Node = _vehicle.get_ref()
	if not rv.unlimited_power:
		if cell.charge + 0.000001 < amount: return false
		cell.charge = maxf(0.0, cell.charge - amount)
	_consumed += amount
	return true

func add_power(amount: float) -> float:
	if battery == null or amount <= 0.0 or not is_finite(amount):
		return 0.0
	var accepted := minf(amount, battery.capacity - battery.charge)
	battery.charge += accepted
	return accepted

func charging_snapshot() -> Dictionary:
	return {"enabled": charging_enabled, "charging": charging, "fuel_reserve": fuel_reserve, "recharge_below": recharge_below}

func restore_charging(data: Dictionary) -> void:
	charging_enabled = data.enabled
	charging = data.charging and charging_enabled
	fuel_reserve = data.fuel_reserve
	recharge_below = data.recharge_below
	generated_rate = 0.0
	load_rate = 0.0
	load_sources.clear()

func charging_status() -> String:
	var rv: Node = _vehicle.get_ref()
	if not charging_enabled: return "RV charging disabled"
	if not engine_running: return "Engine is stopped"
	if battery == null or battery.condition <= 0.0: return "No usable battery installed"
	if not rv.unlimited_fuel and rv.current_fuel <= fuel_reserve: return "Fuel reserve reached. The engine still uses fuel."
	if battery.charge >= battery.capacity - 0.001: return "Battery fully charged"
	if not charging: return "Waiting for charging threshold"
	return "RV charging | Up to +%.1f charge/s" % power_generation_per_second

func _charge(rv: Node, delta: float) -> void:
	if not charging_enabled or not engine_running or battery == null or battery.condition <= 0.0:
		charging = false
		return
	if battery.charge >= battery.capacity - 0.001:
		charging = false
	if battery.charge <= battery.capacity * recharge_below:
		charging = true
	if not charging: return
	var full_power := power_generation_per_second * delta
	var full_fuel := fuel_consumption_per_second * delta
	if full_power <= 0.0 or full_fuel <= 0.0: return
	var available_fuel: float = full_fuel if rv.unlimited_fuel else maxf(rv.current_fuel - fuel_reserve, 0.0)
	var generated := minf(battery.capacity - battery.charge, full_power * clampf(available_fuel / full_fuel, 0.0, 1.0))
	if generated <= 0.0: return
	if rv.consume_fuel(full_fuel * generated / full_power):
		generated_rate = add_power(generated) / delta

func _record_load(source: String, before: float, delta: float) -> void:
	if _consumed > before: load_sources[source] = (_consumed - before) / delta

func step(rv: Node, drive_intensity: float, delta: float) -> bool:
	if delta <= 0.0:
		return engine_running
	generated_rate = 0.0
	_consumed = 0.0
	load_sources.clear()
	if not rv.has_working_engine():
		engine_running = false
	if engine_running:
		var required: float = (rv.fuel_idle_burn_per_second + rv.fuel_drive_burn_per_second * clampf(drive_intensity, 0.0, 1.0)) * rv.get_engine().definition().fuel_multiplier * delta
		if not rv.consume_fuel(required):
			rv.consume_fuel(rv.current_fuel)
			engine_running = false
	# Built-in charging, standby, then registered work by stable per-vehicle ID.
	_charge(rv, delta)
	var equipment: Array[Node] = rv.get_equipment()
	equipment.sort_custom(func(a: Node, b: Node) -> bool: return a.persistent_id < b.persistent_id)
	var standby: float = rv.power_parked_drain_per_second * delta
	if not consume_power(standby) and battery and battery.condition > 0.0:
		_consumed += battery.charge
		battery.charge = 0.0
	_record_load("standby", 0.0, delta)
	for device in equipment:
		if is_instance_valid(device) and device.can_operate() and device.has_method("step_work"):
			var id: String = device.persistent_id
			var before := _consumed
			device.step_work(delta)
			_record_load(id, before, delta)
	var lights: float = (0.12 if rv.headlights_requested else 0.0) + (0.04 if rv.handbrake or rv.brake_input > 0.0 else 0.0) + (0.04 if rv.gear < 0 else 0.0)
	var before_lights := _consumed
	rv.lamps_powered = has_usable_power(0.000001) and consume_power(lights * delta)
	_record_load("exterior", before_lights, delta)
	var strips := 0
	for device in equipment:
		if not device.can_operate(): continue
		if device is CabinLightStrip: strips += 1
	var available := {"cabin": strips > 0, "service": rv.engine_bay.hatch_open}
	var draws := {"cabin": rv.cabin_light_draw * strips, "service": rv.service_light_draw}
	for kind: String in ["cabin", "service"]:
		var before := _consumed
		rv.interior_powered[kind] = rv.interior_requested[kind] and available[kind] and has_usable_power(0.000001) and consume_power(draws[kind] * delta)
		_record_load(kind, before, delta)
	load_rate = _consumed / delta
	return engine_running
