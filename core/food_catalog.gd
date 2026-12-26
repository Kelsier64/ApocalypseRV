extends RefCounted
class_name FoodCatalog

const SCENES := [
	"res://props/food/canned_food.tscn",
	"res://props/food/energy_bar.tscn",
	"res://props/food/beef_jerky.tscn",
	"res://props/food/military_ration.tscn",
	"res://props/food/canned_peaches.tscn",
	"res://props/food/instant_coffee.tscn",
	"res://props/food/tomatoes.tscn",
]
const DEFINITIONS := {
	"res://props/food/canned_food.tscn": preload("res://props/food/canned_food.tres"),
	"res://props/food/energy_bar.tscn": preload("res://props/food/energy_bar.tres"),
	"res://props/food/beef_jerky.tscn": preload("res://props/food/beef_jerky.tres"),
	"res://props/food/military_ration.tscn": preload("res://props/food/military_ration.tres"),
	"res://props/food/canned_peaches.tscn": preload("res://props/food/canned_peaches.tres"),
	"res://props/food/instant_coffee.tscn": preload("res://props/food/instant_coffee.tres"),
	"res://props/food/tomatoes.tscn": preload("res://props/food/tomatoes.tres"),
}

static func definition_for(scene_path: String) -> FoodDefinition:
	return DEFINITIONS.get(scene_path) as FoodDefinition
