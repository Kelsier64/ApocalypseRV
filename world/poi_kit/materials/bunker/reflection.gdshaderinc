uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
const int REFLECTION_STEPS = 40;

vec3 view_position(vec2 uv, float depth, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
#else
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	return point.xyz / point.w;
}

// What a view-space ray from a level water surface meets on screen. Black when it meets nothing.
// softness blurs the picture with the distance the ray travels: sharp where a leg
// stands in the water, smeared by the time it reaches the far wall.
vec3 trace_reflection(vec3 origin, vec3 ray, float softness, float surface_height, mat4 projection, mat4 inverse_projection, mat4 inverse_view) {
	float reach = 0.06;
	float previous = 0.0;
	for (int i = 0; i < REFLECTION_STEPS; i++) {
		vec3 at = origin + ray * reach;
		vec4 clip = projection * vec4(at, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (clip.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) break;
		float gap = view_position(uv, textureLod(depth_texture, uv, 0.0).r, inverse_projection).z - at.z;
		if (gap > 0.0 && gap < (reach - previous) * 1.5 + 0.1) {
			float far = reach;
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
			// The ray only passed behind this. Keep looking past it.
			if (abs(hit.z - (origin + ray * reach).z) > 0.05 + reach * 0.03) {
				previous = far;
				reach = far * 1.15;
				continue;
			}
			vec2 rim = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			// Width of the blurred cone at the hit, in pixels.
			float cone = softness * reach * projection[1][1] * 0.5 * float(textureSize(screen_texture, 0).y) / max(-hit.z, 0.1);
			return textureLod(screen_texture, uv, clamp(log2(max(cone, 1.0)), 0.0, 5.0)).rgb * rim.x * rim.y;
		}
		previous = reach;
		reach *= 1.15;
	}
	return vec3(0.0);
}
