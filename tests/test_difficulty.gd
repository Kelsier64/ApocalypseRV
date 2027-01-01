extends SceneTree
## The difficulty presets: what each scales, that normal changes nothing, and that hard
## still leaves every demand the supervisor can list craftable from generated supplies.
const PLAYER := preload("res://player/player.tscn")
const DISPATCH := preload("res://core/dispatch/dispatch_profile.tres")
const EASY := Difficulty.Level.EASY
const NORMAL := Difficulty.Level.NORMAL
const HARD := Difficulty.Level.HARD
const LEVELS := [EASY, NORMAL, HARD]
const BUNKER_SEEDS := [1, 2, 4, 11, 13, 22, 42]
const SITE_ROLLS := 4

var failures: Array[String] = []
var world: Node3D


func _init() -> void:
	_run.call_deferred()


func check(ok: bool, message: String) -> void:
	if not ok:
		failures.append(message)
		push_error("FAIL: " + message)


func _run() -> void:
	world = Node3D.new()
	root.add_child(world)
	current_scene = world
	_factors()
	_hunger()
	await _damage()
	_site_points()
	_monsters()
	await _bunkers()
	await _demo_bunker()
	_hard_guarantee()
	Difficulty.current = NORMAL
	if failures.is_empty(): print("PASS: difficulty factors, normal unchanged and the hard supply guarantee")
	quit(int(not failures.is_empty()))


func _factors() -> void:
	check(Difficulty.current == NORMAL, "A scene started without the title is on normal")
	var profile := Difficulty.PROFILE
	for factor: Vector3 in [profile.damage, profile.hunger, profile.monsters]:
		check(factor[EASY] < factor[NORMAL] and factor[NORMAL] < factor[HARD], "Damage, hunger and monsters rise with the level")
	check(profile.loot[EASY] > profile.loot[NORMAL] and profile.loot[NORMAL] > profile.loot[HARD], "Loot falls with the level")
	for factor: Vector3 in [profile.damage, profile.hunger, profile.loot, profile.monsters]:
		check(factor[NORMAL] == 1.0, "Normal scales nothing")


func _hunger() -> void:
	var fallen := {}
	for level in LEVELS:
		Difficulty.current = level
		var survival := PlayerSurvival.new()
		survival.advance(60.0)
		fallen[level] = PlayerSurvival.MAX_HUNGER - survival.hunger
	check(is_equal_approx(fallen[NORMAL], 60.0 * PlayerSurvival.DRAIN_PER_SECOND), "Normal hunger is unchanged")
	for level in [EASY, HARD]:
		check(is_equal_approx(fallen[level], fallen[NORMAL] * Difficulty.PROFILE.hunger[level]), "Hunger follows its factor")


func _damage() -> void:
	var player: CharacterBody3D = PLAYER.instantiate()
	world.add_child(player)
	await physics_frame
	var hit: float = player.max_player_health * 0.2
	for level in LEVELS:
		Difficulty.current = level
		player.current_player_health = player.max_player_health
		player.damage_cooldown = 0.0
		player.survival.san = PlayerSurvival.MAX_SAN
		player.sanity.advance(player, 60.0)
		check(is_equal_approx(PlayerSurvival.MAX_SAN - player.survival.san, PlayerSanity.RATES.day),
			"Daylight SAN loss stays the same on level %d" % level)
		player.take_damage(hit)
		check(is_equal_approx(player.max_player_health - player.current_player_health, hit * Difficulty.PROFILE.damage[level]),
			"Damage follows its factor on level %d" % level)
	Difficulty.current = EASY
	player.current_player_health = player.max_player_health
	player.kill()
	check(player.is_player_dead and player.current_player_health == 0.0, "A scripted death stays a death on easy")
	player.queue_free()
	await process_frame


## The scavenge points of every authored small site and shelter.
func _points() -> Array[Node]:
	var points: Array[Node] = []
	var folder := "res://world/roadside_pois/"
	for file in ResourceLoader.list_directory(folder):
		if not file.ends_with(".tscn"): continue
		var site: Node = load(folder + file).instantiate()
		world.add_child(site)
		points.append_array(site.find_children("*", "Marker3D", true, false).filter(func(node: Node) -> bool: return node is PoiLootPoint))
	return points


## Scene paths the points hold at the current level, rolled like a site: one stream per seed.
func _roll(points: Array[Node], seed_value: int) -> PackedStringArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var found := PackedStringArray()
	for point: PoiLootPoint in points:
		var scene := point.roll_scene(rng)
		if scene != null: found.append(scene.resource_path)
	return found


func _site_points() -> void:
	var points := _points()
	check(not points.is_empty(), "The authored sites have scavenge points")
	var totals := {}
	for level in LEVELS:
		Difficulty.current = level
		totals[level] = 0
		for seed_value in SITE_ROLLS:
			var rolled := _roll(points, seed_value)
			check(rolled == _roll(points, seed_value), "The same seed and level give the same supplies")
			totals[level] += rolled.size()
		for point: PoiLootPoint in points:
			if level == NORMAL: check(point.effective_chance() == point.spawn_chance, "Normal keeps every authored chance")
			if point.guaranteed or (point.loot_table == null and point.spawn_chance >= 1.0):
				check(point.effective_chance() == point.spawn_chance, "A guaranteed point stays on every level")
	check(totals[EASY] > totals[NORMAL] and totals[NORMAL] > totals[HARD], "Sites hold more on easy and less on hard: %s" % totals)
	for point: Node in points: point.owner.hide()


func _monsters() -> void:
	var field := WorldField.new(42)
	var giants := {}
	var nights := {}
	for level in LEVELS:
		Difficulty.current = level
		giants[level] = 0
		for x in 20:
			for y in 20:
				if SlenderSpeakerSpawns.plan(field, Vector2i(x, y)).tile != null: giants[level] += 1
		nights[level] = range(300).filter(func(night: int) -> bool: return CrawlerEncounter.scheduled_night(42, night)).size()
		var factor: float = Difficulty.PROFILE.monsters[level]
		check(is_equal_approx(Difficulty.monster_chance(BarrelManSettings.MINOR_CHANCE), BarrelManSettings.MINOR_CHANCE * factor), "Site Barrel Men follow the factor")
		check(is_equal_approx(Difficulty.monster_wait(60.0), 60.0 / factor), "Timed apparitions wait less the more often monsters come")
	for counts: Dictionary in [giants, nights]:
		check(counts[EASY] < counts[NORMAL] and counts[NORMAL] < counts[HARD], "Encounters follow the level: %s" % counts)


## Supplies and encounters of fixed bunkers at each level, and the materials hard leaves.
func _bunkers() -> void:
	var supplies := {}
	var encounters := {}
	for level in LEVELS:
		Difficulty.current = level
		supplies[level] = 0
		encounters[level] = 0
		for seed_value: int in BUNKER_SEEDS:
			var viewport := SubViewport.new()
			viewport.own_world_3d = true
			root.add_child(viewport)
			var inside := PoiInterior.new()
			viewport.add_child(inside)
			var built := await inside.build(seed_value)
			check(built, "Bunker %d builds on level %d" % [seed_value, level])
			if built:
				for actor in inside.entities.get_children():
					if actor is Item and ":band:" in actor.persistent_id: supplies[level] += 1
				var distances := InteriorLayout.distances(inside.layout)
				var farthest := 0.0
				for index in InteriorContentGenerator.eligible_rooms(inside.layout, inside.profile):
					farthest = maxf(farthest, distances[index])
				for roll in InteriorContentGenerator.new(inside).encounter_opportunities(distances, farthest):
					if roll.success: encounters[level] += 1
			viewport.queue_free()
			await process_frame
	check(supplies[EASY] > supplies[NORMAL] and supplies[NORMAL] > supplies[HARD], "Bunker supplies follow the level: %s" % supplies)
	check(encounters[EASY] < encounters[NORMAL] and encounters[NORMAL] < encounters[HARD],
		"Bunker encounters follow the level: %s" % encounters)


func _demo_bunker() -> void:
	var demo := load("res://tests/playgrounds/dispatch_demo_world.gd")
	for level in LEVELS:
		Difficulty.current = level
		var viewport := SubViewport.new()
		viewport.own_world_3d = true
		root.add_child(viewport)
		var inside: PoiInterior = demo.StagedInterior.new()
		inside.instance_id = demo.BUNKER
		viewport.add_child(inside)
		var built := await inside.build(BUNKER_SEEDS[0])
		check(built, "The demo bunker builds at difficulty %d" % level)
		if built:
			var actors := inside.entities.get_children()
			check(actors.filter(func(actor: Node) -> bool: return actor is BarrelMan).size() == 2,
				"The demo bunker generates both Barrel Men at difficulty %d" % level)
			check(actors.filter(func(actor: Node) -> bool: return actor is Overprint).size() == 1,
				"The demo bunker generates its Overprint at difficulty %d" % level)
			check(actors.all(func(actor: Node) -> bool: return not actor is Overprint or not actor.capture_bunker_state().woken),
				"The demo bunker's Overprint is asleep at difficulty %d" % level)
		check(Difficulty.current == level, "Building the demo bunker keeps the run's selected difficulty")
		viewport.queue_free()
		await process_frame


## The list only holds supplies with a known recipe; on hard their materials must still turn up.
func _hard_guarantee() -> void:
	Difficulty.current = HARD
	var needed := {}
	var demands := 0
	for recipe in RecipeCatalog.all():
		if recipe.recipe_id not in DISPATCH.demand_recipes and recipe.display_name not in DISPATCH.power_items: continue
		demands += 1
		needed.merge(recipe.costs)
	check(demands > 0, "The supervisor has supplies to ask for")
	var points := _points()
	var scenes := {}
	for seed_value in SITE_ROLLS:
		for path in _roll(points, seed_value): scenes[path] = true
	var found := {}
	for path: String in scenes:
		var item: Item = load(path).instantiate()
		world.add_child(item)
		found.merge(item.scrap_yields)
		item.queue_free()
	for material: String in needed:
		check(found.has(material), "Hard sites still yield %s for the supervisor's demands" % material)
