uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
const int REFLECTION_STEPS = 28;

vec3 view_position(vec2 uv, float depth, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
#else
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	return point.xyz / point.w;
}

// What a view-space ray from a level water surface meets on screen. Black when it meets nothing.
vec3 trace_reflection(vec3 origin, vec3 ray, float surface_height, mat4 projection, mat4 inverse_projection, mat4 inverse_view) {
	float reach = 0.06;
	float previous = 0.0;
	for (int i = 0; i < REFLECTION_STEPS; i++) {
		vec3 at = origin + ray * reach;
		vec4 clip = projection * vec4(at, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (clip.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) break;
		float gap = view_position(uv, textureLod(depth_texture, uv, 0.0).r, inverse_projection).z - at.z;
		if (gap > 0.0 && gap < (reach - previous) * 1.5 + 0.1) {
			for (int j = 0; j < 5; j++) {
				float middle = (previous + reach) * 0.5;
				vec3 probe = origin + ray * middle;
				vec4 projected = projection * vec4(probe, 1.0);
				uv = projected.xy / projected.w * 0.5 + 0.5;
				if (view_position(uv, textureLod(depth_texture, uv, 0.0).r, inverse_projection).z > probe.z) reach = middle;
				else previous = middle;
			}
			// At a silhouette, the last search sample can land on the bed
			// even for an upward ray. Check the same texel we read colour from.
			vec3 hit = view_position(uv, textureLod(depth_texture, uv, 0.0).r, inverse_projection);
			if ((inverse_view * vec4(hit, 1.0)).y <= surface_height) break;
			vec2 rim = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			return textureLod(screen_texture, uv, 0.0).rgb * rim.x * rim.y;
		}
		previous = reach;
		reach *= 1.2;
	}
	return vec3(0.0);
}
