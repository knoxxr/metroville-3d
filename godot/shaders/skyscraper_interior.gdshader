shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

uniform vec3 facade_color : source_color = vec3(0.84, 0.88, 0.92);
uniform vec3 glass_tint : source_color = vec3(0.32, 0.55, 0.78);
uniform vec3 night_glow_color : source_color = vec3(1.0, 0.84, 0.54);
uniform float floors_per_meter = 0.28;
uniform float windows_per_meter = 0.25;
uniform float mullion_width = 0.14;
uniform float night_factor = 0.0;
uniform float punched = 0.0;   // 1 = residential punched windows with sills, 0 = curtain wall

// Per-building variation is baked into vertex COLOR (works on Forward+ and GL Compatibility):
// rgb = facade tint, a = 1 - (shopfront*128 + abandoned*64 + seed6) / 255
varying vec3 v_world_pos;
global uniform vec2 cloud_offset;
global uniform float cloud_shadow;
global uniform float low_gfx;
varying vec3 v_world_norm;
varying float v_local_y;
varying vec4 v_attr;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x), mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize(MODEL_NORMAL_MATRIX * NORMAL);
	v_local_y = VERTEX.y;
	v_attr = COLOR;
}

void fragment() {
	vec3 n = normalize(v_world_norm);
	vec3 v = normalize(CAMERA_POSITION_WORLD - v_world_pos);
	float code = floor((1.0 - v_attr.a) * 255.0 + 0.5);
	float shopfront = step(127.5, code);
	code -= shopfront * 128.0;
	float abandoned = step(63.5, code);
	code -= abandoned * 64.0;
	float seed = code / 6.4;
	vec3 fcol = facade_color * v_attr.rgb;
	float local_y = v_local_y;
	float grime = mix(1.0, 0.55, abandoned);

	if (abs(n.y) > 0.75) {
		// Roof membrane with seams and gravel
		vec2 r_uv = v_world_pos.xz * 0.25;
		float seam = step(0.95, fract(r_uv.x)) + step(0.95, fract(r_uv.y));
		float gravel = low_gfx > 0.5 ? 0.04 : (vnoise(v_world_pos.xz * 2.0) * 0.06 + vnoise(v_world_pos.xz * 0.3) * 0.05);
		vec3 roof_base = fcol * vec3(0.50, 0.52, 0.56) + vec3(gravel);
		ALBEDO = mix(roof_base, roof_base * 0.72, clamp(seam, 0.0, 1.0)) * grime;
		ROUGHNESS = 0.9;
		METALLIC = 0.02;
	} else {
		float horiz = abs(n.x) > 0.5 ? v_world_pos.z : v_world_pos.x;
		vec2 grid_uv = vec2(horiz * windows_per_meter, v_world_pos.y * floors_per_meter);
		vec2 cell_id = floor(grid_uv);
		vec2 cell_uv = fract(grid_uv);

		float mw = mullion_width;
		float is_spandrel = step(cell_uv.y, mw * 1.55) + step(1.0 - mw * 0.45, cell_uv.y);
		float is_pillar = step(cell_uv.x, mw * 0.92) + step(1.0 - mw * 0.48, cell_uv.x);
		if (punched > 0.5) {
			is_spandrel = step(cell_uv.y, 0.30) + step(0.86, cell_uv.y);
			is_pillar = step(cell_uv.x, 0.22) + step(0.78, cell_uv.x);
		}
		float is_mullion = clamp(is_spandrel + is_pillar, 0.0, 1.0);
		float inner_bevel = smoothstep(0.0, 0.06, cell_uv.x - mw * 0.92) * smoothstep(0.0, 0.06, (1.0 - mw * 0.48) - cell_uv.x);

		// Interior parallax rooms with blinds
		vec3 view_local = vec3(
			abs(n.x) > 0.5 ? v.z * sign(n.x) : v.x * -sign(n.z),
			v.y,
			max(abs(dot(v, n)), 0.16)
		);
		vec2 back_uv = clamp(cell_uv - (view_local.xy / view_local.z) * 0.36, 0.0, 1.0);
		float room_rand = hash21(cell_id + vec2(seed * 17.0, seed * 5.0));
		float blind_rand = hash21(cell_id * 1.73 + vec2(11.4, 5.2) + seed);
		float blind_drop = mix(0.62, 0.98, blind_rand);
		float is_blind = step(blind_drop, cell_uv.y) * step(0.35, blind_rand);

		vec3 wall = mix(vec3(0.16, 0.19, 0.25), vec3(0.52, 0.55, 0.60), back_uv.y);
		vec3 room_col = wall * (0.70 + 0.44 * room_rand);
		float ceiling_strip = smoothstep(0.76, 0.92, back_uv.y) * smoothstep(0.2, 0.4, back_uv.x) * smoothstep(0.8, 0.6, back_uv.x);
		room_col += vec3(0.22, 0.20, 0.16) * ceiling_strip * step(0.48, room_rand);
		room_col = mix(room_col, vec3(0.78, 0.76, 0.72), is_blind * 0.65);

		float fres = 0.10 + 0.90 * pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.4);
		vec3 r_dir = reflect(-v, n);
		vec3 sky_refl = mix(vec3(0.44, 0.60, 0.78), vec3(0.88, 0.93, 1.0), clamp(r_dir.y * 1.45 + 0.22, 0.0, 1.0));
		vec3 glass_col = mix(room_col * glass_tint * 1.35, sky_refl, clamp(fres * 0.30, 0.0, 0.35));
		glass_col *= mix(0.78, 1.0, inner_bevel);

		float stone_grain = 0.0;
		if (low_gfx < 0.5) {
			stone_grain = (vnoise(vec2(horiz * 1.3, v_world_pos.y * 1.3)) - 0.5) * 0.05 + (vnoise(vec2(horiz * 0.15, v_world_pos.y * 0.4)) - 0.5) * 0.05;
			stone_grain -= smoothstep(0.6, 1.0, vnoise(vec2(horiz * 3.0, v_world_pos.y * 0.25))) * 0.04;
		}
		vec3 frame_col = fcol * mix(1.0, 0.86, clamp(is_spandrel, 0.0, 1.0)) + vec3(stone_grain);
		if (punched > 0.5) {
			// window sill shadow line
			float sill = smoothstep(0.30, 0.27, cell_uv.y) * step(0.22, cell_uv.x) * step(cell_uv.x, 0.78);
			frame_col *= 1.0 - sill * 0.35;
		}

		// Ground-floor storefront band: tall glazing + signage fascia
		float shop = shopfront * step(local_y, 4.6);
		float fascia = shopfront * step(4.0, local_y) * step(local_y, 5.2);
		if (shop > 0.5) {
			float sx = fract(horiz * 0.16);
			float frame = step(sx, 0.06) + step(0.94, sx);
			vec3 shop_glass = mix(vec3(0.20, 0.24, 0.27), sky_refl * 0.7, fres * 0.6) + vec3(0.08, 0.06, 0.03);
			glass_col = shop_glass;
			is_mullion = clamp(frame + step(local_y, 0.5), 0.0, 1.0);
			frame_col = vec3(0.16, 0.17, 0.19);
		}
		if (fascia > 0.5) {
			vec3 sign_col = vec3(0.70 + 0.3 * hash21(vec2(seed, 1.0)), 0.25 + 0.6 * hash21(vec2(seed, 2.0)), 0.20 + 0.5 * hash21(vec2(seed, 3.0)));
			glass_col = sign_col;
			frame_col = sign_col;
		}

		float ground_ao = clamp(0.72 + local_y * 0.06, 0.72, 1.0);
		vec3 albedo = mix(glass_col, frame_col, is_mullion) * ground_ao;
		// Abandoned: dirty, broken dark windows
		albedo = mix(albedo, albedo * vec3(0.55, 0.52, 0.48) * (0.6 + 0.4 * room_rand), abandoned);

		ALBEDO = albedo;
		ROUGHNESS = mix(mix(0.06, 0.72, is_mullion), 0.85, abandoned);
		METALLIC = mix(mix(0.65, 0.10, is_mullion), 0.0, abandoned);
		SPECULAR = mix(0.92, 0.38, is_mullion);

		float lit_room = step(0.55, room_rand) * night_factor * (1.0 - is_mullion) * (1.0 - is_blind * 0.45) * (1.0 - abandoned);
		vec3 glow = night_glow_color * mix(vec3(1.0), vec3(0.75, 0.88, 1.15), step(0.8, room_rand));
		EMISSION = glow * lit_room * (0.10 + 0.22 * back_uv.y + 0.45 * ceiling_strip) * (0.55 + 0.6 * room_rand) * (1.0 - is_blind * 0.5);
		EMISSION += (shop + fascia) * night_factor * vec3(1.0, 0.85, 0.6) * 0.9 * (1.0 - abandoned);
	}
	if (low_gfx < 0.5) {
		vec2 cp = v_world_pos.xz * 0.0016 + cloud_offset;
		float cm = smoothstep(0.52, 0.78, vnoise(cp) * 0.6 + vnoise(cp * 2.3) * 0.3 + vnoise(cp * 5.1) * 0.1);
		ALBEDO *= 1.0 - cm * cloud_shadow;
	}
}
