#[compute]
#version 450
// Ink look for a foggy world. The fog on each pixel is known from its depth, so
// contrast, bands and outlines change the surface and never the fog in front of it.
// The filter must not reveal anything the plain picture hides.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D target_image;
layout(set = 0, binding = 1) uniform sampler2D depth_texture;
layout(set = 0, binding = 2) uniform sampler2D source_texture;
layout(push_constant, std430) uniform Params {
	vec4 projection; // P00, P11, P20, P21
	vec4 range; // P22, P32, fog begin, fog end (end <= 0: exponential fog)
	vec4 fog; // linear RGB, density
	vec4 world_x; // camera basis row, origin
	vec4 world_z;
	vec4 look; // strength (negative: copy only), fog layers, fog curve, outline width in pixels
} params;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
const float BANDS = 6.0;

float to_srgb(float v) { return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055; }
float to_linear(float v) { return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); }
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}

// The render data's projection already has reverse Z and a flipped Y. Clear depth is the sky.
vec3 view_at(ivec2 pixel, ivec2 size) {
	float depth = texelFetch(depth_texture, clamp(pixel, ivec2(0), size - 1), 0).r;
	if (depth <= 0.0) return vec3(0.0, 0.0, -100000.0);
	float forward = params.range.y / (depth + params.range.x);
	vec2 ndc = (vec2(pixel) + 0.5) / vec2(size) * 2.0 - 1.0;
	return vec3((ndc + params.projection.zw) * forward / params.projection.xy, -forward);
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = imageSize(target_image);
	if (any(greaterThanEqual(pixel, size))) return;
	vec4 source = texelFetch(source_texture, pixel, 0);
	imageStore(target_image, pixel, source);
	if (params.look.x < 0.0) return;
	vec3 view = view_at(pixel, size);
	float dist = length(view);
	if (dist > 50000.0) return;
	vec3 scene = max(source.rgb, vec3(0.0));

	float f = params.range.w > 0.0
		? pow(smoothstep(params.range.z, params.range.w, dist), params.look.z) * params.fog.a
		: 1.0 - exp(-dist * params.fog.a);
	f = clamp(f, 0.0, 1.0);
	// Glass, wire mesh and rain write no depth. A pixel darker than its fog
	// has to be nearer than the depth behind it, so it carries less fog.
	vec3 share = scene / max(params.fog.rgb, vec3(0.0001));
	if (dot(params.fog.rgb, LUMA) > 0.001) f = min(f, min(share.r, min(share.g, share.b)));
	vec3 surface = max(scene - params.fog.rgb * f, vec3(0.0)); // still dimmed by 1 - f
	float clearness = max(1.0 - f, 0.04);

	float l = to_srgb(dot(surface, LUMA) / clearness);
	float lit = min(l, 1.0);
	float t = clamp((lit - 0.32) * 1.7 + 0.27, 0.0, 1.0);
	float q = t * BANDS;
	float inked = mix(t, (floor(q) + smoothstep(0.4, 0.6, fract(q))) / BANDS, 0.9);
	// Only darken, and leave deep shadow readable: the RV body and hands at night.
	// Night fog is black, so faint light there may be lit haze in front of a
	// hidden shape. Darkening it would cut that shape out against the sky.
	float night = 1.0 - smoothstep(0.0, 0.05, dot(params.fog.rgb, LUMA));
	vec2 toe = mix(vec2(0.02, 0.22), vec2(0.16, 0.42), night);
	inked = clamp(inked, lit * mix(1.0, 0.5, smoothstep(toe.x, toe.y, lit)), lit);
	float gain = to_linear(inked) / max(to_linear(lit), 0.00001);
	if (lit <= 0.0) gain = 1.0;

	// Outline where the depth jumps. Seams and panel edges on one surface get a
	// fainter line, so leaf texture and grain do not sparkle.
	// The plain picture must already show a step there: fog and darkness hide it.
	int width = int(params.look.w);
	float edge = 0.0;
	const ivec2 AROUND[4] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	for (int i = 0; i < 4; i++) {
		ivec2 other = clamp(pixel + AROUND[i] * width, ivec2(0), size - 1);
		float gap = (length(view_at(other, size)) - dist) / dist;
		float jump = smoothstep(0.12, 0.4, gap);
		float here = to_srgb(dot(scene, LUMA));
		float there = to_srgb(dot(max(texelFetch(source_texture, other, 0).rgb, vec3(0.0)), LUMA));
		edge = max(edge, jump * smoothstep(0.02, 0.10, abs(here - there)));
		edge = max(edge, 0.55 * smoothstep(0.06, 0.16, there - here) * step(-0.05, gap));
	}
	float glow = smoothstep(0.95, 1.4, l); // lamps and beacons keep their light
	gain = mix(gain * (1.0 - 0.85 * edge), 1.0, glow);

	float fog = f;
	if (params.look.y > 0.0) {
		vec2 world = vec2(dot(params.world_x.xyz, view) + params.world_x.w, dot(params.world_z.xyz, view) + params.world_z.w);
		float n = noise(world * 0.12) * 0.65 + noise(world * 0.45 + 7.0) * 0.35;
		float s = f * params.look.y + (n - 0.5) * 0.7 * smoothstep(0.0, 0.15, f) * (1.0 - smoothstep(0.85, 1.0, f));
		float stepped = (floor(s) + smoothstep(0.42, 0.58, fract(s))) / params.look.y;
		// Layers only thicken the fog, and never close it before it really ends.
		// Black night fog has no layers: they would only cut into the lamp haze.
		fog = mix(max(f, min(stepped, 0.5 + 0.5 * f)), f, night);
	}
	float keep = mix((1.0 - fog) / clearness, 1.0, glow);
	if (fog <= f) keep = 1.0;
	vec3 result = params.fog.rgb * fog + surface * keep * gain;
	imageStore(target_image, pixel, vec4(mix(source.rgb, result, params.look.x), source.a));
}
