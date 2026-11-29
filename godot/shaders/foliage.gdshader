shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Instanced tree foliage: organic noise-displaced canopy, wind sway, clump AO and leafy translucency.
// Per-instance tint arrives through COLOR (MultiMesh use_colors).

uniform float displace = 0.55;
uniform float sway = 0.12;
uniform float brightness = 1.0;
uniform vec3 base_tint : source_color = vec3(1.0, 1.0, 1.0);
uniform bool use_instance_color = true;
uniform bool evergreen = false;
global uniform vec4 season;   // x blossom, y autumn, z snow cover, w winter dormancy

varying vec3 v_world_pos;
varying float v_up;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise3(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i);
	float n100 = hash31(i + vec3(1, 0, 0));
	float n010 = hash31(i + vec3(0, 1, 0));
	float n110 = hash31(i + vec3(1, 1, 0));
	float n001 = hash31(i + vec3(0, 0, 1));
	float n101 = hash31(i + vec3(1, 0, 1));
	float n011 = hash31(i + vec3(0, 1, 1));
	float n111 = hash31(i + vec3(1, 1, 1));
	return mix(mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y), f.z);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float n = noise3(wp * 0.55) * 0.65 + noise3(wp * 1.4) * 0.35;
	VERTEX += NORMAL * (n - 0.5) * displace * 2.0;
	float ph = TIME * 1.25 + wp.x * 0.045 + wp.z * 0.037;
	float s = sin(ph) * 0.6 + sin(ph * 2.3 + 1.7) * 0.4;
	vec3 local_sway = vec3(s, 0.0, s * 0.6) * sway * max(VERTEX.y + 1.5, 0.0);
	VERTEX += (inverse(mat3(MODEL_MATRIX)) * local_sway) * 0.35;
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_up = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz).y;
}

void fragment() {
	vec3 base = use_instance_color ? COLOR.rgb : vec3(1.0);
	base *= base_tint;
	float clump = noise3(v_world_pos * 1.1) * 0.6 + noise3(v_world_pos * 3.3) * 0.4;
	float ao = mix(0.52, 1.0, clamp(v_up * 0.5 + 0.5, 0.0, 1.0));
	vec3 col = base * ao * (0.62 + 0.50 * clump) * brightness;
	// sunlit tips slightly yellower
	col = mix(col, col * vec3(1.18, 1.14, 0.80), smoothstep(0.55, 0.9, clump) * clamp(v_up, 0.0, 1.0) * 0.6);
	// Seasons: cherry blossom, maple/ginkgo autumn colours, bare winter crowns and snow on top
	float th = hash31(floor(v_world_pos / 7.0) + 0.37);
	if (!evergreen) {
		vec3 fall = th < 0.3 ? vec3(0.70, 0.14, 0.06) : (th < 0.55 ? vec3(0.86, 0.44, 0.08) : (th < 0.85 ? vec3(0.92, 0.76, 0.14) : vec3(0.48, 0.30, 0.12)));
		col = mix(col, fall * (0.7 + 0.5 * clump), season.y * 0.85);
		col = mix(col, vec3(0.98, 0.68, 0.80) * (0.85 + 0.25 * clump), season.x * step(th, 0.38) * 0.95);
		col = mix(col, vec3(0.30, 0.25, 0.20) * (0.7 + 0.5 * clump), season.w * 0.7);
	} else {
		col *= 1.0 - season.w * 0.15;
	}
	col = mix(col, vec3(0.93, 0.95, 0.98), season.z * smoothstep(0.25, 0.8, v_up) * 0.85);
	ALBEDO = col;
	ROUGHNESS = 0.88;
	SPECULAR = 0.25;
	BACKLIGHT = col * 0.30;
}
