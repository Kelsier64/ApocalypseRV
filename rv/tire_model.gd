class_name RVTireModel
extends RefCounted

static func grip_curve(slip: float, peak: float, sliding_fraction: float) -> float:
	var normalized := absf(slip) / maxf(peak, 0.001)
	if normalized <= 1.0:
		return normalized * (2.0 - normalized)
	return sliding_fraction + (1.0 - sliding_fraction) / normalized

static func grip_limit(profile: RVHandlingProfile, load: float, nominal_load: float, surface: float, condition: float) -> float:
	var load_factor := pow(clampf(load / maxf(1.0, nominal_load), 0.25, 3.0), -profile.tire_load_sensitivity)
	var condition_grip := profile.flat_grip if condition <= 0.0 else lerpf(0.72, 1.0, condition / 100.0)
	return maxf(0.0, load) * load_factor * surface * condition_grip

static func force(profile: RVHandlingProfile, slip: Vector2, grip: float) -> Vector2:
	var forward := signf(slip.x) * grip_curve(slip.x, profile.longitudinal_peak_slip, profile.sliding_grip_fraction)
	var lateral := signf(slip.y) * grip_curve(slip.y, profile.lateral_peak_angle, profile.sliding_grip_fraction)
	return Vector2(forward, lateral).limit_length() * grip

enum Surface { ASPHALT, SHOULDER, OFFROAD }

static func response(profile: RVHandlingProfile, field: WorldField, point: Vector3) -> Vector2:
	var at := ground(profile, field, point)
	return Vector2(at.x, at.y)

## One lookup per wheel. X is peak grip, Y is rolling resistance, Z is softness.
static func ground(profile: RVHandlingProfile, field: WorldField, point: Vector3) -> Vector3:
	if field == null: return Vector3(profile.asphalt_grip, profile.rolling_drag, 0.0)
	var road := field.road_query(point.x, point.z)
	var contact := OpenRoad.contact(road, point.y)
	if contact == OpenRoad.Contact.ASPHALT: return Vector3(profile.asphalt_grip, profile.rolling_drag, 0.0)
	if contact == OpenRoad.Contact.GRAVEL: return Vector3(profile.shoulder_grip, profile.loose_surface_drag, 0.0)
	var soft: float = field.softness(Vector2(point.x, point.z), point.y, road, contact)
	var firm := profile.dirt_response if contact == OpenRoad.Contact.DIRT else profile.grass_response
	var blend := firm.lerp(profile.soil_response, soft * 2.0) if soft <= 0.5 else profile.soil_response.lerp(profile.mud_response, soft * 2.0 - 1.0)
	return Vector3(blend.x, blend.y, soft)

static func surface_grip(profile: RVHandlingProfile, field: WorldField, point: Vector3) -> float:
	return response(profile, field, point).x

## Three rolling audio loops. Dirt and wild ground share the rough loop.
static func surface(field: WorldField, point: Vector3) -> Surface:
	if field == null: return Surface.ASPHALT
	match OpenRoad.contact(field.road_query(point.x, point.z), point.y):
		OpenRoad.Contact.ASPHALT: return Surface.ASPHALT
		OpenRoad.Contact.GRAVEL: return Surface.SHOULDER
	return Surface.OFFROAD
