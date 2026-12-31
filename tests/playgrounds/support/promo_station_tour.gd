extends Node3D
## One endless orbit around relay stations, with another world on every cut.

## World seeds by the station of their first relay group: all five silhouettes twice, never the same one or the
## same landform in a row. 28, 30 and 33 are abandoned ruins.
const SEEDS := [12, 16, 38, 28, 24, 30, 1, 33, 23, 29]
const SECONDS := 1.5 ## On each station.
const SWEEP := Vector2(-62.0, 62.0) ## Degrees to either side of the entrance, over the whole shot.
const AIR := 440.0
const HAZE := 190.0 ## Metres before the air thickens.
const RADIUS := 4
const HOUR := 15.5
const SKY := Vector3(1, 0, 0)
const TOWER := 32.0 ## The mast on the roof.
## In building heights with the mast: distance, height above the foot and height looked at. Every station
## fills the same part of the picture, so the cuts match.
const ORBIT := Vector3(1.4, 0.62, 0.45)
const SUN := Vector2(38.0, 34.0) ## Degrees to the right of the camera and above the ground: lit faces with some shadow.

var stage: Node
var _pose := Transform3D.IDENTITY
var _size := 0.0
var _sun := 0.0 ## Bearing in the building's frame, fixed while the camera is on a station.


func film() -> void:
	RenderingServer.frame_pre_draw.connect(_light)
	var passed := 0.0
	for world_seed: int in SEEDS:
		var site := station(world_seed)
		_pose = site.building
		_size = float(MegashelterPlan.generate(int(site.seed)).height) + TOWER
		await stage.build_set(world_seed, _pose, AIR, RADIUS, HOUR, SKY)
		_clear_air()
		stage.player.hide()
		var plan: SitePlan = site.plan
		stage.rv.global_transform = Transform3D(_pose.basis, Vector3(plan.parking.x, _pose.origin.y + 1.7, plan.parking.y))
		stage.camera.fov = 48.0
		var spent := 0.0
		_look(passed)
		_sun = _bearing(passed + SECONDS * 0.5) + deg_to_rad(SUN.x)
		# The sky, the fog and the shadows settle on the new view.
		for frame in 6: await get_tree().process_frame
		stage.action()
		while spent < SECONDS:
			var delta := get_process_delta_time()
			spent += delta
			passed += delta
			_look(passed)
			await get_tree().process_frame
		stage.cut()


static func station(world_seed: int) -> Dictionary:
	var field := WorldField.new(world_seed, WorldProfile.new())
	return field.locations.relay(field.regions.plan(field.regions.relay_key(Vector2i.ZERO))).spawn_data()


## A station's own mist would hide it from up here.
func _clear_air() -> void:
	var look: WorldAtmosphereProfile = stage.clock.atmosphere
	look.clear_begin = HAZE
	look.relay_mist_reach = Vector2(look.clear_begin, look.landscape_end)
	look.relay_sand_reach = look.relay_mist_reach
	look.relay_wall_reach = look.relay_mist_reach
	look.relay_dust = Vector2.ZERO
	look.lit_mist_depth = 0.0
	stage.clock.wind.set_override(WorldWind.CALM) # No dust storm on the dry seeds.
	stage.clock.sun.directional_shadow_max_distance = AIR


func _bearing(passed: float) -> float:
	return deg_to_rad(lerpf(SWEEP.x, SWEEP.y, passed / (SECONDS * SEEDS.size())))


func _look(passed: float) -> void:
	var bearing := _bearing(passed)
	stage.camera.global_position = _pose * (Vector3(sin(bearing) * ORBIT.x, ORBIT.y, cos(bearing) * ORBIT.x) * _size)
	stage.camera.look_at(_pose.origin + Vector3.UP * ORBIT.z * _size)


## The clock turns the sun with the hour, every frame; here it follows the camera from station to station.
func _light() -> void:
	if stage.world == null: return
	var sun: DirectionalLight3D = stage.clock.sun
	var height := deg_to_rad(SUN.y)
	sun.global_basis = Basis.looking_at(-(_pose.basis * Vector3(sin(_sun) * cos(height), sin(height), cos(_sun) * cos(height))))
	sun.force_update_transform() # Otherwise it waits for the next frame, where the clock has already turned it back.
