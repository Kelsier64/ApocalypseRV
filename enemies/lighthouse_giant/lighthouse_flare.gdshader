shader_type spatial;
// Glare around the lens. It keeps a smallest size on screen, so the lamp reads as a
// point of light from far away, and flares up when the beam turns to the eye.
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, fog_disabled, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.84, 0.92, 1.0);
uniform float strength = 1.0;
uniform float size = 3.4;
uniform float far_share = 0.012;
varying float facing;

void vertex() {
	// In view space the eye is the origin. CAMERA_POSITION_WORLD is negated in the
	// double-precision engine build.
	vec3 centre = MODELVIEW_MATRIX[3].xyz;
	float distance_to_eye = length(centre);
	vec3 to_eye = -centre;
	facing = dot(-normalize(MODELVIEW_MATRIX[2].xyz), to_eye / distance_to_eye);
	float glare = smoothstep(0.96, 1.0, facing);
	float scale = max(size, distance_to_eye * far_share) * (1.0 + 2.6 * glare);
	// Step toward the eye so the lamp's own rim does not cut the glow.
	vec4 view = vec4(centre + to_eye / distance_to_eye * min(1.0, distance_to_eye * 0.3), 1.0);
	view.xy += VERTEX.xy * 2.0 * scale;
	POSITION = PROJECTION_MATRIX * view;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float glow = pow(clamp(1.0 - r, 0.0, 1.0), 3.0);
	float core = smoothstep(0.16, 0.0, r) * 1.5;
	float streak = pow(clamp(1.0 - abs(p.x), 0.0, 1.0), 4.0) * smoothstep(0.03, 0.0, abs(p.y)) * 0.5;
	float seen = 0.05 + 0.5 * smoothstep(0.0, 0.7, facing) + 2.4 * smoothstep(0.96, 1.0, facing);
	#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	seen *= 3.0;
	#endif
	ALBEDO = tint * strength * seen * smoothstep(-0.25, 0.1, facing) * (glow * 0.6 + core + streak * smoothstep(0.9, 1.0, facing));
}
