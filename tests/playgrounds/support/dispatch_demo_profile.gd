extends WorldProfile
## The production world with a building picked by hand for the demo's dead station: silos, one burst open
## from the front and one without its top. The seed itself deals silos with a single hole.
const STATION := Vector2i(2, 2)
const BUILDING := 2096345311


func relay_seed(region: Vector2i) -> int:
	return BUILDING if region == STATION else -1


func relay_walks(region: Vector2i) -> bool:
	return region not in [STATION, Vector2i(2, 3), Vector2i(3, 3), Vector2i(3, 2)]


func relay_remains(region: Vector2i) -> bool:
	return relay_walks(region)


## The strike's deadline leaves no time to clear a road.
func road_blockades() -> bool:
	return false
