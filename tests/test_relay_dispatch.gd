extends SceneTree
## Relay dispatch rules: profile contract, seeded demands, the quota state
## machine, the supervisor's list, and a delivery run on real relay plans.
const PROFILE := preload("res://core/dispatch/dispatch_profile.tres")
const SEEDS := [42, 7, 913, 2024]
const RUN_LENGTH := 6
var failures: Array[String] = []

func _init() -> void: run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok and message not in failures: failures.append(message)

func run() -> void:
	_openings()
	_profile_contract()
	_demands()
	_distribution()
	_quota_timeline()
	_deliveries()
	_bearing()
	_second_station()
	_stencils()
	_unlocks()
	_forecast()
	_records()
	_world_runs()
	for message in failures: push_error("FAIL: " + message)
	if failures.is_empty(): print("PASS: relay dispatch profile, demands, quota, list and seeded delivery runs")
	quit(int(not failures.is_empty()))

func _stencils() -> void:
	for glyph in RelayDirectory.LETTERS + "0123456789":
		check(StationCode.GLYPHS.contains(glyph), "The wall stencil sheet holds %s" % glyph)

func _known() -> PackedStringArray:
	return RelayDirectory.known_recipes()

func _profile_contract() -> void:
	var allowed := ItemNames.MATERIALS.duplicate()
	allowed.erase(ItemNames.UNKNOWN_MATERIAL)
	for id in PROFILE.demand_recipes:
		var recipe := RecipeCatalog.find(id)
		check(recipe != null, "Demand recipe %s exists" % id)
		if recipe == null: continue
		for material: String in recipe.costs:
			check(material in allowed, "Demand %s uses only scavengeable materials, not %s" % [id, material])
	check(PROFILE.band_counts.size() == PROFILE.band_edges.size() + 1, "Every band has an item count")
	for id in PROFILE.unlocks:
		check(RecipeCatalog.find(id) != null and id not in PROFILE.demand_recipes and id != "printed_player", "%s can be locked without blocking a demand or a reprint" % id)
	for i in range(1, PROFILE.band_counts.size()):
		check(PROFILE.band_counts[i] >= PROFILE.band_counts[i - 1], "Farther bands ask for at least as many items")
	var power_recipes := 0
	for recipe in RecipeCatalog.all():
		if recipe.display_name in PROFILE.power_items and recipe.recipe_id in _known(): power_recipes += 1
	check(power_recipes > 0, "A battery for an abandoned station can always be crafted")
	check(PROFILE.band(0.0) == 0 and PROFILE.band(PROFILE.band_edges[-1] + 1.0) == PROFILE.band_edges.size(),
		"Bands grow with distance from the opening")

func _demands() -> void:
	var near := 0.0
	var far := PROFILE.band_edges[-1] + 1.0
	var a := RelayDemand.create(42, "region:3,1:slot:relay", far, _known(), PROFILE)
	var b := RelayDemand.create(42, "region:3,1:slot:relay", far, _known(), PROFILE)
	check(a.state == b.state and a.stale == b.stale and a.item == b.item and a.count == b.count,
		"A demand is rebuilt identically from seed and station id")
	var differs := false
	for i in 40:
		var id := "region:%d,0:slot:relay" % i
		var x := RelayDemand.create(42, id, near, _known(), PROFILE)
		var y := RelayDemand.create(43, id, near, _known(), PROFILE)
		if x.state != y.state or x.item != y.item: differs = true
	check(differs, "The world seed changes station demands")
	var second := RelayDemand.create(42, "region:1,0:slot:relay", near, _known(), PROFILE, true)
	check(second.needs_power() and not second.stale, "The second station starts abandoned and listed truthfully")
	check(second.listed(false, false).power, "The supervisor lists the second station as needing power")
	var items := PROFILE.demand_items(_known())
	for band in PROFILE.band_counts.size():
		var distance := 0.0 if band == 0 else PROFILE.band_edges[band - 1] + 1.0
		for i in 30:
			var need := RelayDemand.create(42, "region:%d,%d:slot:relay" % [i, band], distance, _known(), PROFILE)
			check(need.band == band, "Distance sets band %d" % band)
			check(need.item in items, "Listed items come from the whitelist")
			check(need.count >= 1 and need.count <= PROFILE.band_counts[band], "Band %d keeps the item count in range" % band)
	var none := RelayDemand.create(42, "region:9,9:slot:relay", near, PackedStringArray(), PROFILE)
	check(none.needs_power() and not none.stale, "Without known supplies a station only asks for power")

func _distribution() -> void:
	var online := 0
	var abandoned := 0
	var stale := 0
	var total := 400
	for i in total:
		var need := RelayDemand.create(42, "region:%d,%d:slot:relay" % [i % 20, i / 20], 0.0, _known(), PROFILE)
		if need.state == RelayDemand.State.ONLINE:
			online += 1
			check(not need.stale, "Online stations are never stale")
		else:
			abandoned += 1
			if need.stale: stale += 1
	check(absf(float(online) / total - PROFILE.online_share) < 0.1, "Online share follows the profile")
	check(abandoned > 0 and absf(float(stale) / abandoned - PROFILE.stale_share) < 0.12, "Stale share follows the profile")

func _quota_timeline() -> void:
	var hour := DispatchProfile.HOUR
	var start := Vector2.ZERO
	var quota := DispatchQuota.new(PROFILE, start)
	var phases: Array[int] = []
	quota.phase_changed.connect(func(phase: int) -> void: phases.append(phase))
	quota.update(1000.0, start + Vector2(PROFILE.leave_radius * 0.5, 0))
	check(quota.phase == DispatchQuota.Phase.WAITING, "The countdown waits near the start point")
	check(quota.remaining(5000.0) == PROFILE.quota_seconds(), "A waiting quota shows its full length")
	var t := 2000.0
	quota.update(t, start + Vector2(PROFILE.leave_radius + 1.0, 0))
	check(quota.phase == DispatchQuota.Phase.ON_TIME and is_equal_approx(quota.deadline, t + PROFILE.quota_seconds()),
		"Leaving the start point starts the full quota")
	quota.update(quota.deadline - 1.0, Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.ON_TIME, "Returning to the start does not pause the countdown")
	quota.update(quota.deadline, Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.WARNING, "The deadline brings a warning")
	var authorized := quota.deadline + PROFILE.warning_hours * hour
	quota.update(authorized - 1.0, Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.WARNING, "The warning lasts its grace period")
	quota.update(authorized, Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.STRIKE and quota.under_strike(), "The supervisor authorizes a strike")
	check(is_equal_approx(quota.final_at() - authorized, PROFILE.strike_hours * hour), "One countdown runs to the final strike")
	quota.update(quota.final_at() - 1.0, Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.STRIKE, "The strike lasts its whole countdown")
	quota.update(quota.final_at(), Vector2.ZERO)
	check(quota.phase == DispatchQuota.Phase.FINAL, "The countdown ends in the final strike")
	var skipped := DispatchQuota.new(PROFILE, start)
	var passed: Array[int] = []
	skipped.phase_changed.connect(func(phase: int) -> void: passed.append(phase))
	skipped.update(0.0, start + Vector2(PROFILE.leave_radius + 1.0, 0))
	skipped.update(skipped.final_at() + hour, Vector2.ZERO)
	check(passed == phases and passed.size() == 4, "A long gap announces every stage it skipped")
	var online := _station(1, true)
	for i in online.count: skipped.offer(online, online.item, Vector2(3000, 0), skipped.final_at() + hour)
	check(skipped.phase == DispatchQuota.Phase.WAITING, "A delivery calls off even the final strike before it lands")
	var other := _station(4, true)
	quota.lose()
	quota.update(quota.final_at() + hour, Vector2(9000, 0))
	check(not quota.offer(other, other.item, Vector2.ZERO, 0.0) and quota.phase == DispatchQuota.Phase.LOST, "Nothing calls off a strike that has landed")

func _station(index: int, online: bool, stale := false) -> RelayDemand:
	for i in 500:
		var need := RelayDemand.create(42, "region:%d,%d:slot:relay" % [index, i], 0.0, _known(), PROFILE)
		if (need.state == RelayDemand.State.ONLINE) == online and need.stale == stale: return need
	return null

func _deliveries() -> void:
	var quota := DispatchQuota.new(PROFILE, Vector2.ZERO)
	quota.update(0.0, Vector2(PROFILE.leave_radius + 1.0, 0))
	var online := _station(1, true)
	var station_point := Vector2(3000, 0)
	check(not quota.offer(online, "Unknown Material", station_point, 0.0), "A station refuses items it did not ask for")
	var taken := 0
	for i in online.count:
		if quota.offer(online, online.item, station_point, 0.0): taken += 1
	check(taken == online.count and quota.completed.has(online.station_id), "A station completes after its full count")
	check(quota.phase == DispatchQuota.Phase.WAITING and quota.anchor == station_point, "A delivery resets the quota at the station")
	check(not quota.offer(online, online.item, station_point, 0.0), "Each station accepts only one delivery")
	var abandoned := _station(2, false)
	check(not quota.offer(abandoned, abandoned.item, station_point, 0.0), "An abandoned station only takes power")
	check(quota.offer(abandoned, PROFILE.power_items[0], station_point, 0.0) and not quota.needs_power(abandoned), "A battery brings an abandoned station online")
	check(quota.phase == DispatchQuota.Phase.WAITING, "A repair does not start a waiting quota")
	_repairs()
	var stale := _station(3, false, true)
	check(stale != null and not stale.listed(false, false).power and stale.listed(true, false).power, "A stale station is listed with a supply until revealed")
	check(stale.listed(true, true).item == stale.listed(false, false).item, "Once repaired it asks for the supply it was listed with")
	var running := DispatchQuota.new(PROFILE, Vector2.ZERO)
	running.update(0.0, Vector2(PROFILE.leave_radius + 1.0, 0))
	var overdue := running.deadline + PROFILE.warning_hours * DispatchProfile.HOUR + 1.0
	running.update(overdue, Vector2.ZERO)
	var before := running.deadline
	check(running.reveal(stale, overdue), "Arriving at a stale station reveals it")
	check(is_equal_approx(running.deadline, before + PROFILE.stale_extension_hours * DispatchProfile.HOUR), "Revealing extends the quota")
	if PROFILE.stale_extension_hours * DispatchProfile.HOUR > overdue - before:
		check(running.phase == DispatchQuota.Phase.ON_TIME and not running.under_strike(), "An extension past now calls off the strike")
	check(not running.reveal(stale, overdue), "A stale station extends the quota only once")
	check(not running.reveal(online, overdue), "Only stale stations extend the quota")

## A battery buys time; only the delivery after it resets the quota.
func _repairs() -> void:
	var extension := PROFILE.repair_extension_hours * DispatchProfile.HOUR
	check(extension > 0.0 and extension < PROFILE.quota_seconds(), "A repair buys less time than a delivery")
	var station := _station(2, false)
	var point := Vector2(3000, 0)
	var battery := PROFILE.power_items[0]
	for i in 60:
		check(_station(i, false).item not in PROFILE.power_items, "A repaired station never asks for another battery")
	var quota := DispatchQuota.new(PROFILE, Vector2.ZERO)
	quota.update(0.0, Vector2(PROFILE.leave_radius + 1.0, 0))
	var before := quota.deadline
	check(quota.offer(station, battery, point, 10.0) and is_equal_approx(quota.deadline, before + extension), "A repair extends the running quota")
	check(quota.phase == DispatchQuota.Phase.ON_TIME and quota.anchor == Vector2.ZERO and not quota.completed.has(station.station_id), "A repair is not a delivery")
	check(quota.served() == 1 and quota.missing(station) == station.count, "It counts as a served station, which now asks for its supply")
	check(not quota.offer(station, battery, point, 10.0), "A station takes only one battery")
	for i in station.count: check(quota.offer(station, station.item, point, 10.0), "A repaired station takes its supply")
	check(quota.completed.has(station.station_id) and quota.phase == DispatchQuota.Phase.WAITING and quota.anchor == point, "The delivery then resets the quota")
	check(quota.served() == 1, "Repair and delivery at one station count once")
	for late: float in [0.0, PROFILE.warning_hours + 0.5, 1000.0]:
		var overdue := DispatchQuota.new(PROFILE, Vector2.ZERO)
		overdue.update(0.0, Vector2(PROFILE.leave_radius + 1.0, 0))
		var now := overdue.deadline + late * DispatchProfile.HOUR
		overdue.update(now, Vector2.ZERO)
		check(overdue.overdue() and overdue.offer(station, battery, point, now), "An overdue unit can still repair")
		check(not overdue.overdue() and is_equal_approx(overdue.remaining(now), extension), "It calls off any strike and leaves the whole extension")
	quota.lose()
	check(not quota.offer(_station(5, false), battery, point, 10.0), "No repair calls off a strike that has landed")

func _unlocks() -> void:
	var network := DispatchNetwork.new()
	check(network.authorized("battery") and not network.authorized(PROFILE.unlocks[0]), "Only the locked recipes wait for the network")
	network.dispatch = RelayDispatch.new(42, Vector2.ZERO, PROFILE, _known(), "")
	var opened: Array[String] = []
	for i in PROFILE.unlock_every * (PROFILE.unlocks.size() + 1):
		var station := "region:%d,0:slot:relay" % i
		var quota := network.dispatch.quota
		(quota.repaired if i % 2 == 0 else quota.completed)[station] = true
		var id := network.dispatch.just_unlocked(station)
		if i % 2 == 0:
			quota.completed[station] = true
			check(network.dispatch.just_unlocked(station).is_empty() and quota.served() == i + 1, "Delivering to a repaired station opens nothing more")
		if not id.is_empty(): opened.append(id)
		check(id.is_empty() == ((i + 1) % PROFILE.unlock_every != 0 or opened.size() > PROFILE.unlocks.size() or i >= PROFILE.unlock_every * PROFILE.unlocks.size()),
			"A recipe opens on every %dth station until none is left" % PROFILE.unlock_every)
		for k in PROFILE.unlocks.size():
			check(network.authorized(PROFILE.unlocks[k]) == (k < opened.size()), "Recipes open one at a time")
	check(PackedStringArray(opened) == PROFILE.unlocks, "Recipes open in the profile's order")
	network.free()
	for id in PROFILE.unlocks:
		check(SupervisorVoice.record(SupervisorVoice.unlocked(RecipeCatalog.find(id).display_name)).get("lines", []).size() == 2, "The supervisor can read out " + id)

## The forecast must match what the weather then does, and must not change it.
func _forecast() -> void:
	var horizon := PROFILE.forecast_hours * DispatchProfile.HOUR
	var severe := 0
	for seed_value in 40:
		var weather := WorldWeather.new()
		weather.initialize(seed_value)
		var before := weather.capture()
		var ahead := weather.forecast(horizon)
		check(weather.capture() == before, "Reading a forecast leaves the weather alone")
		check(not SupervisorVoice.record(PackedStringArray([SupervisorVoice.forecast(ahead)])).is_empty(), "The supervisor can read every forecast")
		var bad := func() -> bool: return weather.target.y >= 2.0 or weather.target.z >= WorldWeather.FOG_HEAVY
		if ahead.is_empty():
			var seen := [false]
			weather.changed.connect(func() -> void: if bad.call(): seen[0] = true)
			weather.advance(horizon - 1.0)
			check(not seen[0], "Seed %d: nothing severe comes unannounced" % seed_value)
			continue
		severe += 1
		weather.advance(ahead.seconds + 1.0)
		check(weather.target == ahead.weather and bad.call(), "Seed %d: the forecast weather arrives on time" % seed_value)
	check(severe > 0, "Some seeds have severe weather ahead")

func _records() -> void:
	var held := 0
	var asked := 0
	for seed_value: int in SEEDS:
		var field := WorldField.new(seed_value)
		for station in RelayDirectory.stations(field, RelayDirectory.opening_point(field), PROFILE.list_radius).slice(0, 8):
			asked += 1
			var sites := RelayDirectory.survey_record(field, station.id, PROFILE)
			check(sites == RelayDirectory.survey_record(field, station.id, PROFILE), "A record is rebuilt identically")
			check(sites.size() <= PROFILE.record_sites, "A record stays short")
			if not sites.is_empty(): held += 1
			for site in sites:
				check(site.point.distance_to(station.point) <= PROFILE.record_radius and not String(site.name).is_empty(), "Recorded sites are named and nearby")
				var key := site.id.split(":")[1].split(",") as PackedStringArray
				check(field.locations.plan(Vector2i(key[0].to_int(), key[1].to_int())).any(func(plan: SitePlan) -> bool: return plan.id == site.id), "Every recorded place exists")
	check(held > 0 and held < asked, "Some stations hold a record and some do not")
	print("records at %d of %d stations" % [held, asked])

func _bearing() -> void:
	var names := [[Vector2(0, -100), RelayDispatch.Bearing.N], [Vector2(100, -100), RelayDispatch.Bearing.NE],
		[Vector2(100, 0), RelayDispatch.Bearing.E], [Vector2(0, 100), RelayDispatch.Bearing.S],
		[Vector2(-100, 0), RelayDispatch.Bearing.W], [Vector2(-100, -100), RelayDispatch.Bearing.NW]]
	for pair in names:
		check(RelayDispatch.bearing(Vector2.ZERO, pair[0]) == pair[1], "Bearing %s is %d" % [pair[0], pair[1]])

## The second station leads the list, but any other station releases the player from it.
func _second_station() -> void:
	var stations: Array[Dictionary] = []
	var nearest: Array[String] = []
	for i in PROFILE.list_size:
		nearest.append("near:%d" % i)
		stations.append({"id": nearest[i], "point": Vector2(PROFILE.list_radius * 0.1 * (i + 1), 0)})
	stations.append({"id": "second", "point": Vector2(PROFILE.list_radius * 0.9, 0)})
	stations.append({"id": "home", "point": Vector2.ZERO})
	var dispatch := RelayDispatch.new(42, Vector2.ZERO, PROFILE, _known(), "second", "home")
	var ids := func() -> Array: return dispatch.board(stations, Vector2.ZERO).map(func(row: Dictionary) -> String: return row.id)
	dispatch.quota.completed["home"] = true
	check(dispatch.reached().is_empty() and ids.call()[0] == "second", "The opening delivery keeps the second station first")
	dispatch.quota.repaired["second"] = true
	check(dispatch.reached() == ["second"] and ids.call()[0] == "second", "The repaired second station stays first for its delivery")
	dispatch.quota.repaired.clear()
	dispatch.quota.repaired[nearest[0]] = true
	check(dispatch.reached() == [nearest[0]] and ids.call() == nearest, "Going to another station leaves the list sorted by distance alone")
	dispatch.quota.completed[nearest[0]] = true
	check(dispatch.reached() == [nearest[0]] and ids.call()[0] == nearest[1], "A station repaired and supplied counts once")

func _world_runs() -> void:
	for seed_value: int in SEEDS:
		var field := WorldField.new(seed_value)
		var dispatch := RelayDirectory.dispatch(field, PROFILE)
		check(dispatch.second_id != "", "Seed %d has a relay near the opening" % seed_value)
		var rv := dispatch.origin
		var now := 0.0
		for step in RUN_LENGTH:
			var stations := RelayDirectory.stations(field, rv, PROFILE.list_radius)
			var list := dispatch.board(stations, rv)
			check(not list.is_empty(), "Seed %d step %d: the supervisor lists a station" % [seed_value, step])
			if list.is_empty(): break
			check(list.size() <= PROFILE.list_size, "Seed %d: the list stays short" % seed_value)
			var first: Dictionary = list[0]
			if step == 0:
				check(first.id == dispatch.second_id and first.power, "Seed %d: the first listed station is the abandoned second relay" % seed_value)
			for row: Dictionary in list:
				check(not dispatch.quota.completed.has(row.id), "Seed %d: supplied stations leave the list" % seed_value)
				check(row.power or row.item in PROFILE.demand_items(dispatch.known_recipes), "Seed %d: every listed demand can be crafted" % seed_value)
			var station := {"id": first.id, "point": first.point}
			var need := dispatch.demand(station)
			dispatch.quota.reveal(need, now)
			if need.needs_power():
				check(dispatch.quota.offer(need, PROFILE.power_items[0], first.point, now), "Seed %d step %d: the battery is taken" % [seed_value, step])
				var row: Dictionary = dispatch.board(stations, rv)[0]
				check(row.id == first.id and not row.power and row.item in PROFILE.demand_items(dispatch.known_recipes), "Seed %d: a repaired station stays listed with its supply" % seed_value)
			for i in need.count: dispatch.quota.offer(need, need.item, first.point, now)
			check(dispatch.quota.completed.has(first.id), "Seed %d step %d: the delivery completes" % [seed_value, step])
			rv = first.point
			now += DispatchProfile.DAY
			dispatch.quota.update(now, rv)
			check(dispatch.quota.phase == DispatchQuota.Phase.WAITING, "Seed %d: the quota waits at the station just supplied" % seed_value)


func _openings() -> void:
	var elapsed := 0
	var slowest := 0
	var farthest := 0.0
	var far_seed := 0
	var distances: Array[float] = []
	var longest := 0.0
	var long_seed := 0
	var walks := {}
	var supplies := {}
	var seeds := range(-64, 64)
	for seed_value: int in seeds:
		var field := WorldField.new(seed_value)
		var start := Time.get_ticks_usec()
		var home: SitePlan = field.opening.plan
		var cost := Time.get_ticks_usec() - start
		elapsed += cost
		slowest = maxi(slowest, cost)
		var dispatch := RelayDirectory.dispatch(field, PROFILE)
		var other := RelayDirectory.station(field, dispatch.second_id)
		var park := home.parking
		var label := "Seed %d: " % seed_value
		distances.append(dispatch.origin.length())
		if dispatch.origin.length() > farthest: far_seed = seed_value
		farthest = maxf(farthest, dispatch.origin.length())
		var drive := RelayOpening.drive_length(field)
		if drive > longest:
			longest = drive
			long_seed = seed_value
		check(is_finite(drive) and drive >= home.parking.distance_to(field.locations.relay(field.regions.plan(
			RelayDirectory.region_key(other.id))).connection) - 0.1, label + "connected road length")
		var logbook := SignalSurvey.new()
		OpeningRun.mark_station(logbook, field, "D1")
		var record := logbook.sample([], park, 0.0, "")
		check(record.fixes.size() == 1 and record.fixes[0].point.distance_to(dispatch.origin) < 0.01 and not record.fixes[0].visited
			and logbook.fixes.has(home.id) and logbook.frequency == SurveyAntenna.frequency_of(home), label + "the survey record marks the opening station")
		check(record.trail.is_empty() and record.regions.is_empty() and record.entries.is_empty(), label + "the survey record holds no track or bearings")
		var spots := OpeningWalk.positions(home)
		for spot in [spots.body, spots.cargo, spots.crater]:
			check(spot.distance_to(home.door_court) < RelayGrounds.COURT - StrikeCrater.REACH and spot.distance_to(park) > RelayGrounds.COURT,
				label + "driver and strike in the clear court, beyond all service points and the road")
		var left := (park - spots.dud as Vector2).dot(home.right)
		check(left > 5.0 and park.distance_to(spots.dud) < RelayGrounds.COURT, label + "tilted dud clear of shell, front engine, right service side and straight exit")
		var grounds := field.grounds(home)
		var door := grounds.world(grounds.door)
		walks[roundi(home.walk)] = true
		check(home.walk > 0 and absf(home.connection.distance_to(door) - home.walk) < 0.01, label + "walk to the real entrance")
		check(park.distance_to(dispatch.origin) < PROFILE.leave_radius, label + "quota waits at the turnaround")
		var need := dispatch.demand(RelayDirectory.station(field, home.id))
		check(not field.relay_abandoned(home.id) and need.state == RelayDemand.State.ONLINE, label + "online at home")
		var item := dispatch.opening_item()
		supplies[item] = true
		check(need.count == 1 and need.item == item and item in PROFILE.demand_items(dispatch.known_recipes)
			and item not in PROFILE.power_items and item != RecipeCatalog.find("gasoline").display_name
			and item != RecipeCatalog.find("engine_repair_kit").display_name, label + "one non-repair supply")
		check(field.relay_abandoned(other.id) and dispatch.demand(other).needs_power() and not dispatch.demand(other).stale, label + "truthful dead station")
		var board := dispatch.board(RelayDirectory.stations(field, park, PROFILE.list_radius), park)
		check(board[0].id == other.id and board[0].power, label + "the first order names the second station")
		var survey := SignalSurvey.new()
		survey.frequency = other.frequency
		survey.azimuth = snappedf(rad_to_deg(Vector2.UP.angle_to(other.point - park)), SignalSurvey.BEARING_STEP)
		var sources := [other]
		if seed_value in SEEDS or seed_value % 16 == 0:
			sources = SurveyAntenna.sources(field, park, SignalBulletins.new(field, SignalProgrammes.rules()))
			for source in sources:
				if source.has("relay") and not field.relay_abandoned(source.id): source.range = SignalSurvey.BROADCAST_RANGE
		var frame := survey.sample(sources, park, 0.0, "")
		check(frame.can_log and frame.followed == other.id, label + "receive the beacon at default gain")
		var key: Vector2i = RelayDirectory.region_key(home.id)
		var target: Vector2i = RelayDirectory.region_key(other.id)
		var road := field.locations.network(key).local[0]
		check(road.broken_start and road.points[0] == home.connection and road.pose_at(RelayGrounds.COURT).origin.distance_to(
			Vector3(park.x, home.building.origin.y, park.y)) < 0.01, label + "RV on the road centreline")
		var path := RelayOpening.route(field, key, target)
		check(path.size() > 1 and path.front() == key and path.back() == target, label + "road route")
		for i in range(1, path.size()):
			var a := path[i - 1]
			var b := path[i]
			var arm := field.locations.network(a).arms[b]
			var reverse := field.locations.network(b).arms[a]
			check(arm.points[0] == reverse.points[0] and arm.levels[0] == reverse.levels[0]
				and arm in field.locations.roads(a) and reverse in field.locations.roads(b), label + "joined road surfaces")
		for direction: Vector2 in [Vector2.ZERO, home.right, -home.right, home.front, -home.front]:
			var p := park + direction * RelayGrounds.COURT * 0.75
			var sample := field.surface(p.x, p.y)
			check(not grounds.fits(p, 0, 0) and sample.reserved and not sample.get("overgrown", false)
				and not is_finite(sample.water_height) and absf(sample.height - home.building.origin.y) < 0.3, label + "clear dry turning circle")
		if seed_value in SEEDS:
			check(RelayOpening.search(WorldField.new(seed_value)) == [key, target], label + "repeatable pair")
	check(walks.size() > 1 and supplies.size() > 1, "Walks and deliveries vary")
	distances.sort()
	print("OPENING median=%.1f p95=%.1f far_seed=%d longest_drive=%.1f seed=%d" % [
		(distances[63] + distances[64]) * 0.5, distances[ceili(0.95 * distances.size()) - 1], far_seed, longest, long_seed])
	print("OPENING seeds=%d farthest=%.1fm mean=%.2fms max=%.2fms" % [seeds.size(), farthest, elapsed * 0.001 / seeds.size(), slowest * 0.001])
