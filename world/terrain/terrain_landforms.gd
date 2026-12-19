extends RefCounted
class_name TerrainLandforms
## Per-landform tables shared by region blending and terrain previews.
## Indexed by KINDS.
const KINDS := ["meadow", "cliff", "wetland", "ridge", "canyon", "basin"]
const COLORS_V14 := [Color("65724e"), Color("74776c"), Color("414f3e"), Color("797b73"), Color("887259"), Color("424e36")]
const GROUND_DENSITY := [0.82, 0.16, 0.78, 0.24, 0.16, 0.60]
const MOISTURE := [0.25, 0.10, 0.90, 0.04, 0.06, 0.62]
const ROCK_EXPOSURE := [0.10, 0.78, 0.06, 0.85, 0.74, 0.14]
const ROADSIDE_CREST := [5.5, 3.0, 3.8, 10.0, 3.5, 6.5]

static func material_weights(appearance: Vector3) -> Vector2:
	return Vector2(lerpf(ROCK_EXPOSURE[int(appearance.x)], ROCK_EXPOSURE[int(appearance.y)], appearance.z), lerpf(MOISTURE[int(appearance.x)], MOISTURE[int(appearance.y)], appearance.z))
