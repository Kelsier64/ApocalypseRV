extends RefCounted
## Building locator selection rules and cold planning side effects. Relay
## coverage across regions is in test_open_sites.
const LOCATOR = preload("res://core/building_locator.gd")

static func run(check: Callable) -> void:
	_check_selection(check)
	_check_world(check)

static func _check_selection(check: Callable) -> void:
	var behind := _site("behind", Vector3(3.0, 900.0, 4.0))
	var ahead := _site("ahead", Vector3(0.0, 0.0, -6.0))
	var other := _site("other", Vector3.ZERO)
	other.definition_id = "orbit_plaza"
	var sites: Array[Dictionary] = [other, ahead, behind]
	check.call(LOCATOR.nearest_site(sites, Vector3.ZERO, 10.0) == behind, "Building locator includes buildings behind and ignores height and other POI kinds")
	check.call(LOCATOR.nearest_site(sites, Vector3.ZERO, 5.0) == behind, "Building locator includes the exact signal radius")
	check.call(LOCATOR.nearest_site(sites, Vector3.ZERO, 4.9).is_empty(), "Building locator reports no signal outside the horizontal radius")
	check.call(LOCATOR.nearest_site(sites, Vector3(0.0, 200.0, -5.0), 10.0) == ahead, "Building locator selects a different nearest target after movement")
	var tie := _site("a_tie", Vector3(-3.0, 0.0, -4.0))
	var ties: Array[Dictionary] = [behind, tie]
	var selected: Dictionary = LOCATOR.nearest_site(ties, Vector3.ZERO, 5.0)
	ties.reverse()
	check.call(selected == tie and LOCATOR.nearest_site(ties, Vector3.ZERO, 5.0) == tie, "Building locator resolves equal distances independently of candidate order")
	check.call(LOCATOR.new().nearest(Vector3.ZERO).is_empty(), "Unbound building locator reports no signal")
	check.call(LOCATOR.nearest_site(sites, Vector3.ZERO, -1.0).is_empty(), "Building locator rejects an invalid signal radius")

static func _check_world(check: Callable) -> void:
	var field := WorldField.new(6)
	var locator := LOCATOR.new(field)
	var origin := Vector3(0.0, 1000.0, -1600.0)
	seed(37191)
	var expected_random := randi()
	seed(37191)
	var started := Time.get_ticks_usec()
	var found: Dictionary = locator.nearest(origin)
	var cold_usec := Time.get_ticks_usec() - started
	check.call(randi() == expected_random, "Cold building planning does not consume global RNG")
	check.call(not found.is_empty(), "Building locator finds an unloaded deterministic seed-6 megashelter without scene nodes")
	check.call(locator.nearest(origin) == found, "Repeated building queries preserve the deterministic target")
	var fresh: Dictionary = LOCATOR.new(WorldField.new(6)).nearest(origin)
	# Each field plans its own SitePlan objects; compare the stable identity.
	check.call(fresh.get("id") == found.get("id") and fresh.get("building") == found.get("building"), "A fresh field finds the same target")
	if not found.is_empty():
		var pose: Transform3D = found.building
		check.call(locator.nearest(pose.origin + Vector3(0.0, 500.0, 0.0), 0.0) == found, "Zero-radius locator finds the exact building root despite elevation")
	print("BUILDING_LOCATOR cold_ms=", cold_usec / 1000.0, " target=", found.get("id", "none"))

static func _site(id: String, origin: Vector3) -> Dictionary:
	return {"id": id, "definition_id": "modular_megashelter", "building": Transform3D(Basis.IDENTITY, origin)}
