extends RefCounted
## A three-room bunker around one stair layout, for the placement audit and playground.

const LAYOUTS: Array[String] = ["stairs_switchback", "stairs_well", "stairs_straight"]


## Pass the result to PoiInterior.build. The stair room is always the second one.
static func saved(seed_value: int, layout: String) -> Dictionary:
	var profile := PoiInterior.PROFILE.duplicate() as InteriorProfile
	profile.rooms = [PoiInterior.PROFILE.room("entry"), PoiInterior.PROFILE.room(layout), PoiInterior.PROFILE.room("small_01")]
	return {"layout": InteriorLayout.generate(seed_value, 3, profile, 2), "explored": [], "actors": [], "content": BunkerContent.empty()}
