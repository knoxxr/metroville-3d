class_name DetailMeshes
extends RefCounted

# Procedural small-scale meshes (vehicles, pedestrians, boats, rocks).
# Vertex COLOR.a encodes the surface part for vehicle.gdshader:
#   1.0 = body paint (tinted per instance via INSTANCE_CUSTOM), 0.8 = glass, 0.6 = headlight,
#   0.4 = taillight, 0.0 = plain (uses COLOR.rgb)

const PAINT := Color(1, 1, 1, 1.0)
const GLASS := Color(0.05, 0.07, 0.10, 0.8)
const HEAD := Color(0.95, 0.95, 0.88, 0.6)
const TAIL := Color(0.80, 0.08, 0.06, 0.4)
const TIRE := Color(0.05, 0.05, 0.06, 0.0)
const TRIM := Color(0.12, 0.12, 0.13, 0.0)
const CHROME := Color(0.70, 0.72, 0.75, 0.0)

static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var n := (b - a).cross(c - a).normalized()
	for v in [a, c, b, a, d, c]:
		st.set_color(col)
		st.set_normal(n)
		st.add_vertex(v)

static func box(st: SurfaceTool, center: Vector3, size: Vector3, col: Color) -> void:
	var h := size * 0.5
	var p := [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z), center + Vector3(h.x, h.y, -h.z), center + Vector3(-h.x, h.y, -h.z),
		center + Vector3(-h.x, -h.y, h.z), center + Vector3(h.x, -h.y, h.z), center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z)
	]
	_quad(st, p[4], p[5], p[6], p[7], col)  # +z
	_quad(st, p[1], p[0], p[3], p[2], col)  # -z
	_quad(st, p[5], p[1], p[2], p[6], col)  # +x
	_quad(st, p[0], p[4], p[7], p[3], col)  # -x
	_quad(st, p[7], p[6], p[2], p[3], col)  # +y
	_quad(st, p[0], p[1], p[5], p[4], col)  # -y

# Extrudes a closed side profile (z = forward, y = up) symmetrically across x in [-hw, hw]
static func profile(st: SurfaceTool, pts: Array, hw: float, col: Color) -> void:
	var n := pts.size()
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(n)
	for i in range(n):
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[(i + 1) % n]
		_quad(st, Vector3(hw, a.y, a.x), Vector3(hw, b.y, b.x), Vector3(-hw, b.y, b.x), Vector3(-hw, a.y, a.x), col)
		# side caps (fan from centroid)
		for side in [-1.0, 1.0]:
			var v0 := Vector3(hw * side, c.y, c.x)
			var v1 := Vector3(hw * side, a.y, a.x)
			var v2 := Vector3(hw * side, b.y, b.x)
			var nn := Vector3(side, 0, 0)
			var tri := [v0, v2, v1] if side > 0.0 else [v0, v1, v2]
			for v in tri:
				st.set_color(col)
				st.set_normal(nn)
				st.add_vertex(v)

static func wheel(st: SurfaceTool, center: Vector3, r: float, w: float) -> void:
	var seg := 10
	for i in range(seg):
		var a0 := TAU * float(i) / seg
		var a1 := TAU * float(i + 1) / seg
		var p0 := Vector3(0, sin(a0) * r, cos(a0) * r)
		var p1 := Vector3(0, sin(a1) * r, cos(a1) * r)
		_quad(st, center + p0 + Vector3(-w * 0.5, 0, 0), center + p1 + Vector3(-w * 0.5, 0, 0), center + p1 + Vector3(w * 0.5, 0, 0), center + p0 + Vector3(w * 0.5, 0, 0), TIRE)
		for side in [-1.0, 1.0]:
			var cc := center + Vector3(w * 0.5 * side, 0, 0)
			var tri := [cc, cc + p1, cc + p0] if side > 0.0 else [cc, cc + p0, cc + p1]
			for v in tri:
				st.set_color(CHROME if side != 0.0 else TIRE)
				st.set_normal(Vector3(side, 0, 0))
				st.add_vertex(v)

static func _wheels(st: SurfaceTool, hw: float, zf: float, zr: float, r: float) -> void:
	for z in [zf, zr]:
		for sx in [-1.0, 1.0]:
			wheel(st, Vector3(sx * (hw - 0.12), r, z), r, 0.24)

static func vehicle(kind: String) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	match kind:
		"sedan":
			var hw := 0.90
			profile(st, [Vector2(-2.25, 0.32), Vector2(2.25, 0.32), Vector2(2.30, 0.62), Vector2(2.05, 0.86), Vector2(0.95, 0.94),
				Vector2(-1.45, 0.98), Vector2(-2.20, 0.90), Vector2(-2.30, 0.62)], hw, PAINT)
			profile(st, [Vector2(-1.35, 0.95), Vector2(0.92, 0.93), Vector2(0.30, 1.40), Vector2(-0.95, 1.42)], hw * 0.88, GLASS)
			box(st, Vector3(0, 1.43, -0.32), Vector3(hw * 1.68, 0.05, 1.15), PAINT)
			box(st, Vector3(0, 0.36, 0), Vector3(hw * 2.02, 0.14, 4.5), TRIM)
			for sx in [-0.62, 0.62]:
				box(st, Vector3(sx, 0.72, 2.29), Vector3(0.36, 0.12, 0.04), HEAD)
				box(st, Vector3(sx, 0.78, -2.29), Vector3(0.38, 0.12, 0.04), TAIL)
			_wheels(st, hw, 1.38, -1.38, 0.33)
		"suv":
			var hw := 0.96
			profile(st, [Vector2(-2.30, 0.40), Vector2(2.30, 0.40), Vector2(2.36, 0.78), Vector2(2.10, 1.08), Vector2(1.15, 1.14),
				Vector2(-2.25, 1.16), Vector2(-2.36, 0.78)], hw, PAINT)
			profile(st, [Vector2(-2.15, 1.12), Vector2(1.12, 1.12), Vector2(0.55, 1.70), Vector2(-2.05, 1.72)], hw * 0.9, GLASS)
			box(st, Vector3(0, 1.74, -0.75), Vector3(hw * 1.78, 0.06, 2.65), PAINT)
			box(st, Vector3(0, 0.44, 0), Vector3(hw * 2.04, 0.16, 4.6), TRIM)
			for sx in [-0.66, 0.66]:
				box(st, Vector3(sx, 0.90, 2.35), Vector3(0.38, 0.14, 0.04), HEAD)
				box(st, Vector3(sx, 1.00, -2.35), Vector3(0.20, 0.30, 0.04), TAIL)
			_wheels(st, hw, 1.45, -1.45, 0.38)
		"truck":
			var hw := 1.18
			# cab
			profile(st, [Vector2(1.70, 0.55), Vector2(3.30, 0.55), Vector2(3.32, 1.55), Vector2(3.05, 2.65), Vector2(1.70, 2.70)], hw, PAINT)
			profile(st, [Vector2(2.70, 1.70), Vector2(3.20, 1.70), Vector2(3.00, 2.48), Vector2(2.60, 2.50)], hw * 0.92, GLASS)
			# cargo box
			box(st, Vector3(0, 1.85, -0.85), Vector3(hw * 2.04, 2.5, 4.9), Color(0.90, 0.91, 0.92, 0.0))
			box(st, Vector3(0, 0.55, 0), Vector3(hw * 1.9, 0.28, 6.6), TRIM)
			for sx in [-0.8, 0.8]:
				box(st, Vector3(sx, 0.95, 3.33), Vector3(0.34, 0.16, 0.04), HEAD)
				box(st, Vector3(sx, 0.85, -3.31), Vector3(0.30, 0.16, 0.04), TAIL)
			_wheels(st, hw, 2.45, -1.9, 0.48)
			_wheels(st, hw, -0.75, -0.75, 0.48)
		"fire":
			# 소방 펌프차: red body (paint), equipment lockers, ladder rack and light bar
			var hw := 1.22
			profile(st, [Vector2(2.0, 0.55), Vector2(3.5, 0.55), Vector2(3.55, 1.6), Vector2(3.3, 2.7), Vector2(2.0, 2.75)], hw, PAINT)
			profile(st, [Vector2(2.9, 1.75), Vector2(3.42, 1.75), Vector2(3.22, 2.55), Vector2(2.8, 2.58)], hw * 0.92, GLASS)
			box(st, Vector3(0, 1.55, -1.0), Vector3(hw * 2.0, 2.0, 5.8), PAINT)
			box(st, Vector3(0, 1.2, -1.0), Vector3(hw * 2.04, 0.12, 5.6), CHROME)
			box(st, Vector3(0, 2.75, -1.1), Vector3(0.9, 0.18, 5.4), CHROME)
			for z in [-3.2, -2.2, -1.2, -0.2, 0.8]:
				box(st, Vector3(0, 2.86, z), Vector3(0.9, 0.06, 0.08), CHROME)
			box(st, Vector3(-0.45, 2.85, 2.6), Vector3(0.7, 0.18, 0.3), TAIL)
			box(st, Vector3(0.45, 2.85, 2.6), Vector3(0.7, 0.18, 0.3), HEAD)
			box(st, Vector3(0, 0.55, 0), Vector3(hw * 1.9, 0.28, 7.2), TRIM)
			for sx in [-0.8, 0.8]:
				box(st, Vector3(sx, 0.95, 3.56), Vector3(0.34, 0.16, 0.04), HEAD)
				box(st, Vector3(sx, 0.85, -3.91), Vector3(0.30, 0.16, 0.04), TAIL)
			_wheels(st, hw, 2.65, -2.2, 0.5)
			_wheels(st, hw, -1.0, -1.0, 0.5)
		"ambulance":
			# 구급차: high-roof van, red stripe, light bar
			var hw := 1.0
			profile(st, [Vector2(-2.6, 0.40), Vector2(2.5, 0.40), Vector2(2.6, 0.95), Vector2(2.1, 1.45), Vector2(1.5, 1.6), Vector2(1.3, 2.45),
				Vector2(-2.6, 2.45)], hw, PAINT)
			profile(st, [Vector2(1.55, 1.5), Vector2(2.08, 1.42), Vector2(1.55, 2.1), Vector2(1.35, 2.1)], hw * 0.95, GLASS)
			box(st, Vector3(0, 1.25, -0.5), Vector3(hw * 2.02, 0.22, 4.0), Color(0.85, 0.12, 0.10, 0.0))
			box(st, Vector3(0, 1.75, -0.5), Vector3(hw * 2.02, 0.12, 4.0), Color(0.95, 0.62, 0.10, 0.0))
			box(st, Vector3(-0.35, 2.55, 1.0), Vector3(0.55, 0.16, 0.3), TAIL)
			box(st, Vector3(0.35, 2.55, 1.0), Vector3(0.55, 0.16, 0.3), HEAD)
			box(st, Vector3(0, 0.44, 0), Vector3(hw * 2.0, 0.16, 5.1), TRIM)
			for sx in [-0.66, 0.66]:
				box(st, Vector3(sx, 0.85, 2.56), Vector3(0.36, 0.14, 0.04), HEAD)
				box(st, Vector3(sx, 1.2, -2.62), Vector3(0.22, 0.4, 0.04), TAIL)
			_wheels(st, hw, 1.65, -1.6, 0.38)
		"police":
			# 순찰차: sedan in paint colour with a blue/red light bar and blue stripe
			var hw := 0.90
			profile(st, [Vector2(-2.25, 0.32), Vector2(2.25, 0.32), Vector2(2.30, 0.62), Vector2(2.05, 0.86), Vector2(0.95, 0.94),
				Vector2(-1.45, 0.98), Vector2(-2.20, 0.90), Vector2(-2.30, 0.62)], hw, PAINT)
			profile(st, [Vector2(-1.35, 0.95), Vector2(0.92, 0.93), Vector2(0.30, 1.40), Vector2(-0.95, 1.42)], hw * 0.88, GLASS)
			box(st, Vector3(0, 1.43, -0.32), Vector3(hw * 1.68, 0.05, 1.15), PAINT)
			box(st, Vector3(0, 0.66, 0), Vector3(hw * 2.04, 0.14, 4.2), Color(0.10, 0.25, 0.70, 0.0))
			box(st, Vector3(-0.3, 1.55, -0.2), Vector3(0.5, 0.14, 0.25), TAIL)
			box(st, Vector3(0.3, 1.55, -0.2), Vector3(0.5, 0.14, 0.25), Color(0.25, 0.45, 1.0, 0.6))
			box(st, Vector3(0, 0.36, 0), Vector3(hw * 2.02, 0.14, 4.5), TRIM)
			for sx in [-0.62, 0.62]:
				box(st, Vector3(sx, 0.72, 2.29), Vector3(0.36, 0.12, 0.04), HEAD)
				box(st, Vector3(sx, 0.78, -2.29), Vector3(0.38, 0.12, 0.04), TAIL)
			_wheels(st, hw, 1.38, -1.38, 0.33)
		"garbage":
			# 청소차: cab + rounded compactor body (paint colour)
			var hw := 1.15
			profile(st, [Vector2(1.9, 0.55), Vector2(3.3, 0.55), Vector2(3.32, 1.55), Vector2(3.05, 2.55), Vector2(1.9, 2.6)], hw, Color(0.92, 0.93, 0.94, 0.0))
			profile(st, [Vector2(2.7, 1.65), Vector2(3.2, 1.65), Vector2(3.0, 2.4), Vector2(2.6, 2.42)], hw * 0.92, GLASS)
			profile(st, [Vector2(-3.1, 0.8), Vector2(1.8, 0.8), Vector2(1.8, 2.9), Vector2(-2.6, 3.0), Vector2(-3.3, 2.4)], hw, PAINT)
			box(st, Vector3(0, 2.0, -3.25), Vector3(hw * 1.9, 1.6, 0.4), TRIM)
			box(st, Vector3(0, 0.55, 0), Vector3(hw * 1.9, 0.28, 6.6), TRIM)
			for sx in [-0.8, 0.8]:
				box(st, Vector3(sx, 0.95, 3.33), Vector3(0.34, 0.16, 0.04), HEAD)
				box(st, Vector3(sx, 0.85, -3.45), Vector3(0.30, 0.16, 0.04), TAIL)
			_wheels(st, hw, 2.45, -1.9, 0.48)
			_wheels(st, hw, -0.75, -0.75, 0.48)
		"bus":
			var hw := 1.25
			box(st, Vector3(0, 1.75, 0), Vector3(hw * 2.0, 2.6, 11.6), PAINT)
			box(st, Vector3(0, 2.15, 0.1), Vector3(hw * 2.02, 0.95, 10.6), GLASS)
			box(st, Vector3(0, 2.0, 5.81), Vector3(hw * 1.8, 1.3, 0.04), GLASS)
			box(st, Vector3(0, 3.1, -1.5), Vector3(hw * 1.4, 0.3, 3.0), Color(0.75, 0.77, 0.80, 0.0))
			box(st, Vector3(0, 0.55, 0), Vector3(hw * 1.96, 0.3, 11.4), TRIM)
			for sx in [-0.85, 0.85]:
				box(st, Vector3(sx, 0.95, 5.82), Vector3(0.34, 0.16, 0.04), HEAD)
				box(st, Vector3(sx, 1.0, -5.82), Vector3(0.30, 0.30, 0.04), TAIL)
			_wheels(st, hw, 3.6, -3.4, 0.5)
	st.index()
	return st.commit()

# Detailed walker for the animated pedestrian shader. UV.x = limb (0 body, 1 left leg, 2 right leg,
# 3 left arm, 4 right arm) so the shader can swing it around the hip / shoulder; UV.y = surface
# (0 skin, 1 shirt, 2 trousers, 3 hair, 4 shoes, 5 bag) coloured per instance in the shader.
static func _pbox(st: SurfaceTool, c: Vector3, s: Vector3, limb: int, surf: int) -> void:
	var h := s * 0.5
	var p := [c + Vector3(-h.x, -h.y, -h.z), c + Vector3(h.x, -h.y, -h.z), c + Vector3(h.x, h.y, -h.z), c + Vector3(-h.x, h.y, -h.z),
		c + Vector3(-h.x, -h.y, h.z), c + Vector3(h.x, -h.y, h.z), c + Vector3(h.x, h.y, h.z), c + Vector3(-h.x, h.y, h.z)]
	for q in [[4, 5, 6, 7], [1, 0, 3, 2], [5, 1, 2, 6], [0, 4, 7, 3], [7, 6, 2, 3], [0, 1, 5, 4]]:
		var a: Vector3 = p[q[0]]
		var b: Vector3 = p[q[1]]
		var cc: Vector3 = p[q[2]]
		var d: Vector3 = p[q[3]]
		var n := (b - a).cross(cc - a).normalized()
		for v in [a, cc, b, a, d, cc]:
			st.set_uv(Vector2(float(limb), float(surf)))
			st.set_normal(n)
			st.add_vertex(v)

static func person_detailed() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# legs (pivot at the hip, y = 0.88): trousers, shoes
	for side in [[-0.1, 1], [0.1, 2]]:
		var x: float = side[0]
		var limb: int = side[1]
		_pbox(st, Vector3(x, 0.66, 0), Vector3(0.15, 0.44, 0.17), limb, 2)      # thigh
		_pbox(st, Vector3(x, 0.27, 0), Vector3(0.13, 0.42, 0.14), limb, 2)      # shin
		_pbox(st, Vector3(x, 0.04, 0.04), Vector3(0.13, 0.09, 0.26), limb, 4)   # shoe
	# torso, hips and shoulders
	_pbox(st, Vector3(0, 0.92, 0), Vector3(0.34, 0.14, 0.2), 0, 2)
	_pbox(st, Vector3(0, 1.2, 0), Vector3(0.38, 0.46, 0.22), 0, 1)
	_pbox(st, Vector3(0, 1.44, 0), Vector3(0.44, 0.08, 0.22), 0, 1)
	_pbox(st, Vector3(0, 1.21, -0.16), Vector3(0.28, 0.34, 0.12), 0, 5)        # backpack / bag
	# neck and head with hair
	_pbox(st, Vector3(0, 1.52, 0), Vector3(0.1, 0.08, 0.1), 0, 0)
	_pbox(st, Vector3(0, 1.66, 0.01), Vector3(0.21, 0.24, 0.22), 0, 0)
	_pbox(st, Vector3(0, 1.79, -0.01), Vector3(0.23, 0.07, 0.24), 0, 3)
	_pbox(st, Vector3(0, 1.69, -0.1), Vector3(0.23, 0.2, 0.05), 0, 3)
	# arms (pivot at the shoulder, y = 1.42): sleeve, forearm, hand
	for side in [[-0.25, 3], [0.25, 4]]:
		var x: float = side[0]
		var limb: int = side[1]
		_pbox(st, Vector3(x, 1.28, 0), Vector3(0.1, 0.3, 0.11), limb, 1)
		_pbox(st, Vector3(x, 1.02, 0.01), Vector3(0.085, 0.26, 0.09), limb, 0)
		_pbox(st, Vector3(x, 0.86, 0.02), Vector3(0.08, 0.09, 0.07), limb, 0)
	return st.commit()

static func person() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var pants := Color(0.16, 0.18, 0.24, 0.0)
	var skin := Color(0.86, 0.68, 0.54, 0.0)
	box(st, Vector3(-0.1, 0.42, 0), Vector3(0.15, 0.84, 0.18), pants)
	box(st, Vector3(0.1, 0.42, 0), Vector3(0.15, 0.84, 0.18), pants)
	box(st, Vector3(0, 1.15, 0), Vector3(0.42, 0.62, 0.24), PAINT)
	box(st, Vector3(-0.27, 1.12, 0), Vector3(0.1, 0.56, 0.12), PAINT)
	box(st, Vector3(0.27, 1.12, 0), Vector3(0.1, 0.56, 0.12), PAINT)
	box(st, Vector3(0, 1.62, 0), Vector3(0.22, 0.26, 0.22), skin)
	box(st, Vector3(0, 1.77, -0.01), Vector3(0.24, 0.06, 0.24), Color(0.12, 0.09, 0.07, 0.0))
	return st.commit()

static func boat() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hull := PAINT
	profile(st, [Vector2(-6.5, -0.4), Vector2(5.0, -0.4), Vector2(7.6, 1.9), Vector2(-6.8, 2.0)], 2.1, hull)
	box(st, Vector3(0, 0.15, 0), Vector3(4.24, 0.22, 11.6), Color(0.08, 0.10, 0.14, 0.0))
	box(st, Vector3(0, 2.0, -0.5), Vector3(3.7, 0.1, 12.4), Color(0.55, 0.42, 0.28, 0.0))
	box(st, Vector3(0, 3.0, -1.6), Vector3(3.2, 2.0, 5.0), Color(0.95, 0.96, 0.97, 0.0))
	box(st, Vector3(0, 3.3, -1.6), Vector3(3.24, 0.7, 4.6), GLASS)
	box(st, Vector3(0, 4.15, -2.2), Vector3(2.4, 0.3, 2.6), Color(0.95, 0.96, 0.97, 0.0))
	box(st, Vector3(0, 4.9, -2.6), Vector3(0.12, 1.6, 0.12), Color(0.2, 0.2, 0.2, 0.0))
	return st.commit()

static func wake() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var c := Color(1, 1, 1, 1)
	for v in [Vector3(-1.6, 0, -5.0), Vector3(1.6, 0, -5.0), Vector3(9.0, 0, -42.0), Vector3(-1.6, 0, -5.0), Vector3(9.0, 0, -42.0), Vector3(-9.0, 0, -42.0)]:
		st.set_color(c)
		st.set_normal(Vector3.UP)
		st.set_uv(Vector2(clampf(v.x / 18.0 + 0.5, 0.0, 1.0), clampf(-v.z / 42.0, 0.0, 1.0)))
		st.add_vertex(v)
	return st.commit()

# 논 (rice paddy): grassy bund (논둑) around a slightly sunken field; unit size, scaled per instance
static func paddy() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var bund := Color(0.42, 0.50, 0.26, 0.0)
	box(st, Vector3(0, 0.0, -0.48), Vector3(1.0, 0.6, 0.04), bund)
	box(st, Vector3(0, 0.0, 0.48), Vector3(1.0, 0.6, 0.04), bund)
	box(st, Vector3(-0.49, 0.0, 0), Vector3(0.02, 0.6, 1.0), bund)
	box(st, Vector3(0.49, 0.0, 0), Vector3(0.02, 0.6, 1.0), bund)
	box(st, Vector3(0, -0.12, 0), Vector3(0.98, 0.5, 0.94), Color(1, 1, 1, 0.0))   # field (tinted per instance)
	return st.commit()

# 비닐하우스: half-round plastic tunnel, unit length along z
static func vinyl_house() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var film := Color(0.90, 0.93, 0.93, 0.0)
	var n := 8
	for i in range(n):
		var a0 := PI * float(i) / float(n)
		var a1 := PI * float(i + 1) / float(n)
		var p0 := Vector3(cos(a0), sin(a0), 0)
		var p1 := Vector3(cos(a1), sin(a1), 0)
		_quad(st, p0 + Vector3(0, 0, 0.5), p1 + Vector3(0, 0, 0.5), p1 + Vector3(0, 0, -0.5), p0 + Vector3(0, 0, -0.5), film)
	for zz in [0.5, -0.5]:
		for i in range(n):
			var a0 := PI * float(i) / float(n)
			var a1 := PI * float(i + 1) / float(n)
			for v in ([Vector3(0, 0, zz), Vector3(cos(a0), sin(a0), zz), Vector3(cos(a1), sin(a1), zz)] if zz > 0.0 else [Vector3(0, 0, zz), Vector3(cos(a1), sin(a1), zz), Vector3(cos(a0), sin(a0), zz)]):
				st.set_color(Color(0.80, 0.84, 0.82, 0.0))
				st.set_normal(Vector3(0, 0, signf(zz)))
				st.add_vertex(v)
	return st.commit()

# 정자: open hilltop pavilion — stone base, red-brown posts, wooden floor, pyramid tile roof
static func jeongja() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stone := Color(0.62, 0.60, 0.55, 0.0)
	var post := Color(0.52, 0.18, 0.12, 0.0)
	var wood := Color(0.50, 0.34, 0.20, 0.0)
	var tile := Color(0.30, 0.30, 0.30, 0.0)
	box(st, Vector3(0, 0.3, 0), Vector3(5.6, 0.6, 5.6), stone)
	box(st, Vector3(0, 1.1, 0), Vector3(5.0, 0.2, 5.0), wood)
	for sx in [-2.1, 2.1]:
		for sz in [-2.1, 2.1]:
			box(st, Vector3(sx, 2.3, sz), Vector3(0.32, 3.4, 0.32), post)
	box(st, Vector3(0, 3.95, 0), Vector3(4.8, 0.3, 4.8), post)
	# pyramid roof with wide eaves
	var top := Vector3(0, 6.0, 0)
	var e := 3.6
	var corners := [Vector3(-e, 3.9, -e), Vector3(e, 3.9, -e), Vector3(e, 3.9, e), Vector3(-e, 3.9, e)]
	for i in range(4):
		var a: Vector3 = corners[i]
		var b: Vector3 = corners[(i + 1) % 4]
		var n := (b - a).cross(top - a).normalized()
		if n.y < 0.0:
			n = -n
		for v in [a, top, b]:
			st.set_color(tile)
			st.set_normal(n)
			st.add_vertex(v)
	box(st, Vector3(0, 6.1, 0), Vector3(0.4, 0.5, 0.4), tile)
	return st.commit()

static func rock() -> ArrayMesh:
	var sp := SphereMesh.new()
	sp.radius = 1.0
	sp.height = 1.3
	sp.radial_segments = 7
	sp.rings = 4
	var arr := sp.get_mesh_arrays()
	var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	for i in range(verts.size()):
		var v := verts[i]
		var n := sin(v.x * 5.1 + v.z * 3.7) * 0.18 + cos(v.y * 6.3 + v.x * 2.2) * 0.12
		verts[i] = v * (1.0 + n)
		if verts[i].y < -0.2:
			verts[i].y = -0.2
	arr[Mesh.ARRAY_VERTEX] = verts
	var st := SurfaceTool.new()
	var am := ArrayMesh.new()
	am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	st.create_from(am, 0)
	st.generate_normals()
	return st.commit()
