shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

// Vehicles / pedestrians / boats: COLOR.a selects the surface part, INSTANCE_CUSTOM carries the paint colour.
global uniform float city_night;

varying vec4 v_col;
varying vec3 v_paint;

void vertex() {
	v_col = COLOR;
	v_paint = INSTANCE_CUSTOM.rgb;
}

void fragment() {
	float part = v_col.a;
	if (part > 0.9) {
		ALBEDO = v_paint;
		ROUGHNESS = 0.28;
		METALLIC = 0.45;
		SPECULAR = 0.7;
	} else if (part > 0.7) {
		ALBEDO = vec3(0.04, 0.06, 0.09);
		ROUGHNESS = 0.05;
		METALLIC = 0.6;
		SPECULAR = 0.9;
	} else if (part > 0.5) {
		ALBEDO = vec3(0.95, 0.95, 0.88);
		ROUGHNESS = 0.1;
		EMISSION = vec3(1.0, 0.95, 0.80) * (0.15 + city_night * 4.0);
	} else if (part > 0.3) {
		ALBEDO = vec3(0.7, 0.06, 0.05);
		ROUGHNESS = 0.2;
		EMISSION = vec3(1.0, 0.08, 0.05) * (0.25 + city_night * 2.2);
	} else {
		ALBEDO = v_col.rgb;
		ROUGHNESS = 0.8;
		METALLIC = 0.05;
	}
}
