class_name DriverBox
## The everyday items the previous driver left in the item box. Every preset RV and the opening share them.
const ITEMS := ["field_terminal", "flashlight", "food/canned_food", "food/energy_bar", "medical/bandage",
	"recovery_jack", "ground_anchor", "gas_can_empty"]
const EXTRAS := ["lighting/chemical_lightstick", "lighting/road_flare", "repair/duct_tape", "medical/painkillers"]


## Each item enters the tree under the holder once, so its stored record carries the definition's values.
static func stock(rv: Chassis, holder: Node, dice: RandomNumberGenerator) -> void:
	for path: String in ITEMS + [EXTRAS[dice.randi_range(0, EXTRAS.size() - 1)]]:
		var prop: Item = load("res://props/%s.tscn" % path).instantiate()
		prop.presentation_only = true
		holder.add_child(prop)
		if prop is Flashlight: prop.charge = Flashlight.FULL_CHARGE * 0.5
		rv.stored_items.append({"name": prop.item_name, "is_large": prop.is_large,
			"scene_path": prop.scene_file_path, "state": prop.capture_item_state()})
		prop.free()
