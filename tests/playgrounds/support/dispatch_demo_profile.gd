extends WorldProfile
## The production world with a building picked by hand for the demo's dead station: silos, one burst open
## from the front and one without its top. The seed itself deals silos with a single hole.
const STATION := Vector2i(2, 2)
const BUILDING := 2096345311
const HOME := Vector2i(2, 3)
const HOME_WALK := 165.0 ## Metres on foot to the first station, where the seed deals 92. The RV turns 15 m behind the road's end, too far to see the building through the fog. The dead station keeps the seed's 181.


func opening_pair() -> Array[Vector2i]:
	return [HOME, STATION]


func relay_seed(region: Vector2i) -> int:
	return BUILDING if region == STATION else -1


func relay_walk(region: Vector2i) -> float:
	return HOME_WALK if region == HOME else super(region)


## The demo's steps after the repair wait for the player to leave an instance.
func relay_instanced(region: Vector2i) -> bool:
	return region == STATION


## The walk to the first station has a live wire, one line of fence and tall grass. The dead one has two lines of
## fence, one of them under a felled pole, and its wire wakes with the repair. No tall grass there: the way back is
## the chase, not a place to wait. Nothing stands at the two stations whose roads the demo uses.
func relay_perimeter(region: Vector2i) -> Dictionary:
	match region:
		HOME: return {"fences": 1, "hedgehogs": 0, "line": true, "front": false, "wrecks": 0, "cover": true}
		STATION: return {"fences": 2, "hedgehogs": 0, "line": true, "front": false, "wrecks": 0, "cover": false}
		Vector2i(3, 3), Vector2i(3, 2): return {"fences": 0, "hedgehogs": 0, "line": false, "front": false, "wrecks": 0, "cover": false}
	return {}


## The strike's deadline leaves no time to clear a road.
func road_blockades() -> bool:
	return false
