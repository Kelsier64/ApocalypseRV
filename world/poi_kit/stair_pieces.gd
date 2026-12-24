extends RefCounted
class_name StairPieces
## Flights, balustrades and wall rails shared by the interior stairwells, as pieces
## for MegashelterKit.Batch. Callers choose the materials and add the collision.
## A flight runs from the front edge of its first step at floor level (low) to the
## edge of the landing it reaches (high).

const CONCRETE := 0
const STEEL := 2
const SLAB := 0.30
const RAIL_HEIGHT := 1.04

static func flight(low: Vector3, high: Vector3, width: float, treads: int, tread_material := CONCRETE, nosing_material := STEEL, nosing := 0.037) -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	var along := high - low
	var slab := slope(low, high)
	_add(pieces, (low + high) * 0.5 - slab.y * SLAB * 0.5, Vector3(width, SLAB, along.length()), CONCRETE, "box", slab)
	var run := along.z / treads
	var rise := along.y / treads
	for i in treads:
		var toe := low + along * (float(i) / treads)
		_add(pieces, toe + Vector3(0, rise * 0.28, run * 0.5), Vector3(width, rise * 1.45, absf(run)), tread_material)
		pieces[-1].shade = 0.9
		# Recessed steel nosings catch grazing light without bright warning paint.
		_add(pieces, toe + Vector3(0, rise + 0.003, run * 0.085 + signf(run) * (nosing - 0.037) * 0.5), Vector3(width - 0.08, 0.012, nosing), nosing_material)
	return pieces


## Posts on foot plates with three rails. The rails follow the line from a to b.
static func balustrade(a: Vector3, b: Vector3, height := RAIL_HEIGHT) -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	var spans := ceili(a.distance_to(b) / 1.5)
	for i in range(spans + 1):
		var foot := a.lerp(b, float(i) / spans)
		_add(pieces, foot + Vector3.UP * 0.03, Vector3(0.16, 0.06, 0.16), STEEL, "bevel")
		_add(pieces, foot + Vector3.UP * height * 0.5, Vector3(0.054, height, 0.054), STEEL)
		pieces[-1].shade = 0.9
	for level: float in [0.32, 0.65, height]:
		MegashelterInteriorKit.pipe(pieces, a + Vector3.UP * level, b + Vector3.UP * level, 0.037 if level == height else 0.02)
	return pieces


## A grab rail on brackets. Outward points from the rail to the wall behind it.
static func wall_rail(low: Vector3, high: Vector3, outward: Vector3) -> Array[Dictionary]:
	var pieces: Array[Dictionary] = []
	MegashelterInteriorKit.pipe(pieces, low, high, 0.038)
	for t: float in [0.08, 0.46, 0.9]:
		var bracket := low.lerp(high, t)
		var elbow := bracket + Vector3.DOWN * 0.13
		MegashelterInteriorKit.pipe(pieces, bracket, elbow, 0.019)
		MegashelterInteriorKit.pipe(pieces, elbow, elbow + outward, 0.019)
	return pieces


## Local -Z or +Z follows the flight and local Y is square to its slope.
static func slope(low: Vector3, high: Vector3) -> Basis:
	var along := high - low
	return Basis(Vector3.RIGHT, -atan(along.y / along.z))


static func _add(pieces: Array[Dictionary], center: Vector3, size: Vector3, material: int, shape := "box", basis := Basis.IDENTITY) -> void:
	pieces.append({"center": center, "size": size, "material": material, "shape": shape,
		"basis": basis, "bevel": 0.06, "shade": 0.92, "steel_corrosion": 0.55})
