class_name Difficulty
## The preset picked on the title screen for the run being played. Scenes started without the title stay on normal.
enum Level { EASY, NORMAL, HARD }

static var current := Level.NORMAL


static func names() -> PackedStringArray:
	return PackedStringArray(Level.keys().map(func(key: String) -> String: return key.to_lower()))
