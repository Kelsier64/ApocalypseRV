extends RefCounted
class_name RelayMix
## What lies on the walk to one relay station, dealt from its seed: how many
## kinds of obstacle and which ones. One alone makes a dull walk, so every walk
## with the room gets at least LEAST. `perimeter` settles a kind for a staged
## scene, whatever the station. A single line of fence and hedgehogs are
## background and may join any mix.
enum Kind { LINE, FRONT, FENCE, GRASS, WRECK }
const VERSION := 1
const LEAST := 2
const COUNTS: Array[float] = [0.45, 0.35, 0.15, 0.05] ## Shares of walks with LEAST kinds, one more and so on.
const WEIGHTS: Dictionary[Kind, float] = {Kind.LINE: 1.0, Kind.FRONT: 0.4, Kind.FENCE: 0.8, Kind.GRASS: 1.2, Kind.WRECK: 0.45}
const FRONT_FAR := 1.2 ## The old line's weight from FAR metres off the start of the run.
const FAR := 5000.0
const FENCE_ROOM := 62.0 ## Shortest walks with room for two lines of fence, and for a wreck between both turning areas.
const WRECK_ROOM := 45.0

var kinds: Array[Kind] = []

func _init(site: SitePlan, abandoned: bool, bare: bool) -> void:
	if site.walk <= 0.0: return
	var pool := room(site, abandoned, bare)
	var picked := {Kind.LINE: site.perimeter.get("line"), Kind.FRONT: site.perimeter.get("front"), Kind.GRASS: site.perimeter.get("cover")}
	if site.perimeter.has("fences"): picked[Kind.FENCE] = site.perimeter.fences > 1
	if site.perimeter.has("wrecks"): picked[Kind.WRECK] = site.perimeter.wrecks > 0
	for kind: Kind in picked:
		if picked[kind] == null: continue
		if picked[kind]: kinds.append(kind)
		pool.erase(kind)
	var rng := site.rng("relay_mix", VERSION)
	var count := LEAST + rng.rand_weighted(PackedFloat32Array(COUNTS))
	while kinds.size() < count and not pool.is_empty():
		var weights := PackedFloat32Array()
		for kind in pool: weights.append(weight(kind, site))
		var kind := pool[rng.rand_weighted(weights)]
		kinds.append(kind)
		pool.erase(kind)

func has(kind: Kind) -> bool:
	return kind in kinds

static func weight(kind: Kind, site: SitePlan) -> float:
	if kind == Kind.FRONT: return lerpf(WEIGHTS[kind], FRONT_FAR, clampf(site.center.length() / FAR, 0.0, 1.0))
	return WEIGHTS[kind]

## The kinds a walk is long enough for. Tall grass needs a dead station and soil that carries it.
static func room(site: SitePlan, abandoned: bool, bare: bool) -> Array[Kind]:
	var result: Array[Kind] = []
	var length := site.door_court.distance_to(site.connection)
	if length > RelayLine.FIRST + RelayLine.END + RelayLine.SPACING.y: result.append(Kind.LINE)
	if length >= RelayFront.LONG: result.append(Kind.FRONT)
	if length >= FENCE_ROOM: result.append(Kind.FENCE)
	if abandoned and not bare: result.append(Kind.GRASS)
	if length >= WRECK_ROOM: result.append(Kind.WRECK)
	return result
