extends Item

@export var initial_capacity: float = 100.0
@export var initial_weight: float = 15.0
## Batteries placed as world loot keep only some charge. A few are still full.
@export_range(0.0, 1.0) var found_full_chance: float = 0.1
@export var found_charge_share := Vector2(0.05, 0.4)
var restored: bool = false
var battery := BatteryState.new({"id": persistent_id})
func _get_condition() -> float:
	return battery.condition if battery != null else _condition

func _set_condition(value: float) -> void:
	_condition = value
	if battery != null: battery.condition = value

func capture_item_state() -> Dictionary:
	var state := super.capture_item_state()
	battery.scene_path = scene_file_path
	state["battery"] = battery.snapshot()
	return state

func restore_item_state(state: Dictionary) -> void:
	super.restore_item_state(state)
	if state.has("battery"):
		battery = BatteryState.new(state.battery)
		battery.condition = clampf(float(state.get("condition", battery.condition)), 0.0, 100.0)
		restored = true
	_sync_battery_state()

func _ready() -> void:
	super._ready()
	battery.scene_path = scene_file_path
	if not restored:
		battery.capacity = initial_capacity
		battery.charge = initial_capacity
		battery.weight = initial_weight
	mass = battery.weight
	_sync_battery_state()

func apply_found_state(identity: String) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("found_battery_charge:" + identity)
	var share := 1.0 if rng.randf() < found_full_chance else rng.randf_range(found_charge_share.x, found_charge_share.y)
	battery.charge = battery.capacity * share

func _sync_battery_state() -> void:
	persistent_id = battery.id
	mass = battery.weight
