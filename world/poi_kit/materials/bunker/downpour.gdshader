shader_type spatial;
render_mode depth_draw_never, cull_disabled;
// Drops that fall through a ceiling and burst into beads where they land. Each instance
// stands on its landing point. Custom data: phase, pause after the splash, fall height, variation.
uniform float clock = 0.0;
uniform vec4 wet : source_color = vec4(0.70, 0.75, 0.72, 0.62);
const float GRAVITY = 9.8;
const float SPLASH_SECONDS = 0.2;
const float SCATTER = 0.09;
varying float fade;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	float height = INSTANCE_CUSTOM.z;
	float fall = sqrt(2.0 * height / GRAVITY);
	float cycle = fall + max(INSTANCE_CUSTOM.y, SPLASH_SECONDS);
	float run = clock / cycle + INSTANCE_CUSTOM.x;
	float turn = floor(run);
	float age = fract(run) * cycle;
	// Every drop of a stream falls a little beside the last one and has its own size.
	vec2 seed = vec2(turn, INSTANCE_CUSTOM.w * 91.0);
	vec2 aside = (vec2(hash(seed), hash(seed + 17.0)) - 0.5) * 2.0 * SCATTER;
	float bulk = mix(0.7, 1.35, hash(seed + 5.0));
	vec3 at = vec3(aside.x, 0.0, aside.y);
	vec3 size = vec3(0.0);
	fade = 1.0;
	if (UV.x < 0.5) {
		if (age < fall) {
			at.y = height - 0.5 * GRAVITY * age * age;
			// Fast water draws out into a streak.
			size = vec3(0.006, 0.012 + GRAVITY * age * 0.012, 0.006) * bulk;
		}
	} else {
		float since = age - fall;
		if (since > 0.0 && since < SPLASH_SECONDS) {
			float flown = since / SPLASH_SECONDS;
			at.xz += UV2 * flown * mix(0.05, 0.13, hash(seed + UV.x));
			at.y += 1.7 * GRAVITY * 0.5 * since * (SPLASH_SECONDS - since) + 0.004;
			size = vec3(0.010, 0.013, 0.010) * bulk * (1.0 - flown * 0.55);
			fade = 1.0 - flown * flown;
		}
	}
	VERTEX = at + VERTEX * size;
}

void fragment() {
	ALBEDO = wet.rgb;
	ROUGHNESS = 0.16;
	SPECULAR = 0.7;
	ALPHA = wet.a * fade;
}
