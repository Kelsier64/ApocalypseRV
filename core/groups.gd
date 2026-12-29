extends RefCounted
class_name Groups
## Single source of truth for the string groups that wire systems together.
## Renaming a group is a cross-system contract change: monster targeting,
## equipment/RV resolution, and the tests all key off these values.

const RV := "rv"
const CHASSIS := "chassis"
const ITEMS := "items"
const MONSTER_DAMAGEABLE := "monster_damageable"
const CRAFTING_STATIONS := "crafting_stations"
const PLAYER := "player"
const MONSTERS := "monsters"
## CabinAir nodes: the sheltered boxes under RV roofs, which the lit mist stays out of.
const CABIN_AIR := &"cabin_air"
const LOCAL_LIGHTS := &"local_lights"
const TALL_GRASS := &"tall_grass"
## Whatever can hunt the player. Members answer is_pursuing(player).
const PURSUERS := &"pursuers"
const CORPSES := &"corpses"
