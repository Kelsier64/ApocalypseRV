#[compute]
#version 450
// Ink outlines near the camera, and drifting banks or torn layers of fog further out. The depth fog on
// each pixel is known, so shadows and outlines change the surface and never the fog in
// front of it. The filter must not reveal anything the plain picture hides. Only the fog
// layers may step with distance: a step slides over the ground as the camera moves.
layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;
layout(rgba16f, set = 0, binding = 0) uniform restrict writeonly image2D target_image;
layout(set = 0, binding = 1) uniform sampler2D depth_texture;
layout(set = 0, binding = 2) uniform sampler2D source_texture;
layout(push_constant, std430) uniform Params {
	vec4 projection; // P00, P11, P20, P21
	vec4 range; // P22, P32, fog begin, fog end (end <= 0: exponential fog)
	vec4 fog; // linear RGB, density
	vec4 world_x; // camera basis row, origin less the drift of the banks
	vec4 world_y; // camera basis row, height above the ground
	vec4 world_z; // like world_x
	vec4 look; // strength (negative: copy only), outline width in pixels, fog curve, fog layers (0: banks)
	vec4 mist; // mean extinction per metre of the lit mist, its range in metres, strength of the banks
} params;

const vec3 LUMA = vec3(0.2126, 0.7152, 0.0722);
const float SKY = 50000.0;
// Banks: how thick across a whole view, how much lighter or darker than the fog, how
// tall, and their size in metres.
const float BANK_DEPTH = 3.2;
const float BANK_SHADE = 0.55;
const float BANK_HEIGHT = 7.0;
const vec2 BANK_SIZE = vec2(42.0, 15.0);
const float BANK_START = 6.0; // the ground around the player stays clean
const vec2 BANK_CLEAR = vec2(110.0, 230.0); // sight in metres over which the banks thin out
const float BANK_THIN = 0.35;
const int STEPS = 14;

struct Surface {
	vec3 bare; // color without its fog
	float dist;
	float fog;
	float clearness;
	float veil; // the depth fog alone, whatever stands in front of it
};

float to_srgb(float v) { return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1.0 / 2.4) - 0.055; }
float to_linear(float v) { return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4); }

float hash(ivec3 cell) {
	uvec3 v = uvec3(cell) * uvec3(1597334677u, 3812015801u, 2798796415u);
	uint h = (v.x ^ v.y ^ v.z) * 1597334677u;
	return float((h ^ (h >> 15)) & 0xffffu) / 65535.0;
}
float noise(vec3 p) {
	ivec3 i = ivec3(floor(p));
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	vec4 near = vec4(hash(i), hash(i + ivec3(1, 0, 0)), hash(i + ivec3(0, 1, 0)), hash(i + ivec3(1, 1, 0)));
	vec4 far = vec4(hash(i + ivec3(0, 0, 1)), hash(i + ivec3(1, 0, 1)), hash(i + ivec3(0, 1, 1)), hash(i + ivec3(1, 1, 1)));
	vec4 plane = mix(near, far, f.z);
	vec2 line = mix(plane.xz, plane.yw, f.x);
	return mix(line.x, line.y, f.y);
}

// The render data's projection already has reverse Z and a flipped Y. Clear depth is the sky.
vec3 view_at(ivec2 pixel, ivec2 size) {
	float depth = texelFetch(depth_texture, pixel, 0).r;
	float forward = depth <= 0.0 ? SKY * 2.0 : params.range.y / (depth + params.range.x);
	vec2 ndc = (vec2(pixel) + 0.5) / vec2(size) * 2.0 - 1.0;
	return vec3((ndc + params.projection.zw) * forward / params.projection.xy, -forward);
}

float closeness_at(ivec2 pixel, ivec2 size) { return 1.0 / -view_at(clamp(pixel, ivec2(0), size - 1), size).z; }

Surface surface_of(vec3 scene, float dist) {
	Surface s;
	s.dist = dist;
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

// How dark the outline on this pixel is. Edges are drawn on the nearer side of a depth
// jump, fainter creases where two faces of one body meet. Inverse depth is linear across
// a flat face, so floors and walls seen at a slant, their dirt and their shadows get none.
float outline(ivec2 pixel, ivec2 size, vec3 source, float dist, bool enclosed) {
	int width = int(params.look.y);
	float here = to_srgb(dot(source, LUMA));
	float middle = closeness_at(pixel, size);
	float angle = 2.0 * float(width) / (float(size.y) * abs(params.projection.y));
	float edge = 0.0;
	for (int i = 0; i < 2; i++) {
		ivec2 side = i == 0 ? ivec2(width, 0) : ivec2(0, width);
		float bend = (closeness_at(pixel + side, size) + closeness_at(pixel - side, size)) / middle - 2.0;
		float jump = smoothstep(0.08, 0.3, -bend);
		float crease = 0.4 * smoothstep(0.7, 1.6, abs(bend) / angle) * (1.0 - smoothstep(12.0, 30.0, dist));
		// The plain picture must already show a step there: fog and darkness hide it.
		float a = to_srgb(dot(max(texelFetch(source_texture, clamp(pixel + side, ivec2(0), size - 1), 0).rgb, vec3(0.0)), LUMA));
		float b = to_srgb(dot(max(texelFetch(source_texture, clamp(pixel - side, ivec2(0), size - 1), 0).rgb, vec3(0.0)), LUMA));
		float step_seen = smoothstep(0.02, enclosed ? 0.05 : 0.10, max(abs(a - here), abs(b - here)));
		edge = max(edge, max(jump, crease) * step_seen);
	}
	return edge;
}

// Fog banks between the camera and this distance: their cover and their mean thickness.
// They stand still in the world and drift with the mist. Whatever the depth fog hides
// and the sky beside it get the same bank, so the banks never draw a hidden shape.
vec2 banks(vec3 ray, float dist, ivec2 pixel) {
	float end = params.range.w;
	float reach = min(dist, end);
	if (reach <= BANK_START) return vec2(0.0, 0.5);
	float jitter = fract(52.9829189 * fract(dot(vec2(pixel), vec2(0.06711056, 0.00583715))));
	vec3 eye = vec3(params.world_x.w, params.world_y.w, params.world_z.w);
	float body_depth = params.mist.z * BANK_DEPTH / end * mix(1.0, BANK_THIN, smoothstep(BANK_CLEAR.x, BANK_CLEAR.y, end));
	float depth = 0.0, thick = 0.0, weight = 0.0;
	float from = 0.0;
	for (int i = 0; i < STEPS; i++) {
		float to = float(i + 1) / float(STEPS);
		to = reach * to * to;
		float at = mix(from, to, jitter);
		vec3 p = eye + ray * at;
		float n = noise(p / vec3(BANK_SIZE.x, BANK_SIZE.x * 0.4, BANK_SIZE.x)) * 0.65
			+ noise(p / vec3(BANK_SIZE.y, BANK_SIZE.y * 0.5, BANK_SIZE.y) + 17.0) * 0.35;
		float body = smoothstep(0.44, 0.64, n);
		float low = exp(-max(p.y, 0.0) / BANK_HEIGHT);
		float density = body * mix(0.15, 1.0, low) * smoothstep(BANK_START, BANK_START * 2.5, at);
		float seen = (to - from) * exp(-depth);
		depth += density * (to - from) * body_depth;
		thick += body * mix(0.5, 1.0, low) * seen;
		weight += seen;
		from = to;
	}
	return vec2(1.0 - exp(-depth), thick / max(weight, 0.001));
}

// Fog cut into layers with torn edges. The noise is fixed to the world, not the screen.
float layered(float f, vec3 view) {
	vec2 world = vec2(dot(params.world_x.xyz, view) + params.world_x.w, dot(params.world_z.xyz, view) + params.world_z.w);
	float n = noise(vec3(world * 0.12, 0.0)) * 0.65 + noise(vec3(world * 0.45 + 7.0, 0.0)) * 0.35;
	float level = f * params.look.w + (n - 0.5) * 0.7 * smoothstep(0.0, 0.15, f) * (1.0 - smoothstep(0.85, 1.0, f));
	float stepped = (floor(level) + smoothstep(0.42, 0.58, fract(level))) / params.look.w;
	// Layers only thicken the fog, and never close it before it really ends.
	return max(f, min(stepped, 0.5 + 0.5 * f));
}

void main() {
	ivec2 pixel = ivec2(gl_GlobalInvocationID.xy);
	ivec2 size = textureSize(source_texture, 0);
	if (any(greaterThanEqual(pixel, size))) return;
	vec4 source = texelFetch(source_texture, pixel, 0);
	if (params.look.x < 0.0) {
		imageStore(target_image, pixel, source);
		return;
	}
	vec3 scene = max(source.rgb, vec3(0.0));
	vec3 view = view_at(pixel, size);
	float dist = length(view);
	float haze = dot(params.fog.rgb, LUMA);
	float day = smoothstep(0.0, 0.05, haze);
	bool enclosed = params.fog.a <= 0.0;
	vec3 result = scene;
	float glow = 0.0; // lamps and beacons keep their light

	if (dist < SKY) {
		Surface s = surface_of(scene, dist);
		float lit = to_srgb(dot(s.bare, LUMA));
		// Dust or lit mist in front of a fully fogged shape is drawn over the open sky too,
		// and the sky gets no ink. Leave the shape alone as well, or it stands out against it.
		float ink = 1.0 - smoothstep(0.8, 0.98, s.veil);
		glow = smoothstep(0.95, 1.4, lit) * ink;
		// The lit mist is already in the picture and pales a shape without the depth fog knowing.
		ink *= exp(-params.mist.x * min(s.dist, params.mist.y));
		if (ink > 0.0) {
			// Deeper shadows on a smooth curve: tones cut into bands draw blotches on
			// sand and concrete. Deep shadow stays readable, and faint light at night
			// may be lit haze in front of a hidden shape, so both are left alone.
			float shadow = (1.0 - smoothstep(0.1, 0.42, lit)) * smoothstep(mix(0.16, 0.02, day), mix(0.42, 0.2, day), lit);
			float deep = lit * (1.0 - (enclosed ? 0.12 : 0.22) * shadow);
			float gain = lit > 0.0 ? to_linear(deep) / max(to_linear(lit), 0.00001) : 1.0;
			gain = mix(gain * (1.0 - 0.85 * outline(pixel, size, scene, dist, enclosed)), 1.0, glow);
			float fog = s.fog;
			// Black night fog has no layers: they would only cut into the lamp haze.
			if (params.look.w > 0.0 && !enclosed) fog = mix(fog, layered(fog, view), day);
			float keep = fog > s.fog ? mix((1.0 - fog) / s.clearness, 1.0, glow) : 1.0;
			result = mix(scene, params.fog.rgb * fog + s.bare * s.clearness * keep * gain, ink);
		}
	}

	// Black night fog has no banks: they would only cut into the lamp haze.
	if (params.look.w <= 0.0 && params.range.w > 0.0 && !enclosed && day > 0.0) {
		vec3 ray = view / dist;
		ray = vec3(dot(params.world_x.xyz, ray), dot(params.world_y.xyz, ray), dot(params.world_z.xyz, ray));
		vec2 bank = banks(ray, dist, pixel);
		vec3 excess = max(scene - params.fog.rgb * 1.2, vec3(0.0));
		glow = max(glow, smoothstep(0.2, 0.8, max(excess.r, max(excess.g, excess.b)) / haze));
		float shade = 1.0 + BANK_SHADE * (bank.y - 0.35);
		float cover = bank.x * day * (1.0 - glow);
		// The shade belongs to the fog in front of the pixel, so near ground keeps its color.
		float air = smoothstep(0.0, 1.0, min(dist, params.range.w) / params.range.w) * day * (1.0 - glow);
		result = mix(result, params.fog.rgb, cover) * mix(1.0, shade, air);
	}
	imageStore(target_image, pixel, vec4(mix(source.rgb, result, params.look.x), source.a));
}
