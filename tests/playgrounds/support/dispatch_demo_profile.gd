extends WorldProfile
## The production world with another look for the demo's dead station. The seed deals it silos.
const STATION := Vector2i(2, 2)
const LOOK := &"flak" ## Any of MegashelterPlan.FAMILIES. The first station is top-heavy.


func relay_family(region: Vector2i, dealt: int) -> int:
	return MegashelterPlan.FAMILIES.find(LOOK) if region == STATION else dealt
