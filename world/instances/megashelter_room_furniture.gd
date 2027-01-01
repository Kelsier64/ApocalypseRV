extends RefCounted
## Seeded furniture for a relay station's ground floor. The working rooms stand in the
## ranks they were laid out in; the hall is where the last people camped.

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
const Mounting := preload("res://world/instances/bunker_facility_placement.gd")
const Rules := preload("res://world/poi_kit/poi_furniture_placement_rules.gd")
const BEDROLL := preload("res://world/poi_kit/furniture/bunker/bedroll.tscn")
const CAMP_COT := preload("res://world/poi_kit/furniture/bunker/camp_cot.tscn")
const CAMP_FLOOR := preload("res://world/poi_kit/furniture/bunker/camp_floor.tscn")
const CAMP_SCREENED := preload("res://world/poi_kit/furniture/bunker/camp_screened.tscn")
const LUGGAGE := preload("res://world/poi_kit/furniture/bunker/luggage.tscn")
const WARD_BED := preload("res://world/poi_kit/furniture/bunker/ward_bed.tscn")
const BED := Furniture.BED
const BED_BLOCK := Furniture.BED_BLOCK
const CHAIR := Furniture.CHAIR
const COT := Furniture.COT
const CRATE := Furniture.CRATE
const CRATE_STACK := Furniture.CRATE_STACK
const DESK := Furniture.DESK
const FILTERS := Furniture.FILTERS
const GENERATOR := Furniture.GENERATOR
const LOCKER := Furniture.LOCKER
const MESS := Furniture.MESS
const PUMP := Furniture.PUMP
const RACKS := Furniture.RACKS
const RATIONS := Furniture.RATIONS
const SHELF := Furniture.SHELF
const SWITCHGEAR := Furniture.SWITCHGEAR
const TABLE := Furniture.TABLE
const WORKBENCH := Furniture.WORKBENCH

const CAMPS := [CAMP_FLOOR, CAMP_FLOOR, CAMP_COT, CAMP_SCREENED]
const BELONGINGS := [LUGGAGE, BEDROLL, CRATE, CHAIR, RATIONS]

## Same terms as BunkerRoomFurniture.ROOMS, plus "ranks" across the open floor and
## "clusters" around its piers.
const ROOMS := {
	&"reception": {"rows": [[LOCKER, LOCKER]], "extras": [[CHAIR], [LUGGAGE], [CRATE_STACK], [BEDROLL], [CRATE, RATIONS]], "extra_count": Vector2i(2, 3)},
	&"service_spine": {"rows": [], "extras": [[CHAIR], [LUGGAGE], [CRATE, CRATE], [LOCKER, LOCKER], [RATIONS, RATIONS]], "extra_count": Vector2i(2, 3)},
	&"bridge": {"rows": [], "extras": [[LUGGAGE], [BEDROLL, LUGGAGE], [CHAIR], [CRATE, CRATE], [LUGGAGE], [CRATE_STACK], [LOCKER, LOCKER], [CAMP_FLOOR]], "extra_count": Vector2i(4, 6)},
	&"common_hall": {"clusters": [CAMPS, CAMPS, BELONGINGS], "rows": [],
		"extras": [[CAMP_FLOOR], [CAMP_COT], [CAMP_SCREENED], [CAMP_FLOOR], [BEDROLL, LUGGAGE], [LUGGAGE], [CRATE_STACK, RATIONS], [CHAIR, CRATE]], "extra_count": Vector2i(4, 6),
		"islands": [CRATE_STACK, LUGGAGE, LUGGAGE, CHAIR], "island_count": Vector2i(1, 2)},
	&"common_hall_large": {"clusters": [CAMPS, CAMPS, CAMPS, BELONGINGS], "rows": [[CAMP_COT], [CAMP_FLOOR], [CAMP_SCREENED], [CAMP_FLOOR]],
		"extras": [[CAMP_FLOOR], [CAMP_COT], [CAMP_SCREENED], [CAMP_FLOOR], [CAMP_COT], [BEDROLL, LUGGAGE], [BEDROLL, BEDROLL], [LUGGAGE], [CRATE_STACK, RATIONS], [CHAIR, CRATE]], "extra_count": Vector2i(6, 9),
		"islands": [CRATE_STACK, CRATE_STACK, LUGGAGE, LUGGAGE, MESS, CHAIR], "island_count": Vector2i(3, 5)},
	&"sleeping": {"rows": [[LOCKER, LOCKER, LOCKER], [BED]], "ranks": [{"scene": BED_BLOCK, "count": Vector2i(3, 4), "run": 2}],
		"extras": [[BED], [LOCKER, LOCKER], [BED], [LUGGAGE], [CHAIR], [CRATE]], "extra_count": Vector2i(3, 5)},
	&"sleeping_large": {"rows": [[LOCKER, LOCKER, LOCKER, LOCKER], [BED, BED], [LOCKER, LOCKER, LOCKER]], "ranks": [{"scene": BED_BLOCK, "count": Vector2i(6, 10), "run": 3}],
		"extras": [[BED, BED], [BED], [LOCKER, LOCKER], [LUGGAGE], [CHAIR], [LUGGAGE], [CRATE, CRATE]], "extra_count": Vector2i(4, 6)},
	&"medical": {"rows": [[SHELF, SHELF], [LOCKER]], "ranks": [{"scene": WARD_BED, "count": Vector2i(3, 4), "run": 2, "side_by_side": true}],
		"extras": [[DESK], [TABLE], [COT], [SHELF], [CHAIR], [LOCKER, LOCKER], [CRATE]], "extra_count": Vector2i(3, 5)},
	&"medical_large": {"rows": [[SHELF, SHELF], [LOCKER, LOCKER], [TABLE, TABLE]], "ranks": [{"scene": WARD_BED, "count": Vector2i(6, 9), "run": 3, "side_by_side": true}],
		"extras": [[DESK], [DESK], [COT], [COT], [SHELF, SHELF], [CHAIR], [LOCKER, LOCKER], [CRATE, CRATE]], "extra_count": Vector2i(4, 6)},
	&"storage": {"rows": [[SHELF, SHELF, SHELF], [CRATE_STACK]], "ranks": [{"scene": RACKS, "count": Vector2i(3, 4), "run": 2}],
		"extras": [[SHELF, SHELF], [CRATE, CRATE], [CRATE_STACK, CRATE], [RATIONS, RATIONS], [CRATE_STACK], [LOCKER]], "extra_count": Vector2i(3, 5)},
	&"storage_large": {"rows": [[SHELF, SHELF, SHELF], [SHELF, SHELF, SHELF], [CRATE_STACK, CRATE_STACK]], "ranks": [{"scene": RACKS, "count": Vector2i(6, 9), "run": 2}],
		"extras": [[SHELF, SHELF], [CRATE, CRATE, CRATE], [CRATE_STACK, CRATE], [RATIONS, RATIONS], [CRATE_STACK], [LOCKER, LOCKER]], "extra_count": Vector2i(4, 6)},
	&"canteen": {"rows": [[TABLE, TABLE]], "ranks": [{"scene": MESS, "count": Vector2i(3, 5), "run": 2}],
		"extras": [[SHELF], [RATIONS, RATIONS], [CRATE_STACK], [LOCKER], [CHAIR], [CRATE, RATIONS], [CHAIR]], "extra_count": Vector2i(3, 5)},
	&"canteen_large": {"rows": [[TABLE, TABLE], [SHELF, SHELF]], "ranks": [{"scene": MESS, "count": Vector2i(7, 11), "run": 3}],
		"extras": [[SHELF], [RATIONS, RATIONS], [CRATE_STACK], [LOCKER, LOCKER], [CHAIR], [CRATE, RATIONS], [CHAIR]], "extra_count": Vector2i(4, 6)},
	&"services": {"rows": [[SWITCHGEAR, SWITCHGEAR], [GENERATOR], [PUMP, PUMP]], "ranks": [{"scene": FILTERS, "count": Vector2i(2, 3), "run": 1}],
		"extras": [[WORKBENCH], [SHELF], [CRATE_STACK], [PUMP], [LOCKER], [SWITCHGEAR]], "extra_count": Vector2i(2, 4)},
	&"services_large": {"rows": [[SWITCHGEAR, SWITCHGEAR, SWITCHGEAR], [GENERATOR], [GENERATOR], [PUMP, PUMP]], "ranks": [{"scene": FILTERS, "count": Vector2i(5, 8), "run": 2}],
		"extras": [[WORKBENCH], [WORKBENCH], [SHELF, SHELF], [CRATE_STACK], [PUMP], [LOCKER], [SWITCHGEAR]], "extra_count": Vector2i(3, 5)},
	&"bin": {"rows": [[CRATE_STACK]], "extras": [[BEDROLL], [LUGGAGE], [CRATE], [RATIONS], [CRATE], [CHAIR]], "extra_count": Vector2i(3, 5)},
	&"sanitary": {"rows": [[LOCKER, LOCKER, LOCKER]], "extras": [[LOCKER, LOCKER], [CHAIR], [TABLE], [CRATE], [LUGGAGE]], "extra_count": Vector2i(2, 4),
		"islands": [TABLE, CRATE_STACK, CHAIR], "island_count": Vector2i(1, 2)},
	&"sanitary_large": {"rows": [[LOCKER, LOCKER, LOCKER, LOCKER], [LOCKER, LOCKER, LOCKER]], "extras": [[LOCKER, LOCKER], [CHAIR], [TABLE], [CRATE], [LUGGAGE], [CHAIR]], "extra_count": Vector2i(3, 5),
		"islands": [CHAIR, CRATE_STACK, TABLE, TABLE], "island_count": Vector2i(2, 3)},
}
## Chance that a wall pipe leaks in the room. Water runs to the washroom and the machinery.
const LEAKS := {
	&"sanitary": 1.0, &"sanitary_large": 1.0, &"services": 1.0, &"services_large": 1.0,
	&"canteen": 0.6, &"canteen_large": 0.6, &"storage": 0.4, &"storage_large": 0.4,
	&"common_hall": 0.7, &"common_hall_large": 0.7, &"service_spine": 0.3,
}
const STAIR_OPENING := Vector2(1.06, 2.32)
## Nothing taller stands between the entrance and the dispatch room, so its light leads the way.
const SIGHT_HEIGHT := 1.25


## Furnish every room but the dispatch room, keeping the way to the stairs door open.
## Returns the leaking pipes for the building's sound scheduler.
static func furnish(layout: Dictionary, rooms: Array[PoiRoom], stairs: Dictionary) -> Array[BunkerFacilityProp]:
	var leaks: Array[BunkerFacilityProp] = []
	var dispatch := rooms.filter(func(room: PoiRoom) -> bool: return str(room.room_id).begins_with("dispatch"))[0] as PoiRoom
	for i in rooms.size():
		var room := rooms[i]
		if not ROOMS.has(room.room_id): continue
		var geometry := room_geometry(room)
		if not stairs.is_empty() and stairs.room == room:
			geometry.doorways.append(Rules.Doorway.new("stairs", stairs.pose, STAIR_OPENING))
		if str(room.room_id).begins_with("common_hall"):
			geometry.obstacles.append(_sight_line(room, dispatch))
		var id := str(layout.rooms[i].id)
		Furniture.arrange(room, ROOMS[room.room_id], "megashelter-furniture-v1:%d:%s" % [int(layout.seed), id], geometry)
		var rng := RandomNumberGenerator.new()
		rng.seed = ("megashelter-leaks-v1:%d:%s" % [int(layout.seed), id]).sha256_text().substr(0, 15).hex_to_int()
		if rng.randf() >= LEAKS.get(room.room_id, 0.0): continue
		var pipe := Mounting.mount(room, geometry, Mounting.PIPE, rng)
		if pipe != null: leaks.append(pipe)
	return leaks


static func room_geometry(room: PoiRoom) -> Rules.RoomGeometry:
	var geometry := Rules.room_geometry(room)
	var side_door := room.get_node_or_null("Walkway/PedestrianExit") as Marker3D
	if side_door != null: geometry.doorways.append(Rules.Doorway.new("pedestrian", side_door.transform, side_door.get_meta("opening")))
	return geometry


## The quarter of the hall between the entrance, on its south side, and the dispatch room.
static func _sight_line(hall: PoiRoom, dispatch: PoiRoom) -> AABB:
	var side := signf((hall.transform.affine_inverse() * dispatch.transform.origin).x)
	var corner := Vector3(side * hall.footprint.x * 0.5, SIGHT_HEIGHT, hall.footprint.y * 0.5)
	return AABB(Vector3(0, SIGHT_HEIGHT, 0), Vector3(0, 1.2, 0)).expand(corner)
