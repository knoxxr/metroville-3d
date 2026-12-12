class_name UiIcons
extends Control

# Resolution-independent vector icons for the HUD (no external image assets needed),
# plus rasterised map-notification badges for Sprite3D problem markers.

@export var icon: String = "road"
@export var color: Color = Color(0.92, 0.96, 1.0)

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func set_icon(key: String, col: Color = Color(0.92, 0.96, 1.0)) -> void:
	icon = key
	color = col
	queue_redraw()

func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size * 0.5
	draw_icon(self, icon, c, s * 0.5, color)

static func _p(c: Vector2, r: float, pts: Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in pts:
		out.append(c + Vector2(p[0], p[1]) * r)
	return out

static func draw_icon(ci: CanvasItem, key: String, c: Vector2, r: float, col: Color) -> void:
	var lw := maxf(1.5, r * 0.13)
	var dim := Color(col.r, col.g, col.b, col.a * 0.55)
	match key:
		"road":
			ci.draw_colored_polygon(_p(c, r, [[-0.35, -0.9], [0.35, -0.9], [0.85, 0.9], [-0.85, 0.9]]), dim)
			for i in range(3):
				var y0 := -0.75 + float(i) * 0.6
				ci.draw_line(c + Vector2(0, y0) * r, c + Vector2(0, y0 + 0.32) * r, col, lw)
		"zone":
			for i in range(2):
				for j in range(2):
					var o := c + Vector2(-0.82 + float(i) * 0.86, -0.82 + float(j) * 0.86) * r
					ci.draw_rect(Rect2(o, Vector2(0.76, 0.76) * r), col if (i + j) % 2 == 0 else dim)
		"res":
			ci.draw_colored_polygon(_p(c, r, [[-0.75, -0.05], [0.0, -0.8], [0.75, -0.05], [0.75, 0.85], [-0.75, 0.85]]), col)
			ci.draw_rect(Rect2(c + Vector2(-0.18, 0.3) * r, Vector2(0.36, 0.55) * r), Color(0, 0, 0, 0.45))
		"res_high":
			ci.draw_rect(Rect2(c + Vector2(-0.55, -0.85) * r, Vector2(1.1, 1.7) * r), col)
			for i in range(3):
				for j in range(4):
					ci.draw_rect(Rect2(c + Vector2(-0.4 + float(i) * 0.3, -0.7 + float(j) * 0.36) * r, Vector2(0.18, 0.2) * r), Color(0, 0, 0, 0.4))
		"com":
			ci.draw_rect(Rect2(c + Vector2(-0.8, -0.15) * r, Vector2(1.6, 1.0) * r), col)
			for i in range(4):
				ci.draw_colored_polygon(_p(c, r, [[-0.9 + i * 0.45, -0.55], [-0.45 + i * 0.45, -0.55], [-0.45 + i * 0.45, -0.15], [-0.9 + i * 0.45, -0.15]]), col if i % 2 == 0 else dim)
		"com_high":
			ci.draw_rect(Rect2(c + Vector2(-0.7, -0.4) * r, Vector2(0.6, 1.25) * r), dim)
			ci.draw_rect(Rect2(c + Vector2(-0.1, -0.9) * r, Vector2(0.8, 1.75) * r), col)
		"office":
			ci.draw_colored_polygon(_p(c, r, [[-0.45, -0.6], [0.0, -0.95], [0.45, -0.6], [0.45, 0.9], [-0.45, 0.9]]), col)
			for j in range(5):
				ci.draw_line(c + Vector2(-0.3, -0.45 + j * 0.27) * r, c + Vector2(0.3, -0.45 + j * 0.27) * r, Color(0, 0, 0, 0.4), lw * 0.6)
		"ind":
			ci.draw_colored_polygon(_p(c, r, [[-0.9, 0.85], [-0.9, -0.1], [-0.45, 0.2], [-0.45, -0.1], [0.0, 0.2], [0.0, -0.1], [0.45, 0.2], [0.45, -0.85], [0.75, -0.85], [0.75, 0.85]]), col)
		"power":
			ci.draw_colored_polygon(_p(c, r, [[0.15, -0.95], [-0.55, 0.12], [-0.05, 0.12], [-0.2, 0.95], [0.55, -0.15], [0.05, -0.15]]), col)
		"water":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [0.45, -0.1], [-0.45, -0.1]]), col)
			ci.draw_circle(c + Vector2(0, 0.25) * r, r * 0.55, col)
		"fire":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [0.55, -0.05], [0.6, 0.45], [0.3, 0.85], [-0.3, 0.85], [-0.6, 0.45], [-0.45, -0.05], [-0.2, 0.2]]), col)
			ci.draw_circle(c + Vector2(0, 0.5) * r, r * 0.25, Color(0, 0, 0, 0.3))
		"police":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [0.8, -0.6], [0.65, 0.35], [0.0, 0.95], [-0.65, 0.35], [-0.8, -0.6]]), col)
			ci.draw_circle(c, r * 0.25, Color(0, 0, 0, 0.35))
		"health":
			ci.draw_rect(Rect2(c + Vector2(-0.28, -0.85) * r, Vector2(0.56, 1.7) * r), col)
			ci.draw_rect(Rect2(c + Vector2(-0.85, -0.28) * r, Vector2(1.7, 0.56) * r), col)
		"edu":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.75], [0.95, -0.25], [0.0, 0.25], [-0.95, -0.25]]), col)
			ci.draw_colored_polygon(_p(c, r, [[-0.55, 0.0], [0.55, 0.0], [0.55, 0.55], [0.0, 0.8], [-0.55, 0.55]]), dim)
		"park":
			ci.draw_rect(Rect2(c + Vector2(-0.1, 0.3) * r, Vector2(0.2, 0.6) * r), dim)
			ci.draw_circle(c + Vector2(0, -0.2) * r, r * 0.6, col)
		"landmark":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.98], [0.2, -0.3], [0.35, 0.9], [-0.35, 0.9], [-0.2, -0.3]]), col)
			ci.draw_rect(Rect2(c + Vector2(-0.6, 0.7) * r, Vector2(1.2, 0.2) * r), dim)
		"bulldoze":
			ci.draw_line(c + Vector2(-0.7, -0.7) * r, c + Vector2(0.7, 0.7) * r, col, lw * 1.8)
			ci.draw_line(c + Vector2(0.7, -0.7) * r, c + Vector2(-0.7, 0.7) * r, col, lw * 1.8)
		"move":
			ci.draw_line(c + Vector2(-0.85, 0) * r, c + Vector2(0.85, 0) * r, col, lw)
			ci.draw_line(c + Vector2(0, -0.85) * r, c + Vector2(0, 0.85) * r, col, lw)
			for d in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
				var tip: Vector2 = c + d * 0.9 * r
				var side := Vector2(-d.y, d.x)
				ci.draw_colored_polygon(PackedVector2Array([tip, tip - d * 0.35 * r + side * 0.22 * r, tip - d * 0.35 * r - side * 0.22 * r]), col)
		"info":
			ci.draw_arc(c, r * 0.85, 0, TAU, 32, col, lw)
			ci.draw_rect(Rect2(c + Vector2(-0.1, -0.15) * r, Vector2(0.2, 0.65) * r), col)
			ci.draw_circle(c + Vector2(0, -0.45) * r, r * 0.12, col)
		"money":
			ci.draw_arc(c, r * 0.85, 0, TAU, 32, col, lw)
			ci.draw_line(c + Vector2(-0.45, -0.45) * r, c + Vector2(-0.22, 0.45) * r, col, lw)
			ci.draw_line(c + Vector2(-0.22, 0.45) * r, c + Vector2(0.0, -0.2) * r, col, lw)
			ci.draw_line(c + Vector2(0.0, -0.2) * r, c + Vector2(0.22, 0.45) * r, col, lw)
			ci.draw_line(c + Vector2(0.22, 0.45) * r, c + Vector2(0.45, -0.45) * r, col, lw)
			ci.draw_line(c + Vector2(-0.55, -0.05) * r, c + Vector2(0.55, -0.05) * r, col, lw * 0.7)
		"milestone":
			ci.draw_line(c + Vector2(-0.55, 0.9) * r, c + Vector2(-0.55, -0.9) * r, col, lw)
			ci.draw_colored_polygon(_p(c, r, [[-0.5, -0.9], [0.75, -0.6], [-0.5, -0.2]]), col)
		"traffic":
			ci.draw_colored_polygon(_p(c, r, [[-0.85, 0.1], [-0.55, -0.45], [0.55, -0.45], [0.85, 0.1], [0.85, 0.55], [-0.85, 0.55]]), col)
			ci.draw_circle(c + Vector2(-0.45, 0.6) * r, r * 0.2, Color(0, 0, 0, 0.6))
			ci.draw_circle(c + Vector2(0.45, 0.6) * r, r * 0.2, Color(0, 0, 0, 0.6))
		"happy":
			ci.draw_arc(c, r * 0.85, 0, TAU, 32, col, lw)
			ci.draw_circle(c + Vector2(-0.3, -0.2) * r, r * 0.11, col)
			ci.draw_circle(c + Vector2(0.3, -0.2) * r, r * 0.11, col)
			ci.draw_arc(c + Vector2(0, 0.05) * r, r * 0.45, 0.4, PI - 0.4, 16, col, lw)
		"pollution":
			ci.draw_circle(c + Vector2(-0.35, 0.15) * r, r * 0.4, col)
			ci.draw_circle(c + Vector2(0.15, -0.15) * r, r * 0.5, col)
			ci.draw_circle(c + Vector2(0.5, 0.25) * r, r * 0.33, col)
			ci.draw_rect(Rect2(c + Vector2(-0.7, 0.2) * r, Vector2(1.4, 0.35) * r), col)
		"landvalue":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [0.7, -0.15], [0.25, -0.15], [0.25, 0.85], [-0.25, 0.85], [-0.25, -0.15], [-0.7, -0.15]]), col)
		"level":
			for i in range(3):
				var hh := 0.5 + float(i) * 0.4
				ci.draw_rect(Rect2(c + Vector2(-0.8 + float(i) * 0.58, 0.9 - hh) * r, Vector2(0.42, hh) * r), col)
		"upgrade":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.9], [0.8, 0.0], [0.3, 0.0], [0.3, 0.85], [-0.3, 0.85], [-0.3, 0.0], [-0.8, 0.0]]), col)
		"dezone":
			ci.draw_colored_polygon(_p(c, r, [[-0.2, -0.85], [0.85, 0.2], [0.25, 0.8], [-0.8, -0.25]]), col)
			ci.draw_line(c + Vector2(-0.5, 0.55) * r, c + Vector2(0.9, 0.9) * r, dim, lw)
		"brush":
			ci.draw_arc(c, r * 0.75, 0, TAU, 32, col, lw)
			ci.draw_circle(c, r * 0.22, col)
		"brush_big":
			ci.draw_arc(c, r * 0.9, 0, TAU, 32, col, lw)
			ci.draw_circle(c, r * 0.45, col)
		"fill":
			ci.draw_rect(Rect2(c + Vector2(-0.85, -0.5) * r, Vector2(1.7, 1.0) * r), col)
			ci.draw_line(c + Vector2(-0.85, -0.75) * r, c + Vector2(0.85, -0.75) * r, dim, lw)
		"marquee":
			var mr := Rect2(c + Vector2(-0.78, -0.62) * r, Vector2(1.56, 1.24) * r)
			ci.draw_rect(mr, Color(col.r, col.g, col.b, 0.25))
			ci.draw_rect(mr, col, false, lw * 1.15)
			for corner in [mr.position, Vector2(mr.end.x, mr.position.y), mr.end, Vector2(mr.position.x, mr.end.y)]:
				ci.draw_circle(corner, r * 0.14, col)
		"straight":
			ci.draw_line(c + Vector2(-0.8, 0.8) * r, c + Vector2(0.8, -0.8) * r, col, lw * 1.4)
		"curve":
			var pts := PackedVector2Array()
			for i in range(13):
				var t := float(i) / 12.0
				var p0 := Vector2(-0.8, 0.8); var p1 := Vector2(-0.8, -0.8); var p2 := Vector2(0.8, -0.8)
				var q := p0.lerp(p1, t).lerp(p1.lerp(p2, t), t)
				pts.append(c + q * r)
			ci.draw_polyline(pts, col, lw * 1.4)
		"grid":
			for k in [-0.72, 0.0, 0.72]:
				ci.draw_line(c + Vector2(k, -0.78) * r, c + Vector2(k, 0.78) * r, col, lw * 1.15)
				ci.draw_line(c + Vector2(-0.78, k) * r, c + Vector2(0.78, k) * r, col, lw * 1.15)
		"pan":
			ci.draw_line(c + Vector2(-0.75, 0.0) * r, c + Vector2(0.75, 0.0) * r, col, lw * 1.25)
			ci.draw_line(c + Vector2(0.0, -0.75) * r, c + Vector2(0.0, 0.75) * r, col, lw * 1.25)
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [-0.24, -0.58], [0.24, -0.58]]), col)
			ci.draw_colored_polygon(_p(c, r, [[0.0, 0.95], [-0.24, 0.58], [0.24, 0.58]]), col)
			ci.draw_colored_polygon(_p(c, r, [[-0.95, 0.0], [-0.58, -0.24], [-0.58, 0.24]]), col)
			ci.draw_colored_polygon(_p(c, r, [[0.95, 0.0], [0.58, -0.24], [0.58, 0.24]]), col)
		"check":
			ci.draw_polyline(_p(c, r, [[-0.68, 0.02], [-0.18, 0.56], [0.74, -0.54]]), col, lw * 1.8)
		"sample_h":
			ci.draw_line(c + Vector2(-0.82, 0.55) * r, c + Vector2(0.82, 0.55) * r, dim, lw * 1.2)
			ci.draw_line(c + Vector2(0.0, -0.78) * r, c + Vector2(0.0, 0.42) * r, col, lw * 1.3)
			ci.draw_colored_polygon(_p(c, r, [[0.0, 0.52], [-0.28, 0.12], [0.28, 0.12]]), col)
			ci.draw_circle(c + Vector2(0.0, -0.75) * r, r * 0.18, col)
		"close":
			ci.draw_line(c + Vector2(-0.62, -0.62) * r, c + Vector2(0.62, 0.62) * r, col, lw * 1.6)
			ci.draw_line(c + Vector2(0.62, -0.62) * r, c + Vector2(-0.62, 0.62) * r, col, lw * 1.6)
		"rotate":
			ci.draw_arc(c, r * 0.68, -PI * 0.35, PI * 1.25, 20, col, lw * 1.4)
			var tip := c + Vector2(cos(-PI * 0.35), sin(-PI * 0.35)) * r * 0.68
			ci.draw_colored_polygon(PackedVector2Array([tip + Vector2(-0.42, -0.18) * r, tip + Vector2(0.22, -0.42) * r, tip + Vector2(0.12, 0.30) * r]), col)
		"pause":
			ci.draw_rect(Rect2(c + Vector2(-0.55, -0.7) * r, Vector2(0.35, 1.4) * r), col)
			ci.draw_rect(Rect2(c + Vector2(0.2, -0.7) * r, Vector2(0.35, 1.4) * r), col)
		"play":
			ci.draw_colored_polygon(_p(c, r, [[-0.5, -0.75], [0.7, 0.0], [-0.5, 0.75]]), col)
		"fast":
			ci.draw_colored_polygon(_p(c, r, [[-0.85, -0.65], [0.0, 0.0], [-0.85, 0.65]]), col)
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.65], [0.85, 0.0], [0.0, 0.65]]), col)
		"faster":
			for k in range(3):
				var ox := -0.95 + float(k) * 0.6
				ci.draw_colored_polygon(_p(c, r, [[ox, -0.6], [ox + 0.6, 0.0], [ox, 0.6]]), col)
		"sun":
			ci.draw_circle(c, r * 0.4, col)
			for k in range(8):
				var a := TAU * float(k) / 8.0
				ci.draw_line(c + Vector2(cos(a), sin(a)) * r * 0.58, c + Vector2(cos(a), sin(a)) * r * 0.9, col, lw)
		"menu":
			for k in range(3):
				ci.draw_rect(Rect2(c + Vector2(-0.75, -0.6 + float(k) * 0.5) * r, Vector2(1.5, 0.22) * r), col)
		"view":
			ci.draw_arc(c, r * 0.85, 0, TAU, 32, col, lw)
			ci.draw_arc(c, r * 0.85, -PI * 0.5, PI * 0.5, 16, dim, lw)
			ci.draw_line(c + Vector2(-0.85, 0) * r, c + Vector2(0.85, 0) * r, col, lw * 0.7)
			ci.draw_line(c + Vector2(0, -0.85) * r, c + Vector2(0, 0.85) * r, col, lw * 0.7)
		"none", "eye":
			ci.draw_colored_polygon(_p(c, r, [[-0.95, 0.0], [-0.5, -0.45], [0.0, -0.55], [0.5, -0.45], [0.95, 0.0], [0.5, 0.45], [0.0, 0.55], [-0.5, 0.45]]), col)
			ci.draw_circle(c, r * 0.3, Color(0, 0, 0, 0.6))
		"map":
			ci.draw_colored_polygon(_p(c, r, [[-0.9, -0.7], [-0.3, -0.9], [0.3, -0.7], [0.9, -0.9], [0.9, 0.7], [0.3, 0.9], [-0.3, 0.7], [-0.9, 0.9]]), dim)
			ci.draw_line(c + Vector2(-0.3, -0.9) * r, c + Vector2(-0.3, 0.7) * r, col, lw)
			ci.draw_line(c + Vector2(0.3, -0.7) * r, c + Vector2(0.3, 0.9) * r, col, lw)
			ci.draw_circle(c + Vector2(0.55, -0.2) * r, r * 0.16, col)
		"save":
			ci.draw_colored_polygon(_p(c, r, [[-0.8, -0.85], [0.55, -0.85], [0.85, -0.55], [0.85, 0.85], [-0.8, 0.85]]), col)
			ci.draw_rect(Rect2(c + Vector2(-0.45, -0.85) * r, Vector2(0.8, 0.5) * r), Color(0, 0, 0, 0.45))
			ci.draw_rect(Rect2(c + Vector2(-0.5, 0.15) * r, Vector2(1.0, 0.55) * r), Color(0, 0, 0, 0.3))
		"chart":
			ci.draw_line(c + Vector2(-0.85, 0.85) * r, c + Vector2(0.85, 0.85) * r, dim, lw)
			ci.draw_polyline(_p(c, r, [[-0.8, 0.5], [-0.35, 0.1], [0.05, 0.3], [0.75, -0.65]]), col, lw * 1.2)
		"chat":
			ci.draw_colored_polygon(_p(c, r, [[-0.9, -0.75], [0.9, -0.75], [0.9, 0.4], [-0.1, 0.4], [-0.55, 0.9], [-0.5, 0.4], [-0.9, 0.4]]), col)
			for k in range(3):
				ci.draw_circle(c + Vector2(-0.45 + float(k) * 0.45, -0.17) * r, r * 0.12, Color(0.32, 0.20, 0.55))
		"policy":
			ci.draw_rect(Rect2(c + Vector2(-0.65, -0.85) * r, Vector2(1.3, 1.7) * r), col)
			for j in range(4):
				ci.draw_line(c + Vector2(-0.42, -0.5 + float(j) * 0.32) * r, c + Vector2(0.42, -0.5 + float(j) * 0.32) * r, Color(0, 0, 0, 0.45), lw)
			ci.draw_circle(c + Vector2(0.45, 0.6) * r, r * 0.28, Color(0.95, 0.3, 0.25))
		"recycle":
			for k in range(3):
				var a := TAU * float(k) / 3.0 - PI * 0.5
				var p0 := c + Vector2(cos(a), sin(a)) * r * 0.62
				var p1 := c + Vector2(cos(a + 2.0), sin(a + 2.0)) * r * 0.62
				ci.draw_line(p0, p1, col, lw * 1.6)
				ci.draw_circle(p1, r * 0.13, col)
		"city":
			ci.draw_rect(Rect2(c + Vector2(-0.9, -0.2) * r, Vector2(0.5, 1.05) * r), dim)
			ci.draw_rect(Rect2(c + Vector2(-0.3, -0.85) * r, Vector2(0.55, 1.7) * r), col)
			ci.draw_rect(Rect2(c + Vector2(0.35, -0.45) * r, Vector2(0.55, 1.3) * r), dim)
			ci.draw_line(c + Vector2(-0.95, 0.88) * r, c + Vector2(0.95, 0.88) * r, col, lw)
		"port":
			# Ship hull + container stack + gantry crane arm
			ci.draw_colored_polygon(_p(c, r, [[-0.90, 0.35], [0.85, 0.35], [0.65, 0.78], [-0.72, 0.78]]), col)
			ci.draw_rect(Rect2(c + Vector2(-0.55, -0.05) * r, Vector2(0.45, 0.35) * r), dim)
			ci.draw_rect(Rect2(c + Vector2(-0.02, -0.05) * r, Vector2(0.45, 0.35) * r), col)
			ci.draw_line(c + Vector2(0.58, 0.35) * r, c + Vector2(0.58, -0.78) * r, col, lw * 1.4)
			ci.draw_line(c + Vector2(-0.45, -0.68) * r, c + Vector2(0.82, -0.68) * r, col, lw * 1.3)
			ci.draw_line(c + Vector2(-0.15, -0.68) * r, c + Vector2(-0.15, -0.20) * r, dim, lw)
		"plane":
			# Top-down jet airliner silhouette
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.92], [0.16, -0.35], [0.92, 0.08], [0.92, 0.28], [0.16, 0.14], [0.14, 0.62], [0.46, 0.82], [0.46, 0.94], [0.0, 0.82], [-0.46, 0.94], [-0.46, 0.82], [-0.14, 0.62], [-0.16, 0.14], [-0.92, 0.28], [-0.92, 0.08], [-0.16, -0.35]]), col)
		"person":
			# Citizen head + shoulders silhouette
			ci.draw_circle(c + Vector2(0.0, -0.46) * r, r * 0.34, col)
			ci.draw_colored_polygon(_p(c, r, [[-0.68, 0.86], [-0.60, 0.24], [-0.34, 0.02], [0.34, 0.02], [0.60, 0.24], [0.68, 0.86]]), col)
		"shield":
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.95], [0.8, -0.6], [0.65, 0.35], [0.0, 0.95], [-0.65, 0.35], [-0.8, -0.6]]), col)
			ci.draw_colored_polygon(_p(c, r, [[0.0, -0.45], [0.18, 0.0], [0.0, 0.45], [-0.18, 0.0]]), Color(0, 0, 0, 0.4))
		"price":
			ci.draw_colored_polygon(_p(c, r, [[-0.8, 0.0], [0.0, -0.8], [0.8, 0.0], [0.6, 0.0], [0.6, 0.85], [-0.6, 0.85], [-0.6, 0.0]]), dim)
			ci.draw_polyline(_p(c, r, [[-0.5, 0.5], [-0.15, 0.15], [0.1, 0.35], [0.55, -0.2]]), col, lw * 1.4)
		"age":
			ci.draw_circle(c, r * 0.85, dim)
			ci.draw_line(c, c + Vector2(0, -0.6) * r, col, lw * 1.3)
			ci.draw_line(c, c + Vector2(0.45, 0.2) * r, col, lw * 1.3)
		"villa":
			ci.draw_rect(Rect2(c + Vector2(-0.7, -0.75) * r, Vector2(1.4, 1.2) * r), col)
			for i in range(2):
				for j in range(3):
					ci.draw_rect(Rect2(c + Vector2(-0.5 + float(i) * 0.6, -0.6 + float(j) * 0.36) * r, Vector2(0.4, 0.2) * r), Color(0, 0, 0, 0.4))
			for x in [-0.6, 0.0, 0.6]:
				ci.draw_line(c + Vector2(x, 0.45) * r, c + Vector2(x, 0.9) * r, col, lw)
		"mixed":
			ci.draw_rect(Rect2(c + Vector2(-0.85, 0.3) * r, Vector2(1.7, 0.6) * r), dim)
			ci.draw_rect(Rect2(c + Vector2(-0.45, -0.9) * r, Vector2(0.9, 1.2) * r), col)
			for j in range(3):
				ci.draw_rect(Rect2(c + Vector2(-0.3, -0.75 + float(j) * 0.34) * r, Vector2(0.6, 0.16) * r), Color(0, 0, 0, 0.4))
		"complex":
			for i in range(3):
				var hh := 1.1 + float(i % 2) * 0.5
				ci.draw_rect(Rect2(c + Vector2(-0.95 + float(i) * 0.66, 0.9 - hh) * r, Vector2(0.52, hh) * r), col if i != 1 else dim)
			ci.draw_line(c + Vector2(-0.95, 0.9) * r, c + Vector2(0.95, 0.9) * r, col, lw)
		"metro":
			ci.draw_circle(c, r * 0.9, col)
			ci.draw_circle(c, r * 0.62, Color(0, 0, 0, 0.55))
			ci.draw_polyline(_p(c, r, [[-0.4, 0.35], [-0.4, -0.35], [0.0, 0.1], [0.4, -0.35], [0.4, 0.35]]), col, lw * 1.3)
		"bus":
			ci.draw_rect(Rect2(c + Vector2(-0.75, -0.85) * r, Vector2(1.5, 1.5) * r), col)
			ci.draw_rect(Rect2(c + Vector2(-0.6, -0.65) * r, Vector2(1.2, 0.6) * r), Color(0, 0, 0, 0.45))
			ci.draw_circle(c + Vector2(-0.45, 0.75) * r, r * 0.17, col)
			ci.draw_circle(c + Vector2(0.45, 0.75) * r, r * 0.17, col)
		"elevated":
			ci.draw_rect(Rect2(c + Vector2(-0.95, -0.45) * r, Vector2(1.9, 0.3) * r), col)
			for x in [-0.55, 0.55]:
				ci.draw_rect(Rect2(c + Vector2(x - 0.12, -0.15) * r, Vector2(0.24, 1.0) * r), dim)
			ci.draw_line(c + Vector2(-0.95, 0.85) * r, c + Vector2(0.95, 0.85) * r, col, lw)
		"tunnel":
			ci.draw_colored_polygon(_p(c, r, [[-0.95, 0.85], [-0.95, -0.1], [-0.5, -0.65], [0.0, -0.9], [0.5, -0.65], [0.95, -0.1], [0.95, 0.85]]), dim)
			ci.draw_colored_polygon(_p(c, r, [[-0.5, 0.85], [-0.5, 0.1], [-0.25, -0.2], [0.0, -0.3], [0.25, -0.2], [0.5, 0.1], [0.5, 0.85]]), Color(0, 0, 0, 0.75))
		"ground":
			ci.draw_line(c + Vector2(-0.95, 0.3) * r, c + Vector2(0.95, 0.3) * r, col, lw * 2.0)
			ci.draw_line(c + Vector2(-0.95, 0.75) * r, c + Vector2(0.95, 0.75) * r, dim, lw)
		"signal":
			ci.draw_rect(Rect2(c + Vector2(-0.42, -0.95) * r, Vector2(0.84, 1.55) * r), dim)
			ci.draw_circle(c + Vector2(0, -0.6) * r, r * 0.2, Color(1.0, 0.3, 0.25))
			ci.draw_circle(c + Vector2(0, -0.15) * r, r * 0.2, Color(1.0, 0.78, 0.2))
			ci.draw_circle(c + Vector2(0, 0.3) * r, r * 0.2, Color(0.3, 1.0, 0.5))
			ci.draw_line(c + Vector2(0, 0.6) * r, c + Vector2(0, 0.98) * r, col, lw * 1.4)
		"undo":
			ci.draw_arc(c + Vector2(0.08, 0.1) * r, r * 0.62, -PI * 0.5, PI * 0.75, 20, col, lw * 1.4)
			ci.draw_colored_polygon(_p(c, r, [[-0.95, -0.52], [-0.2, -0.95], [-0.2, -0.1]]), col)
		"budget":
			for i in range(3):
				var x := -0.6 + float(i) * 0.6
				ci.draw_line(c + Vector2(x, -0.9) * r, c + Vector2(x, 0.9) * r, dim, lw)
				var y: float = [0.35, -0.4, 0.1][i]
				ci.draw_rect(Rect2(c + Vector2(x - 0.2, y - 0.14) * r, Vector2(0.4, 0.28) * r), col)
		_:
			ci.draw_circle(c, r * 0.6, col)

# ---------------------------------------------------------------------------
# Rasterised notification badges (used by Sprite3D markers above buildings)
# ---------------------------------------------------------------------------
static func _glyph_polys(kind: String) -> Array:
	match kind:
		"power":
			return [PackedVector2Array([Vector2(0.12, -0.62), Vector2(-0.36, 0.08), Vector2(-0.04, 0.08), Vector2(-0.14, 0.62), Vector2(0.36, -0.1), Vector2(0.04, -0.1)])]
		"water":
			var pts := PackedVector2Array([Vector2(0.0, -0.6)])
			for k in range(13):
				var a := lerpf(-0.35, PI + 0.35, float(k) / 12.0)
				pts.append(Vector2(cos(a) * 0.34, 0.18 + sin(a) * 0.34))
			return [pts]
		"goods":
			return [PackedVector2Array([Vector2(-0.4, -0.25), Vector2(0.4, -0.25), Vector2(0.4, 0.45), Vector2(-0.4, 0.45)]),
				PackedVector2Array([Vector2(-0.48, -0.45), Vector2(0.48, -0.45), Vector2(0.48, -0.3), Vector2(-0.48, -0.3)])]
		"pollution":
			return [PackedVector2Array([Vector2(-0.5, 0.3), Vector2(-0.45, 0.0), Vector2(-0.2, -0.15), Vector2(-0.05, -0.4), Vector2(0.25, -0.35), Vector2(0.38, -0.08), Vector2(0.52, 0.05), Vector2(0.52, 0.3)])]
		"fire":
			return [PackedVector2Array([Vector2(0.0, -0.62), Vector2(0.30, -0.12), Vector2(0.38, 0.22), Vector2(0.20, 0.52), Vector2(-0.20, 0.52),
				Vector2(-0.38, 0.22), Vector2(-0.28, -0.08), Vector2(-0.12, 0.12)])]
		"garbage":
			return [PackedVector2Array([Vector2(-0.34, -0.22), Vector2(0.34, -0.22), Vector2(0.26, 0.52), Vector2(-0.26, 0.52)]),
				PackedVector2Array([Vector2(-0.44, -0.40), Vector2(0.44, -0.40), Vector2(0.44, -0.28), Vector2(-0.44, -0.28)]),
				PackedVector2Array([Vector2(-0.12, -0.52), Vector2(0.12, -0.52), Vector2(0.12, -0.40), Vector2(-0.12, -0.40)])]
		"flood":
			var wv: Array = []
			for row in range(2):
				var pts := PackedVector2Array()
				var y0 := -0.12 + float(row) * 0.34
				for k in range(9):
					var x := -0.5 + float(k) / 8.0
					pts.append(Vector2(x, y0 + sin(float(k) * 1.6) * 0.07))
				for k in range(8, -1, -1):
					var x := -0.5 + float(k) / 8.0
					pts.append(Vector2(x, y0 + 0.14 + sin(float(k) * 1.6) * 0.07))
				wv.append(pts)
			wv.append(PackedVector2Array([Vector2(-0.3, -0.25), Vector2(0.0, -0.55), Vector2(0.3, -0.25)]))
			return wv
		"abandoned":
			return [PackedVector2Array([Vector2(-0.48, -0.36), Vector2(-0.36, -0.48), Vector2(0.48, 0.36), Vector2(0.36, 0.48)]),
				PackedVector2Array([Vector2(0.36, -0.48), Vector2(0.48, -0.36), Vector2(-0.36, 0.48), Vector2(-0.48, 0.36)])]
	return []

static func make_problem_icon(kind: String, sz: int) -> Image:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var bg := Color(0.86, 0.16, 0.14)
	match kind:
		"goods": bg = Color(0.92, 0.52, 0.10)
		"pollution": bg = Color(0.50, 0.36, 0.16)
		"abandoned": bg = Color(0.24, 0.24, 0.27)
		"fire": bg = Color(0.95, 0.40, 0.08)
		"garbage": bg = Color(0.38, 0.52, 0.22)
		"flood": bg = Color(0.12, 0.42, 0.86)
	var polys := _glyph_polys(kind)
	var ss := 3
	for y in range(sz):
		for x in range(sz):
			var acc := Color(0, 0, 0, 0)
			for sy in range(ss):
				for sx in range(ss):
					var p := Vector2((float(x) + (float(sx) + 0.5) / ss) / sz * 2.0 - 1.0, (float(y) + (float(sy) + 0.5) / ss) / sz * 2.0 - 1.0)
					var r := p.length()
					var c := Color(0, 0, 0, 0)
					if r < 0.98:
						c = Color(1, 1, 1, 1) if r > 0.84 else bg
						if r <= 0.84:
							c = bg.lerp(bg.darkened(0.25), clampf(p.y * 0.5 + 0.5, 0.0, 1.0))
							for poly in polys:
								if Geometry2D.is_point_in_polygon(p, poly):
									c = Color(1, 1, 1, 1)
					acc += c
			img.set_pixel(x, y, acc / float(ss * ss))
	img.generate_mipmaps()
	return img
