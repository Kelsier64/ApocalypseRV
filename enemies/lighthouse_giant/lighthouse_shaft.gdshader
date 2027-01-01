shader_type spatial;
// Lit haze inside the searchlight's cone, summed along the view ray. It draws the
// cone's back faces so it also works from inside, and ends at the scene's depth.
render_mode unshaded, blend_add, cull_front, depth_draw_never, depth_test_disabled, fog_disabled, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.80, 0.90, 1.0);
uniform float strength = 1.0;
uniform float lens_radius = 0.95;
uniform float spread = 0.07;
uniform float beam_length = 160.0;
// How far the light gets along the middle, and along RAYS rays at RAY_SHARE of the radius.
uniform float reach = 160.0;
const int RAYS = 8;
const float RAY_SHARE = 0.65;
uniform float rim[RAYS];
uniform float brightness = 0.06;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;

const int STEPS = 10;
varying vec3 eye;
varying vec3 back;

void vertex() {
	// Not CAMERA_POSITION_WORLD: the double-precision engine build gives it negated.
	eye = (inverse(MODELVIEW_MATRIX) * vec4(0.0, 0.0, 0.0, 1.0)).xyz;
	back = VERTEX;
}

float reach_at(vec2 across, float share) {
	float turn = mod(atan(across.y, across.x) / TAU * float(RAYS) + float(RAYS), float(RAYS));
	int low = int(turn) % RAYS;
	return mix(reach, mix(rim[low], rim[(low + 1) % RAYS], fract(turn)), smoothstep(0.0, RAY_SHARE, share));
}

void fragment() {
	// Model space: the beam runs along +Y from -length / 2; q is the distance from the cone's tip.
	vec3 ray = back - eye;
	float t_back = length(ray);
	ray /= t_back;
	float tip = lens_radius / spread;
	vec2 o = eye.xz;
	float along = eye.y + beam_length * 0.5;
	float oq = along + tip;
	float k2 = spread * spread;
	float a = dot(ray.xz, ray.xz) - k2 * ray.y * ray.y;
	float b = dot(o, ray.xz) - k2 * oq * ray.y;
	float c = dot(o, o) - k2 * oq * oq;
	float t_in = 0.0;
	if (c > 0.0 || along < 0.0 || along > beam_length) {
		// Outside: enter through the side or an end cap, whichever comes last.
		float root = sqrt(max(b * b - a * c, 0.0));
		if (a > 0.0) { t_in = max(t_in, (-b - root) / a); }
		else if (ray.y > 0.0 && a < 0.0) { t_in = max(t_in, (-b - root) / a); }
		if (along < 0.0 && ray.y > 0.0) { t_in = max(t_in, -along / ray.y); }
		if (along > beam_length && ray.y < 0.0) { t_in = max(t_in, (beam_length - along) / ray.y); }
	}
	float depth = texture(depth_texture, SCREEN_UV).x;
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
	#else
	vec4 scene = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	#endif
	float t_scene = length(scene.xyz / scene.w);
	float t_out = min(t_back, t_scene);
	if (t_out <= t_in) { discard; }
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float width = (t_out - t_in) / float(STEPS);
	float light = 0.0;
	for (int i = 0; i < STEPS; i++) {
		vec3 p = eye + ray * (t_in + width * (float(i) + jitter));
		float y = p.y + beam_length * 0.5;
		float r = lens_radius + spread * y;
		float share = length(p.xz) / r;
		float edge = clamp(1.0 - share * share, 0.0, 1.0);
		float ends = reach_at(p.xz, share);
		// The same light spreads over a wider disc farther out.
		light += edge * edge * pow(lens_radius / r, 1.35) * (1.0 - smoothstep(ends - 3.0, ends + 1.0, y)) * (1.0 - smoothstep(beam_length * 0.55, beam_length, y));
	}
	// Haze throws most light onward, so a beam coming at the eye is the brightest.
	float phase = 0.55 + 1.6 * pow(clamp(-ray.y, 0.0, 1.0), 6.0);
	// Not physical: the far beam is the only warning there is, so it gains with distance.
	phase *= mix(1.0, 3.0, smoothstep(60.0, 300.0, t_in));
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// No high dynamic range or eye adaptation there, so the same light needs a stronger colour.
	phase *= 5.0;
	#endif
	ALBEDO = tint * light * width * brightness * strength * phase;
}
