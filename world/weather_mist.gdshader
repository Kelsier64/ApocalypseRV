shader_type fog;

// The lit body of weather fog and of the air around a relay station, inside a box that
// follows the camera. Patches are fixed to the moving air, and a station's bank stands
// around its lot and walk, so the player drives and walks into it. The distance fog behind
// it still ends the view. RV cabins cancel it with their CabinAir volumes.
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
// Metres above the camera over which the mist thins, and what is left there.
uniform vec3 height_fade = vec3(10.0, 45.0, 0.4);
uniform vec3 albedo = vec3(0.6);
// Skylight inside the mist: the color of the distance fog, black at night.
uniform vec3 glow = vec3(0.0);
// How much brighter the thick of a patch is than the mean, and the gaps darker, so patches show against open fog too.
uniform float patch_shade = 0.0;

float outside_station(vec2 p) {
	vec2 along = walk.zw - walk.xy;
	float t = clamp(dot(p - walk.xy, along) / max(dot(along, along), 0.001), 0.0, 1.0);
	vec2 local = p - lot.xy;
	vec2 beyond = abs(vec2(dot(local, lot_right), dot(local, vec2(-lot_right.y, lot_right.x)))) - lot.zw;
	return max(min(length(p - walk.xy - along * t), max(beyond.x, beyond.y)), 0.0);
}

void fog() {
	vec3 p = WORLD_POSITION;
	float mean = weather_density;
	if (station_density > 0.0) mean = max(mean, station_density * (1.0 - smoothstep(bank_edge.x, bank_edge.y, outside_station(p.xz))));
	vec3 air = (p - drift) * vec3(1.0, 1.8, 1.0);
	float n = texture(noise3d, air / patch_scale.x).r * 0.4 + texture(noise3d, air / patch_scale.y + vec3(0.37, 0.11, 0.73)).r * 0.35
		+ texture(noise3d, air / patch_scale.z + vec3(0.71, 0.53, 0.19)).r * 0.25;
	float body = smoothstep(0.42, 0.62, n);
	float high = mix(1.0, height_fade.z, smoothstep(height_fade.x, height_fade.y, p.y - camera_center.y));
	float edge = 1.0 - smoothstep(radius * 0.85, radius, length(p.xz - camera_center.xz));
	DENSITY = mean * mix(patch_density.x, patch_density.y, body) * high * edge;
	ALBEDO = albedo;
	EMISSION = glow * mix(1.0 - patch_shade, 1.0 + patch_shade, body);
}
