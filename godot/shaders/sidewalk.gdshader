shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

// Concrete paver sidewalk with granite curbs on both edges (UV.x across 0..1, UV.y = metres * 0.1)
uniform float width_m = 3.2;
uniform vec3 paver_a : source_color = vec3(0.64, 0.63, 0.61);
uniform vec3 paver_b : source_color = vec3(0.70, 0.68, 0.65);
uniform vec3 curb_col : source_color = vec3(0.78, 0.78, 0.77);

varying vec3 v_world;
global uniform vec2 cloud_offset;
global uniform float cloud_shadow;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1, 0)), f.x), mix(hash21(i + vec2(0, 1)), hash21(i + vec2(1, 1)), f.x), f.y);
}

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float across = UV.x * width_m;
	float along = UV.y * 10.0;
	float cam_d = length(CAMERA_POSITION_WORLD - v_world);
	float detail = smoothstep(260.0, 50.0, cam_d);

	// 0.6 x 0.6 m pavers, staggered rows
	vec2 tp = vec2(along / 0.6, across / 0.6);
	tp.x += step(1.0, mod(floor(tp.y), 2.0)) * 0.5;
	vec2 cell = floor(tp);
	vec2 f = fract(tp);
	float joint = 1.0 - smoothstep(0.0, 0.05, min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y)));
	float h = hash21(cell);
	vec3 col = mix(paver_a, paver_b, h);
	col *= 1.0 - joint * 0.28 * detail;
	// grime toward the lot edge & stains
	col *= 0.92 + 0.08 * hash21(floor(v_world.xz * 2.0)) * detail;

	// Granite curbs (0.28 m) on both edges
	float curb = step(across, 0.28) + step(width_m - 0.22, across);
	col = mix(col, curb_col, clamp(curb, 0.0, 1.0));
	// shadow line where curb meets pavers
	float cl = smoothstep(0.24, 0.30, across) * (1.0 - smoothstep(0.30, 0.42, across));
	col *= 1.0 - cl * 0.18 * detail;

	vec2 cp = v_world.xz * 0.0016 + cloud_offset;
	float cm = smoothstep(0.52, 0.78, vnoise(cp) * 0.6 + vnoise(cp * 2.3) * 0.3 + vnoise(cp * 5.1) * 0.1);
	col *= 1.0 - cm * cloud_shadow;
	ALBEDO = col;
	ROUGHNESS = mix(0.86, 0.7, curb);
	SPECULAR = 0.35;
}
