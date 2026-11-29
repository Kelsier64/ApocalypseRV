extends Node3D

const SCENARIOS := ["Treatment", "Food"]
const MEDICINE := [
	"res://props/medical/bandage.tscn",
	"res://props/medical/painkillers.tscn",
	"res://props/medical/first_aid_kit.tscn",
]
const FOOD := [
	"res://props/food/instant_coffee.tscn",
	"res://props/food/canned_peaches.tscn",
	"res://props/food/military_ration.tscn",
]

var controls := PlaygroundControls.new()
var player: CharacterBody3D

func _ready() -> void:
	get_window().title = "ApocalypseRV - Loot Expansion"
	var scenario := PlaygroundControls.scenario(SCENARIOS[0])
	print("PLAYGROUND scenario=%s" % scenario)
	PlaygroundStage.flat_lot(self, Vector2(30, 30))
	player = PlaygroundStage.player(self, Vector3(0.0, 0.27, 0.0))
	player.survival.hunger = 34.0
	player.survival.san = 65.0
	player.current_player_health = 30.0 if scenario == "Treatment" else player.max_player_health
	player._update_health_bar()
	player._update_food_bar()
	player._update_san_bar()
	var paths := MEDICINE if scenario == "Treatment" else FOOD
	for index in paths.size():
		var definition: ItemDefinition
		if scenario == "Treatment": definition = PlayerConsumables.MEDICINE[paths[index]]
		else: definition = FoodCatalog.definition_for(paths[index])
		player.add_item(definition.display_name, false, paths[index])
	add_child(controls)
	controls.scenarios(SCENARIOS, scenario)
	controls.note("Select supplies with 1–3. Hold right mouse to use. Sprint with Shift, or jump with Space, to interrupt a hold.")
	controls.readout("HP", func(): return "%.1f / %.0f" % [player.current_player_health, player.max_player_health])
	controls.readout("Stamina", func(): return "%.1f" % player.current_stamina)
	controls.button("Take 10 damage", func(): player.take_damage(10.0))
