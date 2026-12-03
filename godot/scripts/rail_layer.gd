class_name RailLayer
extends Node3D

# Surface railways on real-city maps: ballast bed with embankments, rails, catenary masts, stations
# with platforms and name boards, and two 1호선 trains running in opposite directions.

const TRAIN_CARS := 8
var _path: PackedVector3Array = PackedVector3Array()
var _cum: PackedFloat32Array = PackedFloat32Array()
var _len: float = 0.0
var _train_mm: MultiMesh
var _s: float = 0.0

static func _rail_y(x: float, z: float) -> float:
	# embankments over hollows, bridges over water
	return maxf(TerrainField.sample_height(x, z), TerrainField.WATER_LEVEL + 3.5) + 0.6

func build(r: CityRenderer, rails: Array, stations: Array) -> void:
	for c in get_children():
		c.queue_free()
	_path = PackedVector3Array()
	_train_mm = null
	var bed := SurfaceTool.new()
	bed.begin(Mesh.PRIMITIVE_TRIANGLES)
	var steel := SurfaceTool.new()
	steel.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mast := SurfaceTool.new()
	mast.begin(Mesh.PRIMITIVE_TRIANGLES)
	var first := true
	for rl in rails:
		var poly: Array = rl[1]
		var pts: Array = []
		for i in range(poly.size() - 1):
			var a := RealCities.to_world(poly[i][0], poly[i][1])
			var b := RealCities.to_world(poly[i + 1][0], poly[i + 1][1])
			var n := maxi(1, int(a.distance_to(b) / 12.0))
			for k in range(n):
				var q := a.lerp(b, float(k) / float(n))
				pts.append(Vector3(q.x, _rail_y(q.x, q.y), q.y))
		var lp: Array = poly[poly.size() - 1]
		var e := RealCities.to_world(lp[0], lp[1])
		pts.append(Vector3(e.x, _rail_y(e.x, e.y), e.y))
		# smooth the grade a little (never below the ground)
		for _p in range(3):
			for i in range(1, pts.size() - 1):
				var pv: Vector3 = pts[i]
				pv.y = maxf(_rail_y(pv.x, pv.z) - 1.5, ((pts[i - 1] as Vector3).y + (pts[i + 1] as Vector3).y + pv.y) / 3.0)
				pts[i] = pv
		var tracks := 2 if first else 1
		var dist := 0.0
		for i in range(pts.size() - 1):
			var p0: Vector3 = pts[i]
			var p1: Vector3 = pts[i + 1]
			var f := p1 - p0
			f.y = 0.0
			f = f.normalized()
			var rt := Vector3(-f.z, 0, f.x)
			var yaw := atan2(f.x, f.z)
			var mid := (p0 + p1) * 0.5
			var seg_l := p0.distance_to(p1)
			var gnd := TerrainField.sample_height(mid.x, mid.z)
			var hgt := maxf(0.8, mid.y - gnd + 0.6)
			if mid.y - gnd > 4.0:
				# bridge: deck and piers instead of a solid embankment
				CityRenderer._st_cuboid(bed, Vector3(mid.x, mid.y - 0.6, mid.z), Vector3(4.2 * float(tracks) + 1.4, 1.2, seg_l + 0.4), yaw)
				if i % 3 == 0:
					CityRenderer._st_cuboid(mast, Vector3(mid.x, (mid.y + gnd) * 0.5 - 0.6, mid.z), Vector3(2.0, mid.y - gnd, 2.0), yaw)
			else:
				CityRenderer._st_cuboid(bed, Vector3(mid.x, mid.y - hgt * 0.5, mid.z), Vector3(4.2 * float(tracks) + 1.0, hgt, seg_l + 0.4), yaw)
			for t in range(tracks):
				var off := (float(t) - float(tracks - 1) * 0.5) * 4.2
				for sg in [-0.72, 0.72]:
					var o: Vector3 = rt * (off + sg)
					CityRenderer._st_beam(steel, p0 + o + Vector3(0, 0.15, 0), p1 + o + Vector3(0, 0.15, 0), 0.16)
			dist += seg_l
			if first and int(dist / 60.0) != int((dist - seg_l) / 60.0):
				var side := rt * (4.2 * float(tracks) * 0.5 + 1.0)
				CityRenderer._st_beam(mast, p0 + side, p0 + side + Vector3(0, 7.5, 0), 0.3)
				CityRenderer._st_beam(mast, p0 + side + Vector3(0, 7.2, 0), p0 - side * 0.9 + Vector3(0, 7.2, 0), 0.18)
			if i % 2 == 0:
				r._clear_trees_circle(mid, 8.0)
		if first:
			_path = PackedVector3Array(pts)
		first = false
	for st in stations:
		_station(r, bed, mast, RealCities.to_world(st[0], st[1]), str(st[2]))
	CityRenderer._commit_st(self, bed, r.B.mat_granite_dark, "RailBed")
	CityRenderer._commit_st(self, steel, r.B.mat_aluminum, "Rails")
	CityRenderer._commit_st(self, mast, r.B.mat_concrete, "Catenary")
	_cum = PackedFloat32Array()
	_cum.resize(_path.size())
	_len = 0.0
	for i in range(_path.size()):
		if i > 0:
			_len += _path[i - 1].distance_to(_path[i])
		_cum[i] = _len
	_train_mm = MultiMesh.new()
	_train_mm.transform_format = MultiMesh.TRANSFORM_3D
	_train_mm.use_custom_data = true
	_train_mm.use_colors = true
	_train_mm.mesh = DetailMeshes.vehicle("bus")
	_train_mm.instance_count = TRAIN_CARS * 2
	for i in range(_train_mm.instance_count):
		_train_mm.set_instance_color(i, Color.WHITE)
		_train_mm.set_instance_custom_data(i, Color(0.16, 0.30, 0.62))
	var tmi := MultiMeshInstance3D.new()
	tmi.multimesh = _train_mm
	tmi.material_override = r._veh_mat
	add_child(tmi)

func _station(r: CityRenderer, bed: SurfaceTool, mast: SurfaceTool, sp: Vector2, sname: String) -> void:
	if _path.size() < 3:
		return
	var best := 0
	var bd := INF
	for i in range(_path.size()):
		var d := Vector2(_path[i].x - sp.x, _path[i].z - sp.y).length()
		if d < bd:
			bd = d
			best = i
	var c: Vector3 = _path[best]
	var nx: Vector3 = _path[mini(best + 1, _path.size() - 1)] - _path[maxi(best - 1, 0)]
	nx.y = 0.0
	nx = nx.normalized()
	var yaw := atan2(nx.x, nx.z)
	var rt := Vector3(-nx.z, 0, nx.x)
	for s in [-1.0, 1.0]:
		CityRenderer._st_cuboid(bed, c + rt * s * 6.6 + Vector3(0, 0.4, 0), Vector3(3.2, 1.0, 150.0), yaw)
		CityRenderer._st_cuboid(mast, c + rt * s * 6.6 + Vector3(0, 4.6, 0), Vector3(3.6, 0.25, 120.0), yaw)
	var house := c + rt * 17.0
	house.y = TerrainField.sample_height(house.x, house.z)
	CityRenderer._st_cuboid(mast, house + Vector3(0, 4.0, 0), Vector3(18.0, 8.0, 30.0), yaw)
	var lb := Label3D.new()
	lb.text = sname
	lb.font_size = 96
	lb.pixel_size = 0.02
	lb.outline_size = 10
	lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lb.position = house + Vector3(0, 13.0, 0)
	lb.visibility_range_end = 2500.0
	add_child(lb)
	r._clear_trees_circle(house, 20.0)

func _point(s: float) -> Array:
	s = clampf(s, 0.0, _len)
	var lo := 0
	var hi := _cum.size() - 1
	while hi - lo > 1:
		var m := (lo + hi) / 2
		if _cum[m] <= s:
			lo = m
		else:
			hi = m
	var l := maxf(_cum[hi] - _cum[lo], 0.001)
	var u := (s - _cum[lo]) / l
	return [_path[lo].lerp(_path[hi], u), (_path[hi] - _path[lo]).normalized()]

func update(dt: float) -> void:
	if _train_mm == null or _path.size() < 2:
		return
	_s = fmod(_s + dt * 22.0, _len * 2.0)
	for tr in range(2):
		var head := fmod(_s + float(tr) * _len * 0.8, _len * 2.0)
		var fwd := head < _len
		var s := head if fwd else _len * 2.0 - head
		for c in range(TRAIN_CARS):
			var pd: Array = _point(s - float(c) * 20.5 * (1.0 if fwd else -1.0))
			var d: Vector3 = (pd[1] as Vector3) * (1.0 if fwd else -1.0)
			var rt := Vector3(-d.z, 0, d.x)
			var pos: Vector3 = (pd[0] as Vector3) + rt * 2.1 + Vector3(0, 0.3, 0)
			_train_mm.set_instance_transform(tr * TRAIN_CARS + c, Transform3D(Basis(Vector3.UP, atan2(d.x, d.z)).scaled(Vector3(1.15, 1.25, 1.75)), pos))
