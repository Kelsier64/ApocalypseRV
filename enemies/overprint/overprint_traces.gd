extends Node3D
class_name OverprintTraces
## Hand marks around the doorways the Overprint has squeezed through. A bunker that holds
## one starts out with some, more of them the deeper it goes, and it leaves new ones.

const TEXTURE := preload("res://assets/models/overprint/door_trace.png")
## Share of the doorways marked beforehand, on the deepest floor and the one above.
const FLOORS: Array[float] = [0.4, 0.15]
## Share of the four faces beside a marked doorway that carry marks.
const FACES := 0.55
const SIZE := Vector3(1.1, 0.5, 1.9)
## From the edge of the opening to the middle of the marks, over the frame.
const BESIDE := 0.42
const HEIGHT := 1.25

var _marked: Dictionary[Vector3, bool] = {}
var _rng := RandomNumberGenerator.new()

## The bunker's traces, made on the first call.
static func of(interior: PoiInterior) -> OverprintTraces:
	var traces := interior.get_node_or_null("OverprintTraces") as OverprintTraces
	if traces != null: return traces
	traces = OverprintTraces.new()
	traces.name = "OverprintTraces"
	interior.add_child(traces)
	traces._rng.seed = ("overprint:traces:%d" % int(interior.layout.seed)).hash()
	return traces

## The same bunker always starts out with the same marks.
func furnish(interior: PoiInterior) -> void:
	var deepest := InteriorLayout.floor_count(interior.layout) - 1
	for door in Overprint.doorways(interior):
		var above := deepest - interior.floor_at(door.at)
		if _rng.randf() < (FLOORS[above] if above < FLOORS.size() else 0.0): mark(door)

func mark(door: Dictionary) -> void:
	if _marked.has(door.at): return
	_marked[door.at] = true
	for facing: Vector3 in [door.way, -door.way]:
		for side: float in [-1.0, 1.0]:
			if _rng.randf() > FACES: continue
			var decal := Decal.new()
			decal.texture_albedo = TEXTURE
			decal.size = SIZE * Vector3(_rng.randf_range(0.8, 1.1), 1.0, _rng.randf_range(0.8, 1.1))
			decal.cull_mask = 1
			decal.upper_fade = 0.05
			decal.lower_fade = 0.05
			decal.normal_fade = 0.4
			decal.distance_fade_enabled = true
			decal.distance_fade_begin = 22.0
			decal.distance_fade_length = 6.0
			add_child(decal)
			# A decal looks along its own -Y, here at the wall, with the top of the picture up.
			decal.global_transform = Transform3D(Basis(facing.cross(Vector3.DOWN), facing, Vector3.DOWN),
				door.at + door.across * side * (door.half + BESIDE) + facing * 0.2 + Vector3.UP * (HEIGHT + _rng.randf_range(-0.2, 0.25)))
			decal.rotate_object_local(Vector3.UP, _rng.randf_range(-0.15, 0.15))
