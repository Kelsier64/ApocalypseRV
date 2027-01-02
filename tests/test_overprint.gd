extends SceneTree
## The Overprint in the generated bunker its playground scenario builds.

const PLAYGROUND := preload("res://tests/playgrounds/bunker_playground.tscn")
const WAIT := preload("res://tests/support/test_wait.gd")
const Phase := Overprint.Phase

var failures: Array[String] = []
var stage: Node3D
var hunt: Node
var bunker: PoiInterior
var player: CharacterBody3D
var buttons := {}

func _initialize() -> void:
	_run.call_deferred()

func _run() -> void:
	Engine.set_meta(PlaygroundControls.SCENARIO_META, "Overprint")
	stage = PLAYGROUND.instantiate()
	root.add_child(stage)
	var ready := await WAIT.until(self, func() -> bool: return stage.get("overprint_stage") != null and is_instance_valid(stage.overprint_stage.actor), 30000)
	_check(ready, "The Overprint playground places its monster")
	if ready:
		hunt = stage.overprint_stage
		hunt.return_to_entrance = false # The checks on reviving beside it need the fallback.
		bunker = stage.inside
		player = stage.player
		for hazard in bunker.hazards: hazard.set_physics_process(false)
		bunker.facility.automatic = false
		var panel := VBoxContainer.new()
		stage.add_child(panel)
		(stage.get_node("PlaygroundControls") as PlaygroundControls).build(panel)
		for button: Button in panel.find_children("*", "Button", true, false): buttons[button.text] = button
		await _check_bed_and_hearing()
		await _check_size()
		await _check_wakers()
		await _check_chase()
		await _check_pursuit()
		await _check_sense()
		await _check_company()
		await _check_turning()
		await _check_protected()
		await _check_touch()
		await _check_remains()
		await _check_return()
		await _check_drowning()
		await _check_player_steps()
	Engine.remove_meta(PlaygroundControls.SCENARIO_META)
	stage.queue_free()
	await process_frame
	if failures.is_empty(): print("PASS: Overprint bed, hearing, wakers, size, chase, doorway hold, patrol, pursuit, stairs, search, sensing, turning, lunge, haul, remains, return visits, drowning and player steps")
	quit(int(not failures.is_empty()))

## The bed of this bunker is in a room with a corner to hide in.
func _check_out_of_sight(bed: Transform3D) -> void:
	var beds := OverprintBed.new(bunker)
	var room := bunker.rooms.find_custom(func(candidate: PoiRoom) -> bool: return bunker.room_contains(bunker.rooms.find(candidate), bed.origin + Vector3.UP * 0.3))
	var doors := beds.doorways_into(room)
	var spine := OverprintSpine.new()
	spine.set_probe(1, [])
	spine.doorways = Overprint.doorway_middles(Overprint.doorways(bunker))
	var solid := OverprintVisual.end_of(Overprint.first_size(int(bunker.layout.seed), hunt.settings.largest_start))
	spine.set_length(solid, OverprintVisual.trail_of(solid))
	spine.reset(bunker.get_world_3d().direct_space_state, bed.origin, -bed.basis.z)
	_check(OverprintBed.gap(spine.points, doors) >= OverprintBed.DOOR_GAP, "It sleeps clear of the doorways")
	_check(beds.seen_from(spine.outline(), doors[0]) < 1.0, "Part of it at least is out of sight from the way in")

func _check_bed_and_hearing() -> void:
	var bed: Variant = Overprint.find_bed(bunker)
	_check(bed != null and bed == Overprint.find_bed(bunker), "One layout always gives the same bed")
	if bed == null: return
	_check(bunker.floor_at(bed.origin) == InteriorLayout.floor_count(bunker.layout) - 1, "It sleeps on the deepest floor")
	_check(bunker.rooms.any(func(room: PoiRoom) -> bool: return BunkerLighting.is_dark(room) and room.occupancy().has_point(room.to_local(bed.origin + Vector3.UP))), "It sleeps in the dark")
	_check_out_of_sight(bed)
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	var start := actor.global_position
	await _ticks(30)
	_check(actor.phase == Phase.ASLEEP and actor.global_position.distance_to(start) < 0.05, "It stays asleep in a silent bunker")
	var rules := bunker.noise.rules
	var reach := rules.walking_loudness * actor.sized(actor.settings.sleeping_hearing, actor.settings.size_hearing)
	var map := bunker.navigation.get_navigation_map()
	var route := NavigationServer3D.map_get_path(map, start, _far_room(start), true)
	bunker.noise.emit_faint(actor._ahead(route, reach * 1.2), rules.walking_loudness)
	_check(actor.phase == Phase.ASLEEP, "Footsteps out of earshot do not wake it")
	bunker.noise.emit_faint(actor._ahead(route, reach * 0.8), rules.walking_loudness)
	_check(actor.phase == Phase.ROUSED, "Footsteps close to its bed wake it")
	# The room whose way round is longest against the straight line through the walls.
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	await _ticks(3)
	var behind := Vector3.INF
	var straight := 0.0
	var round := 0.0
	for index in bunker.rooms.size():
		var anchor := bunker.navigation_anchor(index)
		if bunker.flood_in(index) != null or bunker.floor_at(anchor) != bunker.floor_at(start): continue
		var gap := (anchor - start).slide(Vector3.UP).length()
		var way := actor._length(NavigationServer3D.map_get_path(map, start, anchor, true))
		if gap < 3.0 or way / gap <= round / maxf(straight, 0.1) and behind.is_finite(): continue
		behind = anchor
		straight = gap
		round = way
	_check(round > straight * 1.2, "One room lies behind walls (%.1f m, %.1f m round)" % [straight, round])
	var ears := actor.sized(actor.settings.sleeping_hearing, actor.settings.size_hearing)
	bunker.noise.emit_noise(behind, (straight + round) * 0.5 / ears)
	_check(actor.phase == Phase.ASLEEP, "Asleep it does not hear through walls")
	bunker.noise.emit_noise(behind, (round + 1.0) / ears)
	_check(actor.phase == Phase.ROUSED, "It hears what comes round them")

## Lifting the jackpot, a running Raker and a blast each wake it, and the last also wakes Rakers. The building's own noises do not.
func _check_wakers() -> void:
	var rules := bunker.noise.rules
	var loud: Array[float] = []
	var count := func(_at: Vector3, loudness: float) -> void: loud.append(loudness)
	bunker.noise.heard.connect(count)
	_press("Asleep by the jackpot")
	var actor: Overprint = hunt.actor
	var cargo: Item
	for item in bunker.entities.get_children():
		if item is Item and item.persistent_id == bunker.content.cargo_id: cargo = item
	_check(cargo != null and actor.phase == Phase.ASLEEP, "It sleeps while the jackpot lies there")
	if cargo == null: return
	actor.settings = actor.settings.duplicate()
	actor.settings.sleeping_hearing = 0.0
	cargo.prepare_pickup()
	_check(actor.phase == Phase.ROUSED and actor._target_point.distance_to(cargo.global_position) < 0.1, "Lifting the jackpot wakes it, and it knows where")
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.sleeping_hearing = 0.0
	var generator := bunker.generators[0].global_position
	bunker.floor_powered.emit(generator)
	_check(actor.phase == Phase.ROUSED and actor._target_point.distance_to(generator) < 0.1, "Starting a generator wakes it from any floor, and it knows where")
	cargo.free()
	bunker.content.cargo_id = ""
	bunker.content.cargo_room = ""
	# Both the jackpot start and entrance can lie on a patrol route. Keep the player
	# above the bunker until the stairs check places them back on the map.
	player.set_physics_process(false)
	player.global_position = bunker.spawn_transform().origin + Vector3.UP * 20.0
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.sleeping_hearing = 100.0
	_press("Play a broadcast near it")
	bunker.noise.emit_building(actor.global_position, 1000.0)
	_check(actor.phase == Phase.ASLEEP, "Broadcasts, steam and dust do not wake it")
	loud.clear()
	actor.settings.hunting_hearing = 100.0
	actor._enter(Phase.LISTENING)
	_press("Play a broadcast near it")
	_check(actor.phase == Phase.ROUSED, "Awake it goes after a broadcast")
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.sleeping_hearing = 100.0
	var raker: Raker = preload("res://enemies/raker.tscn").instantiate()
	raker.process_mode = Node.PROCESS_MODE_DISABLED
	bunker.entities.add_child(raker)
	raker.global_position = actor.global_position + Vector3(rules.raker_loudness, 0, 0)
	raker.configure_bunker_behavior(bunker, 1, -1, false)
	raker.velocity = Vector3.RIGHT
	raker.bunker_behavior.sound_run(raker, 1.0)
	_check(actor.phase == Phase.ASLEEP, "A Raker walking its round does not wake it")
	raker.velocity = Vector3.RIGHT * raker.bunker_behavior.RUN_SPEED * 1.5
	raker.bunker_behavior.sound_run(raker, 1.0)
	_check(actor.phase == Phase.ROUSED, "A running Raker wakes it")
	raker.free()
	_check(loud.is_empty(), "Rakers hear none of these")
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	var barrel := Node3D.new()
	bunker.entities.add_child(barrel)
	barrel.global_position = actor.global_position + Vector3(8, 0, 0)
	BarrelExplosion.explode(barrel, barrel.global_position + Vector3.UP)
	_check(loud == [rules.explosion_loudness] and actor.phase == Phase.ROUSED, "A blast is heard by everything and wakes it")
	barrel.free()
	bunker.noise.heard.disconnect(count)
	await _ticks(3)

func _check_size() -> void:
	var made := {}
	for size in [0, OverprintVisual.MAX_MIDDLES]:
		hunt.size = size
		_press("Asleep on the deepest floor")
		made[size] = [hunt.actor.spine.body_end, hunt.actor.sized(1.0, hunt.actor.settings.size_speed), hunt.actor.sized(1.0, hunt.actor.settings.size_hearing), hunt.actor.sized(1.0, hunt.actor.settings.size_doorway)]
		_check(hunt.actor.visual.middles == size, "It is placed at the size asked for")
		_check(hunt.actor.settings.top_speed * made[size][1] > player.SPRINT_SPEED, "At any size it outruns a sprinting player on a straight")
	for i in 4: _check(made[0][i] < made[OverprintVisual.MAX_MIDDLES][i], "A big one is longer, faster, hears further and is held longer in doorways (%d)" % i)
	hunt.size = -1
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	var middles := actor.visual.middles
	var styles := actor.visual._middle_styles.duplicate()
	_check(middles <= actor.settings.largest_start, "A seeded one starts small enough to grow")
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	_check(actor.visual.middles == middles and actor.visual._middle_styles == styles, "One layout always gives the same body")
	var solid := actor.spine.body_end
	for _i in OverprintVisual.MAX_MIDDLES + 2: actor._grow()
	_check(actor.visual.middles == OverprintVisual.MAX_MIDDLES and actor.spine.body_end > solid, "It grows up to its limit")
	await _ticks(3)

func _check_chase() -> void:
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.searches = 0
	actor.settings.sense = 0.0 # Its round may lead past the player.
	var bed := actor.global_position
	var goal := _far_room(bed)
	bunker.noise.emit_noise(goal, 1000.0)
	_check(actor.phase == Phase.ROUSED, "A loud noise across the floor wakes it")
	var fastest := 0.0
	var held := 0
	var widest := 0.0
	var reached := false
	for _tick in Engine.physics_ticks_per_second * 60:
		await physics_frame
		fastest = maxf(fastest, actor.speed)
		if actor.squeezing():
			held += 1
			# The frame it stands in leaves it no more than the opening.
			var sides := actor.spine.room[OverprintSpine.LEAD]
			if (actor.global_position - actor._door.at).slide(Vector3.UP).length() < 0.2: widest = maxf(widest, sides.x + sides.y)
		if actor.phase == Phase.LISTENING:
			reached = true
			break
	_check(reached and actor.global_position.distance_to(goal) < 1.5, "It runs to the noise through the bunker (%.1f m away)" % actor.global_position.distance_to(goal))
	_check(fastest > player.SPRINT_SPEED, "On a straight it is faster than a sprinting player (%.1f m/s)" % fastest)
	_check(actor.doorways_passed > 0, "The route crosses doorways")
	if actor.doorways_passed > 0:
		var each := float(held) / Engine.physics_ticks_per_second / actor.doorways_passed
		var hold := actor.sized(actor.settings.doorway_seconds, actor.settings.size_doorway)
		_check(each > hold * 0.7 and each < hold * 1.6, "Each doorway holds it for about its set time (%.1f s)" % each)
		_check(widest > 0.0 and widest < OverprintSpine.HALF_WIDTH * 2.0, "The body is pressed into the opening (%.1f m)" % widest)
	var still := actor.global_position
	await _ticks(20)
	_check(actor.global_position.distance_to(still) < 0.6 and actor.speed < 0.1, "It stops dead to listen")
	actor.settings.listen_seconds = 0.1
	actor.settings.grope_seconds = 0.1
	var stops: Array[Vector3] = []
	for _stop in 2:
		var left := await WAIT.until(self, func() -> bool: return actor.phase == Phase.PATROLLING, 20000, true)
		var arrived := left and await WAIT.until(self, func() -> bool: return actor.phase != Phase.PATROLLING, 90000, true)
		_check(arrived and actor.phase == Phase.LISTENING, "Hearing nothing more, it wanders to another room and listens there")
		stops.append(actor.global_position)
	_check(stops[0].distance_to(stops[1]) > 3.0 and stops[0].distance_to(still) > 3.0, "Each trip ends in a different room")
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.PATROLLING, 20000, true)
	bunker.noise.emit_noise(bed, 1000.0)
	_check(actor.phase == Phase.HUNTING, "A noise breaks off its round")

func _check_pursuit() -> void:
	var map := bunker.navigation.get_navigation_map()
	var rules := bunker.noise.rules
	# A runner leaves the room it sleeps in and goes quiet at the door.
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.searches = 0
	await _ticks(3)
	var route := NavigationServer3D.map_get_path(map, actor.global_position, _far_room(actor.global_position), true)
	var trail: Array[Vector3] = []
	for step in 8: trail.append(actor._ahead(route, 3.0 + step * 1.5))
	for at in trail:
		bunker.noise.emit_noise(at, rules.running_loudness)
		await _ticks(12)
	var silent := trail[-1]
	var doorways := actor.doorways_passed
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 30000, true)
	var beyond := actor.global_position.distance_to(silent)
	_check(actor.phase == Phase.LISTENING and beyond > Overprint.GUESS_BEYOND and actor.doorways_passed > doorways,
		"Where the footsteps end it runs on through the next doorway (%.1f m)" % beyond)
	# A machine only fools it once.
	var machine := _far_room(actor.global_position)
	actor.settings.listen_seconds = 1000.0
	bunker.noise.emit_noise(machine, 1000.0)
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.HUNTING, 5000, true)
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 60000, true)
	_check(actor.global_position.distance_to(machine) < 1.5, "A noise without a trail is searched where it was (%.1f m away)" % actor.global_position.distance_to(machine))
	bunker.noise.emit_noise(machine, 1000.0)
	_check(actor.phase == Phase.LISTENING, "The same noise from the empty place no longer fools it")
	# Two machines do not keep it running back and forth between them.
	actor._empty.clear()
	var near := _far_room(actor.global_position)
	bunker.noise.emit_noise(near, actor.global_position.distance_to(near) / 1.5)
	await WAIT.until(self, func() -> bool: return actor.phase == Phase.HUNTING, 5000, true)
	var chosen := actor.target()
	await WAIT.until(self, func() -> bool: return actor.global_position.distance_to(machine) > Overprint.TRAIL_STEP * 2.0, 20000, true)
	bunker.noise.emit_noise(machine, actor.global_position.distance_to(machine) / 2.4)
	_check(actor.target() == chosen, "A fainter noise does not turn it round on its way")
	bunker.noise.emit_noise(machine + Vector3.RIGHT, actor.global_position.distance_to(machine) / 2.4)
	_check(actor.target() != chosen, "Faint footsteps on the move do")
	bunker.noise.emit_noise(near, 1000.0)
	_check(actor.target() == chosen, "So does a louder noise")
	# Stairs carry sound, and nothing is struck at through a wall.
	var stairs := _stair_ends()
	_check(not stairs.is_empty(), "The playground bunker has stairs between two floors")
	if stairs.is_empty(): return
	player.set_physics_process(false)
	player.global_position = _away_from(stairs) + Vector3.UP * 0.1
	hunt._add(Transform3D(Basis.IDENTITY, stairs[0]))
	actor = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.floor_muffle = 1000.0
	await _ticks(3)
	var length := actor._length(NavigationServer3D.map_get_path(map, stairs[0], stairs[1], true))
	actor._enter(Phase.LISTENING)
	var loudness := length * 1.05 / actor.sized(actor.settings.hunting_hearing, actor.settings.size_hearing)
	bunker.noise.emit_noise(stairs[1], loudness)
	_check(actor.phase == Phase.ROUSED, "It hears a noise at the other end of the stairs")
	var climbed := await WAIT.until(self, func() -> bool: return actor.phase == Phase.LISTENING, 30000, true)
	_check(climbed and actor.global_position.distance_to(stairs[1]) < 1.5, "It takes the stairs to it (%.1f m away)" % actor.global_position.distance_to(stairs[1]))
	_press("Asleep on the deepest floor")
	actor = hunt.actor
	await _ticks(3)
	var ahead := -actor.global_basis.z
	var wall := _wall(actor.global_position + ahead * 1.6 + Vector3.UP, ahead)
	await _ticks(2)
	bunker.noise.emit_noise(actor.global_position + ahead * actor.settings.strike_range * 0.8, 1000.0)
	actor._enter(Phase.HUNTING)
	await _ticks(10)
	_check(actor.phase != Phase.STRIKING, "It does not strike at a noise behind a wall")
	wall.free()
	player.set_physics_process(true)

func _away_from(places: Array[Vector3]) -> Vector3:
	var best := Vector3.ZERO
	var clear := -1.0
	for index in bunker.rooms.size():
		var anchor := bunker.navigation_anchor(index)
		var nearest := places.map(func(at: Vector3) -> float: return at.distance_to(anchor)).min() as float
		if nearest > clear:
			clear = nearest
			best = anchor
	return best

## The two ends of a way between floors, a few steps clear of the stairs.
func _stair_ends() -> Array[Vector3]:
	var map := bunker.navigation.get_navigation_map()
	for index in bunker.rooms.size():
		if not "stairs" in bunker.rooms[index].scene_file_path: continue
		var at := bunker.rooms[index].global_position
		var ends: Array[Vector3] = []
		for link: Dictionary in bunker.layout.links:
			if link.a != index and link.b != index: continue
			var anchor := bunker.navigation_anchor(link.b if link.a == index else link.a)
			if ends.is_empty() or bunker.floor_at(anchor) != bunker.floor_at(ends[0]): ends.append(anchor)
			if ends.size() == 2: return ends
	return []

## A place along the sleeping body with nothing solid beside it, as far as it senses where the room allows.
func _beside(actor: Overprint) -> Dictionary:
	var reach := actor.settings.sleeping_sense
	while reach > OverprintSpine.TOUCH_WIDTH + 1.0:
		for i in range(4, actor.spine.body_end):
			for side: Vector3 in [actor.spine.rights[i], -actor.spine.rights[i]]:
				var at := actor.spine.points[i]
				var out := at + side * (reach + 0.5)
				if absf((out - actor.spine.nearest(out)).slide(Vector3.UP).length() - reach - 0.5) < 0.05 and actor._open_between(out + side * 0.4 + Vector3.UP * 0.6):
					return {"at": at, "side": side, "reach": reach}
		reach -= 0.2
	return {}

## However quiet, a player close to any part of it is noticed, unless a wall is in the way.
func _check_sense() -> void:
	player.set_physics_process(false)
	for asleep: bool in [true, false]:
		_press("Asleep nearby") # Its bed may lie in a cramped room.
		var actor: Overprint = hunt.actor
		actor.settings = actor.settings.duplicate()
		actor.settings.listen_seconds = 1000.0
		await _ticks(3)
		if not asleep: actor._enter(Phase.LISTENING)
		var calm: Phase = actor.phase
		_check(actor.settings.sense > actor.settings.sleeping_sense, "Awake it notices further")
		var room := _beside(actor)
		_check(not room.is_empty(), "There is room to stand beside it")
		if room.is_empty(): continue
		var reach: float = room.reach
		var at: Vector3 = room.at
		var side: Vector3 = room.side
		actor.settings.sleeping_sense = reach
		actor.settings.sense = reach
		var wait := ceili(Overprint.SENSE_INTERVAL * Engine.physics_ticks_per_second) + 2
		_stand(at + side * (reach + 0.5))
		await _ticks(wait)
		_check(actor.phase == calm, "A quiet player out of its reach is not noticed")
		var wall := _wall(at + side * (OverprintSpine.TOUCH_WIDTH + 0.3) + Vector3.UP, side)
		await _ticks(2)
		_stand(at + side * (reach - 0.3))
		await _ticks(wait)
		_check(actor.phase == calm, "It notices nobody through a wall")
		wall.free()
		await _ticks(wait)
		if asleep: _check(actor.phase in [Phase.HUNTING, Phase.STRIKING], "Asleep, it comes at once for a quiet player this close")
		else: _check(actor.phase == Phase.ROUSED, "A quiet player this close is noticed")
	player.global_position = _away_from([hunt.actor.global_position]) + Vector3.UP * 0.1
	player.set_physics_process(true)

## With two players down there it goes for the one it noticed.
func _check_company() -> void:
	var mate: CharacterBody3D = load("res://player/player.tscn").instantiate()
	mate.controls = RemoteControls.new()
	bunker.add_child(mate)
	mate.set_physics_process(false)
	_press("Asleep nearby")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	var far := _away_from([actor.global_position]) + Vector3.UP * 0.1
	player.global_position = far
	mate.global_position = far
	await _ticks(3)
	var before := actor.global_position
	actor._was_woken = true
	bunker.bind_player(mate, null, int(bunker.layout.seed), 2)
	_check(actor.global_position == before and actor._player == player, "A second arrival leaves it where it is")
	actor._was_woken = false
	var room := _beside(actor)
	if not room.is_empty():
		actor.settings.sleeping_sense = room.reach
		mate.global_position += room.at + room.side * (room.reach - 0.3) - mate.feet_position()
		await _ticks(ceili(Overprint.SENSE_INTERVAL * Engine.physics_ticks_per_second) + 2)
		_check(actor.phase in [Phase.HUNTING, Phase.STRIKING] and actor.is_pursuing(mate) and not actor.is_pursuing(player), "It comes for the teammate beside it")
		actor._strike_wait = 0.0
		mate.global_position += actor.spine.points[6] + actor.spine.rights[6] - mate.feet_position()
		var caught := await WAIT.until(self, func() -> bool: return actor.phase == Phase.SEIZING, 5000, true)
		_check(caught and mate.is_executing() and not player.is_executing(), "It seizes the teammate within its reach")
		mate.free()
		await _ticks(2)
		_check(actor.phase != Phase.SEIZING and actor._player == player and not player.is_player_dead, "When its prey leaves the game it lets go and minds the other")
	else: _check(false, "There is room to stand beside it")
	if is_instance_valid(mate): mate.free()

## Sent back the way it came again and again, no part of the body may jump, and furniture never holds it.
func _check_turning() -> void:
	player.set_physics_process(false)
	hunt.size = OverprintVisual.MAX_MIDDLES
	_press("Asleep on the deepest floor")
	hunt.size = -1
	var actor: Overprint = hunt.actor
	player.global_position = _away_from([actor.global_position]) + Vector3.UP * 0.1
	await _ticks(3)
	var ends := [_far_room(actor.global_position), actor.global_position]
	var longest := 0.0
	var still := 0
	var turns := 0
	for tick in Engine.physics_ticks_per_second * 30:
		if tick % (Engine.physics_ticks_per_second * 3) == 0:
			actor._heard_ago = INF
			actor._heard_loudness = 0.01 # Forget the last noise, so the next one turns it.
			bunker.noise.emit_noise(ends[turns % 2], 1000.0)
			turns += 1
		await physics_frame
		for i in actor.spine.body_end: longest = maxf(longest, actor.spine.points[i].distance_to(actor.spine._points_before[i]))
		still = maxi(still, actor._stalls)
	var walk := actor.sized(actor.settings.top_speed, actor.settings.size_speed) / Engine.physics_ticks_per_second
	_check(longest < walk * 4.0, "No part of the body jumps when it turns round (%.2f m in one step)" % longest)
	_check(still < Overprint.MAX_STALLS, "Nothing in the rooms holds it up")
	for room in bunker.rooms:
		for piece in room.get_node("Furnishings").find_children("*", "StaticBody3D", true, false):
			if piece in actor.get_collision_exceptions(): continue
			_check(false, "It rolls over furniture")
			player.set_physics_process(true)
			return
	player.set_physics_process(true)

func _check_protected() -> void:
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	await _ticks(3)
	_stand(actor.spine.points[6] + actor.spine.rights[6])
	var caught := await WAIT.until(self, func() -> bool: return player.is_executing(), 5000, true)
	_check(caught, "Execution starts before protection")
	player.god_mode = true
	player.grab_control.immunity = 0
	_check(not player.can_be_executed() and not player.complete_execution(actor), "A released execution cannot complete or start again")
	await _ticks(3)
	_check(not player.is_grabbed() and not player.is_gameplay_input_blocked() and player.camera.current, "The player owns input and the view again")
	_check(not player.is_player_dead and not actor._fed and not actor._taking and actor.phase not in [Phase.SEIZING, Phase.FUSING] and actor._strike_wait > 0, "The Overprint backs off without claiming a body")
	_check(player.recovery.remark.is_empty() and not player.recovery.shade.is_visible_in_tree(), "No death remark or blackout")
	player.god_mode = false
	player.complete_world_transition(bunker.spawn_transform())

func _check_touch() -> void:
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.sense = 0.0
	actor.settings.sleeping_sense = 0.0
	await _ticks(3)
	player.set_physics_process(false)
	var line := actor.spine
	# Asleep it coils up, so the check needs the side of it that faces open floor.
	var reach := OverprintSpine.TOUCH_WIDTH + actor.settings.strike_reach + 1.2
	var side := Vector3.ZERO
	var on_body := Vector3.ZERO
	var widest := 0.0
	for i in range(OverprintSpine.CORE_START, line.body_end):
		for way: Vector3 in [line.rights[i], -line.rights[i]]:
			var spot := line.points[i] + way * reach
			var sight := PhysicsRayQueryParameters3D.create(line.points[i] + Vector3.UP, spot + way * 0.4 + Vector3.UP, 1)
			var space := spot.distance_to(line.nearest(spot))
			if space <= widest or not bunker.get_world_3d().direct_space_state.intersect_ray(sight).is_empty(): continue
			widest = space
			side = way
			on_body = line.points[i]
	_check(widest > 0.0, "Its bed leaves open floor beside it")
	var beside := on_body + side * reach
	_stand(beside)
	await _ticks(3)
	_check(actor.phase == Phase.ASLEEP, "Standing clear of the body is safe")
	var wall := _wall(on_body + side * 0.9 + Vector3.UP, side)
	await _ticks(2)
	_stand(on_body + side * 1.3)
	await _ticks(3)
	_check(actor.phase == Phase.ASLEEP, "A wall in between protects the player")
	wall.free()
	await _ticks(3)
	_check(actor.phase == Phase.STRIKING and not player.is_player_dead, "Touching the body makes it lunge, and does not kill by itself")
	_stand(beside)
	await WAIT.until(self, func() -> bool: return actor.phase != Phase.STRIKING, 5000, true)
	_check(not player.is_player_dead and actor.phase != Phase.SEIZING, "Stepping out of reach before its arms close escapes the lunge")
	# Caught, the player is hauled into the body and dies there.
	line = actor.spine
	actor._strike_wait = 0.0
	player.set_physics_process(true)
	_stand(line.points[6] + line.rights[6] * 1.0)
	var middles := actor.visual.middles
	var caught := await WAIT.until(self, func() -> bool: return actor.phase == Phase.SEIZING, 5000, true)
	_check(caught and player.is_executing() and not player.is_player_dead, "Staying in reach, the player is seized alive")
	var chest: Vector3 = player.execution_contact_position()
	var first := chest.distance_to(actor.spine.nearest(chest, true) + Vector3.UP * Overprint.HOLD_HEIGHT)
	var last := first
	while actor.phase == Phase.SEIZING:
		chest = player.execution_contact_position()
		last = chest.distance_to(actor.spine.nearest(chest, true) + Vector3.UP * Overprint.HOLD_HEIGHT)
		await physics_frame
	_check(last < first * 0.6, "It hauls them into the thick of the body (%.2f m to %.2f m)" % [first, last])
	_check(player.is_player_dead and not player.is_executing(), "They die inside it")
	_check(player.recovery.remark.contains(str(actor.headcount() + 1)), "The record of the death counts one more unit in it")
	bunker.noise.emit_noise(actor.global_position, 1000.0)
	_check(actor.phase == Phase.FUSING, "Fed, it no longer listens")
	var left := await WAIT.until(self, func() -> bool: return actor.phase == Phase.PATROLLING, 30000, true)
	_check(left, "After a kill it wanders off")
	_check(actor.bodies_joined == 1 and actor.visual._parts["Joined0"].visible, "The body it killed is now part of it")
	_check(actor.visual.middles == middles + 1, "It has grown by that body")
	# With no printer to take the order, the player wakes up beside it.
	var revived := await WAIT.until(self, func() -> bool: return not player.is_player_dead, 20000, true)
	await _ticks(5)
	_check(revived and _remains().is_empty(), "The player revives and leaves no second body behind")
	player.set_physics_process(false)
	_stand(actor.spine.points[6])
	bunker.noise.emit_noise(actor.global_position, 1000.0)
	await _ticks(30)
	_check(actor.phase == Phase.PATROLLING and not player.is_player_dead, "It spares a player who has just revived beside it")
	player.global_position = _away_from([actor.global_position]) + Vector3.UP * 0.1
	await WAIT.until(self, func() -> bool: return not actor._fed, 20000, true)
	bunker.noise.emit_noise(player.global_position, 1000.0)
	await _ticks(ceili(actor.settings.react_seconds * Engine.physics_ticks_per_second) + 2)
	_check(actor.phase == Phase.HUNTING, "A moment later it hunts again")
	player.set_physics_process(true)

func _stand(at: Vector3) -> void:
	player.global_position += at - player.feet_position()

func _check_remains() -> void:
	player.complete_world_transition(bunker.spawn_transform())
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.settings = actor.settings.duplicate()
	actor.settings.listen_seconds = 0.2
	actor.settings.grope_seconds = 0.2
	await _ticks(3)
	var middles := actor.visual.middles
	var player_body: CorpseProp = hunt.leave_remains()
	player_body.global_position = actor.spine.points[6] + actor.spine.rights[6] * 0.8 + Vector3.UP
	var held: CorpseProp = hunt.leave_remains()
	held.global_position = player_body.global_position
	held.set_held(true)
	var joined := await WAIT.until(self, func() -> bool: return actor.bodies_joined == 1, 10000, true)
	_check(joined, "Remains lying against it are fused in, even while it sleeps")
	_check(actor.visual.middles == middles + 1, "Every body it takes makes it longer")
	_check(is_instance_valid(held) and held.processing_owner == null, "Remains someone carries are left alone")
	held.free()
	var raker: CorpseProp = preload("res://props/corpse.tscn").instantiate()
	bunker.entities.add_child(raker)
	var map := bunker.navigation.get_navigation_map()
	raker.global_position = NavigationServer3D.map_get_closest_point(map, actor.global_position - actor.global_basis.z * actor.settings.search_radius * 0.6) + Vector3.UP
	await _ticks(60)
	actor._enter(Phase.GROPING)
	var found := await WAIT.until(self, func() -> bool: return _remains().is_empty(), 30000, true)
	_check(found and actor.bodies_joined == 1, "Searching, it finds other remains nearby and takes them too")

## Leaving and coming back, as the bunker keeps it between visits.
func _check_return() -> void:
	player.complete_world_transition(bunker.spawn_transform())
	_press("Asleep on the deepest floor")
	var actor: Overprint = hunt.actor
	actor.set_meta("bunker_actor_id", "test:overprint")
	actor._grow()
	actor.bodies_joined = 2
	await _ticks(2)
	var asleep := _revisit(actor)
	_check(asleep.phase == Phase.ASLEEP and asleep.global_position.distance_to(hunt.actor.global_position) < 0.01, "Never woken, it still sleeps in its bed on the next visit")
	_check(asleep.visual.middles == actor.visual.middles and asleep.visual._middle_styles.slice(0, actor.visual.middles) == actor.visual._middle_styles.slice(0, actor.visual.middles)
		and asleep.bodies_joined == 2 and asleep.headcount() == actor.headcount(), "It keeps its body and everyone in it")
	asleep.free()
	var remains: CorpseProp = hunt.leave_remains()
	actor._claim(remains)
	var kept := actor.capture_bunker_state()
	_check(kept.size == actor.visual.middles + 1 and kept.joined == 3, "A body it was still taking in when the player left counts as taken")
	remains.free()
	actor._claimed.clear()
	actor._enter(Phase.PATROLLING)
	player.global_position = actor.global_position + Vector3.UP * 0.1
	var awake := _revisit(actor)
	# Patrol can pause to listen before retrying if no sampled room is in range.
	_check(awake._roaming and awake.phase in [Phase.PATROLLING, Phase.LISTENING],
		"Once woken it resumes roaming on the next visit (phase %s)" % Phase.keys()[awake.phase])
	var map := bunker.navigation.get_navigation_map()
	_check(awake._walk(map, player.global_position, awake.global_position) > awake.settings.sense * 2.0, "It is not waiting where the player comes in")
	_check(awake.phase != Phase.PATROLLING or awake._walk(map, player.global_position, awake.target()) >= Overprint.RETURN_DISTANCE, "Its first trip does not lead to the player")
	_check(bunker.facility._events[BunkerFacilityProp.Event.PA_BROADCAST].samples.size() == 2, "The bunker's broadcasts read out how many units it holds")
	awake.free()

func _revisit(actor: Overprint) -> Overprint:
	var saved := WorldActorSnapshot.capture(actor)
	_check(WorldActorSnapshot.validation_error(saved, "actor").is_empty(), "Its state between visits is valid")
	var back: Overprint = WorldActorSnapshot.restore(saved, bunker.entities)
	back.global_transform = saved.transform
	back.bind_bunker_player(player, bunker)
	return back

func _remains() -> Array[Node]:
	return bunker.entities.get_children().filter(func(child: Node) -> bool: return child is CorpseProp and not child.is_queued_for_deletion())

func _check_player_steps() -> void:
	var steps: Array[float] = []
	bunker.noise.faint.connect(func(_at: Vector3, loudness: float): steps.append(loudness))
	player.complete_world_transition(bunker.spawn_transform())
	await WAIT.until(self, player.is_on_floor, 2000, true)
	Input.action_press("crouch")
	await _ticks(10)
	Input.action_press("move_forward")
	await _ticks(Engine.physics_ticks_per_second)
	_check(steps.is_empty(), "Crouch walking gives it nothing to hear")
	Input.action_release("crouch")
	await _ticks(Engine.physics_ticks_per_second)
	Input.action_release("move_forward")
	_check(not steps.is_empty() and steps[0] == bunker.noise.rules.walking_loudness, "Upright walking can be heard")

func _check_drowning() -> void:
	for flood in bunker.floods:
		if not flood.pit.has_area(): continue
		var ends := _across(flood)
		if ends.is_empty(): continue
		player.global_position = bunker.spawn_transform().origin
		hunt._add(Transform3D(Basis.looking_at((ends[1] - ends[0]).slide(Vector3.UP)), ends[0]))
		await _ticks(3)
		bunker.noise.emit_noise(ends[1], 1000.0)
		var drowned := await WAIT.until(self, func() -> bool: return not is_instance_valid(hunt.actor) or hunt.actor.phase == Phase.DROWNED, 20000, true)
		_check(drowned, "A noise across the deep water drowns it")
		var gone := await WAIT.until(self, func() -> bool: return not is_instance_valid(hunt.actor), 20000, true)
		_check(gone, "The drowned mass is removed")
		return
	_check(false, "The playground bunker has a pit with floor on both sides")

## Floor on opposite sides of a pit with nothing solid between them.
func _across(flood: BunkerFlood) -> Array[Vector3]:
	var map := bunker.navigation.get_navigation_map()
	var space := bunker.get_world_3d().direct_space_state
	var centre := Vector3(flood.pit.get_center().x, 0, flood.pit.get_center().y)
	for step in 24:
		var way := Vector3.FORWARD.rotated(Vector3.UP, step * TAU / 24)
		var ends: Array[Vector3] = []
		for side: float in [-1.0, 1.0]:
			for distance: float in [1.6, 2.2, 2.8, 3.4]:
				var local := centre + way * side * distance
				if flood.over_pit(local, 0.6): continue
				var wish := flood.to_global(local)
				var spot := NavigationServer3D.map_get_closest_point(map, wish)
				if (spot - wish).slide(Vector3.UP).length() < 0.1 and flood.contains(flood.to_local(spot)):
					ends.append(spot)
					break
		if ends.size() < 2: continue
		var ray := PhysicsRayQueryParameters3D.create(ends[0] + Vector3.UP * 0.7, ends[1] + Vector3.UP * 0.7, 1)
		if space.intersect_ray(ray).is_empty(): return ends
	return []

func _far_room(from: Vector3) -> Vector3:
	var best := from
	for index in bunker.rooms.size():
		var anchor := bunker.navigation_anchor(index)
		if bunker.flood_in(index) != null or bunker.floor_at(anchor) != bunker.floor_at(from): continue
		if anchor.distance_to(from) > best.distance_to(from): best = anchor
	return best

func _wall(at: Vector3, facing: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(4, 3, 0.1)
	collision.shape = shape
	body.add_child(collision)
	bunker.add_child(body)
	body.look_at_from_position(at, at + facing)
	return body

func _press(label: String) -> void:
	if not buttons.has(label):
		_check(false, "Playground offers " + label)
		return
	buttons[label].pressed.emit()

func _ticks(count: int) -> void:
	for _tick in count: await physics_frame

func _check(ok: bool, message: String) -> void:
	if ok: return
	failures.append(message)
	push_error("FAIL: " + message)
