extends StaticBody3D
## Fixed service socket; the installed item owns all engine durability.
var installed_engine: EngineState = EngineState.new()
var hatch_open: bool = false
var permanent_failure_reason := ""
var rv: Node3D
func _ready() -> void:
	rv = get_parent()
func fail_permanently() -> void:
	permanent_failure_reason = "Engine failure: RV cannot be driven"
	if installed_engine != null: rv.take_damage(installed_engine.health)
func service_reason() -> String:
	if not permanent_failure_reason.is_empty(): return permanent_failure_reason
	if rv.linear_velocity.length() > 0.5: return "Stop the vehicle first"
	if rv.energy.engine_running: return "Stop the engine first"
	if not hatch_open: return "Open the front service hatch first"
	return ""
func interact(player: Node3D) -> String:
	var reason := service_reason()
	if not reason.is_empty(): return reason
	return rv.exchange_engine(player)
func interact_hold(player: Node3D) -> String:
	var reason := service_reason()
	return reason if not reason.is_empty() else rv.remove_engine(player)
func needs_repair() -> bool:
	return installed_engine != null and installed_engine.health < installed_engine.definition().max_health
func repair_health(amount: float) -> void:
	if installed_engine and permanent_failure_reason.is_empty():
		installed_engine.health = minf(installed_engine.definition().max_health, installed_engine.health + maxf(amount, 0.0))
func repair_requirement(player: Node3D) -> String:
	if not service_reason().is_empty(): return service_reason()
	if not needs_repair(): return "No engine needs repair"
	if player.inventory.active_item().get("scene_path", "") != "res://props/engine_repair_kit.tscn": return "Hold an Engine Repair Kit"
	return ""
func take_damage(amount: float) -> void:
	rv.take_damage(amount)
func _process(_delta: float) -> void:
	$EngineVisual.visible = installed_engine != null
	if installed_engine == null: return
	var upgraded := installed_engine.model_id == "upgraded"
	$EngineVisual/Standard.visible = not upgraded
	$EngineVisual/Upgraded.visible = upgraded
	EngineAppearance.apply($EngineVisual/Upgraded if upgraded else $EngineVisual/Standard, installed_engine)

func allows_mount_at(_point: Vector3) -> bool: return false
