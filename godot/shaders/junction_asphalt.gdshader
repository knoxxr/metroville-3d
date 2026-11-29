shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 asphalt_base : source_color = vec3(0.125, 0.128, 0.136);
uniform float congestion_tint = 0.0;
global uniform float city_night;

varying vec3 v_world_pos;
varying vec3 v_world_n;

float hash21(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 31.7);
	return fract(p.x * p.y);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_n = (MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz;
}

void fragment() {
	// World-space micro asphalt grain matching road_pbr.gdshader seamlessly (zero UV distortion on junctions!)
	float near_g = smoothstep(120.0, 15.0, length(CAMERA_POSITION_WORLD - v_world_pos));
	float grain = (vnoise(v_world_pos.xz * 5.0) - 0.5) * 0.045 + (vnoise(v_world_pos.xz * 21.0) - 0.5) * 0.04 * near_g;
	float macro = (vnoise(v_world_pos.xz * 0.15) - 0.5) * 0.03;
	// tyre polish in the middle of the box junction
	float wear = (vnoise(v_world_pos.xz * 0.6) - 0.5) * 0.03;
	vec3 col = asphalt_base + vec3(grain + macro + wear);

	if (congestion_tint > 0.01) {
		vec3 heat = mix(vec3(0.14, 0.80, 0.36), vec3(0.96, 0.24, 0.22), clamp(congestion_tint, 0.0, 1.0));
		col = mix(col, heat, 0.58);
	}

	ALBEDO = col;
	// Flat pad top: always light it as an upward-facing surface (double-sided cap winding differs per renderer)
	if (abs(v_world_n.y) > 0.5) {
		NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	}
	EMISSION = vec3(1.0, 0.72, 0.42) * city_night * 0.09;
	ROUGHNESS = 0.74 + grain * 1.2;
	METALLIC = 0.04;
}
