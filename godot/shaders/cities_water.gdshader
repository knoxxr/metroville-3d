shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Opaque water so screen-space reflections mirror the skyline and bridges cast shadows on it.

uniform vec3 shallow_color : source_color = vec3(0.13, 0.42, 0.46);
uniform vec3 deep_color : source_color = vec3(0.03, 0.13, 0.22);
uniform vec3 shore_color : source_color = vec3(0.42, 0.50, 0.40);
uniform vec3 sky_reflect_color : source_color = vec3(0.46, 0.68, 0.88);
uniform vec3 foam_color : source_color = vec3(0.90, 0.95, 0.98);
uniform float wave_speed = 0.6;
uniform sampler2D ripple_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D swell_tex : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
global uniform vec2 cloud_offset;
global uniform float cloud_shadow;
global uniform float low_gfx;

varying vec3 v_world_pos;
varying float v_depth;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

float wave_h(vec2 xz, float t) {
	vec2 p = xz * 0.11;
	float w = sin(p.x * 1.3 + p.y * 0.8 - t * 1.6) * 0.30;
	w += cos(p.x * 2.6 - p.y * 1.9 - t * 1.2) * 0.20;
	w += (vnoise(p * 2.3 + vec2(t * 0.42, -t * 0.30)) - 0.5) * 0.65;
	w += (vnoise(p * 6.1 + vec2(-t * 0.65, t * 0.48)) - 0.5) * 0.32;
	w += (vnoise(p * 14.0 + vec2(t * 0.9, t * 0.7)) - 0.5) * 0.12;
	return w;
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_depth = COLOR.r;
}

void fragment() {
	if (v_depth <= 0.004) {
		discard;
	}
	if (low_gfx > 0.5) {
		float depth_t = smoothstep(0.03, 0.75, v_depth);
		vec3 body = mix(shallow_color, deep_color, depth_t);
		body = mix(shore_color, body, smoothstep(0.0, 0.10, v_depth));
		vec3 view_dir_w = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		float fresnel = 0.04 + 0.50 * pow(1.0 - clamp(view_dir_w.y, 0.0, 1.0), 3.0);
		ALBEDO = mix(body, sky_reflect_color * 0.95, fresnel);
		ROUGHNESS = 0.28;
		METALLIC = 0.0;
		SPECULAR = 0.25;
	} else {
		float t = TIME * wave_speed;
		float cam_d = length(CAMERA_POSITION_WORLD - v_world_pos);
		// Two scrolling engine-generated normal maps (ripples + swell) at different scales/directions
		vec2 xz = v_world_pos.xz;
		vec3 n1 = texture(ripple_tex, xz * 0.045 + vec2(t * 0.020, t * 0.012)).rgb * 2.0 - 1.0;
		vec3 n2 = texture(ripple_tex, xz * 0.071 - vec2(t * 0.014, -t * 0.019)).rgb * 2.0 - 1.0;
		vec3 n3 = texture(swell_tex, xz * 0.008 + vec2(-t * 0.004, t * 0.006)).rgb * 2.0 - 1.0;
		float amp = mix(1.0, 0.35, smoothstep(80.0, 1400.0, cam_d));
		vec2 slope = (n1.xy + n2.xy) * 0.5 * amp + n3.xy * 0.8;
		vec3 world_n = normalize(vec3(slope.x * 0.55, 1.0, slope.y * 0.55));
		float hc = (n1.x + n2.y) * 0.5;

		float depth_t = smoothstep(0.03, 0.75, v_depth);
		vec3 body = mix(shallow_color, deep_color, depth_t);
		body = mix(shore_color, body, smoothstep(0.0, 0.10, v_depth));

		vec3 view_dir_w = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		vec3 refl_dir = reflect(-view_dir_w, world_n);
		float ndotv = clamp(dot(world_n, view_dir_w), 0.0, 1.0);
		float fresnel = 0.02 + 0.98 * pow(1.0 - ndotv, 5.0);

		vec2 cuv = refl_dir.xz / max(refl_dir.y + 0.22, 0.12) * 1.1 + vec2(TIME * 0.006, 0.0);
		float cloud = smoothstep(0.52, 0.82, vnoise(cuv * 1.6) * 0.65 + vnoise(cuv * 3.9) * 0.35);
		vec3 sky_refl = mix(sky_reflect_color * 0.75, sky_reflect_color * 1.1, clamp(refl_dir.y * 1.4, 0.0, 1.0));
		sky_refl = mix(sky_refl, vec3(0.94, 0.96, 1.0), cloud * 0.30);

		vec3 col = mix(body, sky_refl, clamp(fresnel * 0.55, 0.0, 0.6));

		float foam_noise = vnoise(v_world_pos.xz * 0.42 + vec2(t * 0.8, -t * 0.5)) * 0.6 + vnoise(v_world_pos.xz * 1.3 - t) * 0.4;
		float shore = 1.0 - smoothstep(0.005, 0.11, v_depth);
		float foam = smoothstep(0.38, 0.85, shore * (0.55 + foam_noise * 0.75));
		col = mix(col, foam_color, foam * 0.62);

		// Drifting cumulus shadows
		vec2 cp = v_world_pos.xz * 0.0016 + cloud_offset;
		float cm = smoothstep(0.52, 0.78, vnoise(cp) * 0.6 + vnoise(cp * 2.3) * 0.3 + vnoise(cp * 5.1) * 0.1);
		col *= 1.0 - cm * cloud_shadow * 0.7;

		ALBEDO = col;
		ROUGHNESS = mix(0.03, 0.5, foam);
		METALLIC = 0.0;
		SPECULAR = mix(0.75, 0.3, foam);
		NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
	}
}
