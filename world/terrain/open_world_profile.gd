extends WorldProfile
class_name OpenWorldProfile
## Preview settings, never a highway checkpoint profile. Distances are in metres.
@export_range(1200, 3000, 150) var region_size := 1200
@export_range(2, 5) var relay_group_side := 3
@export_range(0.0, 1.0) var wilderness_share := 0.5
@export_range(0.0, 1.0) var trunk_share := 0.43

## Targets per square kilometre. Roadside and spur share the connected budget.
@export_range(0, 8) var connected_density := 1.8
@export_range(0, 8) var wild_density := 0.85
@export var biome_tag := "temperate"

func validation_error() -> String:
	if region_size < 1200 or region_size > 3000 or relay_group_side < 2 or relay_group_side > 5:
		return "Expected regions of 1200 to 3000 metres and relay groups of 2 to 5 regions per side"
	if not (wilderness_share >= 0 and wilderness_share <= 1 and trunk_share >= 0 and trunk_share <= 1):
		return "Invalid regional road shares"
	if not (connected_density >= 0 and connected_density <= 8 and wild_density >= 0 and wild_density <= 8):
		return "Invalid site density"
	if opening_shelter_id() != "orientation_shelter":
		return "Open terrain requires the orientation shelter"
	return ""
