shader_type spatial;
// Leaked water on a floor, or the stain it leaves on the ceiling it came through.
#include "ripple.gdshaderinc"
#include "reflection.gdshaderinc"
// Half size of the wet patch. Zero keeps the mesh's own outline.
uniform vec2 extent = vec2(0.0);
uniform bool ceiling_stain = false;
uniform float variation = 0.0;
uniform vec4 water : source_color = vec4(0.055, 0.06, 0.05, 0.72);
uniform vec3 damp : source_color = vec3(0.075, 0.078, 0.066);
uniform vec3 lime : source_color = vec3(0.50, 0.47, 0.38);
uniform float clock = 0.0;
uniform vec4 drips[4];
varying vec2 plan;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float blotch(vec2 p) {
	vec2 cell = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(cell), hash(cell + vec2(1, 0)), f.x), mix(hash(cell + vec2(0, 1)), hash(cell + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	plan = VERTEX.xz;
}

void fragment() {
	float pooled = 1.0;
	float soaked = 1.0;
	float tidemark = 0.0;
	if (extent.x > 0.0) {
		float ragged = blotch(plan * 9.0 + variation) * 0.6 + blotch(plan * 23.0 - variation) * 0.4 - 0.5;
		float r = length(plan / extent) + ragged * 0.42;
		pooled = ceiling_stain ? 0.0 : 1.0 - smoothstep(0.86, 0.94, r);
		soaked = 1.0 - smoothstep(0.92, 1.3, r);
		// Lime builds up unevenly, so the rim fades in and out around the stain.
		tidemark = smoothstep(0.55, 0.98, r) * (1.0 - smoothstep(0.98, 1.16, r)) * smoothstep(0.25, 0.75, blotch(plan * 6.0 - variation * 2.0)) * (ceiling_stain ? 0.34 : 0.0);
	}
	vec3 wave = vec3(0.0);
	for (int i = 0; i < 4; i++) wave += drip_ring(plan, drips[i], clock);
	wave *= pooled;
	vec3 tilt = normalize(vec3(-wave.x * 1.5, 1.0, -wave.y * 1.5));
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(tilt, 0.0)).xyz);
	// The lit side of a ring scatters a little light, so it reads in a torch beam.
	ALBEDO = mix(mix(damp, lime, tidemark), water.rgb, pooled) + vec3(0.055, 0.058, 0.052) * smoothstep(0.0, 0.006, wave.z);
	ROUGHNESS = mix(ceiling_stain ? 0.42 : 0.62, 0.09, pooled);
	ALPHA = mix(max(soaked * 0.58, tidemark * 0.7), water.a, pooled);
	vec3 view = normalize(VERTEX);
	vec3 ray = reflect(view, NORMAL);
	if (pooled > 0.0 && (INV_VIEW_MATRIX * vec4(ray, 0.0)).y > 0.0) {
		float fresnel = mix(0.35, 0.98, pow(1.0 - clamp(dot(-view, NORMAL), 0.0, 1.0), 2.0));
		EMISSION = trace_reflection(VERTEX, ray, 0.03, MODEL_MATRIX[3].y, PROJECTION_MATRIX, INV_PROJECTION_MATRIX, INV_VIEW_MATRIX) * fresnel * pooled / water.a;
	}
}
