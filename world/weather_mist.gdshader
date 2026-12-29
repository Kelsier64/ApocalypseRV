shader_type fog;

// The lit body of weather fog and of the air around a relay station, inside a box that
// follows the camera. Patches are fixed to the moving air, and a station's bank stands
// around its lot and walk, so the player drives and walks into it. The distance fog behind
// it still ends the view. It stays out of RV cabins by itself: a CabinAir volume cancels
// density, but not the EMISSION already added to the same cell.
uniform sampler3D noise3d : repeat_enable, filter_linear;
uniform vec3 camera_center;
uniform vec3 drift;
uniform float radius = 80.0;
// Mean extinction per metre of the weather's fog and of the station's air.
uniform float weather_density = 0.0;
uniform float station_density = 0.0;
// The station's walk (xy to zw), its lot, and where its bank is full and gone.
uniform vec4 walk;
uniform vec4 lot; // center, half size
uniform vec2 lot_right = vec2(1.0, 0.0);
uniform vec2 bank_edge = vec2(15.0, 60.0);
// Metres across one noise tile, for the large, middle and small patches.
uniform vec3 patch_scale = vec3(170.0, 58.0, 21.0);
// Density in the gaps and in the thick of a patch, against the mean.
uniform vec2 patch_density = vec2(0.25, 1.9);
uniform vec2 station_patch = vec2(0.5, 1.7);
// Metres from the building over which the station's air gathers, and its share at the walls.
uniform vec2 wall_clear = vec2(30.0, 1.0);
// Metres above the camera over which the mist thins, and what is left there.
uniform vec3 height_fade = vec3(10.0, 45.0, 0.4);
uniform vec3 albedo = vec3(0.6);
// Skylight inside the mist: the color of the distance fog, black at night.
uniform vec3 glow = vec3(0.0);
// How much brighter the thick of a patch is than the mean, and the gaps darker, so patches show against open fog too.
uniform float patch_shade = 0.0;
// World to box rows (origin in w) and half sizes of the RV cabins.
uniform int cabin_count = 0;
uniform vec4 cabin_x[16];
uniform vec4 cabin_y[16];
uniform vec4 cabin_z[16];
uniform vec3 cabin_half[16];
// Metres outside a cabin with no mist, and where it is whole again. Godot blurs the fog over
// several coarse cells, so mist right behind a wall would show on its inside.
uniform vec2 cabin_skin = vec2(0.5, 1.2);

float outside_cabins(vec3 p) {
	float nearest = cabin_skin.y;
	for (int i = 0; i < min(cabin_count, 16); i++) {
		vec4 point = vec4(p, 1.0);
		vec3 beyond = abs(vec3(dot(cabin_x[i], point), dot(cabin_y[i], point), dot(cabin_z[i], point))) - cabin_half[i];
		nearest = min(nearest, length(max(beyond, vec3(0.0))));
	}
	return nearest;
}

float outside_lot(vec2 p) {
	vec2 local = p - lot.xy;
	vec2 beyond = abs(vec2(dot(local, lot_right), dot(local, vec2(-lot_right.y, lot_right.x)))) - lot.zw;
	return max(max(beyond.x, beyond.y), 0.0);
}

float outside_walk(vec2 p) {
	vec2 along = walk.zw - walk.xy;
	float t = clamp(dot(p - walk.xy, along) / max(dot(along, along), 0.001), 0.0, 1.0);
	return length(p - walk.xy - along * t);
}

void fog() {
	vec3 p = WORLD_POSITION;
	float mean = weather_density;
	vec2 patches = patch_density;
	if (station_density > 0.0) {
		float away = outside_lot(p.xz);
		float station = station_density * (1.0 - smoothstep(bank_edge.x, bank_edge.y, min(away, outside_walk(p.xz)))) * mix(wall_clear.y, 1.0, smoothstep(0.0, wall_clear.x, away));
		mean = max(mean, station);
		patches = mix(patches, station_patch, station / max(mean, 0.00001));
	}
	vec3 air = (p - drift) * vec3(1.0, 1.8, 1.0);
	float n = texture(noise3d, air / patch_scale.x).r * 0.4 + texture(noise3d, air / patch_scale.y + vec3(0.37, 0.11, 0.73)).r * 0.35
		+ texture(noise3d, air / patch_scale.z + vec3(0.71, 0.53, 0.19)).r * 0.25;
	float body = smoothstep(0.42, 0.62, n);
	float high = mix(1.0, height_fade.z, smoothstep(height_fade.x, height_fade.y, p.y - camera_center.y));
	float edge = 1.0 - smoothstep(radius * 0.85, radius, length(p.xz - camera_center.xz));
	DENSITY = mean * mix(patches.x, patches.y, body) * high * edge * smoothstep(cabin_skin.x, cabin_skin.y, outside_cabins(p));
	ALBEDO = albedo;
	EMISSION = glow * mix(1.0 - patch_shade, 1.0 + patch_shade, body);
}
