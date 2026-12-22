shader_type spatial;
render_mode depth_draw_never;
// Paint walked off a floor along a path, on a flat mesh just above it. Positions are the mesh's own X and Z.

uniform vec2 path[8];
uniform int points = 0;
uniform float width = 0.30;
uniform vec4 bare : source_color = vec4(0.60, 0.56, 0.48, 0.9);
uniform vec2 stand = vec2(0.0); // Middle of the two hollows worn by standing.
uniform float hollows = 0.0; // 1 shows them.

varying vec2 at;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0)), f.x), f.y);
}

float grain(vec2 p) {
	return noise(p) * 0.5 + noise(p * 2.3 + 11.0) * 0.3 + noise(p * 5.1 + 5.0) * 0.2;
}

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	float near = 9.0;
	for (int i = 0; i + 1 < points; i++) {
		vec2 way = path[i + 1] - path[i];
		near = min(near, distance(at, path[i] + way * clamp(dot(at - path[i], way) / dot(way, way), 0.0, 1.0)));
	}
	float rough = grain(at * 7.0);
	float worn = 1.0 - smoothstep(0.35, 1.25, near / width + (rough - 0.5) * 1.1);
	vec3 tone = bare.rgb * (0.75 + 0.5 * grain(at * 23.0));
	float alpha = worn * bare.a;
	for (float side = -1.0; side < 2.0; side += 2.0) {
		vec2 foot = at - stand - vec2(side * 0.105, 0.0);
		float turned = side * 0.16;
		foot = mat2(vec2(cos(turned), sin(turned)), vec2(-sin(turned), cos(turned))) * foot;
		// Narrower at the heel, which is nearer the room.
		float reach = length(foot / vec2(mix(0.052, 0.040, smoothstep(-0.08, 0.10, foot.y)), 0.150)) + (rough - 0.5) * 0.5;
		float rim = (1.0 - smoothstep(0.9, 2.0, reach)) * hollows;
		float hollow = (1.0 - smoothstep(0.72, 1.05, reach)) * hollows;
		tone = mix(tone, bare.rgb * 1.1, rim * (1.0 - hollow));
		tone = mix(tone, vec3(0.022, 0.020, 0.017), hollow);
		alpha = max(alpha, max(rim * 0.8, hollow * 0.95));
	}
	ALBEDO = tone;
	ALPHA = alpha;
	ROUGHNESS = 0.92;
}
