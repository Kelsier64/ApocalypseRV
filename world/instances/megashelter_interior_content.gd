extends RefCounted
class_name MegashelterInteriorContent
const VERSION := 2


static func validate_content(entry: Dictionary) -> String:
	var error := CheckpointSchema._bunker_content_error(entry, VERSION)
	if not error.is_empty(): return error
	if not entry.content.cargo_id.is_empty() or not entry.content.cargo_room.is_empty(): return "content.cargo"
	for actor in entry.actors:
		if actor is Dictionary and actor.get("kind") == "monster": return "actors.monster"
	return ""
