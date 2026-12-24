shader_type spatial;
render_mode cull_disabled;
// Still, silty water over a bunker floor. Opacity follows the length of water the
// eye looks through, so a pit differs from ankle-deep water only by the faint
// floor that no longer shows. The surface mirrors what is on screen above it.
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear;
uniform sampler2D film_noise : repeat_enable, filter_linear_mipmap;
uniform vec3 silt : source_color = vec3(0.105, 0.108, 0.085);
uniform vec3 scum : source_color = vec3(0.20, 0.20, 0.165);
uniform float murk = 20.0;
const int STEPS = 28;
varying vec3 world_position;

vec3 view_position(vec2 uv, float depth, mat4 inverse_projection) {
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth * 2.0 - 1.0, 1.0);
#else
	vec4 point = inverse_projection * vec4(uv * 2.0 - 1.0, depth, 1.0);
#endif
	return point.xyz / point.w;
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 bed = view_position(SCREEN_UV, textureLod(depth_texture, SCREEN_UV, 0.0).r, INV_PROJECTION_MATRIX);
	float thickness = max(0.0, distance(bed, VERTEX));
	vec2 p = world_position.xz;
	float film = texture(film_noise, p * 0.11).r * 0.65 + texture(film_noise, p * 0.43 + 0.37).r * 0.35;
	float patches = smoothstep(0.50, 0.72, film);
	ALBEDO = mix(silt, scum, patches * 0.5);
	ROUGHNESS = mix(0.06, 0.35, patches);
	// Barely moving: a slow tilt keeps lamp reflections from looking painted on.
	vec2 sway = vec2(texture(film_noise, p * 0.23 + TIME * 0.006).r, texture(film_noise, p * 0.23 + 0.5 - TIME * 0.005).r) - 0.5;
	vec3 tilt = normalize(vec3(sway.x * 0.03, 1.0, sway.y * 0.03));
	NORMAL = normalize((VIEW_MATRIX * vec4(FRONT_FACING ? tilt : -tilt, 0.0)).xyz);

	vec3 view = normalize(VERTEX);
	vec3 ray = reflect(view, NORMAL);
	float reach = 0.06;
	float previous = 0.0;
	vec3 mirrored = vec3(0.0);
	for (int i = 0; i < STEPS && FRONT_FACING; i++) {
		vec3 at = VERTEX + ray * reach;
		vec4 clip = PROJECTION_MATRIX * vec4(at, 1.0);
		vec2 uv = clip.xy / clip.w * 0.5 + 0.5;
		if (clip.w <= 0.0 || any(lessThan(uv, vec2(0.0))) || any(greaterThan(uv, vec2(1.0)))) break;
		float gap = view_position(uv, textureLod(depth_texture, uv, 0.0).r, INV_PROJECTION_MATRIX).z - at.z;
		if (gap > 0.0 && gap < (reach - previous) * 1.5 + 0.1) {
			for (int j = 0; j < 5; j++) {
				float middle = (previous + reach) * 0.5;
				vec3 probe = VERTEX + ray * middle;
				vec4 projected = PROJECTION_MATRIX * vec4(probe, 1.0);
				uv = projected.xy / projected.w * 0.5 + 0.5;
				if (view_position(uv, textureLod(depth_texture, uv, 0.0).r, INV_PROJECTION_MATRIX).z > probe.z) reach = middle;
				else previous = middle;
			}
			vec2 rim = smoothstep(vec2(0.0), vec2(0.08), uv) * smoothstep(vec2(0.0), vec2(0.08), 1.0 - uv);
			mirrored = textureLod(screen_texture, uv, 0.0).rgb * rim.x * rim.y;
			break;
		}
		previous = reach;
		reach *= 1.2;
	}
	float grazing = pow(1.0 - clamp(dot(-view, NORMAL), 0.0, 1.0), 4.0);
	EMISSION = mirrored * mix(0.06, 0.85, grazing) * (1.0 - patches * 0.6);
	ALPHA = clamp(1.0 - exp(-thickness * murk) + patches * 0.15 + grazing * 0.3, 0.0, 1.0);
}
