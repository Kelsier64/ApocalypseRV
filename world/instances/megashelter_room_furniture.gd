extends RefCounted
## Seeded furniture for a relay station's ground floor. The working rooms stand in the
## ranks they were laid out in; the hall is where the last people camped.

const Furniture := preload("res://world/instances/bunker_room_furniture.gd")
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
