#[compute]
#version 450
// Ink look for a foggy world. The fog on each pixel is known from its depth, so
// contrast, bands and outlines change the surface and never the fog in front of it.
// The filter must not reveal anything the plain picture hides. Only the fog layers may
// step with distance: a step slides over the ground as the RV drives.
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
	vec4 look; // strength (negative: copy only), fog layers (0: silhouettes), fog curve, outline width in pixels
} params;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
const float BANDS = 6.0;
const float INDOOR_BAND = 0.11; // sRGB brightness per band
const float SKY = 50000.0;

struct Surface {
	vec3 bare; // color without its fog
	float dist;
	float fog;
	float clearness;
	float veil; // the depth fog alone, whatever stands in front of it
};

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
	float depth = texelFetch(depth_texture, pixel, 0).r;
	if (depth <= 0.0) return vec3(0.0, 0.0, -SKY * 2.0);
	float forward = params.range.y / (depth + params.range.x);
	vec2 ndc = (vec2(pixel) + 0.5) / vec2(size) * 2.0 - 1.0;
	return vec3((ndc + params.projection.zw) * forward / params.projection.xy, -forward);
}

float distance_at(ivec2 pixel, ivec2 size) { return length(view_at(pixel, size)); }

Surface surface_at(ivec2 pixel, ivec2 size) {
	Surface s;
	vec3 scene = max(texelFetch(source_texture, pixel, 0).rgb, vec3(0.0));
	s.dist = distance_at(pixel, size);
	float f = params.range.w > 0.0
		? pow(smoothstep(params.range.z, params.range.w, s.dist), params.look.z) * params.fog.a
		: 1.0 - exp(-s.dist * params.fog.a);
	f = clamp(f, 0.0, 1.0);
	s.veil = f;
	// Glass, wire mesh and rain write no depth. A pixel darker than its fog
	// has to be nearer than the depth behind it, so it carries less fog.
	vec3 share = scene / max(params.fog.rgb, vec3(0.0001));
	if (dot(params.fog.rgb, LUMA) > 0.001) f = min(f, min(share.r, min(share.g, share.b)));
	s.fog = f;
	s.clearness = max(1.0 - f, 0.04);
	s.bare = max(scene - params.fog.rgb * f, vec3(0.0)) / s.clearness;
	return s;
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = textureSize(source_texture, 0);
	if (any(greaterThanEqual(pixel, size))) return;
	vec4 source = texelFetch(source_texture, pixel, 0);
	imageStore(target_image, pixel, source);
	if (params.look.x < 0.0) return;
	Surface s = surface_at(pixel, size);
	if (s.dist > SKY) return;
	// Dust in front of a fully fogged shape is drawn over the open sky too, and the
	// sky is left alone. Leave the shape alone as well, or it stands out against it.
	float strength = params.look.x * (1.0 - smoothstep(0.8, 0.98, s.veil));
	if (strength <= 0.0) return;
	float f = s.fog;
	float haze = dot(params.fog.rgb, LUMA);
	float night = 1.0 - smoothstep(0.0, 0.05, haze);
	bool enclosed = params.fog.a <= 0.0;
	float silhouettes = params.look.y > 0.0 ? 0.0 : 1.0;
	int width = int(params.look.w);
	float glow = smoothstep(0.95, 1.4, to_srgb(dot(s.bare, LUMA))); // lamps and beacons keep their light

	// Silhouettes: rub surface detail out of whatever stands in the fog.
	float flatness = silhouettes * smoothstep(0.12, 0.5, f) * (1.0 - night) * (1.0 - glow);
	if (flatness > 0.0) {
		vec3 sum = s.bare;
		float count = 1.0;
		for (int i = 0; i < 16; i++) {
			float angle = float(i) * 2.39996;
			vec2 offset = vec2(cos(angle), sin(angle)) * sqrt(float(i) + 1.0) * 1.5 * float(width);
			Surface other = surface_at(clamp(pixel + ivec2(round(offset)), ivec2(0), size - 1), size);
			if (abs(other.dist - s.dist) > 0.08 * s.dist) continue;
			sum += min(other.bare, vec3(1.0));
			count += 1.0;
		}
		s.bare = mix(s.bare, sum / count, flatness);
	}

	float l = to_srgb(dot(s.bare, LUMA));
	float lit = min(l, 1.0);
	float t = clamp((lit - 0.32) * 1.7 + 0.27, 0.0, 1.0);
	float q = t * BANDS;
	// Bands belong to near surfaces. In fog their edges would wander over hills.
	float banding = 0.9 * (1.0 - smoothstep(0.1, 0.5, f));
	float inked = mix(t, (floor(q) + smoothstep(0.35, 0.65, fract(q))) / BANDS, banding);
	// Only darken, and leave deep shadow readable: the RV body and hands at night.
	// Night fog is black, so faint light there may be lit haze in front of a
	// hidden shape. Darkening it would cut that shape out against the sky.
	vec2 toe = mix(vec2(0.02, 0.22), vec2(0.16, 0.42), night);
	inked = clamp(inked, lit * mix(1.0, 0.5, smoothstep(toe.x, toe.y, lit)), lit);
	// Buildings are lit by a few lamps, so most of the picture sits in the dark
	// tones. Band those finely and leave the drawing to the outlines.
	if (enclosed) {
		q = lit / INDOOR_BAND;
		inked = mix(lit, (floor(q) + smoothstep(0.3, 0.7, fract(q))) * INDOOR_BAND, 0.95);
		inked = clamp(inked, lit * 0.62, lit);
	}
	float gain = lit > 0.0 ? to_linear(inked) / max(to_linear(lit), 0.00001) : 1.0;

	// Outline where the depth jumps. Seams and panel edges on one surface get a
	// fainter line, so leaf texture and grain do not sparkle.
	// The plain picture must already show a step there: fog and darkness hide it.
	float edge = 0.0;
	float here = to_srgb(dot(max(source.rgb, vec3(0.0)), LUMA));
	const ivec2 AROUND[4] = ivec2[](ivec2(1, 0), ivec2(-1, 0), ivec2(0, 1), ivec2(0, -1));
	for (int i = 0; i < 4; i++) {
		ivec2 other = clamp(pixel + AROUND[i] * width, ivec2(0), size - 1);
		float gap = (distance_at(other, size) - s.dist) / s.dist;
		float there = to_srgb(dot(max(texelFetch(source_texture, other, 0).rgb, vec3(0.0)), LUMA));
		float jump = enclosed ? smoothstep(0.03, 0.12, gap) : smoothstep(0.12, 0.4, gap);
		edge = max(edge, jump * smoothstep(0.02, enclosed ? 0.05 : 0.10, abs(here - there)));
		float seam = smoothstep(0.06, 0.16, there - here);
		if (enclosed) seam = 1.4 * smoothstep(0.14, 0.38, (there - here) / max(there, 0.08));
		edge = max(edge, 0.55 * (1.0 - flatness) * seam * step(-0.05, gap));
	}
	gain = mix(gain * (1.0 - 0.85 * edge), 1.0, glow);

	// Silhouettes also thicken daytime fog a little, smoothly and never less than it is.
	float fog = f + 0.45 * f * (1.0 - f) * silhouettes * (1.0 - night);
	if (params.look.y > 0.0) {
		// Fog layers with torn edges. The noise is fixed to the world, not the screen.
		vec3 view = view_at(pixel, size);
		vec2 world = vec2(dot(params.world_x.xyz, view) + params.world_x.w, dot(params.world_z.xyz, view) + params.world_z.w);
		float n = noise(world * 0.12) * 0.65 + noise(world * 0.45 + 7.0) * 0.35;
		float level = f * params.look.y + (n - 0.5) * 0.7 * smoothstep(0.0, 0.15, f) * (1.0 - smoothstep(0.85, 1.0, f));
		float stepped = (floor(level) + smoothstep(0.42, 0.58, fract(level))) / params.look.y;
		// Layers only thicken the fog, and never close it before it really ends.
		// Black night fog has no layers: they would only cut into the lamp haze.
		fog = mix(max(f, min(stepped, 0.5 + 0.5 * f)), f, night);
	}
	float keep = mix((1.0 - fog) / max(1.0 - f, 0.04), 1.0, glow);
	if (fog <= f) keep = 1.0;
	vec3 result = params.fog.rgb * fog + s.bare * s.clearness * keep * gain;
	imageStore(target_image, pixel, vec4(mix(source.rgb, result, strength), source.a));
}
