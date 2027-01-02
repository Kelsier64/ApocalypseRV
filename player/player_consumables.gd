extends RefCounted
class_name PlayerConsumables
## A press owns one attempt. Cancellation keeps the latch until release.
const MEDICINE := {
	"res://props/medical/bandage.tscn": preload("res://props/medical/bandage.tres"),
	"res://props/medical/first_aid_kit.tscn": preload("res://props/medical/first_aid_kit.tres"),
	"res://props/medical/painkillers.tscn": preload("res://props/medical/painkillers.tres"),
}

var using_item := false
var elapsed := 0.0
var _down := false
var _slot := -1
var _identity := ""
var _scene := ""
var _healing: Array[Vector2] = [] # Remaining seconds, HP per second.
var _stamina_boost_seconds := 0.0
var _stamina_recovery_multiplier := 1.0

func cancel() -> void:
	using_item = false
	elapsed = 0.0
	_slot = -1
	_identity = ""
	_scene = ""

func reset_effects() -> void:
	cancel()
	_healing.clear()
	_stamina_boost_seconds = 0.0
	_stamina_recovery_multiplier = 1.0

func use_hint(actor: CharacterBody3D) -> String:
	var definition := _definition_for(str(actor.inventory.active_item().get("scene_path", "")))
	if not _can_use(actor, definition): return ""
	return "Hold to treat wounds" if definition is MedicalDefinition else "Hold to eat"

func _definition_for(scene_path: String) -> ItemDefinition:
	if MEDICINE.has(scene_path): return MEDICINE[scene_path]
	return FoodCatalog.definition_for(scene_path)

func _can_use(actor: CharacterBody3D, definition: ItemDefinition) -> bool:
	if not PlayerSurvival.simulation_active(actor) or actor.is_gameplay_input_blocked() or actor.get_player_mode() != actor.PlayerMode.NORMAL or actor.locomotion_state != actor.LocomotionState.NORMAL or not actor.can_use_hands() or PlayerControls.of(actor).pressed("sprint") or PlayerControls.of(actor).just_pressed("jump"):
		return false
	if definition is MedicalDefinition:
		return actor.current_player_health < actor.max_player_health
	if definition is FoodDefinition:
		return actor.survival.hunger < PlayerSurvival.MAX_HUNGER or definition.stamina_boost_seconds > 0.0 or (definition.san_recovery > 0.0 and actor.survival.san < PlayerSurvival.MAX_SAN)
	return false

func handle_input(actor: CharacterBody3D, event: InputEvent) -> void:
	if event.is_action_pressed("sprint") or event.is_action_pressed("jump"): cancel()
	if event.is_action_released("use_held_item"):
		_down = false
		cancel()
		return
	if _down or not event.is_action_pressed("use_held_item"): return
	_down = true
	var item: Dictionary = actor.inventory.active_item()
	if not _can_use(actor, _definition_for(str(item.get("scene_path", "")))): return
	_identity = str(item.get("state", {}).get("id", ""))
	if _identity.is_empty(): return
	_slot = actor.inventory.active_slot
	_scene = str(item.scene_path)
	elapsed = 0.0
	using_item = true

func _matches(actor: CharacterBody3D) -> bool:
	var item: Dictionary = actor.inventory.active_item()
	return actor.inventory.active_slot == _slot and str(item.get("state", {}).get("id", "")) == _identity and str(item.get("scene_path", "")) == _scene

func advance(actor: CharacterBody3D, delta: float) -> void:
	if not using_item: return
	var definition := _definition_for(_scene)
	if not _down or not _matches(actor) or not _can_use(actor, definition):
		cancel()
		return
	elapsed += maxf(0.0, delta)
	if elapsed + 1e-9 < _use_seconds(definition): return
	# All gates and stable identity were checked immediately before this
	# synchronous transaction. Remove one record before applying its effects.
	var cue := preload("res://assets/audio/events/actions/eat.tres")
	match _scene.get_file():
		"instant_coffee.tscn": cue = preload("res://assets/audio/events/actions/drink.tres")
		"painkillers.tscn": cue = preload("res://assets/audio/events/actions/pills.tres")
		"bandage.tscn": cue = preload("res://assets/audio/events/actions/wrap.tres")
		"first_aid_kit.tscn": cue = preload("res://assets/audio/events/actions/kit.tres")
	cancel()
	if actor.inventory.consume_active():
		actor.get_node("/root/Sfx").play(cue, actor, actor.camera.position)
		if definition is MedicalDefinition:
			_healing.append(Vector2(definition.healing_seconds, actor.max_player_health * definition.healing_fraction / definition.healing_seconds))
		elif definition is FoodDefinition:
			actor.survival.nourish(definition.nutrition)
			if definition.san_recovery > 0.0: actor.recover_san(definition.san_recovery)
			if definition.stamina_boost_seconds > 0.0:
				_stamina_boost_seconds = definition.stamina_boost_seconds
				_stamina_recovery_multiplier = definition.stamina_recovery_multiplier
		actor.refresh_inventory()
		actor._update_food_bar()

func advance_healing(actor: CharacterBody3D, delta: float) -> void:
	if _healing.is_empty() or not PlayerSurvival.simulation_active(actor): return
	var recovered := 0.0
	for index in range(_healing.size() - 1, -1, -1):
		var effect := _healing[index]
		var seconds := minf(effect.x, delta)
		recovered += seconds * effect.y
		effect.x -= seconds
		if effect.x <= 0.0: _healing.remove_at(index)
		else: _healing[index] = effect
	actor.current_player_health = minf(actor.max_player_health, actor.current_player_health + recovered)
	if actor.current_player_health >= actor.max_player_health: _healing.clear()
	actor._update_health_bar()

func stamina_recovery_time(actor: CharacterBody3D, delta: float) -> float:
	if _stamina_boost_seconds <= 0.0 or not PlayerSurvival.simulation_active(actor): return delta
	var boosted := minf(_stamina_boost_seconds, delta)
	_stamina_boost_seconds -= boosted
	return delta + boosted * (_stamina_recovery_multiplier - 1.0)

func _use_seconds(definition: ItemDefinition) -> float:
	return definition.use_seconds if definition is MedicalDefinition else definition.eat_seconds

func hud_data(actor: CharacterBody3D) -> Dictionary:
	if not using_item: return {}
	var definition := _definition_for(_scene)
	return {"action": "Treating" if definition is MedicalDefinition else "Eating", "elapsed": elapsed, "seconds": _use_seconds(definition)}
