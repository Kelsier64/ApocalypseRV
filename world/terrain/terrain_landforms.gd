extends RefCounted
class_name TerrainLandforms
## Per-landform tables shared by region blending, flora, dust and weather.
## Indexed by KINDS.
const KINDS := ["meadow", "cliff", "wetland", "ridge", "canyon", "basin"]
const COLORS_V14 := [Color("65724e"), Color("74776c"), Color("414f3e"), Color("797b73"), Color("887259"), Color("424e36")]
## Day colour of the dust the wind lifts off each landform: red canyon sand, pale
## ridge and cliff grit, yellow-brown meadow loam. Wet landforms raise little.
const DUST_COLORS := [Color("a8946a"), Color("9d968b"), Color("8c8068"), Color("aaa595"), Color("b07f58"), Color("958564")]
const TREE_DENSITY := [0.16, 0.24, 0.13, 0.075, 0.10, 0.70]
const GROUND_DENSITY := [0.82, 0.16, 0.78, 0.24, 0.16, 0.60]
const MOISTURE := [0.25, 0.10, 0.90, 0.04, 0.06, 0.62]
const ROCK_EXPOSURE := [0.10, 0.78, 0.06, 0.85, 0.74, 0.14]
const ROADSIDE_CREST := [5.5, 3.0, 3.8, 10.0, 3.5, 6.5]

static func material_weights(appearance: Vector3) -> Vector2:
	return Vector2(lerpf(ROCK_EXPOSURE[int(appearance.x)], ROCK_EXPOSURE[int(appearance.y)], appearance.z), lerpf(MOISTURE[int(appearance.x)], MOISTURE[int(appearance.y)], appearance.z))

static func tree_for_kind(kind: int, roll: float) -> int:
	var r := fposmod(roll * 7.39 + 0.17, 1.0)
	match kind:
		0: return 6 if r < 0.70 else 7
		2: return 4 if r < 0.55 else (5 if r < 0.80 else 7)
		5: return 6 if r < 0.40 else (7 if r < 0.70 else int(r * 4.0) % 4)
		3: return 0 if r < 0.75 else 5
	return 1 if r < 0.70 else 4
