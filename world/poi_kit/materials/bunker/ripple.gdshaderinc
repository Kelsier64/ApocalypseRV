// A short steep front followed by lower, closer ripples. The z component
// displaces the mesh in metres. xy is its slope for smooth specular lighting.
vec3 packet(vec2 delta, float radius, float width, float amplitude) {
	float d = length(delta);
	float t = (d - radius) / width;
	if (t < -4.0 || t > 1.0) return vec3(0.0);
	float decay = t > 0.0 ? 3.8 : 0.34;
	float envelope = exp(-t * t * decay);
	float phase = t * (3.0 - t * 0.32);
	float h = cos(phase) * amplitude * envelope;
	float slope = -sin(phase) * (3.0 - t * 0.64) * amplitude * envelope - h * t * 2.0 * decay;
	return vec3(delta * slope / (max(d, 0.04) * width), h);
}

// Rings from one falling drop. landed holds plan position, arrival time and strength.
vec3 drip_ring(vec2 plan, vec4 landed, float clock) {
	const float LIFE = 2.6;
	float age = clock - landed.z;
	if (landed.w <= 0.0 || age < 0.0 || age > LIFE) return vec3(0.0);
	return packet(plan - landed.xy, 0.015 + age * 0.58, 0.042 + age * 0.05,
		landed.w * 0.0085 * (1.0 - smoothstep(0.0, LIFE, age)) / (1.0 + age * 1.3));
}
