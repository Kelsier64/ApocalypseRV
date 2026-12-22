shader_type spatial;
// The machine wall's small tubes. UV covers one tube, UV2.x is its number.
// Every tube shows a dispatcher's pulse. All are flat but one, until the supervisor speaks.

uniform vec3 ink : source_color = vec3(0.62, 0.91, 0.78);
uniform float clock = 0.0;
uniform float pulse_at = 0.0; // Your heartbeats so far.
uniform int count = 25;
uniform int yours = 16;
uniform int lit = 25; // Tubes awake, with yours the last to wake.
uniform int dead = 0; // Bits of tubes that never light.
uniform int missing = 0; // Bits of tubes pulled out of their sockets.
uniform bool speaking = false;
uniform float levels[24]; // The last second of the voice, newest last.

const float THICK = 0.030;

varying flat int number;

void vertex() {
	number = int(UV2.x + 0.5);
}

float pulse(float at) {
	float p = fract(at) * 78.0;
	float rise = max(0.0, 1.0 - abs(p - 33.0) / 3.5) - 0.66 * max(0.0, 1.0 - abs(p - 39.5) / 3.5);
	return rise * 0.34 + 0.07 * sin(clamp((p - 50.0) / 13.0, 0.0, 1.0) * PI);
}

float trace(float x) {
	if (speaking) {
		float at = clamp(x, 0.0, 1.0) * 23.0;
		int from = min(int(at), 22);
		float level = mix(levels[from], levels[from + 1], at - float(from));
		float t = clock - (1.0 - x) * 1.1;
		return 0.22 * level * sin(t * 71.0) * (0.55 + 0.45 * sin(t * 23.7 + float(number)));
	}
	return number == yours ? pulse(pulse_at - (1.0 - x) * 2.3) : 0.0;
}

void fragment() {
	if (((missing >> number) & 1) == 1) discard;
	ALBEDO = vec3(0.006, 0.013, 0.010);
	ROUGHNESS = 0.34;
	SPECULAR = 0.12;
	int turn = number == yours ? count - 1 : number - int(number > yours);
	if (turn < lit && ((dead >> number) & 1) == 0) {
		float slope = (trace(UV.x + 0.006) - trace(UV.x - 0.006)) / 0.012 * 0.75;
		float off = abs(0.5 - UV.y - trace(UV.x)) / sqrt(1.0 + slope * slope);
		float blur = fwidth(UV.y) * 0.75;
		float line = 1.0 - smoothstep(THICK - blur, THICK + blur, off);
		line *= step(abs(UV.x - 0.5), 0.42);
		float mine = number == yours && !speaking ? 1.5 : (speaking ? 0.55 : 0.62);
		vec2 edge = abs(UV - 0.5) * 2.0;
		EMISSION = ink * (line * mine + 0.022 * (1.0 - 0.6 * dot(edge, edge) * 0.5));
	}
}
