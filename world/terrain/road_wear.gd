extends RefCounted
class_name RoadWear
## How far each stretch of road has decayed: a pure function of the world seed,
## the road and the position along it. It changes the look, never the driving.
const STRETCH := 90.0
## Share of sound and of badly broken stretches by OpenRoad.Kind; the rest is patched.
const SOUND := [0.42, 0.34, 0.30]
const BROKEN := [0.16, 0.22, 0.24]

## 0 is sound, about a half patched and cracked, 1 broken up.
static func decay(world_seed: int, road: OpenRoad, s: float) -> float:
	var u := s / STRETCH
	var i := floori(u)
	return lerpf(_stretch(world_seed, road, i), _stretch(world_seed, road, i + 1), smoothstep(0.3, 0.7, u - i))

static func _stretch(world_seed: int, road: OpenRoad, index: int) -> float:
	var bits := hash([world_seed, road.id, index, "road_decay"])
	var roll := float(bits & 0xffff) / 65536.0
	var grade := float((bits >> 16) & 0xffff) / 65536.0
	if roll < SOUND[road.kind]: return 0.18 * grade
	if roll < 1.0 - BROKEN[road.kind]: return lerpf(0.34, 0.62, grade)
	return lerpf(0.8, 1.0, grade)
