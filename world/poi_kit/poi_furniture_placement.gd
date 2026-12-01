@tool
extends Resource
class_name PoiFurniturePlacement
## Furniture coordinates use +Y up and default to +Z towards the usable face.

enum Type { AGAINST_WALL, FREE_STANDING, WALL_MOUNTED, CEILING_HUNG }

@export var type := Type.FREE_STANDING
@export var bounds := AABB()
@export var front := Vector3.BACK
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:m") var front_clearance := 0.0
@export_range(0.0, 10.0, 0.01, "or_greater", "suffix:m") var row_spacing := 0.0
## Each box is one item envelope. Its bottom centre is the placement point.
@export var loot_slots: Array[AABB] = []
## Scene-relative paths to flexible parts, such as cables.
@export var hanging_parts: Array[NodePath] = []


func is_valid() -> bool:
	if not bounds.is_finite() or not type in Type.values():
		return false
	if minf(bounds.size.x, minf(bounds.size.y, bounds.size.z)) <= 0.0:
		return false
	if front != Vector3.BACK and front != Vector3.FORWARD:
		return false
	if not is_finite(front_clearance) or not is_finite(row_spacing) or minf(front_clearance, row_spacing) < 0.0:
		return false
	for slot in loot_slots:
		if not slot.is_finite() or minf(slot.size.x, minf(slot.size.y, slot.size.z)) <= 0.0:
			return false
	return true
