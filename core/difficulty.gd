class_name Difficulty
## The preset picked on the title screen for the run being played. Scenes started without the title stay on normal.
enum Level { EASY, NORMAL, HARD }
const PROFILE: DifficultyProfile = preload("res://core/difficulty_profile.tres")

static var current := Level.NORMAL


static func names() -> PackedStringArray:
	return PackedStringArray(Level.keys().map(func(key: String) -> String: return key.to_lower()))

static func damage_scale() -> float:
	return PROFILE.damage[current]


static func hunger_scale() -> float:
	return PROFILE.hunger[current]


static func loot_scale() -> float:
	return PROFILE.loot[current]


## A supply's chance to appear, or a count of supplies, at this level.
static func loot_chance(base: float) -> float:
	return minf(1.0, base * PROFILE.loot[current])


## A monster's chance to appear at this level.
static func monster_chance(base: float) -> float:
	return minf(1.0, base * PROFILE.monsters[current])


## Share of the barrels on roads that are Barrel Men at this level.
static func barrel_man_share() -> float:
	return PROFILE.barrel_men[current]


## The wait before a monster appears: more often means a shorter wait.
static func monster_wait(seconds: float) -> float:
	return seconds / PROFILE.monsters[current]
