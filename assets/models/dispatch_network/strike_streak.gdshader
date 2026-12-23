shader_type spatial;
render_mode skip_vertex_transform, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, specular_disabled, diffuse_lambert_wrap;
// What a falling round leaves in the air: the fire of its motor, embers and lit smoke. The strip covers
// the whole path, Y from the target up, and turns about it to face the eye. Each point ages from the
// moment the round passed it.
uniform sampler2D turbulence : repeat_enable, filter_linear_mipmap;
uniform vec3 smoke_color : source_color = vec3(0.30, 0.28, 0.26);
uniform float time = 0.0; // Seconds after the hit, negative before it.
uniform float speed = 330.0;
uniform float path = 139.0;
uniform float linger = 3.0;
const float TAIL = 2.3; // Metres from the nose to the nozzle.
const float CORE = 0.30; // Half width of the fire in metres.
const float THIN = 0.0022; // Smallest half width of the fire per metre of distance, so it never drops below a pixel.
varying float height;
varying float reach;
varying float core;

void vertex() {
	vec3 along = normalize(MODEL_MATRIX[1].xyz);
	vec3 middle = MODEL_MATRIX[3].xyz + MODEL_MATRIX[1].xyz * VERTEX.y;
	vec3 eye = CAMERA_POSITION_WORLD - middle;
	vec3 side = normalize(cross(along, eye));
	height = (VERTEX.y + 0.5) * length(MODEL_MATRIX[1].xyz);
	float lived = max(time + (height - TAIL) / speed, 0.0);
	core = max(CORE, length(eye) * THIN);
	reach = max(core * 3.5, 0.6 + 1.5 * (1.0 - exp(-lived * 1.6)));
	VERTEX = (VIEW_MATRIX * vec4(middle + side * VERTEX.x * 2.0 * reach, 1.0)).xyz;
	NORMAL = normalize((VIEW_MATRIX * vec4(normalize(eye) + vec3(0.0, 1.0, 0.0), 0.0)).xyz);
}

void fragment() {
	float lived = time + (height - TAIL) / speed;
	if (lived < 0.0) discard;
	float mouth = mix(0.55, 1.0, smoothstep(0.0, 5.0, lived * speed));
	float across = abs(UV.x * 2.0 - 1.0);
	float off = across * reach / (core * mouth);
	float top = 1.0 - smoothstep(0.75, 1.0, height / path);
	float broad = texture(turbulence, vec2(UV.x * 0.35, height * 0.045 - lived * 0.03)).r;
	float detail = texture(turbulence, vec2(UV.x * 0.8 + 0.4, height * 0.13 + lived * 0.05)).r;
	// White hot behind the round, then an orange thread that breaks up.
	float fire = exp(-lived * 11.0);
	float ember = exp(-lived * 2.4) * mix(1.0, smoothstep(0.30, 0.62, detail), smoothstep(0.05, 0.6, lived));
	float thread = exp(-off * off * 1.6);
	float halo = exp(-off * 1.3) * (1.0 - smoothstep(0.7, 1.0, across));
	vec3 glow = thread * (fire * vec3(5.0, 3.0, 1.2) + ember * vec3(1.5, 0.42, 0.07));
	glow += halo * (fire * vec3(1.1, 0.42, 0.10) + ember * vec3(0.20, 0.05, 0.008));
	float fade = 1.0 - smoothstep(0.35, 1.0, lived / linger);
	float body = 1.0 - smoothstep(0.35, 0.95, across + (broad - 0.5) * 0.7);
	float smoke = body * mix(0.45, 1.0, smoothstep(0.25, 0.7, detail)) * fade * 0.8;
	float lit = clamp(max(thread, halo * 0.6) * (fire + ember), 0.0, 1.0);
	ALPHA = max(smoke, lit) * top;
	ALBEDO = smoke_color;
	EMISSION = glow / max(max(smoke, lit), 0.05);
}
