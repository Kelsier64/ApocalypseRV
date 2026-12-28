extends WorldProfile
## The production world with a building picked by hand for the demo's dead station: silos, one burst open
## from the front and one without its top. The seed itself deals silos with a single hole.
const STATION := Vector2i(2, 2)
const BUILDING := 2096345311
const HOME := Vector2i(2, 3)
const HOME_WALK := 165.0 ## Metres on foot to the first station, where the seed deals 92. The RV turns 15 m behind the road's end, too far to see the building through the fog. The dead station keeps the seed's 181.


func relay_seed(region: Vector2i) -> int:
	return BUILDING if region == STATION else -1


func relay_walk(region: Vector2i) -> float:
	return HOME_WALK if region == HOME else super(region)


## Neither station has a fence or hedgehogs, nor do the two whose roads the demo uses.
func relay_remains(region: Vector2i) -> bool:
	return region not in [STATION, HOME, Vector2i(3, 3), Vector2i(3, 2)]


## The strike's deadline leaves no time to clear a road.
func road_blockades() -> bool:
	return false
