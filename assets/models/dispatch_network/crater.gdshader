shader_type spatial;
// The torn ring around a strike and the hole inside it. The terrain is never dug: within `mouth` metres
// the view ray is followed down into a bowl that exists only here.
uniform float mouth = 1.95;
uniform float depth = 0.75;
uniform float reach = 3.7;
uniform float floor_height = 0.03;
uniform float char_amount : hint_range(0, 1) = 1.0;
uniform vec3 soil = vec3(0.15, 0.10, 0.063);
uniform vec3 cover = vec3(0.084, 0.083, 0.078); // The surface that was broken up.
uniform sampler2D ground_texture : repeat_enable, filter_linear_mipmap;
varying vec3 local;
varying vec3 eye;
varying vec3 facing;

void vertex() {
	local = VERTEX;
	facing = NORMAL;
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
}

float grain_at(vec2 p) {
	return dot(texture(ground_texture, p).rgb, vec3(0.333));
}

void fragment() {
	vec3 at = local;
	vec3 normal = normalize(facing);
	float lump = grain_at(local.xz * 0.21);
	float edge = mouth * 1.13;
	float out_from = length(local.xz);
	float curve = depth / (edge * edge);
	float over = local.y - floor_height + depth - curve * out_from * out_from; // Height over the bowl.
	float sunk = 0.0;
	if (out_from < edge && over > 0.0) {
		vec3 ray = normalize(local - eye);
		float a = -curve * dot(ray.xz, ray.xz);
		float b = ray.y - 2.0 * curve * dot(local.xz, ray.xz);
		float c = over;
		float far = a > -0.0001 ? -c / min(b, -0.001) : (-b - sqrt(max(b * b - 4.0 * a * c, 0.0))) / (2.0 * a);
		at = local + ray * max(far, 0.0);
		sunk = clamp((floor_height - at.y) / depth, 0.0, 1.0);
		float rough = grain_at(at.xz * 0.55 + 0.3) - grain_at(at.xz * 0.55 + 0.34);
		vec3 wall = normalize(vec3(-2.0 * curve * at.x + rough * 2.5, 1.0, -2.0 * curve * at.z - rough * 2.5));
		normal = normalize(mix(normal, wall, smoothstep(0.0, 0.12, sunk)));
	}
	float grain = grain_at(at.xz * 0.62);
	float fine = grain_at(at.xz * 1.9 + at.y);
	float from_middle = length(at.xz) / reach;
	// A ragged hem instead of a cut plate.
	if (from_middle > 0.76 + 1.3 * (0.36 - grain) * (0.5 + lump)) discard;
	vec3 ground = soil * mix(0.55, 1.4, smoothstep(0.10, 0.40, grain)) * mix(0.75, 1.2, smoothstep(0.08, 0.42, fine));
	// Crumbs of the old surface lie on the outer slope.
	float crumbs = smoothstep(0.24, 0.32, grain + 0.10 * fine) * smoothstep(0.50, 0.85, from_middle);
	ground = mix(ground, cover * mix(0.6, 1.4, fine * 2.2), crumbs * 0.8);
	float burnt = char_amount * (1.0 - smoothstep(0.55, 1.25, from_middle + (lump - 0.25) * 1.3));
	ground = mix(ground, vec3(0.013, 0.012, 0.011) * (0.6 + 2.4 * fine), burnt * 0.9);
	ALBEDO = ground * mix(1.0, 0.42, sunk);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(normal, 0.0)).xyz);
	AO = 1.0 - 0.6 * sunk;
	ROUGHNESS = 0.98;
	SPECULAR = 0.04;
}
