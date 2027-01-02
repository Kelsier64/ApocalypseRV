shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;
// Raw sections, floors, reinforcement and rubble of a ruined station.
// COLOR: r tone, g steel, b cut by the bites, a depth into the dark interior.
// UV2: x the floor's phase, y how far this part still reaches into the bite.
#include "res://world/megashelter/megashelter_bite.gdshaderinc"
#include "res://world/megashelter/station_shell_cut.gdshaderinc"
uniform vec4 base_color : source_color = vec4(0.57, 0.58, 0.54, 1.0);
varying vec3 local_position;

float hash31(vec3 p) {
	p = fract(p * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float value_noise(vec3 p) {
	vec3 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x), mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x), mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	local_position = VERTEX;
}

void fragment() {
	if (COLOR.b > 0.5 && bite_distance(local_position, UV2.x) + UV2.y < 0.0) discard;
	// Only floors run on, and only through the torn rooms; they reach furthest into the bites.
	if (in_whole_station_room(local_position) || ((COLOR.b < 0.5 || UV2.y < 0.2) && in_station_room(local_position))) discard;
	// Fine aggregate fades out before it can shimmer in the distance.
	float close = 1.0 - smoothstep(0.04, 0.3, length(fwidth(local_position)));
	float dust = value_noise(local_position * 0.45);
	float grain = mix(0.5, value_noise(local_position * 7.0), close);
	vec3 raw = base_color.rgb * mix(vec3(0.35, 0.33, 0.295), vec3(0.56, 0.535, 0.49), dust * 0.6 + grain * 0.4);
	vec3 steel = mix(vec3(0.08, 0.035, 0.02), vec3(0.15, 0.064, 0.032), grain);
	ALBEDO = mix(raw, steel, COLOR.g) * COLOR.r * mix(1.0, 0.12, COLOR.a);
	ROUGHNESS = 0.96;
	SPECULAR = 0.15;
	vec3 facet = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
	NORMAL = dot(facet, VIEW) < 0.0 ? -facet : facet;
}
